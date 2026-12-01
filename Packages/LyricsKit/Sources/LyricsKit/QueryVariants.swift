import CoreFoundation
import Foundation

/// Cross-language normalization and transliteration helpers for lyrics lookup.
/// Supports Simplified/Traditional Chinese, Japanese Kanji/Kana <-> Romaji,
/// and stripping streaming/domestic subtitle annotations.
enum QueryVariants {
    private static let metadataTagPattern =
        #"\s*[\(\[（](?:[^)\]）]*(?:feat|ft\.?|with|remaster|live|deluxe|tv\s*size|tv\s*ver|movie\s*ver|short\s*ver|full\s*ver|original|ver\.?|version|instrumental|off\s*vocal|片头曲|片尾曲|主题曲|插曲|动画|电影|电视剧|完整版|伴奏|《[^》]*》)[^)\]）]*)[\)\]）]"#

    private static let bracketAnnotationPattern = #"\s*[《【][^》】]*[》】]"#

    private static let parentheticalPattern = #"[\(（]([^\)）]+)[\)）]"#

    /// Streaming services and domestic players add suffixes that lyric databases usually lack.
    static func simplifiedTitle(_ title: String) -> String {
        var result = title
        if let range = result.range(of: " - ") {
            result = String(result[..<range.lowerBound])
        }
        result = result.replacingOccurrences(
            of: metadataTagPattern,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        result = result.replacingOccurrences(
            of: bracketAnnotationPattern,
            with: "",
            options: [.regularExpression]
        )
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? title : trimmed
    }

    /// Removes any trailing/embedded parenthetical (including translated titles like
    /// "夜に駆ける (Racing into the Night)" -> "夜に駆ける").
    static func stripParenthetical(_ title: String) -> String {
        let stripped = title.replacingOccurrences(
            of: #"\s*[\(（][^\)）]+[\)）]"#,
            with: "",
            options: .regularExpression
        ).trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? title : stripped
    }

    /// Extracts an alternate/translated title inside parentheses when it is not
    /// a version/metadata tag (e.g. "アイドル (Idol)" -> "Idol").
    static func parentheticalAlternate(_ title: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: parentheticalPattern) else { return nil }
        let ns = title as NSString
        let matches = regex.matches(in: title, range: NSRange(location: 0, length: ns.length))
        for match in matches where match.numberOfRanges > 1 {
            let inner = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard inner.count >= 2 else { continue }
            let wrapped = "(\(inner))"
            if wrapped.range(of: metadataTagPattern, options: [.regularExpression, .caseInsensitive]) == nil {
                return inner
            }
        }
        return nil
    }

