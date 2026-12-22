import Foundation

/// The catalog, Home, Live TV and progress (Android: the Default*Repository classes).
public struct PortalApi: Sendable {
    let client: ApiClient
    let cache: AnswerCache
    private let saved: SavedAnswers?
    private let changes = ChangeQueue()

    /// `saved`: what stays when the app is closed; without it nothing does.
    public init(client: ApiClient, cache: AnswerCache = AnswerCache(), saved: SavedAnswers? = nil) {
        self.client = client
        self.cache = cache
        self.saved = saved
    }

    private func owner() async -> String? { await client.keeper.state.owner }

    private func cached<T: Decodable & Sendable>(_ path: String, _ query: Query) async throws -> T {
        try await cache.value(path + WebAddress.query(query), owner: await owner()) {
            try await client.get(path, query)
        }
    }

    /// "online" or "offline"; asked for only when no other answer has told it for a while.
    public func iptvHealth() async throws -> String? {
        struct Answer: Decodable, Sendable { let iptv: String? }
        return try await client.get("/api/v2/health/iptv", as: Answer.self).iptv
    }

    // MARK: Home and Discover

    /// The viewer's own rows. An older server has none (404): then `recommendations`.
    public func home(type: String?) async throws -> HomeAnswer {
        try await cached("/api/v2/home", [("type", type)])
    }

    public func recommendations(type: String?) async throws -> Recommendations {
        try await cached("/api/v2/discover/recommendations", [("type", type)])
    }

    public func facets(type: String?) async throws -> DiscoverFacets {
        try await cached("/api/v2/discover/facets", [("type", type)])
    }

    public func browse(_ filter: DiscoverFilter, page: Int) async throws -> BrowsePage {
        try await cached("/api/v2/discover/browse", filter.query + [("page", String(max(page, 1)))])
    }

    /// A title's language and quality versions; one or none means there is nothing to choose.
    public func variants(of id: String) async throws -> [MediaItem] {
        let answer: Variants = try await cached("/api/v2/discover/variants", [("id", id)])
        return answer.variants
    }

    public func people(role: String = "all", page: Int = 1, kind: String?) async throws -> PeoplePage {
        try await client.get("/api/v2/people", [("role", role), ("page", String(page)), ("kind", kind)])
    }

    public func person(_ id: Int) async throws -> PersonPage { try await cached("/api/v2/people/\(id)", []) }

    /// The titles the viewer does not want on Home.
    public func hiddenIds() async throws -> Set<String> {
        Set(try await client.get("/api/user/hidden", as: ContentIds.self).ids)
    }

    /// A Discover card as an item the detail page and the player can use: looked up under its
    /// own category, then under all of them.
    public func open(_ card: MediaItem) async throws -> MediaItem {
        let raw = card.rawId
        let isSeries = card.discoverType == "series"
        if raw.isBlank { throw ApiError.malformed("Discover item has no id") }
        let isCard = card.id != raw
        let catalogId = isCard ? card.id : card.catalogId ?? (isSeries ? "series_" : "movie_") + raw
        let path = isSeries ? "/api/v2/series" : "/api/v2/movies"
        let (found, category) = try await lookUp(path, category: card.category, [("movieId", raw)])
        guard let first = found.data.first else {
            throw ApiError.malformed("\(isSeries ? "Series" : "Movie") \(raw) not found")
        }
        // A series' answer is its seasons: it only shows that the series is there.
        var item = card
        if !isSeries {
            item = try card.overlaid(with: first)
        } else {
            item.id = raw
            item.isSeries = true
        }
        item.type = isSeries ? "series" : "movie"
        item.catalogId = catalogId
        item.categoryId = category
        item.category = category
        return item
    }

    /// `/movies` and `/series` always need a category; `*` when it is unknown or no longer right.
    private func lookUp(_ path: String, category: String?, _ query: Query) async throws -> (Paged<MediaItem>, String) {
        let first = category?.trimmed.nonBlank ?? ChannelGroup.allId
        func ask(_ category: String) async throws -> Paged<MediaItem> {
            try await client.get(path, [("category", category), ("pageAtaTime", "1")] + query)
        }
        let page = try await ask(first)
        if !page.data.isEmpty || first == ChannelGroup.allId { return (page, first) }
        return (try await ask(ChannelGroup.allId), ChannelGroup.allId)
    }

