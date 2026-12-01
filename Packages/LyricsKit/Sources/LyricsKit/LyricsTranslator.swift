import Foundation

/// On-demand batch lyrics translator for tracks whose lyric source (such as
/// LRCLIB or untranslated QQ Music entries) does not include translated lines.
public struct LyricsTranslator: Sendable {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    private let endpoint = URL(string: "https://translate.googleapis.com/translate_a/single")!
    private let transport: Transport
    private let chunkSize = 25

    public init(transport: Transport? = nil) {
        self.transport = transport ?? { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    /// Translates all non-empty lines that do not already have a translation.
    public func translate(_ lines: [LyricLine], targetLanguage: String = "zh-CN") async throws -> [LyricLine] {
        let pendingIndices = lines.indices.filter { idx in
            let text = lines[idx].text.trimmingCharacters(in: .whitespacesAndNewlines)
            let existing = lines[idx].translation?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return !text.isEmpty && existing.isEmpty
        }
        guard !pendingIndices.isEmpty else { return lines }

        var result = lines
        for start in stride(from: 0, to: pendingIndices.count, by: chunkSize) {
            let batchIndices = Array(pendingIndices[start..<min(start + chunkSize, pendingIndices.count)])
            let batchTexts = batchIndices.map { result[$0].text.replacingOccurrences(of: "\n", with: " ") }
            let translated = try await translateBatch(batchTexts, targetLanguage: targetLanguage)
            for (offset, lineIndex) in batchIndices.enumerated() where offset < translated.count {
                let candidate = translated[offset].trimmingCharacters(in: .whitespacesAndNewlines)
                let original = result[lineIndex].text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !candidate.isEmpty && candidate.caseInsensitiveCompare(original) != .orderedSame {
                    result[lineIndex].translation = candidate
                }
            }
        }
        return result
    }

    private func translateBatch(_ texts: [String], targetLanguage: String) async throws -> [String] {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLanguage),
            URLQueryItem(name: "dt", value: "t"),
        ]
        var request = URLRequest(url: components.url!, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")

        let joined = texts.joined(separator: "\n")
        var bodyComponents = URLComponents()
        bodyComponents.queryItems = [URLQueryItem(name: "q", value: joined)]
        request.httpBody = Data((bodyComponents.percentEncodedQuery ?? "").utf8)

        let (data, status) = try await transport(request)
        guard (200..<300).contains(status) else { throw LyricsError.badStatus(status) }

        guard let fullText = Self.extractTranslatedText(from: data) else { return [] }
        return fullText.components(separatedBy: "\n")
    }

    /// Extracts concatenated translated segments from Google's `translate_a/single` array JSON.
    static func extractTranslatedText(from data: Data) -> String? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [Any],
              let sentences = root.first as? [Any]
        else { return nil }

        var combined = ""
        for item in sentences {
            if let pair = item as? [Any], let segment = pair.first as? String {
                combined += segment
            }
        }
        return combined.isEmpty ? nil : combined
    }
}
