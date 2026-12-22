import PortalCastCore

/// What one of Home's pages (Home, Movies, Series) shows, and how it is loaded (Android:
/// ui/discover/DiscoverViewModel.kt).
@MainActor
final class HomeModel {
    struct State: Equatable {
        var isLoading = true
        var watching: [ContinueEntry] = []
        var rows: [HomeRow] = []
        var people: [PersonHit] = []
        /// Not interested: left out of every row.
        var hidden: Set<String> = []
        var error: String?
        var hint: String?
        var facets = DiscoverFacets()
        /// In place of the rows while filters are set.
        var filtered: Filtered?

        var visibleRows: [HomeRow] { rows.filter(\.isVisible) }
        var isEmpty: Bool { watching.isEmpty && visibleRows.isEmpty }
    }

    /// The titles that pass the filters, 40 a page.
    struct Filtered: Equatable {
        var filter: DiscoverFilter
        var items: [MediaItem] = []
        var page = 0
        var total = 0
        var hasMore = false
        var isLoading = true
        var isLoadingMore = false
        var error: String?
    }

    let type: String?
    private(set) var state = State() {
        didSet { if state != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?
    let opener: TitleOpener

    private let api: PortalApi
    private let homes: SavedAnswers?
    private let shared: SharedFilter
    /// The change of the shared filters that is shown here.
    private var sharedSeen = 0
    private var isStarted = false
    private var generation = 0
    private var rowFetches = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(api: PortalApi, type: String?, shared: SharedFilter? = nil, homes: SavedAnswers? = nil) {
        self.api = api
        self.homes = homes
        self.shared = shared ?? SharedFilter()
        self.type = type
        opener = TitleOpener(api: api)
    }

    /// Watched, not interested, My List: the rows are others then.
    func titlesChanged() { if isStarted { reload() } }

    /// On screen: everything the first time, later only what was watched since.
    func appear() {
        takeOverFilters()
        if isStarted {
            Task { await loadWatching() }
        } else {
            isStarted = true
            reload()
        }
    }

    func reload() {
        generation += 1
        let current = generation
        let isCold = state.rows.isEmpty
        state.isLoading = true
        state.error = nil
        state.hint = nil
        state.rows = []
        if isCold { Task { await showSaved(current) } }
        Task { await loadWatching() }
        Task { await loadPeople() }
        Task { await loadRows(current) }
    }

    /// The last Home, until the new one comes; never over rows that were faster.
    private func showSaved(_ current: Int) async {
        guard let saved = await homes?.read(type), current == generation else { return }
        var next = state
        if next.watching.isEmpty { next.watching = HomeRules.continueEntries(from: saved.watching, type: type) }
        if next.isLoading, next.rows.isEmpty {
            next.rows = HomeRules.rows(home: saved.home, recommendations: nil, whatsNew: saved.whatsNew, facets: nil)
        }
        state = next
    }

    private func loadRows(_ current: Int) async {
        let (api, type) = (api, type)
        async let homeAnswer = Self.result { try await api.home(type: type) }
        async let newest = Self.result { try await api.browse(DiscoverFilter(type: type), page: 1) }
        async let choices = Self.result { try await api.facets(type: type) }
        let home = await homeAnswer
        var first = home.map { _ in () }
        var recommendations: Recommendations?
        if case .failure = home {
            let answer = await Self.result { try await api.recommendations(type: type) }
            recommendations = try? answer.get()
            first = answer.map { _ in () }
        }
        let (whatsNew, facets) = (await newest, await choices)
        guard current == generation else { return }

        let rows = HomeRules.rows(
            home: try? home.get(), recommendations: recommendations, whatsNew: try? whatsNew.get(), facets: try? facets.get()
        )
        var next = state
        next.isLoading = false
        next.rows = rows
        if let facets = try? facets.get() { next.facets = facets }
        if case .failure(let error) = first, case .failure = whatsNew, case .failure = facets {
            next.error = HomeRules.message(for: error)
        } else if !rows.contains(where: { $0.kind == .genre || !$0.items.isEmpty }) {
            next.hint = Copy.Home.nothingYet
        }
        state = next
        let (newHome, new) = (try? home.get(), try? whatsNew.get())
        guard newHome != nil || new != nil else { return }
        await homes?.change(type) {
            $0.home = newHome
            $0.whatsNew = new
        }
    }

    private static func result<T: Sendable>(_ call: @Sendable () async throws -> T) async -> Result<T, ApiError> {
        do {
            return .success(try await call())
        } catch {
            return .failure(error.asApiError)
        }
    }

    /// A failure keeps what is shown.
    private func loadWatching() async {
        guard let records = try? await api.progress() else { return }
        let watching = ShowProgress.continueRows(records)
        state.watching = HomeRules.continueEntries(from: watching, type: type)
        await homes?.change(type) { $0.watching = watching }
    }

    private func loadPeople() async {
        if let hidden = try? await api.hiddenIds() { state.hidden = hidden }
        guard let page = try? await api.people(kind: type) else { return }
        var seen: Set<Int> = []
        state.people = Array(page.data.filter { seen.insert($0.id).inserted }.prefix(HomeRules.castShown))
    }

    // MARK: Filters

    /// Picked here, and kept for the other pages.
    func apply(_ filter: DiscoverFilter) {
        var filter = filter
        filter.type = type
        let isEmpty = filter.activeCount == 0
        shared.set(isEmpty ? nil : filter)
        sharedSeen = shared.version
        if isEmpty { state.filtered = nil } else { show(filter) }
    }

    func clearFilters() { apply(DiscoverFilter()) }

    private func takeOverFilters() {
        guard sharedSeen != shared.version else { return }
        sharedSeen = shared.version
        guard let filter = shared.filter?.carried(to: type), filter.activeCount > 0 else {
            state.filtered = nil
            return
        }
        if filter != state.filtered?.filter { show(filter) }
    }

    private func show(_ filter: DiscoverFilter) {
        state.filtered = Filtered(filter: filter)
        Task {
            let answer = await Self.result { [api] in try await api.browse(filter, page: 1) }
            guard var shown = state.filtered, shown.filter == filter, shown.isLoading else { return }
            shown.isLoading = false
            switch answer {
            case .success(let page):
                shown.items = Self.unique(page.data)
                shown.page = 1
                shown.total = page.totalItems ?? page.data.count
                shown.hasMore = page.hasMore(after: page.data.count)
            case .failure(let error): shown.error = HomeRules.message(for: error)
            }
            state.filtered = shown
        }
    }

    func filteredNearsItsEnd() {
        guard let asked = state.filtered, !asked.isLoading, !asked.isLoadingMore, asked.hasMore else { return }
        state.filtered?.isLoadingMore = true
        Task {
            let page = try? await api.browse(asked.filter, page: asked.page + 1)
            guard var shown = state.filtered, shown.filter == asked.filter, shown.page == asked.page, shown.isLoadingMore else { return }
            shown.isLoadingMore = false
            shown.hasMore = false
            if let page {
                shown.items = Self.unique(shown.items + page.data)
                shown.page += 1
                shown.hasMore = !page.data.isEmpty && page.hasMore(after: shown.items.count)
            }
            state.filtered = shown
        }
    }

    private static func unique(_ items: [MediaItem]) -> [MediaItem] {
        var seen: Set<String> = []
        return items.filter { seen.insert($0.id).inserted }
    }

    // MARK: Rows

    /// A genre row came near: its first page, once.
    func rowCameNear(_ id: String) {
        guard let row = state.rows.first(where: { $0.id == id }), row.kind == .genre, !row.isRequested else { return }
        change(id) { $0.isRequested = true }
        load(row, page: 1)
    }

    /// The end of a row came near: its next page.
    func rowNearsItsEnd(_ id: String) {
        guard let row = state.rows.first(where: { $0.id == id }), row.kind != .recommended, row.isLoaded, row.hasMore,
              !row.isLoadingMore else { return }
        change(id) { $0.isLoadingMore = true }
        load(row, page: row.page + 1)
    }

    private func load(_ row: HomeRow, page: Int) {
        let current = generation
        let filter = DiscoverFilter(type: type, genres: row.genre.map { [$0] } ?? [])
        Task {
            await takeTurn()
            let answer = try? await api.browse(filter, page: page)
            endTurn()
            guard current == generation else { return }
            guard let answer else {
                change(row.id) {
                    $0.isLoadingMore = false
                    $0.hasMore = false
                    // A first page that does not come hides the row.
                    if page == 1 { $0.hasFailed = true }
                }
                return
            }
            let new = HomeRules.unique(answer.data, for: row.id, in: state.rows, watching: state.watching)
            change(row.id) {
                var ids = Set($0.items.map(\.id))
                $0.items += new.filter { ids.insert($0.id).inserted }
                $0.page = page
                $0.isLoadingMore = false
                $0.hasMore = !answer.data.isEmpty && answer.hasMore(after: page * answer.data.count)
            }
        }
    }

    private func change(_ id: String, _ edit: (inout HomeRow) -> Void) {
        guard let i = state.rows.firstIndex(where: { $0.id == id }) else { return }
        var row = state.rows[i]
        edit(&row)
        state.rows[i] = row
    }

    /// At most two rows are fetched at a time.
    private func takeTurn() async {
        if rowFetches < HomeRules.maxRowFetches {
            rowFetches += 1
        } else {
            await withCheckedContinuation { waiting.append($0) }
        }
    }

    private func endTurn() {
        if waiting.isEmpty { rowFetches -= 1 } else { waiting.removeFirst().resume() }
    }
}
