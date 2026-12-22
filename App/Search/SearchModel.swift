import Foundation
import PortalCastCore

/// One query over all movies and series, people and channels (Android: ui/search/SearchViewModel.kt).
@MainActor
final class SearchModel {
    enum Filter: String, CaseIterable {
        case all, movies, series, people, live

        var title: String {
            switch self {
            case .all: return "All"
            case .movies: return HomeTab.movies.title
            case .series: return HomeTab.series.title
            case .people: return Copy.Home.cast
            case .live: return HomeTab.live.title
            }
        }
    }

    /// The titles of one kind, page by page.
    struct Section: Equatable {
        var groups: [SearchRules.Group] = []
        var loaded = 0
        var total = 0
        var nextPage = 2
        var isLoadingMore = false

        var hasMore: Bool { loaded < total }

        init() {}

        init(_ page: Paged<MediaItem>) {
            groups = SearchRules.grouped(page.data)
            loaded = page.data.count
            total = page.totalItems ?? page.data.count
        }
    }

    struct State: Equatable {
        var query = ""
        var filter = Filter.all
        var isLoading = false
        /// What the results are for; nil before there are any.
        var searched: String?
        var movies = Section()
        var series = Section()
        var channels: [Channel] = []
        var people: [PersonHit] = []
        /// The person the query clearly names, with their best-known titles.
        var featured: FeaturedPerson?
        var guideVersion = 0
        var error: String?
        var recent: [String] = []
        /// The versions of a result, to pick one of.
        var versions: [MediaItem]?

        var isEmpty: Bool { movies.groups.isEmpty && series.groups.isEmpty && channels.isEmpty && people.isEmpty }

        /// "Movies (12+)".
        func label(of filter: Filter) -> String {
            guard searched != nil else { return filter.title }
            func count(_ n: Int, _ hasMore: Bool = false) -> String { "\(filter.title) (\(n)\(hasMore ? "+" : ""))" }
            switch filter {
            case .all: return filter.title
            case .movies: return count(movies.groups.count, movies.hasMore)
            case .series: return count(series.groups.count, series.hasMore)
            case .people: return count(people.count)
            case .live: return count(channels.count)
            }
        }

        /// People lead when the query names someone, or when no title matched.
        var isPeopleFirst: Bool { featured != nil || (movies.groups.isEmpty && series.groups.isEmpty) }
    }

    private static let filterKey = "search.filter"

    private(set) var state = State() {
        didSet { if state != oldValue { onChange?() } }
    }
    private(set) var guide = Guide()
    var onChange: (() -> Void)?
    /// A title is ready for its page.
    var onOpen: ((MediaItem) -> Void)?
    /// For the titles of a person, which are catalog cards.
    let opener: TitleOpener

    private let api: PortalApi
    private let defaults: UserDefaults
    /// Between the last letter and the search; the tests do not wait.
    private let pause: Duration
    private var searching: Task<Void, Never>?

    init(api: PortalApi, defaults: UserDefaults, pause: Duration = SearchRules.typingPause) {
        self.api = api
        self.defaults = defaults
        self.pause = pause
        opener = TitleOpener(api: api)
        state.filter = defaults.string(forKey: Self.filterKey).flatMap(Filter.init(rawValue:)) ?? .all
        Task {
            guard let own = try? await api.preferences().recentSearches else { return }
            state.recent = SearchRules.cleaned(state.recent + own)
        }
    }

    // MARK: Asking

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// While typing: searched once it rests.
    func set(query: String) {
        guard query != state.query else { return }
        state.query = query
        searching?.cancel()
        let term = Self.trimmed(query)
        guard term.count >= SearchRules.minLetters else {
            var empty = State(query: query, filter: state.filter)
            empty.recent = state.recent
            state = empty
            return
        }
        searching = Task {
            try? await Task.sleep(for: pause)
            if !Task.isCancelled { await run(term) }
        }
    }

    /// The keyboard's Search, or a recent one: at once, and it is remembered.
    func submit(_ query: String? = nil) {
        if let query { state.query = query }
        searching?.cancel()
        let term = Self.trimmed(state.query)
        guard term.count >= SearchRules.minLetters else { return }
        searching = Task { await run(term) }
        remember()
    }

    /// `remembers`: for the next visit too; not when Sports sends the viewer here.
    func set(filter: Filter, remembers: Bool = true) {
        state.filter = filter
        if remembers { defaults.set(filter.rawValue, forKey: Self.filterKey) }
    }

