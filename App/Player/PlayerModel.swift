import Foundation
import OSLog
import PortalCastCore

/// What the player does and shows; the view controller only passes keys on and draws `state`
/// (Android: ui/player/PlayerViewModel.kt).
@MainActor
final class PlayerModel {
    enum Status: Equatable { case loading, buffering, playing, paused, ended }

    struct State: Equatable {
        var session: PlaybackSession
        var status = Status.loading
        /// The error panel is up.
        var error: String?
        var positionMs: Int64 = 0
        var durationMs: Int64 = 0
        var bufferedMs: Int64 = 0
        /// Left or Right is held: where the bar is; the player goes there when it is let go.
        var scrubMs: Int64?
        var isOverlayShown = true
        var isRateLimited = false
        var isReauthorizing = false
        /// A live stream ended by itself and is opened again in a moment.
        var isReopening = false
        /// Live TV: picked with up or down, tuned in a moment.
        var pendingChannel: Channel?
        var offersNextEpisode = false
        var isLoadingNext = false
        var picture: String?

        var isPlaying: Bool { status == .playing || status == .buffering }
        var isBusy: Bool { status == .loading || status == .buffering }
    }

    /// For Live TV's banner; empty until it is there.
    private(set) var guide = Guide()

    private(set) var state: State {
        didSet { if state != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?
    /// A movie or the last episode is over.
    var onFinished: (() -> Void)?
    /// The control row or a panel has the focus: the overlay stays.
    var isInControls = false {
        didSet { if isInControls { hiding?.cancel() } else { hideOverlaySoon() } }
    }

    let engine: any PlayerEngine
    let subtitles: SubtitlesModel
    private let api: PortalApi
    private let resolver: StreamResolver
    private let reporter: WatchReporter
    /// For retries and the pause before a channel is tuned; tests do not wait.
    private let wait: @Sendable (Duration) async throws -> Void
    private static let log = Logger(subsystem: "com.portalcast.tv", category: "player")

    private var stream: ResolvedStream?
    /// Where it was asked to start, or the viewer went since; nil: where the account left it.
    private var startMs: Int64?
    private var loading: Task<Void, Never>?
    private var hiding: Task<Void, Never>?
    private var tuning: Task<Void, Never>?
    private var ticking: Task<Void, Never>?
    /// Looks up the next episode.
    private var following: Task<Void, Never>?
    private var pendingIndex: Int?
    private var failures = 0
    private var tries = StreamTries()
    private var isCompleted = false
    private var hasLeft = false
    private var isHidden = false
    /// By the viewer: a stream that fails meanwhile is opened again and waits for them. (`state.status` is also
    /// paused when a stream stops by itself.)
    private var isPaused = false
    private var hiddenAt = ContinuousClock.now
    private var scrubStart = ContinuousClock.now
    private var scrubLast = ContinuousClock.now

    init(
        session: PlaybackSession, engine: any PlayerEngine, api: PortalApi, resolver: StreamResolver, reporter: WatchReporter,
        memory: SubtitleMemory,
        wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        state = State(session: session)
        self.engine = engine
        self.api = api
        self.resolver = resolver
        self.reporter = reporter
        self.wait = wait
        subtitles = SubtitlesModel(engine: engine, api: api, memory: memory)
        engine.onEvent = { [weak self] in self?.handle($0) }
    }

    private var isLive: Bool { state.session.isLive }

    // MARK: Loading

    /// `resumeMs`: 0 starts over, nil goes on where the account left it.
    func start(resumeMs: Int64?) {
        subtitles.begin(state.session)
        if isLive {
            Task {
                guard let read = try? await api.guide() else { return }
                guide = read
                onChange?()
            }
        }
        startMs = resumeMs
        load(from: resumeMs, fresh: false, isNew: true)
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: PlayerRules.tick)
                guard let self else { return }
                self.tick()
            }
        }
    }

    /// `isNew`: this title begins, it is not only its stream again.
    private func load(from startMs: Int64?, fresh: Bool, isNew: Bool = false) {
        loading?.cancel()
        state.picture = nil
        let session = state.session
        loading = Task {
            var start = startMs
            if isNew, start != nil { await reporter.positionChosen(session) }
            if start == nil, !session.isLive { start = await reporter.resumeMs(for: session) }
            do {
                let stream = try await resolver.resolve(session, fresh: fresh)
                guard !Task.isCancelled, session == state.session else { return }
                open(stream, from: start)
            } catch {
                if !Task.isCancelled { fail(error.asApiError == .rateLimited ? Copy.Player.rateLimited : error.asApiError.userMessage) }
            }
        }
    }

    private func open(_ stream: ResolvedStream, from startMs: Int64?) {
        self.stream = stream
        subtitles.streamUrl = stream.url
        state.error = nil
        // Known before the stream opens, so that a retry goes to the same place.
        if !isLive { state.positionMs = startMs ?? 0 }
        if StreamFormat.isForSystemPlayer(stream) == false {
            return handle(.failed(PlayerFailure(kind: .unsupported, detail: "container")))
        }
        state.status = .loading
        // Not while the app is off screen; Live TV does not even open then.
        if isHidden, isLive { return }
        tries.opened()
        engine.load(stream, startMs: startMs, plays: !isHidden && !isPaused)
    }

    /// The panel's Retry: a new address, from the same place.
    func retry() {
        tries = StreamTries()
        state.isReopening = false
        isPaused = false
        failures = 0
        state.error = nil
        state.isRateLimited = false
        state.status = .loading
        load(from: isLive ? nil : state.positionMs == 0 ? startMs : state.positionMs, fresh: true)
    }

    // MARK: Events

    private func handle(_ event: PlayerEvent) {
        switch event {
        case .ready:
            failures = 0
            state.isReopening = false
            state.error = nil
            state.isRateLimited = false
            state.isReauthorizing = false
            readTimes()
            hideOverlaySoon()
        case .waiting:
            if state.status != .loading { state.status = .buffering }
        case .playing:
            state.status = .playing
            hideOverlaySoon()
        case .paused:
            guard state.status != .ended, state.error == nil else { return }
            state.status = .paused
            showOverlay(hides: false)
        case .ended: ended()
        case .picture(let facts):
            state.picture = facts.text
            report(facts)
        case .failed(let failure): failed(failure)
        }
    }

    private func failed(_ failure: PlayerFailure) {
        let status = failure.status
        if status == 401 || status == 403, tries.mayAskAnew() {
            state.isReauthorizing = true
            state.status = .loading
            return askAnew(status: status ?? 0)
        }
        failures += 1
        if let pause = PlayerRules.retryAfterMs(failure, failures: failures), let stream {
            state.isRateLimited = status == 429
            state.status = .loading
            let place = isLive ? nil : state.positionMs
            loading?.cancel()
            loading = Task {
                try? await wait(.milliseconds(pause))
                if !Task.isCancelled { open(stream, from: place) }
            }
            return
        }
        let container = stream.map { $0.container ?? ($0.isHls ? "HLS" : "unknown") } ?? "none"
        // Counted by hand for now: which formats this player meets and cannot open.
        Self.log.error("not playable: \(failure.kind.rawValue, privacy: .public) \(container, privacy: .public) \(status ?? 0) \(failure.source, privacy: .public)")
        fail(failure.message(isLive: isLive, container: stream?.container))
    }

    /// The stream refused its token: a new address, once.
    private func askAnew(status: Int) {
        guard case .live(let channel, let list) = state.session else { return load(from: state.positionMs, fresh: true) }
        loading?.cancel()
        loading = Task {
            let channels = try? await api.channels(fresh: true)
            guard !Task.isCancelled else { return }
            guard let fresh = channels?.first(where: { $0.id == channel.id }), fresh.cmd?.isEmpty == false else {
                return fail(PlayerRules.channelExpired(status: status))
            }
            state.session = .live(fresh, list: list.map { $0.id == fresh.id ? fresh : $0 })
            load(from: nil, fresh: true)
        }
    }

    private func fail(_ message: String) {
        tuning?.cancel()
        pendingIndex = nil
        subtitles.close()
        engine.stop()
        state.error = message
        state.status = .paused
        state.isOverlayShown = true
        state.isReauthorizing = false
        state.isReopening = false
        state.isRateLimited = false
        state.pendingChannel = nil
        state.isLoadingNext = false
    }

    private func readTimes() {
        state.positionMs = engine.positionMs
        state.durationMs = engine.durationMs
        state.bufferedMs = engine.bufferedMs
    }

    /// Once a second.
    func tick() {
        guard state.error == nil, state.status != .loading else { return }
        readTimes()
        let (position, duration) = (state.positionMs, state.durationMs)
        if state.status == .playing { tries.played(ms: Self.ms(PlayerRules.tick)) }
        if isLive { return }
        if case .episode(let episode) = state.session {
            let isNearEnd = duration > 0 && duration - position <= PlayerRules.nextEpisodeWindowMs(durationMs: duration)
            state.offersNextEpisode = episode.next != nil && isNearEnd
        }
        let session = state.session
        if state.status == .playing { subtitles.played(ms: Self.ms(PlayerRules.tick), durationMs: duration) }
        if state.status == .playing { Task { await reporter.playing(session, positionMs: position, durationMs: duration) } }
        // Wound back after its end and playing: it is in progress again, and can be finished once more.
        if isCompleted, duration > 0, state.status == .playing, !ProgressRules.isWatched(positionMs: position, durationMs: duration) {
            isCompleted = false
        }
        if !isCompleted, ProgressRules.isWatched(positionMs: position, durationMs: duration) {
            isCompleted = true
            Task { await reporter.completed(session, durationMs: duration) }
        }
    }

    private func ended() {
        state.status = .ended
        state.isOverlayShown = true
        if isLive { return reopen() }
        let (session, duration) = (state.session, state.durationMs)
        let isKnown = isCompleted
        isCompleted = true
        // Not waited for: storing it can take a while, and the outbox keeps the order.
        if !isKnown { Task { await reporter.completed(session, durationMs: duration) } }
        if case .episode(let episode) = session, episode.next != nil { playNextEpisode() } else { onFinished?() }
    }

    private func reopen() {
        engine.stop()
        state.status = .loading
        state.isReopening = true
        let pause = tries.reopenPauseMs()
        loading?.cancel()
        loading = Task {
            try? await wait(.milliseconds(pause))
            if !Task.isCancelled { load(from: nil, fresh: false) }
        }
    }

    private func report(_ facts: PictureFacts) {
        let (api, session) = (api, state.session)
        Task { try? await api.reportPicture(of: session, width: facts.width, height: facts.height, fps: facts.fps, codec: facts.codec) }
    }

    // MARK: Keys

    func togglePlay() {
        if state.isPlaying { pause() } else { play() }
    }

    func play() {
        if state.isReopening { return retry() }
        if state.status == .ended {
            engine.seek(toMs: 0)
            startMs = 0
        }
        isPaused = false
        engine.play()
        showOverlay()
    }

    func pause() {
        isPaused = true
        engine.pause()
        showOverlay(hides: false)
        savePlace()
    }

    func seek(byMs step: Int64) {
        guard !isLive, state.durationMs > 0 else { return showOverlay() }
        let target = min(max(engine.positionMs + step, 0), state.durationMs)
        engine.seek(toMs: target)
        startMs = target
        state.positionMs = target
        showOverlay()
    }

    /// A held Left or Right, every few milliseconds: only the bar moves.
    func scrub(forward: Bool) {
        guard !isLive, state.durationMs > 0 else { return showOverlay() }
        let now = ContinuousClock.now
        if let from = state.scrubMs {
            let step = PlayerRules.scrubStepMs(
                heldMs: Self.ms(now - scrubStart), sinceLastMs: Self.ms(now - scrubLast), durationMs: state.durationMs
            )
            state.scrubMs = min(max(from + (forward ? step : -step), 0), state.durationMs)
        } else {
            scrubStart = now
            state.scrubMs = engine.positionMs
        }
        scrubLast = now
        showOverlay()
    }

    private static func ms(_ d: Duration) -> Int64 { d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000 }

    /// Let go: one seek to where the bar is.
    func endScrub() {
        guard let target = state.scrubMs else { return }
        engine.seek(toMs: target)
        startMs = target
        state.scrubMs = nil
        state.positionMs = target
        showOverlay()
    }

    /// Live TV: along the list, round at its ends; tuned once the keys rest.
    func stepChannel(by delta: Int) {
        guard case .live(let channel, let list) = state.session, list.count > 1 else { return showOverlay() }
        let from = pendingIndex ?? list.firstIndex { $0.id == channel.id } ?? 0
        let index = ((from + delta) % list.count + list.count) % list.count
        pendingIndex = index
        state.pendingChannel = list[index]
        showOverlay(hides: false)
        tuning?.cancel()
        tuning = Task {
            try? await wait(PlayerRules.channelSettles)
            if !Task.isCancelled { begin(.live(list[index], list: list)) }
        }
    }

    /// Something else in the same player.
    private func begin(_ session: PlaybackSession) {
        engine.stop()
        pendingIndex = nil
        startMs = nil
        isPaused = false
        isCompleted = false
        tries = StreamTries()
        failures = 0
        state = State(session: session)
        subtitles.begin(session)
        load(from: nil, fresh: false, isNew: true)
    }

    func playNextEpisode() {
        guard case .episode(let episode) = state.session, let next = episode.next, !state.isLoadingNext else { return }
        state.isLoadingNext = true
        let place = (state.positionMs, state.durationMs)
        let isFinished = isCompleted
        following?.cancel()
        following = Task {
            // Told before the next one begins, stored in its own time.
            if !isFinished { Task { await reporter.flush(.episode(episode), positionMs: place.0, durationMs: place.1) } }
            do {
                let file = try await api.episodeFile(series: episode.series.id, season: episode.seasonId, episode: next.id)
                // The player closed meanwhile: nothing starts behind it.
                guard !hasLeft, !Task.isCancelled else { return }
                var after = episode
                after.episode = next
                after.file = file.id.isEmpty ? next : file
                begin(.episode(after))
            } catch {
                guard !hasLeft, !Task.isCancelled else { return }
                fail(PlayerRules.nextFailed(error.asApiError.userMessage))
            }
        }
    }

    // MARK: Overlay

    func showOverlay(hides: Bool = true) {
        state.isOverlayShown = true
        if hides { hideOverlaySoon() } else { hiding?.cancel() }
    }

    func hideOverlay() {
        hiding?.cancel()
        if state.status == .playing { state.isOverlayShown = false }
    }

    private func hideOverlaySoon() {
        hiding?.cancel()
        hiding = Task { [weak self] in
            try? await Task.sleep(for: PlayerRules.overlayHides)
            guard !Task.isCancelled, let self, self.state.status == .playing, self.state.pendingChannel == nil, !self.isInControls else { return }
            self.state.isOverlayShown = false
        }
    }

    // MARK: Leaving

    private func savePlace() {
        guard !isLive, !isCompleted else { return }
        let (session, position, duration) = (state.session, engine.positionMs, state.durationMs)
        Task { await reporter.flush(session, positionMs: position, durationMs: duration) }
    }

    /// The player closes: the place is kept, the stream let go of.
    func leave() {
        guard !hasLeft else { return }
        hasLeft = true
        savePlace()
        subtitles.end()
        for task in [loading, hiding, tuning, ticking, following] { task?.cancel() }
        engine.stop()
    }

    /// Another app, or the Home Screen: nothing plays behind it, and Live TV frees its connection.
    func appHidden() {
        guard !isHidden else { return }
        isHidden = true
        hiddenAt = .now
        if isLive { engine.stop() } else { pause() }
    }

    /// Back: it plays on. An address left alone for long often no longer answers.
    func appShown() {
        guard isHidden else { return }
        isHidden = false
        if isLive || state.error != nil || ContinuousClock.now - hiddenAt > PlayerRules.staleAfter {
            retry()
        } else {
            isPaused = false
            engine.play()
        }
        showOverlay()
    }
}
