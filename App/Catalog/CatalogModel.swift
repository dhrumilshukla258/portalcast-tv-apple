import PortalCastCore

/// Categories, and the titles of the picked one, 14 at a time (Android: ui/movies/CatalogViewModel.kt).
@MainActor
final class CatalogModel {
    struct State: Equatable {
        var isLoadingGroups = true
        var groupsError: String?
        var groups: [ChannelGroup] = []
        var category: String
        var sort = CatalogSort.latest
        var list = PagedItems()
        var isLoading = false
        var error: String?

        var group: ChannelGroup? { groups.first { $0.id == category } }
    }

    /// This many before the end the next page is asked for.
    static let ahead = 8

    let place: CatalogPlace
    private(set) var state: State {
        didSet { if state != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?

    private let api: PortalApi
    /// A page of the last category or order that comes late is dropped.
    private var generation = 0

    init(api: PortalApi, place: CatalogPlace) {
        self.api = api
        self.place = place
        state = State(category: place.firstCategory)
        loadGroups()
    }

    private func loadGroups() {
        state.isLoadingGroups = true
        state.groupsError = nil
        Task {
            do {
                let groups = place.shown(try await api.categories(of: place.shelf))
                var next = state
                next.isLoadingGroups = false
                next.groups = groups
                if !groups.contains(where: { $0.id == next.category }) { next.category = place.firstCategory }
                state = next
                startList()
            } catch {
                state.isLoadingGroups = false
                state.groupsError = error.asApiError.panelMessage
            }
        }
    }

    func select(_ category: String) {
        guard category != state.category else { return }
        state.category = category
        startList()
    }

    func toggleSort() {
        state.sort = state.sort.toggled
        startList()
    }

    func retry() {
        if state.groupsError != nil { loadGroups() } else { loadMore() }
    }

    func loadMore() {
        guard !state.isLoading, !state.list.isAtEnd, !state.isLoadingGroups, state.groupsError == nil else { return }
        let (current, asked) = (generation, state)
        state.isLoading = true
        state.error = nil
        Task {
            do {
                let page = try await api.titles(in: asked.category, of: place.shelf, page: asked.list.nextPage, sort: asked.sort)
                guard current == generation else { return }
                var next = state
                next.isLoading = false
                next.list.append(page)
                state = next
            } catch {
                guard current == generation else { return }
                state.isLoading = false
                state.error = error.asApiError.panelMessage
            }
        }
    }

    private func startList() {
        generation += 1
        var next = state
        next.list = PagedItems()
        next.isLoading = false
        next.error = nil
        state = next
        loadMore()
    }
}
