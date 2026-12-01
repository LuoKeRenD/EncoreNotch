import Foundation

/// Combines QQ Music and LRCLIB so tracks get the best available timing:
/// QQ Music is consulted first (including word-synced QRC lyrics), while
/// LRCLIB fills in international tracks that QQ Music misses or only has plain text for.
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
        var qqResult: Lyrics?
        var qqError: Error?

        do {
            qqResult = try await qqMusic.lyrics(for: query)
            if let qqResult, qqResult.hasWordTiming {
                return qqResult
            }
        } catch {
            qqError = error
        }

        // Prefer QQ Music synced lyrics immediately when available.
        // Only consult LRCLIB when QQ Music missed, errored, or returned plain/instrumental text.
        if case .synced = qqResult {
            return qqResult
        }

        do {
            if let lrcResult = try await lrclib.lyrics(for: query) {
                if case .synced = lrcResult { return lrcResult }
                if qqResult == nil { return lrcResult }
            }
        } catch {
            if let qqResult { return qqResult }
            if let qqError { throw qqError }
            throw error
        }

        if let qqResult { return qqResult }
        if let qqError { throw qqError }
        return nil
    }

    /// Searches both QQ Music and LRCLIB in parallel for manual selection,
    /// preferring QQ Music within the same timing quality tier.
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

        switch qqOutcome {
        case .success(let items): combined += items
        case .failure(let error): firstError = error
        }
        switch lrcOutcome {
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
