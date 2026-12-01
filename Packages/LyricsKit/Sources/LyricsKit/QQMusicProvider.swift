import Foundation

/// Fetches synchronized LRC lyrics from QQ Music's public smartbox search and
/// lyric endpoints, complementing LRCLIB for Chinese and Asian catalogs.
public struct QQMusicProvider: LyricsProvider {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    private let smartboxURL = URL(string: "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg")!
    private let lyricURL = URL(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg")!
    private let qrcDownloadURL = URL(string: "https://c.y.qq.com/qqmusic/fcgi-bin/lyric_download.fcg")!
    private let transport: Transport

    private static let instrumentalMarker = "此歌曲为没有填词的纯音乐"

    public init(transport: Transport? = nil) {
        self.transport = transport ?? { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        }
    }

    // MARK: - API Models

    private struct SmartboxResponse: Decodable {
        struct DataBody: Decodable {
            struct SongList: Decodable {
                let itemlist: [SongItem]?
            }
            let song: SongList?
        }
        let code: Int?
        let data: DataBody?
    }

    struct SongItem: Decodable, Equatable, Sendable {
        let id: String?
        let mid: String
        let name: String
        let singer: String
    }

    private struct LyricResponse: Decodable {
        let code: Int?
        let lyric: String?
        let trans: String?
    }

    // MARK: - LyricsProvider

    public func lyrics(for query: TrackQuery) async throws -> Lyrics? {
        let trimmedTitle = query.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedArtist = query.artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return nil }

        var candidates: [SongItem] = []
        var seenMids: Set<String> = []

        func appendUnique(_ items: [SongItem]) {
            for item in items where seenMids.insert(item.mid).inserted {
                candidates.append(item)
            }
        }

        // 1. Primary query: "title artist"
        let primaryKeyword = trimmedArtist.isEmpty ? trimmedTitle : "\(trimmedTitle) \(trimmedArtist)"
        appendUnique(try await searchSongs(keyword: primaryKeyword))

        // 2. Simplified title (strips "(Live)", " - Remaster", etc.)
        let simplified = LRCLIBProvider.simplifiedTitle(trimmedTitle)
        if candidates.isEmpty, simplified != trimmedTitle {
            let simplifiedKeyword = trimmedArtist.isEmpty ? simplified : "\(simplified) \(trimmedArtist)"
            appendUnique((try? await searchSongs(keyword: simplifiedKeyword)) ?? [])
        }

        // 3. Simplified/Traditional Chinese script variants
        if candidates.isEmpty {
            for variant in LRCLIBProvider.chineseScriptVariants(of: query) {
                let kw = variant.artist.isEmpty ? variant.title : "\(variant.title) \(variant.artist)"
                appendUnique((try? await searchSongs(keyword: kw)) ?? [])
            }
        }

        // 4. Cross-language variants: alternate parenthetical titles, Japanese Kana -> Romaji
        if candidates.isEmpty {
            for variant in QueryVariants.automaticCrossLanguageVariants(title: trimmedTitle, artist: trimmedArtist) {
                let kw = [variant.title, variant.artist].filter { !$0.isEmpty }.joined(separator: " ")
                guard !kw.isEmpty else { continue }
                appendUnique((try? await searchSongs(keyword: kw)) ?? [])
                if !candidates.isEmpty { break }
            }
        }

        // 5. Title-only fallback if artist name was romanized/translated differently
        if candidates.isEmpty, !trimmedArtist.isEmpty {
            let baseTitle = QueryVariants.stripParenthetical(simplified)
            appendUnique((try? await searchSongs(keyword: baseTitle)) ?? [])
            if candidates.isEmpty, baseTitle != trimmedTitle {
                appendUnique((try? await searchSongs(keyword: trimmedTitle)) ?? [])
            }
        }

        guard !candidates.isEmpty else { return nil }

        let ranked = candidates.sorted {
            Self.matchScore($0, for: query) > Self.matchScore($1, for: query)
        }

        for song in ranked.prefix(3) {
            if let lyrics = try await fetchLyrics(for: song) {
                return lyrics
            }
        }
        return nil
    }

