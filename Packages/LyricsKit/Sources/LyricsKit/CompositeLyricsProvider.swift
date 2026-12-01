import Foundation

/// Combines LRCLIB and QQ Music so tracks get the best available timing:
/// word-synced lyrics from LRCLIB win immediately, while QQ Music fills in
/// Chinese/domestic tracks that LRCLIB misses or only has plain text for.
public struct CompositeLyricsProvider: LyricsProvider {
    private let lrclib: LRCLIBProvider
    private let qqMusic: QQMusicProvider

    public init(
        lrclib: LRCLIBProvider = LRCLIBProvider(),
        qqMusic: QQMusicProvider = QQMusicProvider()
    ) {
        self.lrclib = lrclib
        self.qqMusic = qqMusic
    }

    public func lyrics(for query: TrackQuery) async throws -> Lyrics? {
        var lrclibResult: Lyrics?
        var lrclibError: Error?

        do {
            lrclibResult = try await lrclib.lyrics(for: query)
            if let lrclibResult, lrclibResult.hasWordTiming {
                return lrclibResult
            }
        } catch {
            lrclibError = error
        }

        // Already have line-synced lyrics from LRCLIB? Return them immediately
        // without extra latency. Only consult QQ Music when LRCLIB missed,
        // errored, or returned plain/instrumental text.
        if case .synced = lrclibResult {
            return lrclibResult
        }

        do {
            if let qqResult = try await qqMusic.lyrics(for: query) {
                if case .synced = qqResult { return qqResult }
                if lrclibResult == nil { return qqResult }
            }
        } catch {
            if let lrclibResult { return lrclibResult }
            if let lrclibError { throw lrclibError }
            throw error
        }

        if let lrclibResult { return lrclibResult }
        if let lrclibError { throw lrclibError }
        return nil
    }

    /// Searches both QQ Music and LRCLIB in parallel for manual selection.
    public func search(title: String, artist: String, duration: TimeInterval = 0) async throws -> [LyricsSearchResult] {
        async let qqTask: Result<[LyricsSearchResult], Error> = {
            do { return .success(try await qqMusic.search(title: title, artist: artist, duration: duration)) }
            catch { return .failure(error) }
        }()
        async let lrcTask: Result<[LyricsSearchResult], Error> = {
            do { return .success(try await lrclib.search(title: title, artist: artist, duration: duration)) }
            catch { return .failure(error) }
        }()

        let (qqOutcome, lrcOutcome) = await (qqTask, lrcTask)
        var combined: [LyricsSearchResult] = []
        var firstError: Error?

        switch lrcOutcome {
        case .success(let items): combined += items
        case .failure(let error): firstError = error
        }
        switch qqOutcome {
        case .success(let items): combined += items
        case .failure(let error): if firstError == nil { firstError = error }
        }

        if combined.isEmpty, let firstError {
            throw firstError
        }

        func tier(_ lyrics: Lyrics) -> Int {
            switch lyrics {
            case .synced: return lyrics.hasWordTiming ? 0 : 1
            case .plain: return 2
            case .instrumental: return 3
            }
        }

        return combined.enumerated()
            .sorted { (tier($0.element.lyrics), $0.offset) < (tier($1.element.lyrics), $1.offset) }
            .map(\.element)
    }
}