    private func run(_ query: String) async {
        state.isLoading = true
        state.error = nil
        async let movies = Self.result { [api] in try await api.search(query, in: .movies, page: 1) }
        async let series = Self.result { [api] in try await api.search(query, in: .series, page: 1) }
        async let people = Self.result { [api] in try await api.searchPeople(query) }
        async let channels = Self.result { [api] in SearchRules.channels(try await api.channels(), matching: query) }
        let (m, s, p, c) = (await movies, await series, await people, await channels)
        // Another one took its place.
        guard !Task.isCancelled else { return }
        var next = state
        next.isLoading = false
        next.searched = query
        next.movies = (try? m.get()).map(Section.init) ?? Section()
        next.series = (try? s.get()).map(Section.init) ?? Section()
        next.channels = (try? c.get()) ?? []
        let found = try? p.get()
        next.people = found?.people ?? []
        next.featured = found?.featured.flatMap { $0.credits.isEmpty ? nil : $0 }
        if case .failure(let error) = m, case .failure = s, case .failure = p { next.error = error.panelMessage }
        state = next
        if !next.channels.isEmpty, guide.isEmpty, let read = try? await api.guide() {
            guide = read
            state.guideVersion += 1
        }
    }

    private static func result<T: Sendable>(_ ask: @Sendable () async throws -> T) async -> Result<T, ApiError> {
        do { return .success(try await ask()) } catch { return .failure(error.asApiError) }
    }

    /// The end of a kind's titles came near.
    func loadMore(series isSeries: Bool) {
        let path: WritableKeyPath<State, Section> & Sendable = isSeries ? \.series : \.movies
        let section = state[keyPath: path]
        guard let query = state.searched, section.hasMore, !section.isLoadingMore else { return }
        state[keyPath: path].isLoadingMore = true
        Task {
            let page = try? await api.search(query, in: isSeries ? .series : .movies, page: section.nextPage)
            guard state.searched == query else { return }
            var next = state[keyPath: path]
            next.isLoadingMore = false
            if let page {
                next.groups = SearchRules.grouped(page.data, into: next.groups)
                next.loaded += page.data.count
                next.total = page.data.isEmpty ? next.loaded : page.totalItems ?? next.total
                next.nextPage += 1
            }
            state[keyPath: path] = next
        }
    }

    // MARK: Opening

    /// One version opens at once; of several the viewer picks one.
    func open(_ group: SearchRules.Group) {
        remember()
        if group.versions.count == 1 { onOpen?(group.versions[0]) } else { state.versions = group.versions.map { Self.labelled($0, title: group.title) } }
    }

    /// As Home's picker shows them: under the clean title, told apart by the server's short label or by
    /// what their own name says.
    private static func labelled(_ item: MediaItem, title: String) -> MediaItem {
        var item = item
        let own = item.versionLabel ?? ""
        item.variantLabel = own.isEmpty ? item.displayTitle : own
        item.title = title
        item.name = title
        return item
    }

    /// The version as it was found opens, not as the picker showed it.
    func pick(_ version: MediaItem) {
        state.versions = nil
        let found = (state.movies.groups + state.series.groups).flatMap(\.versions).first { $0.id == version.id }
        onOpen?(found ?? version)
    }

    func dismissVersions() { state.versions = nil }

    func open(credit item: MediaItem) {
        remember()
        opener.open(item)
    }

    /// Channel up and down go through the results.
    func play(_ channel: Channel) -> PlaybackSession {
        remember()
        Task { await api.remember(channel: channel.id, group: channel.groupId) }
        return .live(channel, list: state.channels)
    }

    /// Something of the results was used, or Search was pressed: the query is one to offer again.
    func remember() {
        let term = Self.trimmed(state.query)
        guard term.count >= SearchRules.minLetters else { return }
        let next = SearchRules.recent(state.recent, adding: term)
        guard next != state.recent else { return }
        state.recent = next
        Task {
            // With the account's own: they may not have been read when this page opened.
            let all = try? await api.changePreferences { own in
                var change = Preferences()
                change.recentSearches = SearchRules.cleaned(next + (own.recentSearches ?? []))
                return change
            }
            if let saved = all?.recentSearches { state.recent = SearchRules.cleaned(saved) }
        }
    }
}
