import Foundation

/// `GET /api/v2/sports`: games to come of the viewer's leagues, with the channels the guide shows them
/// on (Android: data/model/Sports.kt).
public struct SportsSchedule: Decodable, Equatable, Sendable {
    public static let usualSource = "sporting-events.org"

    /// Named on the page, as its owner asks.
    public var source: String
    /// The server's first fetch still runs: ask again in a moment.
    public var isLoading: Bool
    /// The server has a guide, so games can have channels.
    public var hasGuide: Bool
    public var leagues: [SportsLeague]
    public var games: [SportsGame]

    enum CodingKeys: String, CodingKey { case source, loading, guide, leagues, games }
    private enum SourceKeys: String, CodingKey { case name }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        source = (try? c.nestedContainer(keyedBy: SourceKeys.self, forKey: .source))?.text(.name) ?? Self.usualSource
        isLoading = c.flag(.loading) ?? false
        hasGuide = c.flag(.guide) ?? false
        leagues = c.list(.leagues)
        games = c.list(.games)
    }
}

public struct SportsLeague: Decodable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var sport: String

    public init(id: String, name: String, sport: String) {
        self.id = id
        self.name = name
        self.sport = sport
    }

    enum CodingKeys: String, CodingKey { case id, name, sport }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.text(.id) ?? ""
        name = c.text(.name) ?? ""
        sport = c.text(.sport) ?? ""
    }
}

public struct SportsGame: Decodable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var competition: String
    public var sport: String
    /// The day in UTC, "2026-10-24".
    public var date: String
    /// nil while the time is not known.
    public var startMs: Int64?
    public var title: String
    public var venue: String
    public var broadcast: [String]
    public var isLive: Bool
    /// Ids only: names and logos are the channel list's.
    public var channels: [String]

    public init(id: String, sport: String = "", date: String = "", startMs: Int64? = nil, title: String = "", isLive: Bool = false) {
        self.id = id
        self.sport = sport
        self.date = date
        self.startMs = startMs
        self.title = title
        self.isLive = isLive
        (competition, venue, broadcast, channels) = ("", "", [], [])
    }

    enum CodingKeys: String, CodingKey { case id, competition, sport, date, start, title, venue, broadcast, live, channels }

    private struct Match: Decodable {
        let id: String
        enum CodingKeys: String, CodingKey { case channelId }
        init(from decoder: any Decoder) throws { id = try decoder.container(keyedBy: CodingKeys.self).text(.channelId) ?? "" }
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.text(.id) ?? ""
        competition = c.text(.competition) ?? ""
        sport = c.text(.sport) ?? ""
        date = c.text(.date) ?? ""
        startMs = c.int(.start).map { Int64($0) }
        title = c.text(.title) ?? ""
        venue = c.text(.venue) ?? ""
        broadcast = c.object(.broadcast) ?? []
        isLive = c.flag(.live) ?? false
        let matches: [Match] = c.list(.channels)
        channels = matches.map(\.id)
    }
}

/// `GET /api/v2/sports/leagues`: every league there is, and the viewer's.
public struct SportsLeagues: Decodable, Equatable, Sendable {
    public var leagues: [SportsLeague]
    public var chosen: [String]
    public var max: Int

    enum CodingKeys: String, CodingKey { case leagues, chosen, max }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        leagues = c.list(.leagues)
        chosen = c.object(.chosen) ?? []
        max = c.int(.max) ?? 20
    }
}

/// Days, chips and words of the Sports page (Android: ui/sports/SportsLayout.kt).
public enum SportsRules {
    /// A month: some sports have a game only every few weeks.
    public static let days = 30
    /// While the server fetches for the first time.
    public static let asksAgain: Duration = .seconds(4)
    public static let maxAsks = 3

    public struct Day: Equatable, Sendable {
        /// Its first moment.
        public let date: Date
        public let label: String
        public let games: [SportsGame]
    }

    private static func distinct<T: Hashable>(_ all: [T]) -> [T] {
        var seen: Set<T> = []
        return all.filter { seen.insert($0).inserted }
    }

    /// A chip per sport of the chosen leagues, also one without a game this month, then the games' own.
    public static func sports(in schedule: SportsSchedule) -> [String] {
        distinct((schedule.leagues.map(\.sport) + schedule.games.map(\.sport)).filter { !$0.isBlank })
    }

    /// The viewer's day of a game; one without a time keeps its date.
    static func day(of game: SportsGame, calendar: Calendar) -> Date? {
        if let start = game.startMs { return calendar.startOfDay(for: Date(timeIntervalSince1970: Double(start) / 1000)) }
        let parts = game.date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// By day, live ones first in each. `sport` nil: all.
    public static func days(
        _ games: [SportsGame], sport: String?, now: Date = Date(), zone: TimeZone = .current, locale: Locale = .current
    ) -> [Day] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var byDay: [Date: [SportsGame]] = [:]
        for game in games where sport == nil || game.sport == sport {
            if let day = day(of: game, calendar: calendar) { byDay[day, default: []].append(game) }
        }
        let format = DateFormatter()
        format.locale = locale
        format.timeZone = zone
        format.dateFormat = "EEE d MMM"
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)
        return byDay.keys.sorted().map { date in
            let label = date == today ? "Today" : date == tomorrow ? "Tomorrow" : format.string(from: date)
            let all = byDay[date] ?? []
            return Day(date: date, label: label, games: all.filter(\.isLive) + all.filter { !$0.isLive })
        }
    }

    public static func timeLabel(_ game: SportsGame, use24h: Bool, zone: TimeZone = .current) -> String {
        game.startMs.map { LiveRules.clock(ms: $0, use24h: use24h, zone: zone) } ?? "Time TBC"
    }

    /// "Premier League · Liverpool, England".
    public static func facts(of game: SportsGame) -> String { [game.competition, game.venue].filter { !$0.isBlank }.joined(separator: " · ") }

    /// The channels the guide shows it on that the viewer has.
    public static func channels(of game: SportsGame, in byId: [String: Channel]) -> [Channel] { distinct(game.channels).compactMap { byId[$0] } }

    private static let note = Pattern(#"\s*\([^)]*\)"#)

    /// What "Find channel" looks for: the first broadcaster, without notes like "(US)"; else the game.
    public static func findQuery(for game: SportsGame) -> String {
        game.broadcast.lazy.map { note.replacingAll(in: $0, with: "").trimmed }.first { $0.count >= 2 } ?? game.title
    }

    /// "12 games in the next 30 days".
    public static func countLabel(_ count: Int) -> String { "\(gameCount(count)) in the next \(days) days" }

    public static func gameCount(_ count: Int) -> String { "\(count) \(count == 1 ? "game" : "games")" }

    public static func message(for error: ApiError) -> String {
        if case .http(let status, _, _) = error, status == 404 {
            return "This server has no Sports page yet. Update the PortalCast server to get it."
        }
        return error.userMessage
    }
}