    // MARK: Search

    public enum Shelf: Sendable { case movies, series }

    /// Every category at once, 14 a page.
    public func search(_ query: String, in shelf: Shelf, page: Int) async throws -> Paged<MediaItem> {
        try await client.get(shelf == .movies ? "/api/v2/movies" : "/api/v2/series", [
            ("category", ChannelGroup.allId), ("page", String(page)), ("search", query), ("pageAtaTime", "1"),
        ])
    }

    public func categories(of shelf: Shelf) async throws -> [ChannelGroup] {
        // In an envelope, unlike Live TV's groups.
        try await client.get(shelf == .movies ? "/api/v2/movie-groups" : "/api/v2/series-groups", as: Paged<ChannelGroup>.self).data
    }

    /// 14 a page.
    public func titles(in category: String, of shelf: Shelf, page: Int, sort: CatalogSort) async throws -> Paged<MediaItem> {
        try await client.get(shelf == .movies ? "/api/v2/movies" : "/api/v2/series", [
            ("category", category), ("page", String(page)), ("sort", sort.rawValue), ("pageAtaTime", "1"),
        ])
    }

    public func searchPeople(_ query: String) async throws -> PeopleSearch {
        try await client.get("/api/v2/search/people", [("q", query), ("limit", "30")])
    }

    // MARK: A title's page

    /// `kind`: "movie" or "series", for an item without its catalog id.
    public func details(of item: MediaItem, kind: String) async throws -> TitleDetails {
        let query: Query = item.catalogId == nil ? [("type", kind), ("raw", item.rawId)] : [("id", item.catalogId)]
        return try await client.get("/api/v2/discover/details", query)
    }

    public func similar(to id: String) async throws -> [MediaItem] {
        let answer: Cards = try await cached("/api/v2/discover/similar", [("id", id)])
        return answer.data
    }

    /// What is in My List. It changes from any device, so it is never kept.
    public func listIds() async throws -> Set<String> {
        Set(try await client.get("/api/user/list/ids", as: ContentIds.self).ids)
    }

    public func setInList(_ id: String, _ isInList: Bool) async throws {
        try await client.send(isInList ? "PUT" : "DELETE", "/api/user/list/" + WebAddress.escaped(id))
    }

    // MARK: What the viewer keeps

    private func cards(_ path: String) async throws -> [MediaItem] {
        let answer: Cards = try await client.get(path)
        return answer.data
    }

    public func myList() async throws -> [MediaItem] { try await cards("/api/user/list") }
    public func watchedTitles() async throws -> [MediaItem] { try await cards("/api/user/watched") }
    public func hiddenTitles() async throws -> [MediaItem] { try await cards("/api/user/hidden/cards") }

    public func setWatched(_ id: String, _ isWatched: Bool) async throws {
        try await client.send(isWatched ? "PUT" : "DELETE", "/api/user/watched/" + WebAddress.escaped(id))
        await forgetHome()
    }

    /// Not interested: kept off Home.
    public func setHidden(_ id: String, _ isHidden: Bool) async throws {
        try await client.send(isHidden ? "PUT" : "DELETE", "/api/user/hidden/" + WebAddress.escaped(id))
        await forgetHome()
    }

    /// Both change Home's rows.
    private func forgetHome() async {
        await cache.forget(prefix: "/api/v2/")
        await cache.forget(prefix: "progress")
    }

    // MARK: Files and links

    /// The file to play for a movie of a list; its id is not always the movie's.
    public func movieFile(id: String, category: String?) async throws -> MediaItem {
        let (page, _) = try await lookUp("/api/v2/movies", category: category, [("movieId", id)])
        guard let file = page.data.first else { throw ApiError.malformed("No playable file for movie \(id)") }
        return file
    }

    public func seasons(of series: String, category: String?) async throws -> [MediaItem] {
        try await lookUp("/api/v2/series", category: category, [("movieId", series)]).0.data
    }

    public func episodes(of series: String, season: String, page: Int, category: String?) async throws -> Paged<MediaItem> {
        try await client.get("/api/v2/series", [
            ("category", category?.trimmed.nonBlank ?? ChannelGroup.allId), ("page", String(max(page, 1))),
            ("movieId", series), ("seasonId", season), ("pageAtaTime", "1"),
        ])
    }

