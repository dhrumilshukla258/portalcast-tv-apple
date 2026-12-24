import Foundation

public enum HomeTab: String, CaseIterable, Sendable {
    case search, discover, live, movies, series, sports, people, mylist

    public var title: String {
        switch self {
        case .search: return "Search"
        case .discover: return "Home"
        case .live: return "Live TV"
        case .movies: return "Movies"
        case .series: return "Series"
        case .sports: return "Sports"
        case .people: return Copy.Home.cast
        case .mylist: return "My List"
        }
    }

    /// The tabs across the top, left to right; Settings follows them.
    public static let top: [HomeTab] = [.discover, .live, .sports, .search, .mylist]
    /// The chips of Home.
    public static let sections: [HomeTab] = [.movies, .series]

    /// The top tab a screen belongs to.
    public var topTab: HomeTab {
        switch self {
        case .movies, .series, .people: return .discover
        default: return self
        }
    }

    /// Where a chip leads. Movies and Series are two switches over Home, which shows both: one
    /// narrows to it, the next press on either brings both back.
    public func section(pressing chip: HomeTab) -> HomeTab {
        if chip == .people { return self == .people ? .discover : .people }
        return self == .movies || self == .series ? .discover : chip
    }

    public func isOn(_ chip: HomeTab) -> Bool { chip == self || (self == .discover && chip != .people) }
}

public struct HomeRow: Equatable, Sendable, Identifiable {
    public enum Kind: Sendable { case recommended, whatsNew, genre }

    public let id: String
    public let kind: Kind
    public let title: String
    public var genre: String?
    public var items: [MediaItem] = []
    /// The last page loaded; 0 is none yet.
    public var page = 0
    public var hasMore = false
    public var isRequested = false
    public var isLoadingMore = false
    public var hasFailed = false

    public var isLoaded: Bool { page > 0 }

    /// A genre row not loaded yet keeps its place, so that it is asked for when it comes near.
    public var isVisible: Bool {
        if hasFailed { return false }
        return (kind == .genre && !isLoaded) || !items.isEmpty
    }
}

/// A Continue Watching card and the item its page opens with.
public struct ContinueEntry: Equatable, Hashable, Sendable, Identifiable {
    /// The progress row it stands for.
    public let id: String
    public let title: String
    /// "S1·Pilot · 23 min left".
    public let detail: String?
    public let progressPercent: Int
    public let isSeries: Bool
    public let target: MediaItem
    /// The title's backdrop, for the wide card.
    public let widePath: String?
}

/// What Home shows and in which order (Android: ui/discover/DiscoverViewModel.kt).
public enum HomeRules {
    /// "S1·Pilot · 23 min left" as the episode and the time left; anything else as it is.
    public static func detailLines(_ detail: String) -> [String] {
        guard detail.hasSuffix(" left"), let at = detail.range(of: " · ", options: .backwards) else { return [detail] }
        return [String(detail[..<at.lowerBound]), String(detail[at.upperBound...])]
    }

    public static let maxGenreRows = 10
    /// Rows fetched at one time.
    public static let maxRowFetches = 2
    /// The next page is asked for this many cards before the end.
    public static let pageAhead = 8
    /// A shorter row shows everything already and has no "See all".
    public static let seeAllFrom = 8
    /// The Cast row comes after this many rows, and has this many faces; fewer than `castMin`
    /// people is no row.
    public static let castAfterRows = 2
    public static let castShown = 20
    public static let castMin = 4
    /// Posters of the next row fetched ahead.
    public static let postersAhead = 8

