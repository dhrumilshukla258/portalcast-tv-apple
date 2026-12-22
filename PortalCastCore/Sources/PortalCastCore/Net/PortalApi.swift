import Foundation

/// The catalog, Home, Live TV and progress (Android: the Default*Repository classes).
public struct PortalApi: Sendable {
    let client: ApiClient
    let cache: AnswerCache

    public init(client: ApiClient, cache: AnswerCache = AnswerCache()) {
        self.client = client
        self.cache = cache
    }

    private func owner() async -> String? { await client.keeper.state.owner }

    private func cached<T: Decodable & Sendable>(_ path: String, _ query: Query) async throws -> T {
        try await cache.value(path + WebAddress.query(query), owner: await owner()) {
            try await client.get(path, query)
        }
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

    /// Every channel, in TV order. `fresh`: new stream addresses, after one was refused.
    public func channels(fresh: Bool = false) async throws -> [Channel] {
        if fresh { await cache.forget(prefix: "channels") }
        return try await cache.value("channels", owner: await owner(), lifetime: .infinity) {
            LiveRules.prepared(try await client.get("/api/v2/channels", as: ReadableList<Channel>.self).items)
        }
    }

    // MARK: Progress

    static let progressLifetime: TimeInterval = 4

    public func progress(fresh: Bool = false) async throws -> [ProgressRecord] {
        if fresh { await cache.forget(prefix: "progress") }
        return try await cache.value("progress", owner: await owner(), lifetime: Self.progressLifetime) {
            try await client.get("/api/user/progress", as: ReadableList<ProgressRecord>.self).items
        }
    }

    func save(_ record: ProgressRecord) async throws {
        await cache.forget(prefix: "progress")
        _ = try await client.put("/api/user/progress", record)
    }

    public func deleteProgress(of mediaId: String) async throws {
        await cache.forget(prefix: "progress")
        try await client.send("DELETE", "/api/user/progress/" + WebAddress.escaped(mediaId))
    }

    // MARK: Preferences

    /// Sends the keys that are set; the answer is all of them.
    public func update(_ change: Preferences) async throws -> Preferences {
        let response = try await client.put("/api/user/preferences", change)
        return try ApiClient.decode(response, as: PreferencesAnswer.self).preferences ?? change
    }
}
