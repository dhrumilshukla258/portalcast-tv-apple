import Foundation

/// Episode and season numbers and titles, read out of the names portals send ("Episode 13.
/// Friends and Family", newest first) (Android: ui/series/EpisodeInfo.kt; web: episodeInfo.ts).
public enum EpisodeInfo {
    private static let sxxeyy = Pattern(#"\bS\d{1,2}\s*E(\d{1,4})\b"#, ignoreCase: true)
    private static let leadingEpisode = Pattern(#"^\s*(?:episode|ep\.?|e)\s*(\d{1,4})\s*(?:[.:\-–—)]\s*)?"#, ignoreCase: true)
    private static let leadingNumber = Pattern(#"^\s*(\d{1,4})\s*[.:\-–—)]\s+"#)
    private static let seasonInName = Pattern(#"\bseason\s*(\d{1,3})\b"#, ignoreCase: true)
    private static let seasonShort = Pattern(#"\bS(\d{1,2})(?:E\d{1,3})?\b"#, ignoreCase: true)
    private static let seasonOnly = Pattern(#"^(?:season|s)\s*\d{1,3}$"#, ignoreCase: true)
    private static let isoDate = Pattern(#"^\s*((?:19|20)\d{2})-(\d{1,2})-(\d{1,2})\s*(?:[.:\-–—|]\s*)?"#)
    private static let dmyDate = Pattern(#"^\s*(\d{1,2})[-./](\d{1,2})[-./]((?:19|20)\d{2})\s*(?:[.:\-–—|]\s*)?"#)
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let monthWord =
        "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
    private static let mdyWords = Pattern(
        #"^\s*"# + monthWord + #"\.?\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+((?:19|20)\d{2})\s*(?:[.:\-–—|]\s*)?"#, ignoreCase: true
    )
    private static let dmyWords = Pattern(
        #"^\s*(\d{1,2})(?:st|nd|rd|th)?\s+"# + monthWord + #"\.?,?\s+((?:19|20)\d{2})\s*(?:[.:\-–—|]\s*)?"#, ignoreCase: true
    )
    private static let afterShow = Pattern(#"^\s*[-–—:|]\s*"#)
    private static let spaces = Pattern(#"\s+"#)

    /// "Kamali - October 19, 2026" is "October 19, 2026".
    private static func withoutShow(_ name: String, _ series: String?) -> String {
        guard let show = series?.trimmed, !show.isEmpty,
              let range = name.range(of: show, options: [.caseInsensitive, .anchored]) else { return name }
        let rest = String(name[range.upperBound...])
        return afterShow.isFound(in: rest) ? afterShow.replacingFirst(in: rest, with: "") : name
    }

    private static func afterNumber(_ name: String) -> String {
        var t = sxxeyy.replacingAll(in: name, with: " ")
        t = leadingEpisode.replacingFirst(in: t, with: "")
        return leadingNumber.replacingFirst(in: t, with: "").trimmed
    }

    /// "26 May 2026" when the name starts with a date.
    public static func airDate(of episode: MediaItem, series: String? = nil) -> String? {
        let rest = withoutShow(afterNumber(episode.displayTitle.trimmed), series)
        func month(_ word: String?) -> Int {
            guard let w = word?.lowercased(), let i = months.firstIndex(where: { w.hasPrefix($0.lowercased()) }) else { return 0 }
            return i + 1
        }
        func written(_ day: String?, _ month: Int, _ year: String?) -> String? {
            guard let day = day.flatMap({ Int($0) }), let year, (1...12).contains(month), (1...31).contains(day) else { return nil }
            return "\(day) \(months[month - 1]) \(year)"
        }
        if let m = mdyWords.first(in: rest)?.groups { return written(m[2], month(m[1]), m[3]) }
        if let m = dmyWords.first(in: rest)?.groups { return written(m[1], month(m[2]), m[3]) }
        if let m = isoDate.first(in: rest)?.groups { return written(m[3], Int(m[2] ?? "") ?? 0, m[1]) }
        if let m = dmyDate.first(in: rest)?.groups { return written(m[1], Int(m[2] ?? "") ?? 0, m[3]) }
        return nil
    }

    private static func numberInName(_ name: String) -> Int? {
        for pattern in [sxxeyy, leadingEpisode, leadingNumber] {
            if let n = pattern.first(in: name)?.groups[1].flatMap({ Int($0) }) { return n }
        }
        return nil
    }

    /// From the name, else `episode_num`, else the place in the list.
    public static func number(of episode: MediaItem, at index: Int) -> Int {
        if let n = numberInName(episode.displayTitle) { return n }
        if let n = episode.episodeNum, n > 0 { return n }
        return index + 1
    }

    public static func hasOwnNumber(_ episode: MediaItem) -> Bool {
        numberInName(episode.displayTitle) != nil || (episode.episodeNum ?? 0) > 0
    }

    /// The title without number, date and show; "Episode N" when nothing else is left.
    public static func title(of episode: MediaItem, at index: Int, series: String? = nil) -> String {
        var rest = withoutShow(afterNumber(episode.displayTitle.trimmed), series)
        for pattern in [isoDate, dmyDate, mdyWords, dmyWords, leadingEpisode, leadingNumber] {
            rest = pattern.replacingFirst(in: rest, with: "")
        }
        rest = spaces.replacingAll(in: rest, with: " ").trimmed
        rest = String(rest.drop { "-–—:.| ".contains($0) })
        let isShow = series.map { rest.equalsIgnoringCase($0.trimmed) } ?? false
        return rest.isEmpty || isShow || seasonOnly.isFound(in: rest) ? "Episode \(number(of: episode, at: index))" : rest
    }

    public static func sorted(episodes: [MediaItem]) -> [MediaItem] {
        sorted(episodes) { number(of: $0, at: $1) }
    }

    /// `season_number`, else `number`, else "Season 7" or "S07" in the name; nil when nothing says
    /// it, and movie-link's `series` is then left out. Never just a number in the name: "24" and
    /// "The 100" are shows.
    public static func realSeasonNumber(of season: MediaItem) -> Int? {
        if let n = season.seasonNumber, (0...999).contains(n) { return n }
        if let n = season.number, n > 0 { return n }
        for pattern in [seasonInName, seasonShort] {
            if let n = pattern.first(in: season.displayTitle)?.groups[1].flatMap({ Int($0) }) { return n }
        }
        return nil
    }

    /// The season's number, else its place in the list: to show and to sort by.
    public static func seasonNumber(of season: MediaItem, at index: Int) -> Int {
        realSeasonNumber(of: season) ?? index + 1
    }

    /// "Season 5"; season 0 is "Specials".
    public static func seasonLabel(of season: MediaItem, at index: Int) -> String {
        let n = seasonNumber(of: season, at: index)
        return n == 0 ? "Specials" : "Season \(n)"
    }

    public static func sorted(seasons: [MediaItem]) -> [MediaItem] {
        sorted(seasons) { seasonNumber(of: $0, at: $1) }
    }

    /// Ascending; equal numbers keep their order.
    private static func sorted(_ items: [MediaItem], by number: (MediaItem, Int) -> Int) -> [MediaItem] {
        items.enumerated().map { (item: $1, number: number($1, $0), index: $0) }
            .sorted { ($0.number, $0.index) < ($1.number, $1.index) }
            .map { $0.item }
    }
}

/// Whether a season of a list is the one a saved position names. A show listed one season at a
/// time is served as one, and its seasons' ids name the ones they come from
/// ("m:7:574273.7~515872.1") (Android: ui/series/SeasonIds.kt).
public enum SeasonIds {
    private static let merged = Pattern(#"^m:\d+:(.+)$"#)

    public static func matches(_ listId: String?, wanted: String?) -> Bool {
        guard let wanted, !wanted.isEmpty, let listId else { return false }
        if listId == wanted { return true }
        guard let sources = merged.first(in: listId)?.groups[1] else { return false }
        return sources.split(whereSeparator: { "~+ ".contains($0) }).contains { source in
            guard let dot = source.firstIndex(of: ".") else { return false }
            return source[source.index(after: dot)...] == wanted
        }
    }

    public static func find(_ wanted: String?, in seasons: [MediaItem]) -> MediaItem? {
        seasons.first { $0.id == wanted } ?? seasons.first { matches($0.id, wanted: wanted) }
    }
}