    /// The movies route, also for an episode.
    public func episodeFile(series: String, season: String, episode: String) async throws -> MediaItem {
        let page: Paged<MediaItem> = try await client.get("/api/v2/movies", [
            ("category", ChannelGroup.allId), ("movieId", series), ("seasonId", season), ("episodeId", episode),
            ("pageAtaTime", "1"),
        ])
        guard let file = page.data.first else { throw ApiError.malformed("No playable file for episode \(episode)") }
        return file
    }

    /// The address to play, as the server gives it (without its origin).
    func playLink(_ query: Query) async throws -> String {
        let answer: JSONValue = try await client.get("/api/v2/movie-link", query)
        guard let cmd = (answer["js"]?["cmd"]?.text ?? answer["cmd"]?.text)?.trimmed, !cmd.isEmpty else {
            throw ApiError.malformed("Stream URL not found")
        }
        return cmd
    }

    func server() async throws -> String {
        guard let server = await client.keeper.state.server else { throw ApiError.noServer }
        return server
    }

    /// Tells what was really decoded, so that the catalog's badges are true. Older servers do not
    /// know the route.
    public func reportPicture(of session: PlaybackSession, width: Int, height: Int, fps: Double?, codec: String?) async throws {
        guard let key = session.pictureKey, !key.id.isBlank else { return }
        var body: [String: JSONValue] = [
            "itemType": .string(key.type), "itemId": .string(key.id), "width": .int(Int64(width)), "height": .int(Int64(height)),
        ]
        if let fps { body["fps"] = .double((fps * 1000).rounded() / 1000) }
        if let codec { body["codec"] = .string(codec) }
        try await client.send("POST", "/api/v2/media-info", body: try JSONEncoder().encode(body))
    }

    // MARK: Subtitles

    /// `token`: the playing stream's; it names the file, so that exact matches come first.
    public func subtitles(_ query: SubtitleQuery, language: String, token: String?) async throws -> [SubtitleResult] {
        let answer: SubtitleSearchAnswer = try await client.get("/api/v2/subtitles/search", [
            ("title", query.title), ("year", query.year), ("season", query.season.map(String.init)),
            ("episode", query.episode.map(String.init)), ("lang", language), ("t", token),
        ])
        return answer.results
    }

    /// WebVTT. Older servers know only OpenSubtitles' own number.
    public func subtitle(_ id: String) async throws -> String {
        let number = id.hasPrefix("os:") ? id.removingPrefix("os:") : nil
        let answer = try await client.send("GET", "/api/v2/subtitles/download", [("id", id), ("fileId", number)])
        return String(decoding: answer.body, as: UTF8.self)
    }

    /// The subtitle files beside a library's video.
    public func filesBeside(token: String) async throws -> [FileSubtitle] {
        let answer: FileTracksAnswer = try await client.get("/api/media/info", [("t", token)])
        return answer.external.filter { $0.url.hasPrefix("/api/") }
    }

    /// A text of this server, by its path.
    public func text(at path: String) async throws -> String {
        String(decoding: try await client.send("GET", path).body, as: UTF8.self)
    }

    public func report(kept: SubtitleKept, token: String) async throws {
        try await client.send("POST", "/api/v2/subtitles/kept", [("t", token)], body: try JSONEncoder().encode(kept))
    }

    // MARK: Live TV

    /// Older than anything kept: asks the server. When it does not answer, the kept one stays.
    private static let asksAnew = -TimeInterval.infinity

    /// Every channel, in TV order. `fresh`: new stream addresses, after one was refused.
    public func channels(fresh: Bool = false) async throws -> [Channel] {
        try await channels(within: fresh ? Self.asksAnew : .infinity)
    }

    private func channels(within lifetime: TimeInterval) async throws -> [Channel] {
        try await cache.value("channels", owner: await owner(), lifetime: lifetime) {
            LiveRules.prepared(try await client.get("/api/v2/channels", as: ReadableList<Channel>.self).items)
        }
    }

    public func groups(fresh: Bool = false) async throws -> [ChannelGroup] {
        try await groups(within: fresh ? Self.asksAnew : .infinity)
    }

