import Combine
import Foundation

/// Loads lyrics for the current track and tracks where playback is within them.
@MainActor
public final class LyricsController: ObservableObject {
    public enum Status: Equatable, Sendable {
        case idle
        case loading
        case loaded(Lyrics)
        case notFound
        case failed
    }

    @Published public private(set) var status: Status = .idle
    /// Seconds added to the playback position, so positive shows lyrics earlier.
    @Published public private(set) var globalOffset: TimeInterval
    @Published public private(set) var trackOffset: TimeInterval = 0
    /// Changes on each seek, so views redraw even while playback is paused.
    @Published public private(set) var seekCount = 0
    /// The track being followed, with the most complete metadata seen so far.
    @Published public private(set) var currentTrack: TrackQuery?
    @Published public private(set) var hasUserLyrics = false
    @Published public private(set) var isTranslating = false

    public static let offsetRange: ClosedRange<TimeInterval> = -5...5
    private static let globalOffsetKey = "lyricsGlobalOffset"
    private static let trackOffsetsKey = "lyricsTrackOffsets"

    private let defaults: UserDefaults
    private let provider: any LyricsProvider
    private let settleDelay: Duration
    private let retryDelay: Duration
    private var clock = PlaybackClock()
    private var trackKey: String?
    private let userStore: UserLyricsStore?
    private var loadTask: Task<Void, Never>?
    private var translateTask: Task<Void, Never>?
    private let translator = LyricsTranslator()
    private var lastSample: (position: TimeInterval, stamp: Date, rate: Double, isPlaying: Bool)?
    private var seekHold: (position: TimeInterval, until: TimeInterval)?

    /// How long after a seek the player may still report its old position.
    private static let seekHoldDuration: TimeInterval = 1.5
    private static let seekMatchTolerance: TimeInterval = 1.5

    public init(
        provider: any LyricsProvider,
        settleDelay: Duration = .milliseconds(300),
        retryDelay: Duration = .seconds(1),
        defaults: UserDefaults = .standard,
        userStore: UserLyricsStore? = nil
    ) {
        self.provider = provider
        self.userStore = userStore
        self.settleDelay = settleDelay
        self.retryDelay = retryDelay
        self.defaults = defaults
        self.globalOffset = defaults.double(forKey: Self.globalOffsetKey)
    }

    private static func sanitized(_ offset: TimeInterval) -> TimeInterval {
        // Whole tenths, so repeated steps do not accumulate floating point noise.
        (Swift.min(Swift.max(offset, offsetRange.lowerBound), offsetRange.upperBound) * 10).rounded() / 10
    }

    public func setGlobalOffset(_ offset: TimeInterval) {
        globalOffset = Self.sanitized(offset)
        defaults.set(globalOffset, forKey: Self.globalOffsetKey)
    }

    /// Remembered per track. Does nothing when no track is loaded.
    public func setTrackOffset(_ offset: TimeInterval) {
        guard let trackKey else { return }
        trackOffset = Self.sanitized(offset)
        var stored = defaults.dictionary(forKey: Self.trackOffsetsKey) as? [String: Double] ?? [:]
        stored[trackKey] = trackOffset == 0 ? nil : trackOffset
        defaults.set(stored, forKey: Self.trackOffsetsKey)
    }

    private func storedTrackOffset(for key: String?) -> TimeInterval {
        guard let key else { return 0 }
        return (defaults.dictionary(forKey: Self.trackOffsetsKey) as? [String: Double])?[key] ?? 0
    }

    /// Call on every player update. Repeats for the same track cost nothing,
    /// and nil clears the current lyrics.
    public func setTrack(_ query: TrackQuery?) {
        let key = query.map { "\($0.title)\u{1F}\($0.artist)".lowercased() }
        if key == trackKey {
            // Metadata often arrives piecemeal, so keep the most complete version.
            if let query, query != currentTrack { currentTrack = query }
            return
        }

        trackKey = key
        currentTrack = query
        hasUserLyrics = false
        loadTask?.cancel()
        translateTask?.cancel()
        isTranslating = false
        clock = PlaybackClock()
        lastSample = nil
        seekHold = nil
        trackOffset = storedTrackOffset(for: key)

        guard query != nil else {
            status = .idle
            return
        }
        status = .loading
        loadTask = Task { [weak self] in await self?.load() }
    }

