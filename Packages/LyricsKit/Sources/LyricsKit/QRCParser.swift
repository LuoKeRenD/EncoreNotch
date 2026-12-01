import Compression
import Foundation

/// Decrypts and parses QQ Music's word-synced QRC lyric payloads.
public enum QRCParser {
    // QQ Music's 3-key DES schedule (applied as Decrypt(k1) -> Encrypt(k2) -> Decrypt(k3)).
    private static let key1 = Array("!@#)(NHL".utf8)
    private static let key2 = Array("123ZXC!@".utf8)
    private static let key3 = Array("!@#)(*$%".utf8)

    private static let sbox1: [UInt8] = [
        14,  4, 13,  1,  2, 15, 11,  8,  3, 10,  6, 12,  5,  9,  0,  7,
         0, 15,  7,  4, 14,  2, 13,  1, 10,  6, 12, 11,  9,  5,  3,  8,
         4,  1, 14,  8, 13,  6,  2, 11, 15, 12,  9,  7,  3, 10,  5,  0,
        15, 12,  8,  2,  4,  9,  1,  7,  5, 11,  3, 14, 10,  0,  6, 13,
    ]
    private static let sbox2: [UInt8] = [
        15,  1,  8, 14,  6, 11,  3,  4,  9,  7,  2, 13, 12,  0,  5, 10,
         3, 13,  4,  7, 15,  2,  8, 15, 12,  0,  1, 10,  6,  9, 11,  5,
         0, 14,  7, 11, 10,  4, 13,  1,  5,  8, 12,  6,  9,  3,  2, 15,
        13,  8, 10,  1,  3, 15,  4,  2, 11,  6,  7, 12,  0,  5, 14,  9,
    ]
    private static let sbox3: [UInt8] = [
        10,  0,  9, 14,  6,  3, 15,  5,  1, 13, 12,  7, 11,  4,  2,  8,
        13,  7,  0,  9,  3,  4,  6, 10,  2,  8,  5, 14, 12, 11, 15,  1,
        13,  6,  4,  9,  8, 15,  3,  0, 11,  1,  2, 12,  5, 10, 14,  7,
         1, 10, 13,  0,  6,  9,  8,  7,  4, 15, 14,  3, 11,  5,  2, 12,
    ]
    private static let sbox4: [UInt8] = [
         7, 13, 14,  3,  0,  6,  9, 10,  1,  2,  8,  5, 11, 12,  4, 15,
        13,  8, 11,  5,  6, 15,  0,  3,  4,  7,  2, 12,  1, 10, 14,  9,
        10,  6,  9,  0, 12, 11,  7, 13, 15,  1,  3, 14,  5,  2,  8,  4,
         3, 15,  0,  6, 10, 10, 13,  8,  9,  4,  5, 11, 12,  7,  2, 14,
    ]
    private static let sbox5: [UInt8] = [
         2, 12,  4,  1,  7, 10, 11,  6,  8,  5,  3, 15, 13,  0, 14,  9,
        14, 11,  2, 12,  4,  7, 13,  1,  5,  0, 15, 10,  3,  9,  8,  6,
         4,  2,  1, 11, 10, 13,  7,  8, 15,  9, 12,  5,  6,  3,  0, 14,
        11,  8, 12,  7,  1, 14,  2, 13,  6, 15,  0,  9, 10,  4,  5,  3,
    ]
    private static let sbox6: [UInt8] = [
        12,  1, 10, 15,  9,  2,  6,  8,  0, 13,  3,  4, 14,  7,  5, 11,
        10, 15,  4,  2,  7, 12,  9,  5,  6,  1, 13, 14,  0, 11,  3,  8,
         9, 14, 15,  5,  2,  8, 12,  3,  7,  0,  4, 10,  1, 13, 11,  6,
         4,  3,  2, 12,  9,  5, 15, 10, 11, 14,  1,  7,  6,  0,  8, 13,
    ]
    private static let sbox7: [UInt8] = [
         4, 11,  2, 14, 15,  0,  8, 13,  3, 12,  9,  7,  5, 10,  6,  1,
        13,  0, 11,  7,  4,  9,  1, 10, 14,  3,  5, 12,  2, 15,  8,  6,
         1,  4, 11, 13, 12,  3,  7, 14, 10, 15,  6,  8,  0,  5,  9,  2,
         6, 11, 13,  8,  1,  4, 10,  7,  9,  5,  0, 15, 14,  2,  3, 12,
    ]
    private static let sbox8: [UInt8] = [
        13,  2,  8,  4,  6, 15, 11,  1, 10,  9,  3, 14,  5,  0, 12,  7,
         1, 15, 13,  8, 10,  3,  7,  4, 12,  5,  6, 11,  0, 14,  9,  2,
         7, 11,  4,  1,  9, 12, 14,  2,  0,  6, 10, 13, 15,  3,  5,  8,
         2,  1, 14,  7,  4, 10,  8, 13, 15, 12,  9,  0,  3,  5,  6, 11,
    ]