    /// The server's rows, or one of recommendations from an older server, then What's new, then
    /// the genres. A title shows once: each row keeps what no row above it has.
    public static func rows(
        home: HomeAnswer?, recommendations: Recommendations?, whatsNew: BrowsePage?, facets: DiscoverFacets?
    ) -> [HomeRow] {
        var shown: Set<String> = []
        func unique(_ items: [MediaItem]) -> [MediaItem] { items.filter { shown.insert(key(of: $0)).inserted } }
        func row(_ id: String, _ kind: HomeRow.Kind, _ title: String, _ items: [MediaItem]) -> HomeRow {
            HomeRow(id: id, kind: kind, title: title, items: unique(items), page: 1, isRequested: true)
        }
        var rows = (home?.rows ?? []).map { row("home:\($0.key)", .recommended, $0.title, $0.data) }
        if let recommendations {
            let title = recommendations.basedOnTitle?.nonBlank.map(Copy.Home.becauseYouWatched) ?? Copy.Home.recommended
            rows.append(row("recommended", .recommended, title, recommendations.data))
        }
        if let whatsNew, !whatsNew.data.isEmpty {
            var new = row("whats_new", .whatsNew, Copy.Home.whatsNew, whatsNew.data)
            new.hasMore = whatsNew.hasMore(after: whatsNew.data.count)
            rows.append(new)
        }
        if let facets {
            rows += genres(in: facets, preferred: home?.genreOrder ?? []).map {
                HomeRow(id: "genre:\($0)", kind: .genre, title: $0, genre: $0)
            }
        }
        return rows
    }

    /// The viewer's genres first, then the biggest.
    public static func genres(in facets: DiscoverFacets, preferred: [String] = []) -> [String] {
        let bySize = facets.genres.filter { !$0.value.isBlank && !$0.value.equalsIgnoringCase("Uncategorized") }
            .enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.map { $0.element.value }
        let known = Set(bySize)
        var seen: Set<String> = []
        return Array((preferred.filter(known.contains) + bySize).filter { seen.insert($0).inserted }.prefix(maxGenreRows))
    }

    /// One key per title.
    public static func key(of item: MediaItem) -> String { item.contentId ?? item.id }

    /// `items` without what another row or Continue Watching shows.
    public static func unique(_ items: [MediaItem], for row: String, in rows: [HomeRow], watching: [ContinueEntry]) -> [MediaItem] {
        var shown = Set(watching.map { key(of: $0.target) })
        for other in rows where other.id != row { shown.formUnion(other.items.map(key(of:))) }
        return items.filter { !shown.contains(key(of: $0)) }
    }

    /// One card per title; `type` narrows to movies or series.
    public static func continueEntries(from records: [ProgressRecord], type: String?) -> [ContinueEntry] {
        var seen: Set<String> = []
        return records.compactMap(continueEntry)
            .filter { type == nil || $0.isSeries == (type == "series") }
            .filter { seen.insert(($0.isSeries ? "s:" : "m:") + $0.target.id).inserted }
    }

    static func continueEntry(from record: ProgressRecord) -> ContinueEntry? {
        let meta = record.meta
        let isSeries = meta.type == "series" || meta.isSeries == 1
        guard let title = meta.title?.nonBlank ?? meta.name else { return nil }
        // The title's own id when known: on some portals mediaId is a file's, which opens nothing.
        let prefix = isSeries ? "series_" : "movie_"
        let own = meta.catalogId.flatMap { $0.hasPrefix(prefix) ? $0.removingPrefix(prefix).nonBlank : nil }
        let id = own ?? meta.mediaId?.nonBlank ?? record.mediaId

        var target = MediaItem(id: id, name: title)
        target.type = isSeries ? "series" : "movie"
        target.categoryId = meta.categoryId
        target.title = title
        target.screenshotUri = meta.screenshotUri
        target.catalogId = meta.catalogId
        target.isSeries = isSeries ? true : nil
        target.seriesId = isSeries ? id : nil

        var parts: [String] = []
        if isSeries {
            let episode = [meta.seriesNumber.map { "S\($0)" }, meta.episodeTitle?.nonBlank].compactMap { $0 }
            if !episode.isEmpty { parts.append(episode.joined(separator: "·")) }
        }
        if let left = meta.duration.flatMap({ Formatting.timeLeft(seconds: $0 - (meta.currentTime ?? record.progress)) }) {
            parts.append(left)
        }
        return ContinueEntry(
            id: record.mediaId, title: title, detail: parts.isEmpty ? nil : parts.joined(separator: " · "),
            progressPercent: min(max(meta.progressPercent ?? 0, 0), 100), isSeries: isSeries, target: target,
            widePath: record.backdropPath?.nonBlank
        )
    }

    public static func message(for error: ApiError) -> String {
        error == .coldCache ? Copy.Errors.coldCacheHome : error.userMessage
    }
}
