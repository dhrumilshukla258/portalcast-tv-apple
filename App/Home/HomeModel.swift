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

        var visibleRows: [HomeRow] { rows.filter(\.isVisible) }
        var isEmpty: Bool { watching.isEmpty && visibleRows.isEmpty }
    }

    let type: String?
    private(set) var state = State() {
        didSet { if state != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?
    let opener: TitleOpener

    private let api: PortalApi
    private var isStarted = false
    private var generation = 0
    private var rowFetches = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(api: PortalApi, type: String?) {
        self.api = api
        self.type = type
        opener = TitleOpener(api: api)
    }

    /// Watched, not interested, My List: the rows are others then.
    func titlesChanged() { if isStarted { reload() } }

    /// On screen: everything the first time, later only what was watched since.
    func appear() {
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
        state.isLoading = true
        state.error = nil
        state.hint = nil
        state.rows = []
        Task { await loadWatching() }
        Task { await loadPeople() }
        Task { await loadRows(current) }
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
        if case .failure(let error) = first, case .failure = whatsNew, case .failure = facets {
            next.error = HomeRules.message(for: error)
        } else if !rows.contains(where: { $0.kind == .genre || !$0.items.isEmpty }) {
            next.hint = Copy.Home.nothingYet
        }
        state = next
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
        state.watching = HomeRules.continueEntries(from: ShowProgress.continueRows(records), type: type)
    }

    private func loadPeople() async {
        if let hidden = try? await api.hiddenIds() { state.hidden = hidden }
        guard let page = try? await api.people(kind: type) else { return }
        var seen: Set<Int> = []
        state.people = Array(page.data.filter { seen.insert($0.id).inserted }.prefix(HomeRules.castShown))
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
