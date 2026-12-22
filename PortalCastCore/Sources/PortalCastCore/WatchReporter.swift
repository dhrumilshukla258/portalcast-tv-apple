import Foundation

/// What a show goes on with, once that is looked up.
public enum NextLookup: Equatable, Sendable {
    /// The show's row at the episode to go on with.
    case next(ProgressRecord)
    case finished
    /// It could not be told now.
    case unknown
}

/// Saves positions while something plays, at most every 30 seconds, at once on pause and on leaving;
/// never for Live TV. An episode has two rows, its file's and its show's. How they are read:
/// `ShowProgress`; how they get to the server: `ProgressOutbox` (Android:
/// playback/DefaultProgressReporter.kt).
@ProgressActor
public final class WatchReporter {
    /// Playback waits this long for the saved position, then starts without it.
    private static let startWaits: Duration = .seconds(5)

    /// A show's lists, for what follows an episode; nil when one did not load.
    struct Lists: Sendable {
        var seasons: @Sendable (_ series: String, _ category: String?) async -> [MediaItem]? = { _, _ in nil }
        var episodes: @Sendable (_ series: String, _ season: String, _ page: Int, _ category: String?) async -> Paged<MediaItem>? = { _, _, _, _ in nil }
    }

    /// For removing a card: the rows as stored, and taking one away.
    struct Store: Sendable {
        var rows: @Sendable () async throws -> [ProgressRecord] = { [] }
        var delete: @Sendable (_ id: String) async throws -> Void = { _ in }
    }

    public nonisolated let outbox: ProgressOutbox
    private let save: @Sendable (ProgressRecord) async throws -> Void
    private let store: Store
    private let read: @Sendable () async throws -> [ProgressRecord]
    private let lists: Lists
    private let timing: ProgressTiming

    private var active: String?
    private var savedAt = Date.distantPast
    private var savedPositionMs: Int64?
    /// A movie's older row under its file's id, kept in step: movie to row.
    private var olderRows: [String: String] = [:]
    private var playback: Playback?

    @ProgressActor
    private final class Playback {
        let key: String
        /// Its saved position is known, or the viewer chose one: it may be saved.
        var isKnown: Bool
        var hasStarted: Bool
        /// What was known when it started: the marks to send along (older servers drop them).
        var rows: [ProgressRecord] = []
        /// A saved position that came too late to start from: kept until playback has passed it.
        var place = 0.0
        var saved: Double?
        var waiting: [CheckedContinuation<Void, Never>] = []

        init(key: String, isChosen: Bool) {
            self.key = key
            isKnown = isChosen
            hasStarted = isChosen
        }

        func tell() {
            let told = waiting
            waiting = []
            told.forEach { $0.resume() }
        }
    }

    public nonisolated convenience init(api: PortalApi, kept: (any KeptProgress)? = nil) {
        self.init(
            save: { try await api.save($0) }, read: { try await api.progress() },
            lists: Lists(
                seasons: { try? await api.seasons(of: $0, category: $1) },
                episodes: { try? await api.episodes(of: $0, season: $1, page: $2, category: $3) }
            ),
            store: Store(rows: { try await api.storedProgress() }, delete: { try await api.deleteProgress(of: $0) }),
            kept: kept, serverNow: { api.serverTime.nowMs() }
        )
    }

    nonisolated init(
        save: @escaping @Sendable (ProgressRecord) async throws -> Void, read: @escaping @Sendable () async throws -> [ProgressRecord],
        lists: Lists = Lists(), store: Store = Store(), kept: (any KeptProgress)? = nil, timing: ProgressTiming = ProgressTiming(),
        serverNow: (@Sendable () -> Int64)? = nil
    ) {
        self.save = save
        self.read = read
        self.lists = lists
        self.store = store
        self.timing = timing
        outbox = ProgressOutbox(
            save: save, read: read, kept: kept, timing: timing, serverNow: serverNow ?? { ServerTime.ms(timing.now()) }
        )
    }

    // MARK: A playback begins

    @discardableResult
    private func start(_ session: PlaybackSession, isChosen: Bool) -> Playback {
        let p = Playback(key: session.key, isChosen: isChosen)
        playback?.tell()
        playback = p
        _ = timing.start { [self] in
            var failures = 0
            while playback === p, !Task.isCancelled {
                if let rows = try? await read() {
                    let saved = savedPosition(session, in: rows)
                    if p.hasStarted, !isChosen { p.place = saved }
                    p.rows = rows
                    p.isKnown = true
                    p.saved = saved
                    p.tell()
                    return
                }
                do { try await timing.sleep(ProgressTiming.pause(after: failures)) } catch { return }
                failures += 1
            }
        }
        return p
    }

