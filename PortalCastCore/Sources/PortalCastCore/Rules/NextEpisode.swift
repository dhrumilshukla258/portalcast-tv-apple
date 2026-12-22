import Foundation

/// The episode a show goes on with once one is finished: the next one not watched yet, in its season,
/// else in the seasons after it; Specials never follow a season (Android: playback/NextEpisode.kt).
enum NextEpisode: Equatable, Sendable {
    case found(MediaItem, season: String)
    /// That was the last one.
    case none
    /// It cannot be told: a list did not load, the episode is not in its season's list, or finding
    /// out takes more than `maxRequests` lists.
    case unknown

    /// How many later seasons are looked through for an unwatched episode.
    private static let maxSeasonsAhead = 5
    static let maxRequests = 20

    /// Lists are read a page at a time, only as far as needed. `title` finds the finished episode when
    /// its row only names a file; `loaded` are the season's episodes at hand, perhaps only some; the
    /// closures answer nil when a list did not load.
    static func find(
        after episode: String, title: String?, season: String, loaded: [MediaItem], isWatched: @Sendable (String) -> Bool,
        seasons: @Sendable () async -> [MediaItem]?, page: @Sendable (_ season: String, _ page: Int) async -> Paged<MediaItem>?
    ) async -> NextEpisode {
        if let id = id(of: episode, title: title, in: loaded), let next = firstUnwatched(loaded, after: id, isWatched) {
            return .found(next, season: season)
        }
        if season.isBlank { return .unknown }
        var left = maxRequests

        /// The season's first unwatched episode, or `none`. `isAfter`: after the finished one.
        func search(_ season: String, isAfter: Bool) async -> NextEpisode {
            var all: [MediaItem] = []
            var seen: Set<String> = []
            var n = 1
            while left > 0 {
                left -= 1
                guard let got = await page(season, n) else { return .unknown }
                n += 1
                let fresh = got.data.filter { seen.insert($0.id).inserted }
                all += fresh
                let total = got.totalItems ?? 0
                let isWhole = fresh.isEmpty || (total > 0 && all.count >= total)
                let finished = isAfter ? id(of: episode, title: title, in: all) : nil
                if isAfter, finished == nil {
                    if isWhole { return .unknown }
                    continue
                }
                let next = firstUnwatched(all, after: finished, isWatched)
                if let next, isAfter || isWhole || beginsAtFirst(all) { return .found(next, season: season) }
                // Newest first, everything after the finished one was listed before it.
                if next == nil, isWhole || (isAfter && isNewestFirst(all)) { return .none }
            }
            return .unknown
        }

        let following = await search(season, isAfter: true)
        if following != .none { return following }
        if left <= 0 { return .unknown }
        left -= 1
        guard let list = await seasons() else { return .unknown }
        let numbered = list.enumerated().map { (season: $1, number: EpisodeInfo.seasonNumber(of: $1, at: $0), index: $0) }
        let current = SeasonIds.find(season, in: list)
        guard let from = numbered.first(where: { $0.season.id == current?.id && current != nil })?.number else { return .unknown }
        let later = numbered.filter { $0.number > from }.sorted { ($0.number, $0.index) < ($1.number, $1.index) }
        for next in later.prefix(maxSeasonsAhead) {
            let first = await search(next.season.id, isAfter: false)
            if first != .none { return first }
        }
        return .none
    }

    private static func firstUnwatched(_ episodes: [MediaItem], after id: String?, _ isWatched: (String) -> Bool) -> MediaItem? {
        let ordered = EpisodeInfo.sorted(episodes: episodes)
        guard let id else { return ordered.first { !isWatched($0.id) } }
        guard let at = ordered.firstIndex(where: { $0.id == id }) else { return nil }
        return ordered[(at + 1)...].first { !isWatched($0.id) }
    }

    private static func isNewestFirst(_ list: [MediaItem]) -> Bool {
        guard list.count > 1, let first = list.first, let last = list.last else { return false }
        return EpisodeInfo.number(of: first, at: 0) > EpisodeInfo.number(of: last, at: list.count - 1)
    }

    /// The list holds the season's beginning: episode 1, and what follows it.
    private static func beginsAtFirst(_ list: [MediaItem]) -> Bool {
        guard !isNewestFirst(list), let first = EpisodeInfo.sorted(episodes: list).first else { return false }
        return EpisodeInfo.number(of: first, at: 0) == 1
    }

    /// The finished episode's id in a list: its own, else by its title.
    private static func id(of episode: String, title: String?, in list: [MediaItem]) -> String? {
        if list.contains(where: { $0.id == episode }) { return episode }
        guard let title = title?.trimmed.nonBlank else { return nil }
        let same = list.filter { $0.displayTitle.trimmed.equalsIgnoringCase(title) }
        return same.count == 1 ? same[0].id : nil
    }
}
