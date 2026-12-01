import Foundation
import Testing
@testable import LyricsKit

@Suite("Cross-language & Japanese Romaji Query Variants")
struct QueryVariantsTests {
    @Test("Converts Japanese kana and kanji to ASCII romaji")
    func japaneseToRomaji() {
        #expect(QueryVariants.japaneseRomaji("夜に駆ける") == "yoru ni kakeru")
        #expect(QueryVariants.japaneseRomaji("アイドル") == "aidoru")
        #expect(QueryVariants.japaneseRomaji("宇多田ヒカル") == "utada hikaru")
        let eva = QueryVariants.japaneseRomaji("残酷な天使のテーゼ") ?? ""
        let isASCII = eva.allSatisfy(\.isASCII)
        #expect(isASCII)
        #expect(eva.contains("zankoku"))
    }

    @Test("Converts romaji input to Katakana and Hiragana")
    func romajiToKana() {
        #expect(QueryVariants.romajiToKatakana("aidoru") == "アイドル")
        #expect(QueryVariants.romajiToHiragana("yoru ni kakeru") == "よるにかける")
        #expect(QueryVariants.romajiToKatakana("12345") == nil)
    }

    @Test("Strips domestic/anime annotations and extracts parenthetical alternates")
    func subtitleAndParenthetical() {
        #expect(QueryVariants.simplifiedTitle("紅蓮華 (《鬼灭之刃》TV动画片头曲)") == "紅蓮華")
        #expect(QueryVariants.simplifiedTitle("Lemon (TV Size)") == "Lemon")
        #expect(QueryVariants.simplifiedTitle("アイドル（Original）") == "アイドル")
        #expect(QueryVariants.stripParenthetical("夜に駆ける (Racing into the Night)") == "夜に駆ける")
        #expect(QueryVariants.parentheticalAlternate("夜に駆ける (Racing into the Night)") == "Racing into the Night")
        #expect(QueryVariants.parentheticalAlternate("Lemon (TV Size)") == nil)
    }

    @Test("LRCLIB falls back to Japanese romaji when original script misses")
    func lrclibRomajiFallback() async throws {
        let provider = LRCLIBProvider { request in
            let url = request.url!
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let track = items.first(where: { $0.name == "track_name" })?.value ?? ""
            if track.lowercased() == "yoru ni kakeru" {
                let json = """
                [{"id": 42, "trackName": "Yoru ni Kakeru", "artistName": "YOASOBI", "duration": 261, "syncedLyrics": "[00:01.00] 沈むように溶けてゆくように"}]
                """
                return (Data(json.utf8), 200)
            }
            return (Data("[]".utf8), 200)
        }

        let lyrics = try await provider.lyrics(for: TrackQuery(
            title: "夜に駆ける",
            artist: "YOASOBI",
            duration: 261
        ))
        if case .synced(let lines) = lyrics {
            #expect(lines.first?.text == "沈むように溶けてゆくように")
        } else {
            Issue.record("Expected synced lyrics via romaji fallback")
        }
    }

    @Test("QQ Music manual search falls back from romaji to Katakana")
    func qqMusicRomajiToKatakanaSearch() async throws {
        let provider = QQMusicProvider { request in
            let url = request.url!
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if url.path.contains("smartbox_new.fcg") {
                let key = items.first(where: { $0.name == "key" })?.value ?? ""
                if key.contains("アイドル") {
                    let json = """
                    {"code": 0, "data": {"song": {"itemlist": [{"id": "1", "mid": "mid_idol", "name": "アイドル", "singer": "YOASOBI"}]}}}
                    """
                    return (Data(json.utf8), 200)
                }
                return (Data(#"{"code": 0, "data": {"song": {"itemlist": []}}}"#.utf8), 200)
            } else {
                let json = """
                {"code": 0, "lyric": "[00:05.00] 無敵の笑顔で荒らすメディア"}
                """
                return (Data(json.utf8), 200)
            }
        }

        let results = try await provider.search(title: "aidoru", artist: "YOASOBI")
        #expect(results.count == 1)
        #expect(results.first?.title == "アイドル")
        #expect(results.first?.source == "QQ Music")
    }
}
