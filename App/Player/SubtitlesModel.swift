import Foundation
import Observation
import PortalCastCore

/// What this device remembers of subtitles: the language, and per title the one that was on and
/// its timing (Android: playback/SubtitlePrefs.kt).
@MainActor
struct SubtitleMemory {
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults) { self.defaults = defaults }

    var language: String {
        get { defaults.string(forKey: "subtitles.language") ?? "en" }
        nonmutating set { defaults.set(newValue, forKey: "subtitles.language") }
    }

    func delayMs(_ title: String) -> Int64 { Int64(defaults.integer(forKey: "subtitles.delay:\(title)")) }

    func setDelayMs(_ title: String, _ ms: Int64) {
        let key = "subtitles.delay:\(title)"
        if ms == 0 { defaults.removeObject(forKey: key) } else { defaults.set(Int(ms), forKey: key) }
    }

    func subtitle(_ title: String) -> String? { defaults.string(forKey: "subtitles.id:\(title)") }

    func setSubtitle(_ title: String, _ id: String?) {
        let key = "subtitles.id:\(title)"
        if let id { defaults.set(id, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}

/// Subtitles and audio tracks of what plays. Built-in ones are the engine's; online ones and
/// files are read and drawn by the app, so that their timing can be moved both ways (Android:
/// ui/player/PlayerViewModel.kt, "subtitles").
@MainActor
@Observable
final class SubtitlesModel {
    /// The open panel.
    struct Panel: Equatable {
        /// Opened from the audio button: only audio tracks.
        var isAudio = false
        var embedded: [EngineTrack] = []
        var files: [FileSubtitle] = []
        var audio: [EngineTrack] = []
        /// "Off", "English (built-in)", "Online · <release>".
        var activeLabel = SubtitlesModel.off
        var language = "en"
        var query = ""
        var isFinding = false
        var isSearching = false
        /// nil: not searched yet.
        var results: [SubtitleResult]?
        var message: String?
        /// The result that is being loaded.
        var loading: String?
        var failed: Set<String> = []
        /// The online subtitle that is on.
        var active: String?
        /// The address of the file beside the video that is on.
        var activeFile: String?
    }

    struct State: Equatable {
        /// Subtitles drawn by the app are on.
        var isExternal = false
        var delayMs: Int64 = 0
        var panel: Panel?
    }

    /// Also a default of `Panel`, which belongs to no actor.
    nonisolated static let off = "Off"

    private(set) var state = State()
    @ObservationIgnored var onChange: (() -> Void)?
    /// The line on screen, nil for none; not in `state`, as it comes many times a minute.
    @ObservationIgnored var onLine: ((String?) -> Void)?
    /// Its token names the file to the server.
    @ObservationIgnored var streamUrl: String?

    @ObservationIgnored private let engine: any PlayerEngine
    @ObservationIgnored private let api: PortalApi
    @ObservationIgnored private let memory: SubtitleMemory
    @ObservationIgnored private var session: PlaybackSession?
    /// Of the title that plays; an answer for the last one is dropped.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var cues: [SubtitleCue] = []
    @ObservationIgnored private var drawing: Task<Void, Never>?
    // Kept while the title plays, so that the panel opens again as it was.
    @ObservationIgnored private var results: [SubtitleResult]?
    @ObservationIgnored private var failed: Set<String> = []
    @ObservationIgnored private var active: String?
    /// "File · English", "Online · <release>": what the app draws, also when the
    /// panel opens again.
    @ObservationIgnored private var externalLabel: String?
    @ObservationIgnored private var activeFile: String?
    @ObservationIgnored private var activeRelease: String?
    @ObservationIgnored private var activeLanguage: String?
    // The one kept on is told to the server, once per timing.
    @ObservationIgnored private var watchedKey: String?
    @ObservationIgnored private var watchedMs: Int64 = 0
    @ObservationIgnored private var settledMs: Int64 = 0
    @ObservationIgnored private var reported: SubtitleKept?

    init(engine: any PlayerEngine, api: PortalApi, memory: SubtitleMemory) {
        self.engine = engine
        self.api = api
        self.memory = memory
    }

    private func change(_ edit: (inout State) -> Void) {
        var next = state
        edit(&next)
        guard next != state else { return }
        state = next
        onChange?()
    }

    private func changePanel(_ edit: (inout Panel) -> Void) {
        change { state in
            guard var panel = state.panel else { return }
            edit(&panel)
            state.panel = panel
        }
    }

    private var title: String? { session?.pictureKeyText }

    // MARK: A title begins and ends

    /// Brings back what was on the last time.
    func begin(_ session: PlaybackSession) {
        end()
        self.session = session
        generation += 1
        results = nil
        failed = []
        activeRelease = nil
        activeLanguage = nil
        reported = nil
        streamUrl = nil
        let delay = title.map { memory.delayMs($0) } ?? 0
        change { $0 = State(delayMs: delay) }
        guard let title, let id = memory.subtitle(title) else { return }
        Task { await load(id, label: nil, remember: false, tellsFailure: false, keptDelayMs: nil) }
    }

    func end() {
        drawing?.cancel()
        drawing = nil
        cues = []
        active = nil
        activeFile = nil
        onLine?(nil)
    }

    // MARK: Panel

    func open(audio isAudio: Bool = false) {
        guard let session, !session.isLive else { return }
        change { state in
            var panel = state.panel ?? Panel(
                language: memory.language, query: SubtitleRules.query(for: session), results: results, failed: failed
            )
            panel.isAudio = isAudio
            panel.embedded = engine.textTracks
            panel.audio = engine.audioTracks
            panel.activeLabel = state.isExternal
                ? externalLabel ?? "Online subtitles" : panel.embedded.first(where: \.isSelected).map { "\($0.label) (built-in)" } ?? Self.off
            panel.active = active
            panel.activeFile = activeFile
            state.panel = panel
        }
        if !isAudio { loadFiles() }
    }

    func close() { change { $0.panel = nil } }

    private func loadFiles() {
        guard let streamUrl, SubtitleRules.isLibraryFile(streamUrl), let token = SubtitleRules.token(of: streamUrl) else { return }
        let current = generation
        Task {
            let files = (try? await api.filesBeside(token: token)) ?? []
            if current == generation { changePanel { $0.files = files } }
        }
    }

    // MARK: Choosing

    func selectAudio(_ id: String) {
        engine.selectAudio(id)
        close()
    }

    func turnOff() {
        clear()
        engine.selectText(nil)
        close()
    }

    func select(embedded id: String) {
        clear()
        engine.selectText(id)
        close()
    }

    private func clear() {
        end()
        if let title { memory.setSubtitle(title, nil) }
        change { $0.isExternal = false }
    }

    func pick(_ file: FileSubtitle) {
        let current = generation
        Task {
            let text = try? await api.text(at: file.url)
            guard current == generation else { return }
            if !show(text, label: "File · \(file.label)", id: nil, file: file.url) {
                changePanel { $0.message = "Couldn't load that subtitle. Try another." }
            }
        }
    }

    /// One at a time: while one loads, presses do nothing.
    func pick(_ result: SubtitleResult) {
        guard let panel = state.panel, panel.loading == nil, !panel.isFinding else { return }
        Task { await load(result.id, label: result.releaseName, remember: true, tellsFailure: true, keptDelayMs: result.sharedDelayMs) }
    }

    @discardableResult
    private func load(_ id: String, label: String?, remember: Bool, tellsFailure: Bool, keptDelayMs: Int64?) async -> Bool {
        let (current, language) = (generation, memory.language)
        changePanel { $0.loading = id }
        let text = try? await api.subtitle(id)
        guard current == generation else { return false }
        if show(text, label: "Online · \(label ?? "subtitle")", id: id) {
            activeRelease = label
            activeLanguage = language
            if remember, let title { memory.setSubtitle(title, id) }
            // The timing others settled on, unless this viewer has one of their own.
            if let keptDelayMs, keptDelayMs != 0, state.delayMs == 0 { set(delayMs: keptDelayMs) }
            failed.remove(id)
            changePanel { $0.failed = failed }
            return true
        }
        failed.insert(id)
        changePanel { panel in
            panel.failed = failed
            if tellsFailure {
                panel.message = SubtitleRules.failure(of: id, isShowing: state.isExternal, results: panel.results, failed: failed)
            }
        }
        return false
    }

    /// false when there is no line in it; what is on stays then.
    private func show(_ text: String?, label: String, id: String?, file: String? = nil) -> Bool {
        let parsed = text.map(SubtitleCue.parse) ?? []
        guard !parsed.isEmpty else {
            changePanel { $0.loading = nil }
            return false
        }
        // Not two over each other.
        engine.selectText(nil)
        cues = parsed
        active = id
        activeFile = file
        externalLabel = label
        change { state in
            state.isExternal = true
            state.panel?.loading = nil
            state.panel?.message = nil
            state.panel?.activeLabel = label
            state.panel?.active = id
            state.panel?.activeFile = file
        }
        drawing?.cancel()
        drawing = Task { [weak self] in
            var last: String?
            while !Task.isCancelled {
                guard let self else { return }
                let line = SubtitleCue.at(self.engine.positionMs, delayMs: self.state.delayMs, in: self.cues)?.text
                if line != last {
                    last = line
                    self.onLine?(line)
                }
                try? await Task.sleep(for: SubtitleRules.lineTick)
            }
        }
        return true
    }

    // MARK: Online search

    func set(query: String) { changePanel { $0.query = String(query.prefix(200)) } }

    func nextLanguage() {
        let next = SubtitleRules.language(after: memory.language)
        memory.language = next
        results = nil
        changePanel {
            $0.language = next
            $0.results = nil
            $0.message = nil
        }
    }

    /// nil when the search failed; the panel says why.
    private func search() async -> [SubtitleResult]? {
        guard let session else { return nil }
        let typed = state.panel?.query ?? ""
        let own = SubtitleRules.query(for: session)
        let query = SubtitleQuery(typed.allSatisfy(\.isWhitespace) ? own : typed)
        do {
            let found = try await api.subtitles(query, language: memory.language, token: streamUrl.flatMap(SubtitleRules.token))
            results = found
            changePanel { $0.results = found }
            return found
        } catch {
            let message = "Search failed: \(error.asApiError.userMessage)"
            changePanel { $0.message = message }
            return nil
        }
    }

    func searchOnline() {
        guard let panel = state.panel, !panel.isSearching, !panel.isFinding else { return }
        changePanel {
            $0.isSearching = true
            $0.message = nil
        }
        Task {
            let found = await search()
            changePanel {
                $0.isSearching = false
                if found?.isEmpty == true { $0.message = "Nothing found. The server needs an OpenSubtitles API key for online search." }
            }
        }
    }

    /// One press: the best result is loaded and shown; when it cannot be, the next ones.
    func findBest() {
        guard let panel = state.panel, !panel.isFinding, !panel.isSearching, panel.loading == nil else { return }
        let current = generation
        changePanel {
            $0.isFinding = true
            $0.message = nil
        }
        Task {
            let found = await search()
            var hasLoaded = false
            for result in SubtitleRules.bestMatchOrder(found ?? [], failed: failed).prefix(SubtitleRules.bestMatchTries) {
                guard current == generation else { return }
                hasLoaded = await load(
                    result.id, label: result.releaseName, remember: true, tellsFailure: false, keptDelayMs: result.sharedDelayMs
                )
                if hasLoaded { break }
            }
            guard current == generation else { return }
            changePanel { panel in
                panel.isFinding = false
                guard let found, !hasLoaded else { return }
                let next = state.isExternal ? "Your current subtitles stay on." : "Try one from the list."
                panel.message = found.isEmpty ? "Nothing found for this search." : "None of the top matches loaded. \(next)"
            }
        }
    }

    // MARK: Timing

    func shift(byMs delta: Int64) { set(delayMs: state.delayMs + delta) }

    func resetDelay() { set(delayMs: 0) }

    private func set(delayMs: Int64) {
        let delay = SubtitleRules.clamped(delayMs: delayMs)
        change { $0.delayMs = delay }
        if let title { memory.setDelayMs(title, delay) }
        settledMs = 0
    }

    /// Called for every second that plays: an online subtitle that stays on for a good part of the
    /// title, its timing left alone, is told to the server as the right one.
    func played(ms: Int64, durationMs: Int64) {
        if active != watchedKey {
            watchedKey = active
            watchedMs = 0
            settledMs = 0
        }
        guard let active else { return }
        watchedMs += ms
        settledMs += ms
        guard watchedMs >= SubtitleRules.keptAfterMs(durationMs: durationMs), settledMs >= SubtitleRules.delaySettlesMs,
              let token = streamUrl.flatMap(SubtitleRules.token) else { return }
        let kept = SubtitleKept(id: active, lang: activeLanguage ?? memory.language, delayMs: state.delayMs, label: activeRelease)
        guard kept != reported else { return }
        reported = kept
        let api = api
        Task { try? await api.report(kept: kept, token: token) }
    }
}
