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
        /// What failed is tried again by itself.
        var isRetrying = false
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
    /// Milliseconds of a clock that never goes back.
    private let clock: @MainActor () -> Int64
    private static let log = Logger(subsystem: "stream.portalcast.tv", category: "player")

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
    private var tries = StreamTries()
    /// How long nothing of the stream has come while it is waited for, in ticks; nil: it plays, is paused, or is not
    /// asked for.
    private var waitedMs: Int64?
    /// How far it was loaded when `waitedMs` was last 0.
    private var loadedMs: Int64 = 0
    /// The engine has the stream open, so its position is the title's; else `state.positionMs` keeps it.
    private var isOpen = false
    /// The viewer moved here while the stream was not open.
    private var movedMs: Int64?
    /// Where the film failed last.
    private var failedAtMs: Int64?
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
        wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        clock: @escaping @MainActor () -> Int64 = { Int64(ProcessInfo.processInfo.systemUptime * 1000) }
    ) {
        state = State(session: session)
        self.engine = engine
        self.api = api
        self.resolver = resolver
        self.reporter = reporter
        self.wait = wait
        self.clock = clock
        subtitles = SubtitlesModel(engine: engine, api: api, memory: memory)
        engine.onEvent = { [weak self] in self?.handle($0) }
    }

    private var isLive: Bool { state.session.isLive }
    private var positionMs: Int64 { isOpen ? engine.positionMs : state.positionMs }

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
                if !Task.isCancelled { failedToResolve(error.asApiError, from: start) }
            }
        }
    }

    private func failedToResolve(_ error: ApiError, from place: Int64?) {
        if let place { state.positionMs = place }
        switch error {
        case .rateLimited: fail(Copy.Player.tooManyRequests)
        // The server is not there (a restart, the network): it may be in a moment.
        case .network: openAgain(orSay: Copy.Player.networkError)
        case .http(502...504, _, _): openAgain(orSay: error.userMessage)
        default: fail(error.userMessage)
        }
    }

    private func open(_ stream: ResolvedStream, from place: Int64?) {
        let startMs = movedMs ?? place
        movedMs = nil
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
        waitedMs = 0
        loadedMs = 0
        isOpen = false
        engine.load(stream, startMs: startMs, plays: !isHidden && !isPaused)
    }

    /// The panel's Try again: a new address, from the same place.
    func retry() {
        tries.startAnew()
        state.isReopening = false
        state.isRetrying = false
        isPaused = false
        state.error = nil
        state.isRateLimited = false
        state.status = .loading
        load(from: place, fresh: true)
    }

    // MARK: Events

    private func handle(_ event: PlayerEvent) {
        switch event {
        case .ready:
            waitedMs = nil
            isOpen = true
            if let movedMs { engine.seek(toMs: movedMs) }
            movedMs = nil
            tries.plays(at: clock())
            state.isReopening = false
            state.isRetrying = false
            state.error = nil
            state.isRateLimited = false
            state.isReauthorizing = false
            readTimes()
            hideOverlaySoon()
        case .waiting:
            if waitedMs == nil {
                waitedMs = 0
                loadedMs = engine.bufferedMs
            }
            if state.status != .loading { state.status = .buffering }
        case .playing:
            waitedMs = nil
            state.status = .playing
            hideOverlaySoon()
        case .paused:
            // Not open yet: it opens and then waits for the viewer (`isPaused`).
            guard isOpen else { return }
            waitedMs = nil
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
        waitedMs = nil
        if status == 401 || status == 403 {
            guard tries.mayAskAnew(at: clock()) else { return fail(failure.message(isLive: isLive)) }
            state.isReauthorizing = true
            state.status = .loading
            return askAnew(status: status ?? 0)
        }
        let container = stream?.container
        switch failure.kind {
        case .refused, .network:
            state.isRateLimited = status == 429
            return openAgain(status: status, orSay: failure.message(isLive: isLive, container: container))
        // It has played, so the format is not what is wrong; Live TV can send a bad part.
        case .other where isLive || state.durationMs > 0:
            return openAgain(hasStopped: isLive, orSay: isLive ? Copy.Player.keepsStopping : failure.message(isLive: false))
        case .unsupported, .unreadable, .other: break
        }
        let format = stream.map { $0.container ?? ($0.isHls ? "HLS" : "unknown") } ?? "none"
        // Counted by hand for now: which formats this player meets and cannot open.
        Self.log.error("not playable: \(failure.kind.rawValue, privacy: .public) \(format, privacy: .public) \(status ?? 0) \(failure.source, privacy: .public)")
        fail(failure.message(isLive: isLive, container: container))
    }

    /// Where a stream opened again starts. The engine forgets it when it stops.
    private var place: Int64? { isLive ? nil : state.positionMs == 0 ? startMs : state.positionMs }

    /// Before the engine lets go. One whose stream failed may say 0: then the last tick's stays.
    private func keepPlace() {
        if !isLive, positionMs > 0 { state.positionMs = positionMs }
    }

    /// The stream stopped or did not open: once more from its place after a pause (`StreamTries`), or `message` when
    /// that was enough.
    private func openAgain(status: Int? = nil, hasStopped: Bool = false, orSay message: String) {
        if !isLive {
            keepPlace()
            if let failedAtMs, state.positionMs > failedAtMs { tries.advanced() }
            failedAtMs = state.positionMs
        }
        guard let pause = tries.failed(at: clock(), status: status) else { return fail(message) }
        waitedMs = nil
        isOpen = false
        engine.stop()
        state.status = .loading
        state.isReauthorizing = false
        state.isReopening = hasStopped
        state.isRetrying = true
        loading?.cancel()
        loading = Task {
            try? await wait(.milliseconds(pause))
            // Asked now: the viewer may have moved on the bar meanwhile.
            if !Task.isCancelled { load(from: place, fresh: false) }
        }
    }

    /// The stream refused its token: a new address, once.
    private func askAnew(status: Int) {
        guard case .live(let channel, let list) = state.session else {
            keepPlace()
            isOpen = false
            return load(from: place, fresh: true)
        }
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
        waitedMs = nil
        keepPlace()
        isOpen = false
        engine.stop()
        state.error = message
        state.status = .paused
        state.isOverlayShown = true
        state.isReauthorizing = false
        state.isReopening = false
        state.isRetrying = false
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
        // Less counts too: after a seek back it is loaded from there.
        if waitedMs != nil, engine.bufferedMs != loadedMs {
            loadedMs = engine.bufferedMs
            waitedMs = 0
        }
        if let waited = waitedMs, !isHidden {
            waitedMs = waited + Self.ms(PlayerRules.tick)
            if waited >= Self.ms(isOpen ? PlayerRules.stallsAfter : PlayerRules.opensWithin) { return failed(PlayerFailure(kind: .network)) }
        }
        guard state.error == nil, state.status != .loading, isOpen else { return }
        readTimes()
        let (position, duration) = (state.positionMs, state.durationMs)
        if state.status == .playing { tries.plays(at: clock()) }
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
        if isLive { return openAgain(hasStopped: true, orSay: Copy.Player.keepsStopping) }
        let (session, duration) = (state.session, state.durationMs)
        let isKnown = isCompleted
        isCompleted = true
        // Not waited for: storing it can take a while, and the outbox keeps the order.
        if !isKnown { Task { await reporter.completed(session, durationMs: duration) } }
        if case .episode(let episode) = session, episode.next != nil { playNextEpisode() } else { onFinished?() }
    }

    private func report(_ facts: PictureFacts) {
        let (api, session) = (api, state.session)
        Task { try? await api.reportPicture(of: session, width: facts.width, height: facts.height, fps: facts.fps, codec: facts.codec) }
    }

    // MARK: Keys

    /// OK over the picture. It does not pause what is still loading, and what is tried again it tries at once.
    func togglePlay() {
        if state.isPlaying { pause() } else { play() }
    }

    /// The remote's Play/Pause key and the button: they also pause a title that is waited for.
    func togglePause() {
        if playsOrWill { pause() } else { play() }
    }

    /// It plays, or is a title that will as soon as it can.
    var playsOrWill: Bool { state.isPlaying || (!isLive && state.status == .loading && !isPaused) }

    func play() {
        if state.isRetrying { return retry() }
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
        // The button shows it, also while the stream is not open and `state` stays as it was.
        onChange?()
        showOverlay(hides: false)
        savePlace()
    }

    func seek(byMs step: Int64) {
        guard !isLive, state.durationMs > 0 else { return showOverlay() }
        let target = min(max(positionMs + step, 0), state.durationMs)
        if isOpen { engine.seek(toMs: target) } else { movedMs = target }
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
            state.scrubMs = positionMs
        }
        scrubLast = now
        showOverlay()
    }

    private static func ms(_ d: Duration) -> Int64 { d.components.seconds * 1000 + d.components.attoseconds / 1_000_000_000_000_000 }

    /// Let go: one seek to where the bar is.
    func endScrub() {
        guard let target = state.scrubMs else { return }
        if isOpen { engine.seek(toMs: target) } else { movedMs = target }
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
        waitedMs = nil
        isOpen = false
        failedAtMs = nil
        movedMs = nil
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
        let (session, position, duration) = (state.session, positionMs, state.durationMs)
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
        if isLive {
            waitedMs = nil
            isOpen = false
            engine.stop()
        } else {
            pause()
        }
    }

    /// Back: it plays on. An address left alone for long often no longer answers.
    func appShown() {
        guard isHidden else { return }
        isHidden = false
        // Tries made before that say nothing about now.
        tries.startAnew()
        if isLive || state.error != nil || state.isRetrying || ContinuousClock.now - hiddenAt > PlayerRules.staleAfter {
            retry()
        } else {
            isPaused = false
            engine.play()
        }
        showOverlay()
    }
}
