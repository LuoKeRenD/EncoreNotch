import XCTest
@testable import LyricsKit

final class QQMusicProviderTests: XCTestCase {
    func testDecodesHTMLEntitiesInLyricsAndMetadata() {
        let decoded = QQMusicProvider.decodeHTMLEntities("Don&#39;t Stop &amp; &quot;Go&quot; &apos;Now&apos;")
        XCTAssertEqual(decoded, #"Don't Stop & "Go" 'Now'"#)
    }

    func testRecognizesQQMusicInstrumentalPlaceholder() {
        let raw = "[00:00.00]此歌曲为没有填词的纯音乐，请您欣赏"
        XCTAssertEqual(QQMusicProvider.parseRawLyric(raw), .instrumental)
    }

    func testSearchesSmartboxAndFetchesSyncedLyrics() async throws {
        let smartboxJSON = Data(#"""
        {
          "code": 0,
          "data": {
            "song": {
              "itemlist": [
                {"id": "97773", "mid": "0039MnYb0qxYhV", "name": "晴天", "singer": "周杰伦"}
              ]
            }
          }
        }
        """#.utf8)

        let lyricJSON = Data(#"""
        {
          "code": 0,
          "lyric": "[00:00.00]晴天 - 周杰伦\n[00:28.50]故事的小黄花\n[00:32.10]Don&#39;t cry"
        }
        """#.utf8)

        let provider = QQMusicProvider { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://y.qq.com/")
            let url = request.url?.absoluteString ?? ""
            if url.contains("smartbox_new.fcg") {
                return (smartboxJSON, 200)
            }
            if url.contains("fcg_query_lyric_new.fcg") {
                XCTAssertTrue(url.contains("songmid=0039MnYb0qxYhV"))
                return (lyricJSON, 200)
            }
            return (Data(), 404)
        }

        let lyrics = try await provider.lyrics(for: TrackQuery(title: "晴天", artist: "周杰伦", duration: 269))
        guard case .synced(let lines) = lyrics else {
            return XCTFail("Expected synced lyrics, got \(String(describing: lyrics))")
        }
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[1].text, "故事的小黄花")
        XCTAssertEqual(lines[2].text, "Don't cry")
    }

    func testCompositeFallsBackToQQMusicWhenLRCLIBMissesOrFails() async throws {
        let failingLRCLIB = LRCLIBProvider { _ in
            throw LyricsError.badStatus(503)
        }

        let smartboxJSON = Data(#"""
        {"code":0,"data":{"song":{"itemlist":[{"id":"1","mid":"mid123","name":"稻香","singer":"周杰伦"}]}}}
        """#.utf8)
        let lyricJSON = Data(#"""
        {"code":0,"lyric":"[00:05.00]对这个世界如果你有太多的抱怨"}
        """#.utf8)

        let qq = QQMusicProvider { request in
            let url = request.url?.absoluteString ?? ""
            return url.contains("smartbox_new.fcg") ? (smartboxJSON, 200) : (lyricJSON, 200)
        }

        let composite = CompositeLyricsProvider(lrclib: failingLRCLIB, qqMusic: qq)
        let lyrics = try await composite.lyrics(for: TrackQuery(title: "稻香", artist: "周杰伦"))
        guard case .synced(let lines) = lyrics else {
            return XCTFail("Expected synced lyrics from QQ Music fallback")
        }
        XCTAssertEqual(lines.first?.text, "对这个世界如果你有太多的抱怨")
    }

    func testCompositeUpgradesPlainLRCLIBToSyncedQQMusic() async throws {
        let plainLRCLIB = LRCLIBProvider { _ in
            let json = Data(#"[{"id":1,"trackName":"晴天","artistName":"周杰伦","plainLyrics":"故事的小黄花"}]"#.utf8)
            return (json, 200)
        }
        let smartboxJSON = Data(#"""
        {"code":0,"data":{"song":{"itemlist":[{"id":"1","mid":"mid999","name":"晴天","singer":"周杰伦"}]}}}
        """#.utf8)
        let lyricJSON = Data(#"""
        {"code":0,"lyric":"[00:28.50]故事的小黄花"}
        """#.utf8)
        let qq = QQMusicProvider { request in
            let url = request.url?.absoluteString ?? ""
            return url.contains("smartbox_new.fcg") ? (smartboxJSON, 200) : (lyricJSON, 200)
        }

        let composite = CompositeLyricsProvider(lrclib: plainLRCLIB, qqMusic: qq)
        let lyrics = try await composite.lyrics(for: TrackQuery(title: "晴天", artist: "周杰伦"))
        guard case .synced(let lines) = lyrics else {
            return XCTFail("Expected synced lyrics from QQ Music to upgrade plain LRCLIB")
        }
        XCTAssertEqual(lines.first?.text, "故事的小黄花")
    }

    func testParsesQRCWordByWordLyrics() {
        let qrc = """
        [offset:0]
        [28500,3200]故(28500,400)事(28900,400)的(29300,300)小(29600,400)黄(30000,500)花(30500,1200)
        """
        let lines = QRCParser.parseQRCContent(qrc)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].text, "故事的小黄花")
        XCTAssertEqual(lines[0].start, 28.5, accuracy: 0.001)
        XCTAssertEqual(lines[0].end ?? 0, 31.7, accuracy: 0.001)
        XCTAssertEqual(lines[0].words.count, 6)
        XCTAssertEqual(lines[0].words[0].text, "故")
        XCTAssertEqual(lines[0].words[0].start, 28.5, accuracy: 0.001)
        XCTAssertEqual(lines[0].words[0].end, 28.9, accuracy: 0.001)
        XCTAssertTrue(Lyrics.synced(lines).hasWordTiming)
    }

    func testCompositePrefersQQMusicOverLRCLIB() async throws {
        let lrclib = LRCLIBProvider { _ in
            let json = Data(#"[{"id":1,"trackName":"晴天","artistName":"周杰伦","duration":269,"syncedLyrics":"[00:28.50]LRCLIB line"}]"#.utf8)
            return (json, 200)
        }
        let smartboxJSON = Data(#"""
        {"code":0,"data":{"song":{"itemlist":[{"id":"1","mid":"mid999","name":"晴天","singer":"周杰伦"}]}}}
        """#.utf8)
        let lyricJSON = Data(#"""
        {"code":0,"lyric":"[00:28.50]QQ Music line"}
        """#.utf8)
        let qq = QQMusicProvider { request in
            let url = request.url?.absoluteString ?? ""
            if url.contains("smartbox_new.fcg") { return (smartboxJSON, 200) }
            if url.contains("fcg_query_lyric_new.fcg") { return (lyricJSON, 200) }
            return (Data(), 404)
        }

        let composite = CompositeLyricsProvider(lrclib: lrclib, qqMusic: qq)
        let lyrics = try await composite.lyrics(for: TrackQuery(title: "晴天", artist: "周杰伦", duration: 269))
        guard case .synced(let lines) = lyrics else {
            return XCTFail("Expected synced lyrics")
        }
        XCTAssertEqual(lines.first?.text, "QQ Music line")
    }

    func testMergesTranslationsIntoSyncedLinesAndAMLLPayload() {
        let original = [
            LyricLine(start: 10.0, text: "夢ならばどれほどよかったでしょう", end: 14.0),
            LyricLine(start: 14.5, text: "未だにあなたのことを夢にみる", end: 18.0),
        ]
        let trans = LRCParser.parse("""
        [00:10.05]如果这一切都是梦境该有多好
        [00:14.50]//
        """)
        let merged = QRCParser.mergeTranslations(trans, into: original)
        XCTAssertEqual(merged[0].translation, "如果这一切都是梦境该有多好")
        XCTAssertNil(merged[1].translation)
        XCTAssertTrue(Lyrics.synced(merged).hasTranslation)

        let payload = AMLLPayload.lines(from: merged)
        XCTAssertEqual(payload[0]["translatedLyric"] as? String, "如果这一切都是梦境该有多好")
        XCTAssertEqual(payload[1]["translatedLyric"] as? String, "")

        let hiddenPayload = AMLLPayload.lines(from: merged, includeTranslation: false)
        XCTAssertEqual(hiddenPayload[0]["translatedLyric"] as? String, "")
    }

    func testOnDemandTranslatorPopulatesMissingTranslations() async throws {
        let translator = LyricsTranslator { _ in
            let response = Data(#"[[["那片雪花曾落在我的鼻尖\n","That snowflake once fell on my nose\n"],["现在正倒飞回往年冬天","Now flying backwards to last winter"]],null,"en"]"#.utf8)
            return (response, 200)
        }
        let lines = [
            LyricLine(start: 23.56, text: "That snowflake once fell on my nose"),
            LyricLine(start: 28.55, text: "Now flying backwards to last winter"),
        ]
        let translated = try await translator.translate(lines)
        XCTAssertEqual(translated[0].translation, "那片雪花曾落在我的鼻尖")
        XCTAssertEqual(translated[1].translation, "现在正倒飞回往年冬天")
    }
}