    private func groups(within lifetime: TimeInterval) async throws -> [ChannelGroup] {
        try await cache.value("groups", owner: await owner(), lifetime: lifetime) {
            try await client.get("/api/v2/groups", as: ReadableList<ChannelGroup>.self).items
        }
    }

    /// Checks channels and groups older than ten minutes with the server; true when others came.
    public func renewChannels() async -> Bool {
        let viewer = await owner()
        let oldGroups: [ChannelGroup]? = await cache.known("groups", owner: viewer)
        guard let old: [Channel] = await cache.known("channels", owner: viewer) else { return false }
        let newGroups = (try? await groups(within: AnswerCache.usualLifetime)) ?? oldGroups
        let new = (try? await channels(within: AnswerCache.usualLifetime)) ?? old
        return new != old || newGroups != oldGroups
    }

    /// The channel as the newest list has it: its address may be another one since a page read it. Asks for nothing.
    func newest(_ channel: Channel) async -> Channel {
        let all: [Channel]? = await cache.known("channels", owner: await owner())
        return all?.first { $0.id == channel.id && $0.cmd?.nonBlank != nil } ?? channel
    }

    static let guideLifetime: TimeInterval = 30 * 60

    /// The guide for the next six hours; `ApiError.coldCache` while the server has none.
    public func guide(fresh: Bool = false) async throws -> Guide {
        try await cache.value("guide", owner: await owner(), lifetime: fresh ? Self.asksAnew : Self.guideLifetime) {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            guard let guide = Guide(answer: try await guideAnswer(), nowMs: nowMs) else { throw ApiError.coldCache }
            return guide
        }
    }

    /// Servers without the six hours' route answer 404, older ones with their web page: then the
    /// whole guide.
    private func guideAnswer() async throws -> Data {
        do {
            let window = try await client.send("GET", "/api/v2/epg/window", [("hours", "6")])
            if window.headers["content-type"]?.lowercased().contains("json") == true { return window.body }
        } catch ApiError.http(let status, _, _) where status == 404 {}
        return try await client.send("GET", "/api/v2/epg").body
    }

    /// Which provider's channels these are: the account keeps its last channel per provider. nil when it
    /// cannot be told now; a server too old for the question has the usual one.
    public func providerKey() async -> String? {
        struct Answer: Decodable, Sendable { let providerKey: String? }
        let usual = "stalker_unknown"
        return try? await cache.value("provider-key", owner: await owner()) {
            do {
                return try await client.get("/api/v2/provider-key", as: Answer.self).providerKey?.nonBlank ?? usual
            } catch ApiError.http(let status, _, _) where status == 404 {
                return usual
            }
        }
    }

    /// The favourites after it. Told which way, not turned over: another device may have done it already.
    @discardableResult
    public func setFavourite(_ channel: String, _ isFavourite: Bool) async throws -> [String] {
        try await changePreferences { own in
            let now = own.favorites ?? []
            var change = Preferences()
            change.favorites = !isFavourite ? now.filter { $0 != channel } : now.contains(channel) ? now : now + [channel]
            return change
        }.favorites ?? []
    }

    /// A channel was opened: the account's recent ones, its last channel and group. Nothing waits
    /// for it, and nothing is said when it fails. Without the account's own lists nothing is sent:
    /// a list is replaced whole, and the others in it would be gone.
    public func remember(channel: String, group: String?) async {
        if channel.isBlank { return }
        // Not known: the maps are left alone rather than given another provider's entry.
        let key = await providerKey()
        _ = try? await changePreferences { own in
            func with(_ map: [String: String]?, _ key: String, _ value: String) -> [String: String] {
                (map ?? [:]).merging([key: value]) { _, new in new }
            }
            var change = Preferences()
            change.recentChannels = LiveRules.recent(own.recentChannels ?? [], playing: channel)
            if let key {
                change.lastSelectedTvChannel = with(own.lastSelectedTvChannel, key, channel)
                if let group = group?.nonBlank { change.lastSelectedTvGroup = with(own.lastSelectedTvGroup, key, group) }
            }
            change.lastSelectedCategory = with(own.lastSelectedCategory, "lastPlayedTvChannelId", channel)
            return change
        }
    }