    private static let keyRndShift: [UInt32] = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]
    private static let keyPermC: [Int] = [
        56, 48, 40, 32, 24, 16,  8,  0, 57, 49, 41, 33, 25, 17,
         9,  1, 58, 50, 42, 34, 26, 18, 10,  2, 59, 51, 43, 35,
    ]
    private static let keyPermD: [Int] = [
        62, 54, 46, 38, 30, 22, 14,  6, 61, 53, 45, 37, 29, 21,
        13,  5, 60, 52, 44, 36, 28, 20, 12,  4, 27, 19, 11,  3,
    ]
    private static let keyCompression: [Int] = [
        13, 16, 10, 23,  0,  4,  2, 27, 14,  5, 20,  9,
        22, 18, 11,  3, 25,  7, 15,  6, 26, 19, 12,  1,
        40, 51, 30, 36, 46, 54, 29, 39, 50, 44, 32, 47,
        43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31,
    ]

    // Precomputed 3DES decrypt schedules.
    private static let schedules: ([[UInt8]], [[UInt8]], [[UInt8]]) = (
        desKeySetup(key1, decrypt: true),
        desKeySetup(key2, decrypt: false),
        desKeySetup(key3, decrypt: true)
    )

    // MARK: - Public API

    /// Parses the XML response from `lyric_download.fcg`, decrypting the
    /// `<content><![CDATA[...]]></content>` payload and merging any
    /// `<contentts><![CDATA[...]]></contentts>` translation lines.
    public static func parseDownloadXML(_ xml: String) -> [LyricLine] {
        guard let rawContent = extractCDATA(tag: "content", from: xml),
              !rawContent.isEmpty,
              let decryptedXML = decrypt(hex: rawContent)
        else { return [] }

        var lines = parseDecryptedQRC(decryptedXML)
        guard !lines.isEmpty else { return [] }

        if let rawTrans = extractCDATA(tag: "contentts", from: xml), !rawTrans.isEmpty {
            let transText: String?
            if rawTrans.contains("[") {
                transText = QQMusicProvider.decodeHTMLEntities(rawTrans)
            } else {
                transText = decrypt(hex: rawTrans).map(QQMusicProvider.decodeHTMLEntities)
            }
            if let transText {
                let transLines = LRCParser.parse(transText)
                lines = mergeTranslations(transLines, into: lines)
            }
        }
        return lines
    }

    /// Merges timestamped translation lines onto the closest matching original lyric lines.
    public static func mergeTranslations(_ translations: [LyricLine], into lines: [LyricLine]) -> [LyricLine] {
        let validTrans = translations.filter { line in
            let t = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !t.isEmpty && t != "//"
        }
        guard !validTrans.isEmpty else { return lines }

        var result = lines
        var usedIndices: Set<Int> = []
        let tolerance: TimeInterval = 0.6

        for i in result.indices {
            let start = result[i].start
            var bestIdx: Int?
            var bestDiff = tolerance

            for (j, trans) in validTrans.enumerated() where !usedIndices.contains(j) {
                let diff = abs(trans.start - start)
                if diff <= bestDiff {
                    bestDiff = diff
                    bestIdx = j
                }
            }

            if let matchIdx = bestIdx {
                let transText = validTrans[matchIdx].text.trimmingCharacters(in: .whitespacesAndNewlines)
                if transText != result[i].text.trimmingCharacters(in: .whitespacesAndNewlines) {
                    result[i].translation = transText
                }
                usedIndices.insert(matchIdx)
            }
        }
        return result
    }

    private static func extractCDATA(tag: String, from xml: String) -> String? {
        guard let openTag = xml.range(of: "<\(tag)"),
              let closeTag = xml.range(of: "</\(tag)>", range: openTag.upperBound..<xml.endIndex),
              let cdataStart = xml.range(of: "<![CDATA[", range: openTag.upperBound..<closeTag.lowerBound),
              let cdataEnd = xml.range(of: "]]>", range: cdataStart.upperBound..<closeTag.lowerBound)
        else { return nil }
        return String(xml[cdataStart.upperBound..<cdataEnd.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Decrypts a hex-encoded QRC payload into UTF-8 XML/QRC text.
    public static func decrypt(hex: String) -> String? {
        let bytes = hexToBytes(hex)
        guard bytes.count >= 8, bytes.count % 8 == 0 else { return nil }

        var decrypted = [UInt8](repeating: 0, count: bytes.count)
        let (s0, s1, s2) = schedules
        var block = [UInt8](repeating: 0, count: 8)
        var tmp = [UInt8](repeating: 0, count: 8)

        for offset in stride(from: 0, to: bytes.count, by: 8) {
            for i in 0..<8 { block[i] = bytes[offset + i] }
            desCrypt(block, into: &tmp, schedule: s0)
            desCrypt(tmp, into: &block, schedule: s1)
            desCrypt(block, into: &tmp, schedule: s2)
            for i in 0..<8 { decrypted[offset + i] = tmp[i] }
        }

        guard let inflated = zlibInflate(decrypted) else { return nil }
        return String(data: inflated, encoding: .utf8)
    }

    /// Parses decrypted QRC XML (containing `LyricContent="..."`) or raw QRC lines
    /// into `[LyricLine]` with word-level `LyricWord` timing.
    public static func parseDecryptedQRC(_ text: String) -> [LyricLine] {
        let content: String
        if let extracted = extractLyricContentAttribute(from: text) {
            content = QQMusicProvider.decodeHTMLEntities(extracted)
        } else {
            content = QQMusicProvider.decodeHTMLEntities(text)
        }
        return parseQRCContent(content)
    }

    /// Parses raw QRC lyric lines of the form `[lineStartMs,lineDurMs]word(wordStartMs,wordDurMs)...`.
    public static func parseQRCContent(_ text: String) -> [LyricLine] {
        guard let lineRegex = try? NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#),
              let wordRegex = try? NSRegularExpression(pattern: #"([^\(\)]*?)\((\d+),(\d+)\)"#)
        else { return [] }

        var lines: [LyricLine] = []
        var offset: TimeInterval = 0

        for raw in text.split(whereSeparator: \.isNewline) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("[offset:"),
               let close = trimmed.firstIndex(of: "]") {
                let inner = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 8)..<close]
                if let ms = Double(inner.trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                }
                continue
            }

            let nsLine = trimmed as NSString
            guard let lineMatch = lineRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: nsLine.length)),
                  let lineStartMs = Double(nsLine.substring(with: lineMatch.range(at: 1))),
                  let lineDurMs = Double(nsLine.substring(with: lineMatch.range(at: 2)))
            else { continue }

            let body = nsLine.substring(with: lineMatch.range(at: 3))
            let nsBody = body as NSString
            let wordMatches = wordRegex.matches(in: body, range: NSRange(location: 0, length: nsBody.length))

            var words: [LyricWord] = []
            var fullText = ""
            for wm in wordMatches {
                let token = nsBody.substring(with: wm.range(at: 1))
                guard let wStartMs = Double(nsBody.substring(with: wm.range(at: 2))),
                      let wDurMs = Double(nsBody.substring(with: wm.range(at: 3)))
                else { continue }
                fullText += token
                if !token.isEmpty {
                    let wStart = max(0, wStartMs / 1000 - offset)
                    let wEnd = max(wStart, (wStartMs + wDurMs) / 1000 - offset)
                    words.append(LyricWord(start: wStart, end: wEnd, text: token))
                }
            }

            let lineStart = max(0, lineStartMs / 1000 - offset)
            let lineEnd = max(lineStart, (lineStartMs + lineDurMs) / 1000 - offset)
            let cleanedText = fullText.trimmingCharacters(in: .whitespaces)
            if !cleanedText.isEmpty {
                lines.append(LyricLine(start: lineStart, text: cleanedText, end: lineEnd, words: words))
            }
        }

        return lines.enumerated()
            .sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
            .map(\.element)
    }

    // MARK: - XML Attribute Extraction

    private static func extractLyricContentAttribute(from xml: String) -> String? {
        guard let attrStart = xml.range(of: "LyricContent=\"") else { return nil }
        let after = attrStart.upperBound
        guard let attrEnd = xml.range(of: "\"", range: after..<xml.endIndex) else { return nil }
        return String(xml[after..<attrEnd.lowerBound])
    }

    // MARK: - Hex & Zlib

    private static func hexToBytes(_ hex: String) -> [UInt8] {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hex.count / 2)
        var high: UInt8?
        for scalar in hex.utf8 {
            let nibble: UInt8
            switch scalar {
            case 48...57: nibble = scalar - 48
            case 65...70: nibble = scalar - 55
            case 97...102: nibble = scalar - 87
            default: continue
            }
            if let h = high {
                bytes.append((h << 4) | nibble)
                high = nil
            } else {
                high = nibble
            }
        }
        return bytes
    }

    private static func zlibInflate(_ data: [UInt8]) -> Data? {
        // Apple's COMPRESSION_ZLIB expects raw deflate (RFC 1951); strip 2-byte zlib header (0x78 ...).
        let startIndex = (data.count > 2 && data[0] == 0x78) ? 2 : 0
        let payloadCount = data.count - startIndex
        guard payloadCount > 0 else { return nil }

        var capacity = max(data.count * 6, 4096)
        for _ in 0..<5 {
            var output = [UInt8](repeating: 0, count: capacity)
            let decodedCount = data.withUnsafeBufferPointer { srcBuf -> Int in
                guard let srcBase = srcBuf.baseAddress else { return 0 }
                return output.withUnsafeMutableBufferPointer { dstBuf -> Int in
                    guard let dstBase = dstBuf.baseAddress else { return 0 }
                    return compression_decode_buffer(
                        dstBase,
                        capacity,
                        srcBase.advanced(by: startIndex),
                        payloadCount,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedCount > 0 && decodedCount < capacity {
                return Data(output.prefix(decodedCount))
            }
            capacity *= 2
        }
        return nil
    }

    // MARK: - QQ Music Custom DES

    @inline(__always)
    private static func bitNum(_ a: [UInt8], _ b: Int, _ c: Int) -> UInt32 {
        let index = (b / 32) * 4 + 3 - ((b % 32) / 8)
        let bit = (UInt32(a[index]) >> (7 - (b % 8))) & 0x01
        return bit << c
    }

    @inline(__always)
    private static func bitNumIntR(_ a: UInt32, _ b: Int, _ c: Int) -> UInt8 {
        UInt8(((a >> (31 - b)) & 0x0000_0001) << c)
    }

    @inline(__always)
    private static func bitNumIntL(_ a: UInt32, _ b: Int, _ c: Int) -> UInt32 {
        ((a << b) & 0x8000_0000) >> c
    }

    @inline(__always)
    private static func sboxBit(_ a: UInt8) -> Int {
        Int((a & 0x20) | ((a & 0x1f) >> 1) | ((a & 0x01) << 4))
    }

    private static func ip(_ input: [UInt8]) -> (UInt32, UInt32) {
        let s0: UInt32 =
            bitNum(input, 57, 31) | bitNum(input, 49, 30) | bitNum(input, 41, 29) | bitNum(input, 33, 28) |
            bitNum(input, 25, 27) | bitNum(input, 17, 26) | bitNum(input,  9, 25) | bitNum(input,  1, 24) |
            bitNum(input, 59, 23) | bitNum(input, 51, 22) | bitNum(input, 43, 21) | bitNum(input, 35, 20) |
            bitNum(input, 27, 19) | bitNum(input, 19, 18) | bitNum(input, 11, 17) | bitNum(input,  3, 16) |
            bitNum(input, 61, 15) | bitNum(input, 53, 14) | bitNum(input, 45, 13) | bitNum(input, 37, 12) |
            bitNum(input, 29, 11) | bitNum(input, 21, 10) | bitNum(input, 13,  9) | bitNum(input,  5,  8) |
            bitNum(input, 63,  7) | bitNum(input, 55,  6) | bitNum(input, 47,  5) | bitNum(input, 39,  4) |
            bitNum(input, 31,  3) | bitNum(input, 23,  2) | bitNum(input, 15,  1) | bitNum(input,  7,  0)

        let s1: UInt32 =
            bitNum(input, 56, 31) | bitNum(input, 48, 30) | bitNum(input, 40, 29) | bitNum(input, 32, 28) |
            bitNum(input, 24, 27) | bitNum(input, 16, 26) | bitNum(input,  8, 25) | bitNum(input,  0, 24) |
            bitNum(input, 58, 23) | bitNum(input, 50, 22) | bitNum(input, 42, 21) | bitNum(input, 34, 20) |
            bitNum(input, 26, 19) | bitNum(input, 18, 18) | bitNum(input, 10, 17) | bitNum(input,  2, 16) |
            bitNum(input, 60, 15) | bitNum(input, 52, 14) | bitNum(input, 44, 13) | bitNum(input, 36, 12) |
            bitNum(input, 28, 11) | bitNum(input, 20, 10) | bitNum(input, 12,  9) | bitNum(input,  4,  8) |
            bitNum(input, 62,  7) | bitNum(input, 54,  6) | bitNum(input, 46,  5) | bitNum(input, 38,  4) |
            bitNum(input, 30,  3) | bitNum(input, 22,  2) | bitNum(input, 14,  1) | bitNum(input,  6,  0)

        return (s0, s1)
    }

    private static func invIP(_ s0: UInt32, _ s1: UInt32, into out: inout [UInt8]) {
        out[3] = bitNumIntR(s1,  7, 7) | bitNumIntR(s0,  7, 6) | bitNumIntR(s1, 15, 5) |
                 bitNumIntR(s0, 15, 4) | bitNumIntR(s1, 23, 3) | bitNumIntR(s0, 23, 2) |
                 bitNumIntR(s1, 31, 1) | bitNumIntR(s0, 31, 0)
        out[2] = bitNumIntR(s1,  6, 7) | bitNumIntR(s0,  6, 6) | bitNumIntR(s1, 14, 5) |
                 bitNumIntR(s0, 14, 4) | bitNumIntR(s1, 22, 3) | bitNumIntR(s0, 22, 2) |
                 bitNumIntR(s1, 30, 1) | bitNumIntR(s0, 30, 0)
        out[1] = bitNumIntR(s1,  5, 7) | bitNumIntR(s0,  5, 6) | bitNumIntR(s1, 13, 5) |
                 bitNumIntR(s0, 13, 4) | bitNumIntR(s1, 21, 3) | bitNumIntR(s0, 21, 2) |
                 bitNumIntR(s1, 29, 1) | bitNumIntR(s0, 29, 0)
        out[0] = bitNumIntR(s1,  4, 7) | bitNumIntR(s0,  4, 6) | bitNumIntR(s1, 12, 5) |
                 bitNumIntR(s0, 12, 4) | bitNumIntR(s1, 20, 3) | bitNumIntR(s0, 20, 2) |
                 bitNumIntR(s1, 28, 1) | bitNumIntR(s0, 28, 0)
        out[7] = bitNumIntR(s1,  3, 7) | bitNumIntR(s0,  3, 6) | bitNumIntR(s1, 11, 5) |
                 bitNumIntR(s0, 11, 4) | bitNumIntR(s1, 19, 3) | bitNumIntR(s0, 19, 2) |
                 bitNumIntR(s1, 27, 1) | bitNumIntR(s0, 27, 0)
        out[6] = bitNumIntR(s1,  2, 7) | bitNumIntR(s0,  2, 6) | bitNumIntR(s1, 10, 5) |
                 bitNumIntR(s0, 10, 4) | bitNumIntR(s1, 18, 3) | bitNumIntR(s0, 18, 2) |
                 bitNumIntR(s1, 26, 1) | bitNumIntR(s0, 26, 0)
        out[5] = bitNumIntR(s1,  1, 7) | bitNumIntR(s0,  1, 6) | bitNumIntR(s1,  9, 5) |
                 bitNumIntR(s0,  9, 4) | bitNumIntR(s1, 17, 3) | bitNumIntR(s0, 17, 2) |
                 bitNumIntR(s1, 25, 1) | bitNumIntR(s0, 25, 0)
        out[4] = bitNumIntR(s1,  0, 7) | bitNumIntR(s0,  0, 6) | bitNumIntR(s1,  8, 5) |
                 bitNumIntR(s0,  8, 4) | bitNumIntR(s1, 16, 3) | bitNumIntR(s0, 16, 2) |
                 bitNumIntR(s1, 24, 1) | bitNumIntR(s0, 24, 0)
    }

    private static func feistel(_ state: UInt32, _ key: [UInt8]) -> UInt32 {
        let t1: UInt32 =
            bitNumIntL(state, 31,  0) | ((state & 0xf000_0000) >> 1) | bitNumIntL(state,  4,  5) |
            bitNumIntL(state,  3,  6) | ((state & 0x0f00_0000) >> 3) | bitNumIntL(state,  8, 11) |
            bitNumIntL(state,  7, 12) | ((state & 0x00f0_0000) >> 5) | bitNumIntL(state, 12, 17) |
            bitNumIntL(state, 11, 18) | ((state & 0x000f_0000) >> 7) | bitNumIntL(state, 16, 23)

        let t2: UInt32 =
            bitNumIntL(state, 15,  0) | ((state & 0x0000_f000) << 15) | bitNumIntL(state, 20,  5) |
            bitNumIntL(state, 19,  6) | ((state & 0x0000_0f00) << 13) | bitNumIntL(state, 24, 11) |
            bitNumIntL(state, 23, 12) | ((state & 0x0000_00f0) << 11) | bitNumIntL(state, 28, 17) |
            bitNumIntL(state, 27, 18) | ((state & 0x0000_000f) <<  9) | bitNumIntL(state,  0, 23)

        let l0 = UInt8((t1 >> 24) & 0xff) ^ key[0]
        let l1 = UInt8((t1 >> 16) & 0xff) ^ key[1]
        let l2 = UInt8((t1 >>  8) & 0xff) ^ key[2]
        let l3 = UInt8((t2 >> 24) & 0xff) ^ key[3]
        let l4 = UInt8((t2 >> 16) & 0xff) ^ key[4]
        let l5 = UInt8((t2 >>  8) & 0xff) ^ key[5]

        let s: UInt32 =
            (UInt32(sbox1[sboxBit(l0 >> 2)]) << 28) |
            (UInt32(sbox2[sboxBit(((l0 & 0x03) << 4) | (l1 >> 4))]) << 24) |
            (UInt32(sbox3[sboxBit(((l1 & 0x0f) << 2) | (l2 >> 6))]) << 20) |
            (UInt32(sbox4[sboxBit(l2 & 0x3f)]) << 16) |
            (UInt32(sbox5[sboxBit(l3 >> 2)]) << 12) |
            (UInt32(sbox6[sboxBit(((l3 & 0x03) << 4) | (l4 >> 4))]) << 8) |
            (UInt32(sbox7[sboxBit(((l4 & 0x0f) << 2) | (l5 >> 6))]) << 4) |
             UInt32(sbox8[sboxBit(l5 & 0x3f)])

        return
            bitNumIntL(s, 15,  0) | bitNumIntL(s,  6,  1) | bitNumIntL(s, 19,  2) |
            bitNumIntL(s, 20,  3) | bitNumIntL(s, 28,  4) | bitNumIntL(s, 11,  5) |
            bitNumIntL(s, 27,  6) | bitNumIntL(s, 16,  7) | bitNumIntL(s,  0,  8) |
            bitNumIntL(s, 14,  9) | bitNumIntL(s, 22, 10) | bitNumIntL(s, 25, 11) |
            bitNumIntL(s,  4, 12) | bitNumIntL(s, 17, 13) | bitNumIntL(s, 30, 14) |
            bitNumIntL(s,  9, 15) | bitNumIntL(s,  1, 16) | bitNumIntL(s,  7, 17) |
            bitNumIntL(s, 23, 18) | bitNumIntL(s, 13, 19) | bitNumIntL(s, 31, 20) |
            bitNumIntL(s, 26, 21) | bitNumIntL(s,  2, 22) | bitNumIntL(s,  8, 23) |
            bitNumIntL(s, 18, 24) | bitNumIntL(s, 12, 25) | bitNumIntL(s, 29, 26) |
            bitNumIntL(s,  5, 27) | bitNumIntL(s, 21, 28) | bitNumIntL(s, 10, 29) |
            bitNumIntL(s,  3, 30) | bitNumIntL(s, 24, 31)
    }

    private static func desKeySetup(_ key: [UInt8], decrypt: Bool) -> [[UInt8]] {
        var c: UInt32 = 0
        var d: UInt32 = 0
        for i in 0..<28 {
            c |= bitNum(key, keyPermC[i], 31 - i)
            d |= bitNum(key, keyPermD[i], 31 - i)
        }

        var schedule = Array(repeating: [UInt8](repeating: 0, count: 6), count: 16)
        for i in 0..<16 {
            let shift = keyRndShift[i]
            c = ((c << shift) | (c >> (28 - shift))) & 0xffff_fff0
            d = ((d << shift) | (d >> (28 - shift))) & 0xffff_fff0

            let idx = decrypt ? (15 - i) : i
            for j in 0..<24 {
                schedule[idx][j / 8] |= bitNumIntR(c, keyCompression[j], 7 - (j % 8))
            }
            for j in 24..<48 {
                schedule[idx][j / 8] |= bitNumIntR(d, keyCompression[j] - 27, 7 - (j % 8))
            }
        }
        return schedule
    }

    private static func desCrypt(_ input: [UInt8], into out: inout [UInt8], schedule: [[UInt8]]) {
        var (s0, s1) = ip(input)
        for idx in 0..<15 {
            let t = s1
            s1 = feistel(s1, schedule[idx]) ^ s0
            s0 = t
        }
        s0 = feistel(s1, schedule[15]) ^ s0
        invIP(s0, s1, into: &out)
    }
}