    /// Searches QQ Music and fetches lyrics for top matches, for manual selection.
    public func search(title: String, artist: String, duration: TimeInterval = 0) async throws -> [LyricsSearchResult] {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let keyword = [trimmedTitle, trimmedArtist].filter { !$0.isEmpty }.joined(separator: " ")
        guard !keyword.isEmpty else { return [] }

        var songs: [SongItem] = []
        var seenMids: Set<String> = []
        var triedKeywords: Set<String> = []

        func appendUnique(_ incoming: [SongItem]) {
            for item in incoming where seenMids.insert(item.mid).inserted {
                songs.append(item)
            }
        }

        triedKeywords.insert(keyword)
        appendUnique(try await searchSongs(keyword: keyword))

        if songs.count < 3 {
            let variants = QueryVariants.chineseScriptVariants(title: trimmedTitle, artist: trimmedArtist)
                + QueryVariants.manualSearchVariants(title: trimmedTitle, artist: trimmedArtist)
            for variant in variants where songs.count < 6 {
                let kw = [variant.title, variant.artist].filter { !$0.isEmpty }.joined(separator: " ")
                guard !kw.isEmpty, triedKeywords.insert(kw).inserted else { continue }
                if let extra = try? await searchSongs(keyword: kw) {
                    appendUnique(extra)
                }
            }
        }

        if songs.isEmpty, !trimmedTitle.isEmpty, !trimmedArtist.isEmpty {
            let baseTitle = QueryVariants.stripParenthetical(QueryVariants.simplifiedTitle(trimmedTitle))
            if triedKeywords.insert(baseTitle).inserted,
               let titleOnly = try? await searchSongs(keyword: baseTitle) {
                appendUnique(titleOnly)
            }
        }

        let topSongs = Array(songs.prefix(6))

        return await withTaskGroup(of: (Int, LyricsSearchResult?).self) { group in
            for (index, song) in topSongs.enumerated() {
                group.addTask {
                    guard let lyrics = try? await fetchLyrics(for: song) else {
                        return (index, nil)
                    }
                    let result = LyricsSearchResult(
                        id: "qqmusic:\(song.mid)",
                        title: Self.decodeHTMLEntities(song.name),
                        artist: Self.decodeHTMLEntities(song.singer),
                        album: "",
                        duration: nil,
                        source: "QQ Music",
                        lyrics: lyrics
                    )
                    return (index, result)
                }
            }
            var collected: [(Int, LyricsSearchResult)] = []
            for await (index, result) in group {
                if let result { collected.append((index, result)) }
            }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    // MARK: - Networking

    private func searchSongs(keyword: String) async throws -> [SongItem] {
        var components = URLComponents(url: smartboxURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "key", value: keyword),
        ]
        guard let url = components.url else { return [] }

        let (data, status) = try await transport(makeRequest(url: url))
        guard (200..<300).contains(status) else { throw LyricsError.badStatus(status) }

        let decoded = try JSONDecoder().decode(SmartboxResponse.self, from: data)
        return decoded.data?.song?.itemlist ?? []
    }

    /// Fetches word-synced QRC lyrics first (when numeric `song.id` is available),
    /// falling back to standard line-synced LRC via `fcg_query_lyric_new.fcg`.
    private func fetchLyrics(for song: SongItem) async throws -> Lyrics? {
        if let id = song.id, !id.isEmpty, id.allSatisfy(\.isNumber),
           let qrc = try? await fetchQRCLyrics(musicID: id) {
            return qrc
        }
        return try await fetchLyrics(songmid: song.mid)
    }

    private func fetchQRCLyrics(musicID: String) async throws -> Lyrics? {
        var request = makeRequest(url: qrcDownloadURL)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("version=15&miniversion=82&lrctype=4&musicid=\(musicID)".utf8)

        let (data, status) = try await transport(request)
        guard (200..<300).contains(status),
              let xml = String(data: data, encoding: .utf8)
        else { return nil }

        let lines = QRCParser.parseDownloadXML(xml)
        guard lines.contains(where: { !$0.text.isEmpty }) else { return nil }
        return .synced(lines)
    }

    private func fetchLyrics(songmid: String) async throws -> Lyrics? {
        var components = URLComponents(url: lyricURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "1"),
            URLQueryItem(name: "songmid", value: songmid),
        ]
        guard let url = components.url else { return nil }

        let (data, status) = try await transport(makeRequest(url: url))
        guard (200..<300).contains(status) else { throw LyricsError.badStatus(status) }

        let decoded = try JSONDecoder().decode(LyricResponse.self, from: data)
        guard let rawLyric = decoded.lyric, !rawLyric.isEmpty else { return nil }

        return Self.parseRawLyric(rawLyric, rawTranslation: decoded.trans)
    }

    private func makeRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)", forHTTPHeaderField: "User-Agent")
        return request
    }

    // MARK: - Parsing & Matching

    static func parseRawLyric(_ raw: String, rawTranslation: String? = nil) -> Lyrics? {
        let text = decodeRawText(raw)

        if text.contains(instrumentalMarker) {
            return .instrumental
        }

        var lines = LRCParser.parse(text)
        if lines.contains(where: { !$0.text.isEmpty }) {
            if let rawTranslation, !rawTranslation.isEmpty {
                let transLines = LRCParser.parse(decodeRawText(rawTranslation))
                lines = QRCParser.mergeTranslations(transLines, into: lines)
            }
            return .synced(lines)
        }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : .plain(trimmed)
    }

    private static func decodeRawText(_ raw: String) -> String {
        if !raw.contains("["), let base64Data = Data(base64Encoded: raw),
           let decoded = String(data: base64Data, encoding: .utf8), !decoded.isEmpty {
            return decodeHTMLEntities(decoded)
        }
        return decodeHTMLEntities(raw)
    }

    /// Decodes common HTML entities that QQ Music embeds in song names and lyrics.
    static func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = text
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")

        // Decode remaining numeric character references (e.g. &#10; or &#38;).
        if let regex = try? NSRegularExpression(pattern: #"&#(\d+);"#) {
            let ns = result as NSString
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                if let code = UInt32(ns.substring(with: match.range(at: 1))),
                   let scalar = UnicodeScalar(code) {
                    result = (result as NSString).replacingCharacters(in: match.range, with: String(scalar))
                }
            }
        }
        return result
    }

    private static func normalize(_ text: String) -> String {
        let simplified = text.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? text
        return simplified
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matchScore(_ item: SongItem, for query: TrackQuery) -> Int {
        let qTitle = normalize(query.title)
        let qArtist = normalize(query.artist)
        let iTitle = normalize(decodeHTMLEntities(item.name))
        let iArtist = normalize(decodeHTMLEntities(item.singer))

        var score = 0
        if iTitle == qTitle {
            score += 10
        } else if iTitle.contains(qTitle) || qTitle.contains(iTitle) {
            score += 5
        }
        if !qArtist.isEmpty {
            if iArtist == qArtist {
                score += 8
            } else if iArtist.contains(qArtist) || qArtist.contains(iArtist) {
                score += 4
            }
        }
        return score
    }
}