    /// True if the string contains Hiragana or Katakana.
    static func containsJapaneseKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x3040...0x309F).contains(v)
                || (0x30A0...0x30FF).contains(v)
                || (0x31F0...0x31FF).contains(v)
        }
    }

    /// True if the string contains CJK Unified Ideographs or Japanese Kana.
    static func containsCJK(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let v = scalar.value
            return (0x4E00...0x9FFF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0x3040...0x30FF).contains(v)
        }
    }

    /// True if the string is pure ASCII with at least two Latin letters.
    static func isRomajiCandidate(_ text: String) -> Bool {
        guard !text.isEmpty, text.allSatisfy(\.isASCII) else { return false }
        let letterCount = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        return letterCount >= 2
    }

    /// Rewrites the query in Simplified and Traditional Chinese, leaving out any that match the original.
    static func chineseScriptVariants(title: String, artist: String) -> [(title: String, artist: String)] {
        var variants: [(title: String, artist: String)] = []
        for transform in [StringTransform("Hant-Hans"), StringTransform("Hans-Hant")] {
            let t = title.applyingTransform(transform, reverse: false) ?? title
            let a = artist.applyingTransform(transform, reverse: false) ?? artist
            let isOriginal = t == title && a == artist
            if !isOriginal, !variants.contains(where: { $0.title == t && $0.artist == a }) {
                variants.append((t, a))
            }
        }
        return variants
    }

    /// Converts Japanese Kanji/Kana to ASCII Romaji using CoreFoundation's Japanese tokenizer.
    static func japaneseRomaji(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, containsCJK(trimmed) else { return nil }

        let cfText = trimmed as CFString
        let range = CFRangeMake(0, CFStringGetLength(cfText))
        let locale = CFLocaleCreate(nil, CFLocaleIdentifier("ja" as CFString))
        let tokenizer = CFStringTokenizerCreate(nil, cfText, range, kCFStringTokenizerUnitWord, locale)

        var tokens: [String] = []
        while CFStringTokenizerAdvanceToNextToken(tokenizer) != [] {
            if let latin = CFStringTokenizerCopyCurrentTokenAttribute(
                tokenizer,
                kCFStringTokenizerAttributeLatinTranscription
            ) as? String {
                tokens.append(latin)
            } else {
                let tokRange = CFStringTokenizerGetCurrentTokenRange(tokenizer)
                if let sub = CFStringCreateWithSubstring(nil, cfText, tokRange) as String? {
                    let s = sub.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !s.isEmpty { tokens.append(s) }
                }
            }
        }

        let joined = tokens
            .joined(separator: " ")
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !joined.isEmpty, joined.lowercased() != trimmed.lowercased() else { return nil }
        return joined
    }

    /// Converts ASCII Romaji to Katakana (e.g. "aidoru" -> "アイドル").
    static func romajiToKatakana(_ text: String) -> String? {
        transliterateRomaji(text, transform: StringTransform("Latin-Katakana"))
    }

    /// Converts ASCII Romaji to Hiragana (e.g. "yoru ni kakeru" -> "よるにかける").
    static func romajiToHiragana(_ text: String) -> String? {
        transliterateRomaji(text, transform: StringTransform("Latin-Hiragana"))
    }

    private static func transliterateRomaji(_ text: String, transform: StringTransform) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard isRomajiCandidate(trimmed) else { return nil }
        guard let converted = trimmed.applyingTransform(transform, reverse: false) else { return nil }
        let compact = converted.replacingOccurrences(of: " ", with: "")
        guard containsJapaneseKana(compact), compact != trimmed else { return nil }
        return compact
    }

    /// Conservative cross-language fallbacks for automatic lookup (`lyrics(for:)`).
    /// Only fires Japanese Romaji when Japanese Kana is actually present, and
    /// never converts English titles to Kana automatically.
    static func automaticCrossLanguageVariants(title: String, artist: String) -> [(title: String, artist: String)] {
        var variants: [(title: String, artist: String)] = []

        func append(_ t: String, _ a: String) {
            let ct = t.trimmingCharacters(in: .whitespacesAndNewlines)
            let ca = a.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ct.isEmpty || !ca.isEmpty else { return }
            if ct == title && ca == artist { return }
            if !variants.contains(where: { $0.title == ct && $0.artist == ca }) {
                variants.append((ct, ca))
            }
        }

        let simplified = simplifiedTitle(title)
        let baseTitle = stripParenthetical(simplified)
        if baseTitle != title && baseTitle != simplified {
            append(baseTitle, artist)
        }
        if let alt = parentheticalAlternate(title) {
            append(alt, artist)
        }

        if containsJapaneseKana(baseTitle) || containsJapaneseKana(artist) {
            let titleRomaji = containsJapaneseKana(baseTitle) ? japaneseRomaji(baseTitle) : nil
            let artistRomaji = containsJapaneseKana(artist) ? japaneseRomaji(artist) : nil
            if let rt = titleRomaji, let ra = artistRomaji {
                append(rt, ra)
                append(rt, artist)
                append(baseTitle, ra)
            } else if let rt = titleRomaji {
                append(rt, artist)
            } else if let ra = artistRomaji {
                append(baseTitle, ra)
            }
        }

        return variants
    }

    /// Broader cross-language fallbacks for manual user search (`search(title:artist:)`),
    /// including Kanji/Kana -> Romaji and Romaji -> Katakana/Hiragana.
    static func manualSearchVariants(title: String, artist: String) -> [(title: String, artist: String)] {
        var variants = automaticCrossLanguageVariants(title: title, artist: artist)

        func append(_ t: String, _ a: String) {
            let ct = t.trimmingCharacters(in: .whitespacesAndNewlines)
            let ca = a.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ct.isEmpty || !ca.isEmpty else { return }
            if ct == title && ca == artist { return }
            if !variants.contains(where: { $0.title == ct && $0.artist == ca }) {
                variants.append((ct, ca))
            }
        }

        let baseTitle = stripParenthetical(simplifiedTitle(title))
        if baseTitle != title {
            append(baseTitle, artist)
        }

        let titleRomaji = japaneseRomaji(baseTitle)
        let artistRomaji = japaneseRomaji(artist)
        if let rt = titleRomaji, let ra = artistRomaji {
            append(rt, ra)
            append(rt, artist)
            append(baseTitle, ra)
        } else if let rt = titleRomaji {
            append(rt, artist)
        } else if let ra = artistRomaji {
            append(baseTitle, ra)
        }

        if isRomajiCandidate(baseTitle) {
            if let kata = romajiToKatakana(baseTitle) {
                append(kata, artist)
            }
            if let hira = romajiToHiragana(baseTitle) {
                append(hira, artist)
            }
        }

        return variants
    }
}