    // MARK: Sports

    /// Always asked, as what is live changes; the server keeps it for two minutes itself. `fresh`: past
    /// that too.
    public func sports(fresh: Bool = false) async throws -> SportsSchedule {
        let moment = fresh ? String(Int64(Date().timeIntervalSince1970 * 1000)) : nil
        let viewer = await owner()
        let answer = try await client.send("GET", "/api/v2/sports", [("days", String(SportsRules.days)), ("t", moment)])
        let schedule = try ApiClient.decode(answer, as: SportsSchedule.self)
        // One whose first fetch still runs says nothing worth keeping.
        if !schedule.isLoading {
            await cache.put(schedule, for: "sports", owner: viewer)
            await saved?.keep(answer.body, as: "sports", owner: viewer)
        }
        return schedule
    }

    /// The last answer, also from before the app was closed, to show while a new one is on its way.
    public func knownSports() async -> SportsSchedule? {
        let viewer = await owner()
        if let known: SportsSchedule = await cache.known("sports", owner: viewer) { return known }
        guard let body = await saved?.body("sports"), let stored = try? JSONDecoder().decode(SportsSchedule.self, from: body) else { return nil }
        // A new answer may have come while the file was read.
        return await cache.known("sports", owner: viewer) ?? stored
    }

    public func sportsLeagues() async throws -> SportsLeagues { try await client.get("/api/v2/sports/leagues") }

    // MARK: Progress

    static let progressLifetime: TimeInterval = 4

    public func progress(fresh: Bool = false) async throws -> [ProgressRecord] {
        if fresh { await cache.forget(prefix: "progress") }
        return try await cache.value("progress", owner: await owner(), lifetime: Self.progressLifetime) {
            // Whichever app wrote them.
            ShowProgress.currentRows(try await client.get("/api/user/progress", as: ReadableList<ProgressRecord>.self).items)
        }
    }

    /// The rows as they are stored, for changing them.
    func storedProgress() async throws -> [ProgressRecord] {
        try await client.get("/api/user/progress", as: ReadableList<ProgressRecord>.self).items
    }

    func save(_ record: ProgressRecord) async throws {
        await cache.forget(prefix: "progress")
        let result: Result<HTTPResponse, any Error>
        do { result = .success(try await client.put("/api/user/progress", record)) } catch { result = .failure(error) }
        // Again: a read that began before the write has the rows from before it.
        await cache.forget(prefix: "progress")
        _ = try result.get()
    }

    var serverTime: ServerTime { client.serverTime }

    public func deleteProgress(of mediaId: String) async throws {
        await cache.forget(prefix: "progress")
        try await client.send("DELETE", "/api/user/progress/" + WebAddress.escaped(mediaId))
    }

    // MARK: Preferences

    /// `fresh`: before a list of it is changed, as another device may have changed it too.
    public func preferences(fresh: Bool = false) async throws -> Preferences {
        if fresh { await cache.forget(prefix: "preferences") }
        return try await cache.value("preferences", owner: await owner()) {
            try await client.get("/api/user/profile", as: Profile.self).preferences ?? Preferences()
        }
    }

    /// Changes a list or a map of the account's: read, changed and sent whole, one change after the
    /// other, so that none undoes the one before.
    @discardableResult
    public func changePreferences(_ change: @escaping @Sendable (Preferences) -> Preferences) async throws -> Preferences {
        try await changes.run { try await update(change(try await preferences(fresh: true))) }
    }

    /// Sends the keys that are set; the answer is all of them.
    @discardableResult
    public func update(_ change: Preferences) async throws -> Preferences {
        let response = try await client.put("/api/user/preferences", change)
        let own = (try? await preferences()) ?? Preferences()
        let all = try ApiClient.decode(response, as: PreferencesAnswer.self).preferences ?? own.merged(with: change)
        await cache.put(all, for: "preferences", owner: await owner())
        return all
    }
}

/// Runs one piece of work after the other.
private actor ChangeQueue {
    private var last: Task<Void, Never>?

    func run<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let before = last
        let task = Task<T, any Error> {
            await before?.value
            return try await work()
        }
        last = Task { _ = try? await task.value }
        return try await task.value
    }
}
