import Observation
import PortalCastCore

/// What a movie's and a series' page load beside the title itself: details, My List, More Like
/// This (Android: ui/discover/TitleExtras.kt).
@MainActor
@Observable
final class TitleExtras {
    private(set) var details: TitleDetails?
    private(set) var similar: [MediaItem] = []
    /// nil until it is known, and on a server without My List: no button then.
    private(set) var isInList: Bool?
    private(set) var error: String?
    private(set) var opening = TitleOpener.State()

    @ObservationIgnored let opener: TitleOpener
    /// For the version picker, which the page's controller presents.
    @ObservationIgnored var onOpening: (() -> Void)?
    @ObservationIgnored private let api: PortalApi
    @ObservationIgnored private let item: MediaItem
    @ObservationIgnored private let kind: String
    @ObservationIgnored private var isSavingList = false

    /// `kind`: "movie" or "series".
    init(item: MediaItem, kind: String, api: PortalApi) {
        self.item = item
        self.kind = kind
        self.api = api
        opener = TitleOpener(api: api)
        opener.onChange = { [weak self] in
            guard let self else { return }
            self.opening = self.opener.state
            self.onOpening?()
        }
    }

    private var id: String { item.contentId ?? "\(kind)_\(item.rawId)" }

    func load() {
        let id = id
        Task { details = try? await api.details(of: item, kind: kind) }
        Task { if let ids = try? await api.listIds() { isInList = ids.contains(id) } }
        Task { similar = ((try? await api.similar(to: id)) ?? []).filter { $0.id != id } }
    }

    /// Changes at once, and back when the server says no.
    func toggleList() {
        guard let was = isInList, !isSavingList else { return }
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
