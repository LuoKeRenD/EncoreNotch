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
}