    /// `session`'s playback; nil when another one runs. One that nobody announced starts here.
    private func current(_ session: PlaybackSession) -> Playback? {
        guard let playback else { return start(session, isChosen: true) }
        return playback.key == session.key ? playback : nil
    }

    /// The viewer picked where it starts.
    public func positionChosen(_ session: PlaybackSession) {
        if !session.isLive { start(session, isChosen: true) }
    }

    /// Where it goes on, nil from the start. Asked once, when it begins.
    public func resumeMs(for session: PlaybackSession) async -> Int64? {
        if session.isLive { return nil }
        let p = start(session, isChosen: false)
        let timeout = timing.start { [timing] in
            try? await timing.sleep(Self.startWaits)
            p.tell()
        }
        await withCheckedContinuation { p.waiting.append($0) }
        timeout.cancel()
        p.hasStarted = true
        guard p.isKnown, let saved = p.saved, saved > 0 else { return nil }
        return Int64(saved * 1000)
    }

    private func savedPosition(_ session: PlaybackSession, in rows: [ProgressRecord]) -> Double {
        switch session {
        case .live: return 0
        case .episode(let e): return ShowProgress.savedPosition(rows, file: e.file.id)
        case .movie(let m):
            guard let row = ProgressRules.movieRow(in: rows, movie: m.item.id) else { return 0 }
            if row.mediaId != m.item.id { olderRows[m.item.id] = row.mediaId }
            return ProgressRules.resumeMs(of: row).map { Double($0) / 1000 } ?? 0
        }
    }

    // MARK: Saving

    /// Once a second while playing.
    public func playing(_ session: PlaybackSession, positionMs: Int64, durationMs: Int64) {
        if session.isLive { return }
        let time = timing.now()
        guard session.key == active else {
            // A new title: its 30 seconds start now.
            active = session.key
            savedAt = time
            savedPositionMs = nil
            return
        }
        guard time.timeIntervalSince(savedAt) * 1000 >= Double(ProgressRules.saveEveryMs),
              ProgressRules.isSavable(positionMs: positionMs, durationMs: durationMs) else { return }
        savedAt = time
        if let last = savedPositionMs, abs(positionMs - last) < ProgressRules.minMoveMs { return }
        savedPositionMs = positionMs
        save(session, positionMs: positionMs, durationMs: durationMs)
    }

    /// Paused, left or stopped. Returns once it is stored, or cannot be now.
    public func flush(_ session: PlaybackSession, positionMs: Int64, durationMs: Int64) async {
        // Late, for a playback that another one followed: that one's place and pace stay as they are.
        if session.isLive || current(session) == nil { return }
        active = session.key
        savedAt = timing.now()
        guard ProgressRules.isSavable(positionMs: positionMs, durationMs: durationMs) else { return }
        save(session, positionMs: positionMs, durationMs: durationMs)
        _ = await outbox.stored()
    }

    private func save(_ session: PlaybackSession, positionMs: Int64, durationMs: Int64) {
        let seconds = Double(max(positionMs, 0)) / 1000
        guard let meta = session.progressMeta(positionMs: positionMs, durationMs: durationMs, now: timing.now()),
              let p = current(session), p.isKnown, seconds >= p.place else { return }
        p.place = 0
        func row(_ id: String, _ meta: ProgressMeta) -> ProgressRecord { ProgressRecord(mediaId: id, progress: seconds, meta: meta) }
        guard case .episode(let e) = session else { return outbox.put(rowIds(of: session).map { row($0, meta) }) }
        var show = row(e.series.id, meta)
        let also = ShowProgress.alsoWatched(p.rows, series: e.series.id)
        show.meta.alsoWatched = also.isEmpty ? nil : also
        var file = row(e.file.id, meta)
        // Finished before: it says so while it is watched again.
        if ShowProgress.episodeStates(p.rows)[e.file.id]?.isWatched == true { file.meta.watched = true }
        outbox.put(e.file.id == e.series.id ? [show] : [file, show])
    }

    /// A movie's rows: its own, and an older one under its file's id.
    private func rowIds(of session: PlaybackSession) -> [String] {
        guard case .movie(let m) = session else { return [] }
        return ShowProgress.distinct([m.item.id, olderRows[m.item.id]].compactMap { $0 })
    }

    // MARK: Continue Watching

