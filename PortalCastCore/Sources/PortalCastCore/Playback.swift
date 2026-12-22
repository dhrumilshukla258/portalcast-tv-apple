import Foundation

/// What the player is asked to play (Android: playback/PlaybackSession.kt).
public enum PlaybackSession: Equatable, Sendable {
    /// With the list the channel was picked from, for channel up and down.
    case live(Channel, list: [Channel])
    case movie(Movie)
    case episode(Episode)

    public struct Movie: Equatable, Sendable {
        public var item: MediaItem
        public var file: MediaItem
        public var category: String?

        public init(item: MediaItem, file: MediaItem, category: String?) {
            self.item = item
            self.file = file
            self.category = category
        }
    }

    public struct Episode: Equatable, Sendable {
        public var series: MediaItem
        public var seasonId: String
        public var episode: MediaItem
        public var file: MediaItem
        /// The season's episodes, in order.
        public var siblings: [MediaItem]
        public var category: String?
        /// To show only. The episode's own `seriesNumber` can be the episode on some portals.
        public var seasonNumber: Int?

        public init(
            series: MediaItem, seasonId: String, episode: MediaItem, file: MediaItem, siblings: [MediaItem],
            category: String?, seasonNumber: Int?
        ) {
            self.series = series
            self.seasonId = seasonId
            self.episode = episode
            self.file = file
            self.siblings = siblings
            self.category = category
            self.seasonNumber = seasonNumber
        }

        public var index: Int { siblings.firstIndex { $0.id == episode.id } ?? 0 }

        public var next: MediaItem? {
            guard let i = siblings.firstIndex(where: { $0.id == episode.id }), i + 1 < siblings.count else {
                // Not in the list: the list's first, as on Android.
                return siblings.contains { $0.id == episode.id } ? nil : siblings.first
            }
            return siblings[i + 1]
        }

        /// "E4 · Lies".
        public var nextTitle: String? {
            guard let next, let i = siblings.firstIndex(where: { $0.id == next.id }) else { return nil }
            return "E\(EpisodeInfo.number(of: next, at: i)) · \(EpisodeInfo.title(of: next, at: i))"
        }
    }

    public var isLive: Bool {
        if case .live = self { return true }
        return false
    }

    /// For the admin's "who's watching": the real title, never the file's name.
    public var label: String {
        switch self {
        case .live(let channel, _): return channel.displayName
        case .movie(let m): return m.item.displayTitle
        case .episode(let e):
            let unnamed = e.episode.episodeNum.map { "Episode \($0)" } ?? "Episode"
            return "\(e.series.displayTitle) - " + (e.episode.displayTitle.nonBlank ?? unnamed)
        }
    }

    public var title: String {
        if case .episode(let e) = self { return e.series.displayTitle }
        return label
    }

    /// Under the title in the player: "2019 · Drama" or "Season 2 · E3 · Secrets".
    public var subtitle: String {
        switch self {
        case .live: return ""
        case .movie(let m): return [m.item.displayYear, m.item.displayGenres].compactMap { $0 }.joined(separator: " · ")
        case .episode(let e):
            let season = e.seasonNumber.map { "Season \($0) · " } ?? ""
            let hasNumber = EpisodeInfo.hasOwnNumber(e.episode) || !e.siblings.isEmpty
            let number = hasNumber ? "E\(EpisodeInfo.number(of: e.episode, at: e.index)) · " : ""
            return season + number + EpisodeInfo.title(of: e.episode, at: e.index)
        }
    }

    /// The progress rows a save writes: a movie's one, an episode's own and its series'.
    var progressIds: [String] {
        switch self {
        case .live: return []
        case .movie(let m): return [m.item.id]
        case .episode(let e): return e.file.id == e.series.id ? [e.file.id] : [e.file.id, e.series.id]
        }
    }

    /// What the server keeps picture facts under: the title or the episode, never the file.
    var pictureKey: (type: String, id: String)? {
        switch self {
        case .live: return nil
        case .movie(let m):
            return ("movie", m.item.catalogId?.removingPrefix("movie_") ?? m.item.streamId?.nonBlank ?? m.item.rawId)
        case .episode(let e): return ("episode", e.episode.id)
        }
    }

    /// "movie:123", "episode:e4": what the device remembers for a title. nil for Live TV.
    public var pictureKeyText: String? { pictureKey.map { "\($0.type):\($0.id)" } }

    var key: String {
        switch self {
        case .live(let channel, _): return "live:\(channel.id)"
        case .movie(let m): return "movie:\(m.item.id):\(m.file.id)"
        case .episode(let e): return "episode:\(e.file.id)"
        }
    }

