import Observation
import PortalCastCore

/// A movie's page (Android: ui/movies/MovieDetailViewModel.kt, ui/discover/TitleExtras.kt).
@MainActor
@Observable
final class MovieModel {
    private(set) var item: MediaItem
    private(set) var details: TitleDetails?
    private(set) var similar: [MediaItem] = []
    /// nil until it is known, and on a server without My List: no button then.
    private(set) var isInList: Bool?
    private(set) var isProgressKnown = false
    private(set) var resumeMs: Int64?
    private(set) var isStarting = false
    private(set) var error: String?
    private(set) var opening = TitleOpener.State()

    @ObservationIgnored let opener: TitleOpener
    /// The player opens: from `resumeMs`, 0 is the beginning.
    @ObservationIgnored var onPlay: ((PlaybackSession, Int64?) -> Void)?
    /// For the version picker, which the page's controller presents.
    @ObservationIgnored var onOpening: (() -> Void)?
    @ObservationIgnored private let api: PortalApi
    @ObservationIgnored private var file: MediaItem?
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var isSavingList = false

    init(item: MediaItem, api: PortalApi) {
        self.item = item
        self.api = api
        opener = TitleOpener(api: api)
        opener.onChange = { [weak self] in
            guard let self else { return }
            self.opening = self.opener.state
            self.onOpening?()
        }
    }

    private var category: String? {
        guard let c = item.categoryId, !c.isEmpty, c != ChannelGroup.allId else { return nil }
        return c
    }

    /// A file of the server's own library is what plays already: opening its card found it.
    private var isLibraryFile: Bool { item.id.hasPrefix("LF") && Int(item.id.dropFirst(2)) != nil }

    /// On screen: everything once; the place again each time, as it moved on while playing.
    func appear() {
        Task { await loadProgress() }
        guard !isLoaded else { return }
        isLoaded = true
        Task { await loadFile() }
        Task { details = try? await api.details(of: item, kind: "movie") }
        guard let id = item.contentId else { return }
        Task { if let ids = try? await api.listIds() { isInList = ids.contains(id) } }
        Task { similar = ((try? await api.similar(to: id)) ?? []).filter { $0.id != id } }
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

    /// Changes at once, and back when the server says no.
    func toggleList() {
        guard let was = isInList, !isSavingList, let id = item.contentId else { return }
        isSavingList = true
        isInList = !was
        error = nil
        Task {
            defer { isSavingList = false }
            do {
                try await api.setInList(id, !was)
            } catch {
                isInList = was
                self.error = Copy.Title.listFailed
            }
        }
    }
}
