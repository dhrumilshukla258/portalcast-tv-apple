import Foundation

public struct User: Codable, Equatable, Sendable {
    public var id: Int
    public var email: String
    public var name: String?
    public var role: String?
    public var avatarUrl: String?

    public init(id: Int = 0, email: String = "", name: String? = nil) {
        self.id = id
        self.email = email
        self.name = name
    }

    enum CodingKeys: String, CodingKey { case id, email, name, role, avatarUrl }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.int(.id) ?? 0
        email = c.text(.email) ?? ""
        name = c.text(.name)
        role = c.text(.role)
        avatarUrl = c.text(.avatarUrl)
    }

    public var displayName: String { name?.nonBlank ?? String(email.prefix { $0 != "@" }) }
}

struct SignInAnswer: Decodable, Sendable {
    let accessToken: String
    let refreshToken: String
    let user: User
}

struct RefreshAnswer: Decodable, Sendable {
    let accessToken: String
    /// The same one as sent; older answers leave it out.
    let refreshToken: String?
}

public struct DeviceCode: Decodable, Equatable, Sendable {
    public let deviceCode: String
    /// "ABC-DEF".
    public let userCode: String
    /// The page to confirm it on, shown as a QR code.
    public let verificationUrl: String
}

struct DevicePoll: Decodable, Sendable {
    /// "pending", "authorized" or "expired".
    let status: String
    let accessToken: String?
    let refreshToken: String?
    let user: User?
    let error: String?

    enum CodingKeys: String, CodingKey { case status, accessToken, refreshToken, user, error }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = c.text(.status) ?? "expired"
        accessToken = c.text(.accessToken)
        refreshToken = c.text(.refreshToken)
        user = c.object(.user)
        error = c.text(.error)
    }
}

/// The account's choices, shared by all its devices. A PUT replaces each top-level key it
/// carries, so a map or list is always sent whole; a nil is left out.
public struct Preferences: Codable, Equatable, Sendable {
    public var favorites: [String]?
    public var recentChannels: [String]?
    public var lastSelectedCategory: [String: String]?
    public var lastSelectedTvGroup: [String: String]?
    public var lastSelectedTvChannel: [String: String]?
    public var recentSearches: [String]?
    public var sportsLeagues: [String]?
    /// "classic", "minimal" or "console".
    public var theme: String?

    public init() {}

    enum CodingKeys: String, CodingKey {
        case favorites, recentChannels, lastSelectedCategory, lastSelectedTvGroup, lastSelectedTvChannel
        case recentSearches, sportsLeagues, theme
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        favorites = c.object(.favorites)
        recentChannels = c.object(.recentChannels)
        lastSelectedCategory = c.object(.lastSelectedCategory)
        lastSelectedTvGroup = c.object(.lastSelectedTvGroup)
        lastSelectedTvChannel = c.object(.lastSelectedTvChannel)
        recentSearches = c.object(.recentSearches)
        sportsLeagues = c.object(.sportsLeagues)
        theme = c.text(.theme)
    }

    /// With the keys `change` sets in place of its own.
    func merged(with change: Preferences) -> Preferences {
        var all = self
        all.favorites = change.favorites ?? favorites
        all.recentChannels = change.recentChannels ?? recentChannels
        all.lastSelectedCategory = change.lastSelectedCategory ?? lastSelectedCategory
        all.lastSelectedTvGroup = change.lastSelectedTvGroup ?? lastSelectedTvGroup
        all.lastSelectedTvChannel = change.lastSelectedTvChannel ?? lastSelectedTvChannel
        all.recentSearches = change.recentSearches ?? recentSearches
        all.sportsLeagues = change.sportsLeagues ?? sportsLeagues
        all.theme = change.theme ?? theme
        return all
    }
}

/// `GET /api/user/opensubtitles`; older servers send only the first two.
public struct SubtitleAccounts: Decodable, Equatable, Sendable {
    public var isLinked: Bool
    public var userName: String?
    public var hasOwnKey: Bool
    public var hasServerKey: Bool
    public var hasOwnSubdlKey: Bool
    public var hasServerSubdlKey: Bool

    enum CodingKeys: String, CodingKey { case linked, username, hasOwnApiKey, serverHasApiKey, subdl }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isLinked = c.flag(.linked) ?? false
        userName = c.text(.username)
        hasOwnKey = c.flag(.hasOwnApiKey) ?? false
        hasServerKey = c.flag(.serverHasApiKey) ?? false
        let subdl = try? c.nestedContainer(keyedBy: CodingKeys.self, forKey: .subdl)
        hasOwnSubdlKey = subdl?.flag(.hasOwnApiKey) ?? false
        hasServerSubdlKey = subdl?.flag(.serverHasApiKey) ?? false
    }

    /// nil: not read yet (Android: ui/settings/SettingsScreen.kt SubtitleAccountsSection).
    public static func openSubtitlesLine(_ own: SubtitleAccounts?) -> String {
        guard let own else { return Copy.loading }
        return own.isLinked ? "OpenSubtitles: signed in as \(own.userName ?? "")" : "OpenSubtitles: not signed in"
    }

    public var openSubtitlesKeyLine: String {
        if hasOwnKey { return "Using your own API key" }
        return hasServerKey ? "Using the server's API key" : "No API key yet: add one (free at opensubtitles.com/consumers)"
    }

    public static func subdlLine(_ own: SubtitleAccounts?) -> String {
        guard let own else { return "SubDL" }
        if own.hasOwnSubdlKey { return "SubDL: using your own API key" }
        return own.hasServerSubdlKey ? "SubDL: using the server's API key" : "SubDL: no API key"
    }
}