    /// The same for all clients; nil when there is no title yet, as a row without one shows as
    /// "??" on the web.
    func progressMeta(positionMs: Int64, durationMs: Int64, now: Date) -> ProgressMeta? {
        var m = ProgressMeta()
        let share = durationMs > 0 ? Double(positionMs) / Double(durationMs) * 100 : 0
        m.currentTime = Double(max(positionMs, 0)) / 1000
        m.duration = Double(max(durationMs, 0)) / 1000
        m.progressPercent = Int(min(max(share, 0), 100).rounded())
        m.timestamp = Int64(now.timeIntervalSince1970 * 1000)
        switch self {
        case .live:
            return nil
        case .movie(let p):
            guard let title = p.item.displayTitle.nonBlank else { return nil }
            m.id = p.item.id
            m.playbackFileId = p.file.id
            m.mediaId = p.item.id
            m.itemId = p.item.id
            m.categoryId = p.category ?? p.item.categoryId
            m.type = "movie"
            m.title = title
            m.name = title
            m.episodeTitle = title
            m.screenshotUri = p.item.screenshotUri ?? ""
            m.isSeries = 0
            m.catalogId = p.item.catalogId ?? "movie_\(p.item.rawId)"
        case .episode(let p):
            guard let title = p.series.displayTitle.nonBlank else { return nil }
            m.id = p.file.id
            m.playbackFileId = p.file.id
            m.mediaId = p.series.id
            m.itemId = p.file.id
            m.seasonId = p.seasonId
            m.categoryId = p.category ?? p.series.categoryId
            m.type = "series"
            m.title = title
            m.name = title
            m.episodeTitle = p.episode.displayTitle.nonBlank ?? p.episode.episodeNum.map { "Episode \($0)" } ?? ""
            m.screenshotUri = p.series.screenshotUri ?? p.episode.screenshotUri ?? ""
            m.isSeries = 1
            m.seriesNumber = p.episode.seriesNumber
            m.catalogId = p.series.catalogId ?? "series_\(p.series.rawId)"
        }
        return m
    }
}

/// The address the player loads and what is known about it.
public struct ResolvedStream: Equatable, Sendable {
    public var url: String
    public var isHls: Bool
    /// "mkv", "mp4", when the file says so.
    public var container: String?

    public init(url: String, isHls: Bool, container: String? = nil) {
        self.url = url
        self.isHls = isHls
        self.container = container
    }
}

/// Which player can play a stream. Apple's own (AVPlayer) opens HLS and the MP4 family; it has no
/// reader for Matroska, a bare transport stream, AVI and the like.
public enum StreamFormat {
    private static let system: Set<String> = ["mp4", "m4v", "mov", "3gp"]
    private static let other: Set<String> = ["mkv", "webm", "avi", "ts", "m2ts", "mts", "mpg", "mpeg", "flv", "wmv", "asf", "vob", "ogm"]

    /// nil: not known from its name.
    public static func isForSystemPlayer(_ stream: ResolvedStream) -> Bool? {
        if stream.isHls { return true }
        guard let container = stream.container?.lowercased() else { return nil }
        if system.contains(container) { return true }
        return other.contains(container) ? false : nil
    }

    /// The type AVPlayer is told, as the server's addresses have no file name.
    public static func mimeType(of stream: ResolvedStream) -> String? {
        if stream.isHls { return "application/vnd.apple.mpegurl" }
        switch stream.container?.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        default: return nil
        }
    }
}