    private func load() async {
        try? await Task.sleep(for: settleDelay)
        guard !Task.isCancelled, let query = currentTrack else { return }

        if let trackKey, let saved = userStore?.lyrics(forTrackKey: trackKey) {
            hasUserLyrics = true
            status = .loaded(saved)
            return
        }

        for attempt in 0..<2 {
            do {
                let result = try await provider.lyrics(for: query)
                guard !Task.isCancelled else { return }
                status = result.map(Status.loaded) ?? .notFound
                return
            } catch {
                guard !Task.isCancelled else { return }
                if attempt == 0 { try? await Task.sleep(for: retryDelay) }
                guard !Task.isCancelled else { return }
            }
        }
        status = .failed
    }

    /// Uses these lyrics for the current track from now on.
    public func saveUserLyrics(_ lyrics: Lyrics) {
        guard let trackKey else { return }
        loadTask?.cancel()
        translateTask?.cancel()
        isTranslating = false
        userStore?.save(lyrics, forTrackKey: trackKey)
        hasUserLyrics = true
        status = .loaded(lyrics)
    }

    /// Forgets the user's lyrics and goes back to the automatic lookup.
    public func removeUserLyrics() {
        guard let trackKey else { return }
        userStore?.remove(forTrackKey: trackKey)
        hasUserLyrics = false
        loadTask?.cancel()
        translateTask?.cancel()
        isTranslating = false
        status = .loading
        loadTask = Task { [weak self] in await self?.load() }
    }

    /// Translates the currently loaded synced lyrics on demand if they do not
    /// already include translations from the lyric provider.
    public func translateCurrentLyricsIfNeeded(targetLanguage: String = "zh-CN") {
        guard let expectedTrackKey = trackKey,
              case .loaded(.synced(let lines)) = status,
              !Lyrics.synced(lines).hasTranslation,
              !isTranslating
        else { return }

        translateTask?.cancel()
        isTranslating = true
        let translator = self.translator
        translateTask = Task { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    if self?.trackKey == expectedTrackKey {
                        self?.isTranslating = false
                    }
                }
            }
            guard let translated = try? await translator.translate(lines, targetLanguage: targetLanguage),
                  !Task.isCancelled
            else { return }
            guard let self, self.trackKey == expectedTrackKey else { return }
            self.status = .loaded(.synced(translated))
        }
    }

    /// Feeds a player sample into the clock. Updates that only changed
    /// metadata repeat the previous sample and must not count as new timing.
    public func ingest(
        position: TimeInterval,
        stamp: Date,
        rate: Double,
        isPlaying: Bool,
        wallNow: Date = Date(),
        uptime: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        if let last = lastSample, last.position == position, last.stamp == stamp,
           last.rate == rate, last.isPlaying == isPlaying {
            return
        }

        let current = PlaybackClock.currentPosition(
            reported: position,
            sampleAge: wallNow.timeIntervalSince(stamp),
            rate: rate,
            isPlaying: isPlaying
        )

        if let hold = seekHold {
            if uptime >= hold.until {
                seekHold = nil
            } else if abs(current - hold.position) > Self.seekMatchTolerance {
                // Still the position from before the seek.
                return
            }
        }

        lastSample = (position, stamp, rate, isPlaying)
        clock.ingest(position: current, rate: rate, isPlaying: isPlaying, at: uptime)
    }

    /// Moves to a seek target without waiting for the player to confirm it.
    /// Some players report nothing new for a seek made while paused.
    public func noteSeek(to position: TimeInterval, uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let target = Swift.max(0, position)
        clock.seek(to: target, at: uptime)
        seekHold = (target, uptime + Self.seekHoldDuration)
        seekCount += 1
    }

    public func position(at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        clock.position(at: uptime)
    }

    /// Where to seek the player so that a lyric at `time` is showing.
    public func seekTarget(forLyricTime time: TimeInterval) -> TimeInterval {
        Swift.max(0, time - globalOffset - trackOffset)
    }

    /// The position to look up lyrics with, including the user's offsets.
    public func lyricPosition(at uptime: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
        position(at: uptime) + globalOffset + trackOffset
    }
}