struct Profile: Decodable, Sendable {
    let user: User
    let preferences: Preferences?

    enum CodingKeys: String, CodingKey { case preferences }

    init(from decoder: any Decoder) throws {
        user = try User(from: decoder)
        let c = try decoder.container(keyedBy: CodingKeys.self)
        preferences = c.object(.preferences)
    }
}

struct PreferencesAnswer: Decodable, Sendable {
    let preferences: Preferences?
}

/// A row of `/api/user/progress`: what the server answers, and what a save sends.
public struct ProgressRecord: Codable, Equatable, Sendable {
    public var mediaId: String
    /// Seconds.
    public var progress: Double
    public var completed: Bool
    public var meta: ProgressMeta
    /// Added by the server when it answers.
    public var backdropPath: String?
    /// When the server stored it.
    public var updatedAt: String?

    public init(mediaId: String, progress: Double = 0, completed: Bool = false, meta: ProgressMeta = ProgressMeta()) {
        self.mediaId = mediaId
        self.progress = progress
        self.completed = completed
        self.meta = meta
    }

    enum CodingKeys: String, CodingKey {
        case mediaId, progress, completed, meta, updatedAt
        case backdropPath = "backdrop_path"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mediaId = c.text(.mediaId) ?? ""
        progress = c.double(.progress) ?? 0
        completed = c.flag(.completed) ?? false
        meta = c.object(.meta) ?? ProgressMeta()
        backdropPath = c.text(.backdropPath)
        updatedAt = c.text(.updatedAt)
    }
}

/// What every client writes beside a position, field for field the same, or Continue Watching
/// would differ between devices.
public struct ProgressMeta: Codable, Equatable, Sendable {
    public var id: String?
    public var playbackFileId: String?
    public var mediaId: String?
    public var itemId: String?
    public var seasonId: String?
    public var categoryId: String?
    public var type: String?
    public var title: String?
    public var currentTime: Double?
    public var duration: Double?
    public var progressPercent: Int?
    /// Milliseconds since 1970.
    public var timestamp: Int64?
    public var name: String?
    public var episodeTitle: String?
    public var screenshotUri: String?
    public var isSeries: Int?
    public var seriesNumber: Int?
    public var catalogId: String?
    /// The episode's own id; the file's can be another.
    public var episodeCardId: String?
    /// In progress again, finished before.
    public var watched: Bool?
    /// The show's row is at a finished episode, whose next one is still to be looked up.
    public var ended: Bool?
    /// Watched episodes and files that have no row of their own.
    public var alsoWatched: [String]?
    /// The server's copy for another version of the title.
    public var mirrorOf: String?
    /// The server's mark for a whole title.
    public var markedWatched: Bool?

    public init() {}

    enum CodingKeys: String, CodingKey {
        case id, playbackFileId, mediaId, itemId, seasonId, categoryId, type, title, currentTime, duration
        case progressPercent, timestamp, name, episodeTitle, catalogId
        case episodeCardId, watched, ended, alsoWatched, mirrorOf, markedWatched
        case screenshotUri = "screenshot_uri"
        case isSeries = "is_series"
        case seriesNumber = "series_number"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.text(.id)
        playbackFileId = c.text(.playbackFileId)
        mediaId = c.text(.mediaId)
        itemId = c.text(.itemId)
        seasonId = c.text(.seasonId)
        categoryId = c.text(.categoryId)
        type = c.text(.type)
        title = c.text(.title)
        currentTime = c.double(.currentTime)
        duration = c.double(.duration)
        progressPercent = c.int(.progressPercent)
        timestamp = c.int(.timestamp).map { Int64($0) }
        name = c.text(.name)
        episodeTitle = c.text(.episodeTitle)
        screenshotUri = c.text(.screenshotUri)
        isSeries = c.int(.isSeries)
        seriesNumber = c.int(.seriesNumber)
        catalogId = c.text(.catalogId)
        episodeCardId = c.text(.episodeCardId)
        watched = c.flag(.watched)
        ended = c.flag(.ended)
        alsoWatched = c.object(.alsoWatched)
        mirrorOf = c.text(.mirrorOf)
        markedWatched = c.flag(.markedWatched)
    }
}
