import Observation
import PortalCastCore

/// A movie's page (Android: ui/movies/MovieDetailViewModel.kt).
@MainActor
@Observable
final class MovieModel {
    private(set) var item: MediaItem
    private(set) var isProgressKnown = false
    private(set) var resumeMs: Int64?
    private(set) var isStarting = false
    private(set) var error: String?

    let extras: TitleExtras
    /// The player opens: from `resumeMs`, 0 is the beginning.
    @ObservationIgnored var onPlay: ((PlaybackSession, Int64?) -> Void)?
    /// Opened to be played: it does so once, when the place is known.
    @ObservationIgnored var playsAtOnce = false
    @ObservationIgnored private let api: PortalApi
    @ObservationIgnored private var file: MediaItem?
    @ObservationIgnored private var isLoaded = false

    init(item: MediaItem, api: PortalApi) {
        self.item = item
        self.api = api
        extras = TitleExtras(item: item, kind: "movie", api: api)
    }

    private var category: String? {
        guard let c = item.categoryId, !c.isEmpty, c != ChannelGroup.allId else { return nil }
        return c
    }

    /// A file of the server's own library is what plays already: opening its card found it.
    private var isLibraryFile: Bool { item.id.hasPrefix("LF") && Int(item.id.dropFirst(2)) != nil }

    /// On screen: everything once; the place again each time, as it moved on while playing.
    func appear() {
        Task {
            await loadProgress()
            if playsAtOnce { play(fromStart: false) }
        }
        guard !isLoaded else { return }
        isLoaded = true
        Task { await loadFile() }
        extras.load()
    }

    private func loadProgress() async {
        let rows = try? await api.progress(fresh: true)
        resumeMs = rows.flatMap { ProgressRules.resumeMs(of: ProgressRules.movieRow(in: $0, movie: item.id)) }
        isProgressKnown = true
    }

    /// The file is always looked up: on some portals every item of a list looks playable, and its
    /// id plays nothing. An item that cannot be found again is the file itself when it says so.
    @discardableResult
    private func loadFile() async -> ApiError? {
        if isLibraryFile {
            file = item
            return nil
        }
        do {
            let found = try await api.movieFile(id: item.id, category: category)
            file = found
            item = item.filled(from: found)
            return nil
        } catch {
            if item.cmd != nil {
                file = item
                return nil
            }
            return error.asApiError
        }
    }

    func play(fromStart: Bool) {
        playsAtOnce = false
        guard !isStarting else { return }
        isStarting = true
        error = nil
        Task {
            defer { isStarting = false }
            if file == nil, let problem = await loadFile() {
                error = problem.panelMessage
                return
            }
            guard let file, !file.id.isEmpty else {
                error = Copy.Player.noFile
                return
            }
            onPlay?(.movie(.init(item: item, file: file, category: category)), fromStart ? 0 : resumeMs)
        }
    }
}