    /// Takes a card off Continue Watching; what was watched stays marked. Everything on its way is stored
    /// first, or it would bring the card back.
    public func removeCard(_ id: String) async throws {
        guard await outbox.settle() else { throw ApiError.network(reason: "progress could not be stored") }
        let removal = ShowProgress.removal(of: id, from: try await store.rows())
        for id in removal.remove { try await store.delete(id) }
        for row in removal.write { try await save(row) }
    }

    // MARK: Finished

    /// Watched to 90 % or to the end. Returns once it is stored and the next episode looked up, which
    /// can take long: the player does not wait for it.
    public func completed(_ session: PlaybackSession, durationMs: Int64) async {
        let seconds = Double(max(durationMs, 0)) / 1000
        guard !session.isLive, let meta = session.progressMeta(positionMs: durationMs, durationMs: durationMs, now: timing.now()) else { return }
        func row(_ id: String, isCompleted: Bool) -> ProgressRecord {
            ProgressRecord(mediaId: id, progress: seconds, completed: isCompleted, meta: meta)
        }
        guard case .episode(let e) = session else {
            outbox.put(rowIds(of: session).map { row($0, isCompleted: true) })
            _ = await outbox.stored()
            return
        }
        // The file's row (none when it has the series' id), then the show's, at the finished episode
        // until the next one is looked up.
        let show = e.series.id
        let isOwn = e.file.id == show
        let also = ShowProgress.distinct(
            ShowProgress.alsoWatched(current(session)?.rows ?? [], series: show) + (isOwn ? [e.file.id, e.episode.id] : [])
        )
        var ended = row(show, isCompleted: false)
        ended.meta.ended = true
        ended.meta.alsoWatched = also.isEmpty ? nil : also
        outbox.put(isOwn ? [ended] : [row(e.file.id, isCompleted: true), ended])
        let since = outbox.turn
        // A task of its own: the player may close now. However long storing it takes, the show stays
        // at this episode until then.
        await timing.start { [self] in
            while !(await outbox.stored()) { if Task.isCancelled { return } }
            if outbox.isNewer(than: since, show) { return }
            _ = await lookUp(show, loaded: e.siblings, category: e.category ?? e.series.categoryId)
        }.value
    }

    /// The show's row stayed at a finished episode, and its card or page is opened.
    public func lookUpNext(series: String, loaded: [MediaItem] = []) async -> NextLookup {
        await lookUp(series, loaded: loaded, category: nil)
    }

    private func lookUp(_ series: String, loaded: [MediaItem], category: String?) async -> NextLookup {
        let since = outbox.turn
        guard await outbox.stored(), let rows = try? await read() else { return .unknown }
        playback?.rows = rows
        guard let row = ShowProgress.continueRow(rows, series: series) else { return .finished }
        guard ShowProgress.isEnded(row) else { return .next(row) }
        let meta = row.meta
        let show = meta.mediaId?.nonBlank ?? row.mediaId
        let watched = Set(ShowProgress.episodeStates(rows).filter { $0.value.isWatched }.keys)
        let (from, lists) = (category ?? meta.categoryId, lists)
        let next = await NextEpisode.find(
            after: [meta.episodeCardId, meta.playbackFileId, meta.id].lazy.compactMap { $0?.nonBlank }.first ?? "",
            title: meta.episodeTitle, season: meta.seasonId ?? "", loaded: loaded, isWatched: { watched.contains($0) },
            seasons: { await lists.seasons(show, from) }, page: { await lists.episodes(show, $0, $1, from) }
        )
        // Something else of this show was saved meanwhile: that is newer.
        if next == .unknown || outbox.isNewer(than: since, show) { return .unknown }
        var done = meta
        done.ended = nil
        done.watched = nil
        done.mirrorOf = nil
        guard case .found(let episode, let season) = next else {
            let length = meta.duration.flatMap { $0 > 0 ? $0 : nil } ?? row.progress
            outbox.put([ProgressRecord(mediaId: show, progress: length, completed: true, meta: done)])
            return .finished
        }
        // At the next episode, not started.
        done.id = episode.id
        done.playbackFileId = episode.id
        done.itemId = episode.id
        done.episodeCardId = episode.id
        done.seasonId = season
        done.currentTime = 0
        done.duration = 0
        done.progressPercent = 0
        done.timestamp = ServerTime.ms(timing.now())
        done.episodeTitle = PlaybackSession.title(of: episode)
        done.seriesNumber = episode.seriesNumber
        let showRow = ProgressRecord(mediaId: show, progress: 0, meta: done)
        outbox.put([showRow])
        return .next(showRow)
    }
}