/// Turns what is to be played into an address; asked again when the stream answers 401 or 403
/// (Android: playback/DefaultStreamResolver.kt).
public actor StreamResolver {
    private let api: PortalApi
    private let wantsDirectLive: @Sendable () async -> Bool
    private var known: [String: ResolvedStream] = [:]

    /// `wantsDirectLive`: Settings, "Direct live streams". Live TV then asks to be sent straight to
    /// the provider; the server decides whether it does.
    public init(api: PortalApi, wantsDirectLive: @escaping @Sendable () async -> Bool = { false }) {
        self.api = api
        self.wantsDirectLive = wantsDirectLive
    }

    private static let relayed = Pattern(#"([?&])proxy=1(?=&|$)"#)

    public func resolve(_ session: PlaybackSession, fresh: Bool = false) async throws -> ResolvedStream {
        if case .live(let channel, _) = session {
            guard let cmd = channel.cmd?.trimmed.nonBlank else { throw ApiError.malformed("Channel has no stream URL") }
            var url = ImageAddress.stream(cmd, server: try await api.server())
            if await wantsDirectLive() { url = Self.relayed.replacingAll(in: url) { ($0.groups[1] ?? "") + "proxy=0" } }
            return ResolvedStream(url: url, isHls: true)
        }
        let server = try await api.server()
        let key = server + session.key
        if !fresh, let stream = known[key] { return stream }
        let cmd = try await api.playLink(Self.linkQuery(for: session))
        let stream = ResolvedStream(
            url: ImageAddress.stream(cmd, server: server), isHls: cmd.lowercased().contains("m3u8"),
            container: Self.file(of: session)?.containerExtension?.nonBlank
        )
        known[key] = stream
        return stream
    }

    private static func file(of session: PlaybackSession) -> MediaItem? {
        switch session {
        case .live: return nil
        case .movie(let m): return m.file
        case .episode(let e): return e.file
        }
    }

    static func linkQuery(for session: PlaybackSession) -> Query {
        switch session {
        case .live: return []
        case .movie(let m):
            return [
                ("id", m.file.id), ("title", session.label.nonBlank), ("category", (m.item.labelCategory ?? m.category)?.nonBlank),
                ("itemId", m.item.id.nonBlank), ("itemType", "movie"),
            ]
        case .episode(let e):
            let category = e.series.labelCategory ?? e.episode.labelCategory ?? e.category
            return [
                ("id", e.file.id), ("series", e.episode.seriesNumber.map(String.init)), ("title", session.label.nonBlank),
                ("category", category?.nonBlank), ("itemId", e.episode.id.nonBlank), ("itemType", "episode"),
            ]
        }
    }
}

/// Saves positions while something plays: at most every 30 seconds, at once on pause and on
/// leaving, never for Live TV (Android: playback/DefaultProgressReporter.kt).
public actor WatchReporter {
    private let save: @Sendable (ProgressRecord) async throws -> Void
    private let read: @Sendable () async throws -> [ProgressRecord]
    private let now: @Sendable () -> Date
    private var active: String?
    private var savedAt = Date.distantPast
    private var savedPositionMs: Int64?
    private var isSaving = false
    /// A movie's older row under its file's id, kept in step: movie to row.
    private var olderRows: [String: String] = [:]

    public init(api: PortalApi, now: @escaping @Sendable () -> Date = { Date() }) {
        self.init(save: { try await api.save($0) }, read: { try await api.progress() }, now: now)
    }

    init(
        save: @escaping @Sendable (ProgressRecord) async throws -> Void,
        read: @escaping @Sendable () async throws -> [ProgressRecord], now: @escaping @Sendable () -> Date
    ) {
        self.save = save
        self.read = read
        self.now = now
    }

    /// Once a second while playing.
    public func playing(_ session: PlaybackSession, positionMs: Int64, durationMs: Int64) async {
        if session.isLive { return }
        let time = now()
        guard session.key == active else {
            // A new title: its 30 seconds start now.
            active = session.key
            savedAt = time
            savedPositionMs = nil
            return
        }
        guard time.timeIntervalSince(savedAt) * 1000 >= Double(ProgressRules.saveEveryMs), !isSaving,
              ProgressRules.isSavable(positionMs: positionMs, durationMs: durationMs) else { return }
        savedAt = time
        if let last = savedPositionMs, abs(positionMs - last) < ProgressRules.minMoveMs { return }
        savedPositionMs = positionMs
        isSaving = true
        await write(session, positionMs: positionMs, durationMs: durationMs, completed: false)
        isSaving = false
    }

    /// Paused, left or stopped.
    public func flush(_ session: PlaybackSession, positionMs: Int64, durationMs: Int64) async {
        if session.isLive { return }
        active = session.key
        savedAt = now()
        guard ProgressRules.isSavable(positionMs: positionMs, durationMs: durationMs) else { return }
        await write(session, positionMs: positionMs, durationMs: durationMs, completed: false)
    }

    /// Watched to 90 % or to the end.
    public func completed(_ session: PlaybackSession, durationMs: Int64) async {
        await write(session, positionMs: durationMs, durationMs: durationMs, completed: true)
    }

    public func resumeMs(for session: PlaybackSession) async -> Int64? {
        guard !session.isLive, let rows = try? await read() else { return nil }
        guard case .movie(let m) = session else {
            // An episode goes on from its own row: the series' can be another episode's.
            return ProgressRules.resumeMs(of: rows.first { $0.mediaId == session.progressIds.first })
        }
        let row = ProgressRules.movieRow(in: rows, movie: m.item.id)
        if let row, row.mediaId != m.item.id { olderRows[m.item.id] = row.mediaId }
        return ProgressRules.resumeMs(of: row)
    }

    private func write(_ session: PlaybackSession, positionMs: Int64, durationMs: Int64, completed: Bool) async {
        guard let meta = session.progressMeta(positionMs: positionMs, durationMs: durationMs, now: now()) else { return }
        var ids = session.progressIds
        if case .movie(let m) = session, let older = olderRows[m.item.id] { ids.append(older) }
        for id in ids {
            // A save that fails is made good by the next one.
            try? await save(ProgressRecord(mediaId: id, progress: Double(max(positionMs, 0)) / 1000, completed: completed, meta: meta))
        }
    }
}
