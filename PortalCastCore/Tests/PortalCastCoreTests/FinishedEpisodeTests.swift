import Foundation
import XCTest
@testable import PortalCastCore

/// Runs its jobs one after another on one thread, and knows when there is nothing left to do.
private final class TestLoop: TaskExecutor, @unchecked Sendable {
    private let queue = DispatchQueue(label: "test-loop")
    private let lock = NSLock()
    private var jobs = 0

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        lock.withLock { jobs += 1 }
        queue.async {
            job.runSynchronously(on: self.asUnownedTaskExecutor())
            self.lock.withLock { self.jobs -= 1 }
        }
    }

    /// Everything that could go on has: what is left waits for time to pass.
    func settle() {
        while lock.withLock({ jobs }) > 0 { queue.sync {} }
    }
}

/// Time that passes only when told to.
private final class TestTime: @unchecked Sendable {
    private struct Sleeper {
        let id: Int
        let due: Int64
        let continuation: CheckedContinuation<Void, any Error>
    }

    let loop = TestLoop()
    private let lock = NSLock()
    private var sleepers: [Sleeper] = []
    private var cancelled: Set<Int> = []
    private var ids = 0
    private var passed: Int64 = 0

    var nowMs: Int64 { lock.withLock { passed } }

    func sleep(_ duration: Duration) async throws {
        let ms = duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000
        let id = lock.withLock {
            ids += 1
            return ids
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let isCancelled = lock.withLock {
                    if cancelled.remove(id) != nil { return true }
                    sleepers.append(Sleeper(id: id, due: passed + ms, continuation: continuation))
                    return false
                }
                if isCancelled { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let sleeper = lock.withLock { () -> Sleeper? in
                guard let i = sleepers.firstIndex(where: { $0.id == id }) else {
                    cancelled.insert(id)
                    return nil
                }
                return sleepers.remove(at: i)
            }
            sleeper?.continuation.resume(throwing: CancellationError())
        }
    }

    func advance(byMs ms: Int64) {
        let end = nowMs + ms
        while true {
            loop.settle()
            let next = lock.withLock { () -> Sleeper? in
                guard let i = sleepers.indices.min(by: { (sleepers[$0].due, sleepers[$0].id) < (sleepers[$1].due, sleepers[$1].id) }),
                      sleepers[i].due <= end else { return nil }
                passed = max(passed, sleepers[i].due)
                return sleepers.remove(at: i)
            }
            guard let next else { break }
            next.continuation.resume()
        }
        lock.withLock { passed = end }
    }
}

/// What a viewer sees after watching a show: every step goes through the real reporter into a store of
/// rows, read by the real readers. The same file runs in the Android and the web app
/// (Android: FinishedEpisodeCasesTest.kt).
final class FinishedEpisodeTests: XCTestCase {
    private struct Episode {
        let key: String, id: String, file: String, name: String, seasonId: String

        var item: MediaItem {
            var item = MediaItem(id: id, name: name)
            item.seriesNumber = 1
            return item
        }

        func field(_ name: String) -> String? { ["id": id, "file": file, "name": self.name][name] }
    }

    /// A show and its lists, a page at a time. Only touched on the loop, or while that rests.
    private final class Show: @unchecked Sendable {
        let id: String
        let title: String
        let isOnly: Bool
        let episodes: [Episode]
        private let seasons: [MediaItem]
        private let lists: [String: [MediaItem]]
        private let pageSize: Int
        var isFailing = false
        private(set) var requests = 0

        init(_ json: JSONValue) {
            id = json.string("id")
            title = json.string("title")
            isOnly = json["only"] == .bool(true)
            pageSize = 2
            let list = json.list("seasons")
            episodes = list.flatMap { s in
                s.list("episodes").map {
                    Episode(key: $0.string("key"), id: $0.string("id"), file: $0.string("file"), name: $0.string("name"), seasonId: s.string("id"))
                }
            }
            seasons = list.map {
                var season = MediaItem(id: $0.string("id"), name: "")
                season.seasonNumber = $0.int("number")
                return season
            }
            lists = Dictionary(grouping: episodes, by: \.seasonId).mapValues { $0.map(\.item) }
        }

        init(season: String, episodes: [MediaItem], pageSize: Int) {
            (id, title, isOnly, self.episodes) = ("s", "", false, [])
            seasons = [MediaItem(id: season, name: "Season 1")]
            lists = [season: episodes]
            self.pageSize = pageSize
        }

        func episode(_ key: String) -> Episode { episodes.first { $0.key == key }! }

        func allSeasons() -> [MediaItem]? {
            requests += 1
            return isFailing ? nil : seasons
        }

        func page(_ season: String, _ page: Int) -> Paged<MediaItem>? {
            requests += 1
            guard !isFailing, let all = lists[season] else { return nil }
            return Paged(data: Array(all.dropFirst((page - 1) * pageSize).prefix(pageSize)), totalItems: all.count)
        }
    }

    /// What one device keeps.
    private final class Device: KeptProgress, @unchecked Sendable {
        var rows: [Unsent] = []
        func load(owner: String) async -> [Unsent] { rows }
        func keep(_ rows: [Unsent], owner: String) { self.rows = rows }
    }

    /// One app of the viewer: its reporter, and all it started.
    private final class App: @unchecked Sendable {
        let reporter: WatchReporter
        private let tasks: Tasks

        final class Tasks: @unchecked Sendable {
            var all: [Task<Void, Never>] = []
        }

        init(_ viewer: Viewer, device: Device, aheadMs: Int64) {
            let (time, tasks) = (viewer.time, Tasks())
            self.tasks = tasks
            let timing = ProgressTiming(
                now: { Date(timeIntervalSince1970: Double(viewer.clock + aheadMs) / 1000) }, sleep: { try await time.sleep($0) },
                start: { work in
                    let task = Task(executorPreference: time.loop) { await work() }
                    tasks.all.append(task)
                    return task
                }
            )
            let show = viewer.show
            reporter = WatchReporter(
                save: { try await viewer.save($0) }, read: { try await viewer.read() },
                lists: .init(seasons: { _, _ in show.allSeasons() }, episodes: { _, season, page, _ in show.page(season, page) }),
                kept: device, timing: timing, serverNow: { viewer.clock }
            )
        }

        func quit() { tasks.all.forEach { $0.cancel() } }
    }

    /// One viewer's stored rows (the server's store) and the steps on them.
    private final class Viewer: @unchecked Sendable {
        let time = TestTime()
        let show: Show
        private let file: JSONValue
        /// It does not keep marks by itself.
        private let isOldServer: Bool
        private let clockAhead: JSONValue?
        private var ids: [String] = []
        private var stored: [String: ProgressRecord] = [:]
        /// The rows' clock: the time that passed, and a second for each write.
        private var written = Int64(1_767_225_600_000)
        private let durationMs: Int64
        private var failing: JSONValue?
        private var left: [String: Int] = [:]
        /// The next write takes a while.
        private var isSlow = false
        private var devices: [String: Device] = [:]
        private var apps: [String: App] = [:]

        init(_ file: JSONValue, _ show: Show, isOldServer: Bool, clockAhead: JSONValue?) {
            self.file = file
            self.show = show
            self.isOldServer = isOldServer
            self.clockAhead = clockAhead
            durationMs = Int64(file.int("durationSec") ?? 0) * 1000
        }

        var clock: Int64 { written + time.nowMs }
        var all: [ProgressRecord] { ids.compactMap { stored[$0] } }
        var rows: [ProgressRecord] { ShowProgress.currentRows(all) }

        private func app(_ s: JSONValue) -> App {
            let name = s["device"]?.text ?? "a"
            if let app = apps[name] { return app }
            let device = devices[name] ?? Device()
            devices[name] = device
            let app = App(self, device: device, aheadMs: Int64(clockAhead?.int(name) ?? 0) * 1000)
            apps[name] = app
            return app
        }

        func close() {
            apps.values.forEach { $0.quit() }
            time.loop.settle()
        }

        // MARK: The network

        /// What the step says of it: a request that fails, or never answers.
        private func request(_ kind: String) async throws {
            let down = ApiError.network(reason: "not now")
            if let n = left["hang." + kind], n > 0 {
                left["hang." + kind] = n - 1
                try await time.sleep(.seconds(15))
                throw down
            }
            if failing?[kind] == .bool(true) { throw down }
            guard let n = left["fail." + kind], n > 0 else { return }
            left["fail." + kind] = n - 1
            throw down
        }

        func read() async throws -> [ProgressRecord] {
            try await request("get")
            return rows
        }

        func save(_ record: ProgressRecord) async throws {
            try await request("put")
            if let status = failing?.int("status") {
                throw status == 403 ? ApiError.forbidden("") : ApiError.http(status: status, message: "", code: nil)
            }
            if isSlow {
                isSlow = false
                try await time.sleep(.milliseconds(5))
            }
            put(record)
        }

        /// Marks are kept as the server keeps them (portalcast-server viewer_writes.rs keep_marks).
        private func put(_ new: ProgressRecord) {
            written += 1000
            var record = new
            if let before = stored[new.mediaId], !isOldServer {
                let had = before.meta
                let isHandedOver = had.type == "series" && before.progress <= 2 && had.itemId == new.mediaId
                    && !(had.playbackFileId ?? "").isEmpty && had.playbackFileId != had.itemId
                let hasMark = before.completed || had.watched == true || isHandedOver
                if hasMark, !new.completed { record.meta.watched = true }
                if hasMark, let card = had.episodeCardId, new.meta.episodeCardId == nil, !(had.itemId ?? "").isEmpty, new.meta.itemId == had.itemId {
                    record.meta.episodeCardId = card
                }
                let also = had.alsoWatched ?? []
                if !also.isEmpty { record.meta.alsoWatched = ShowProgress.distinct(also + (new.meta.alsoWatched ?? [])) }
            }
            record.updatedAt = Date(timeIntervalSince1970: Double(clock) / 1000)
                .formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            if stored.updateValue(record, forKey: new.mediaId) == nil { ids.append(new.mediaId) }
        }

        private func remove(_ id: String) {
            stored[id] = nil
            ids.removeAll { $0 == id }
        }

        // MARK: Rows as the file writes them

        private static let hole = Pattern(#"\{(\w+)(?:\.(\w+))?\}"#)

        /// {series}, {title}, {1x2.id}...; {ep.*}, {next.*} and {season} for old rows.
        func fill(_ json: JSONValue, _ ep: Episode? = nil, _ next: Episode? = nil) throws -> JSONValue {
            let text = String(decoding: try JSONEncoder().encode(json), as: UTF8.self)
            let filled = Self.hole.replacingAll(in: text) { m in
                let (name, field) = (m.groups[1] ?? "", m.groups[2] ?? "")
                switch name {
                case "series": return show.id
                case "title": return show.title
                case "season": return ep?.seasonId ?? ""
                case "ep": return ep?.field(field) ?? ""
                case "next": return next?.field(field) ?? ""
                default: return show.episode(name).field(field) ?? ""
                }
            }
            return try JSONDecoder().decode(JSONValue.self, from: Data(filled.utf8))
        }

        private func putAll(_ rows: JSONValue?, _ ep: Episode? = nil, _ next: Episode? = nil) throws {
            for record in try fill(rows ?? .array([]), ep, next).decoded(as: [ProgressRecord].self) { put(record) }
        }

        // MARK: Steps

        private func session(_ e: Episode) -> PlaybackSession {
            .episode(.init(
                series: MediaItem(id: show.id, name: show.title), seasonId: e.seasonId, episode: e.item, file: MediaItem(id: e.file),
                siblings: show.episodes.filter { $0.seasonId == e.seasonId }.prefix(2).map(\.item), category: nil, seasonNumber: nil
            ))
        }

        func step(_ s: JSONValue) {
            failing = s["fail"]
            left = [:]
            for what in ["fail", "hang"] {
                for kind in ["get", "put"] {
                    if case .int(let n)? = s[what]?[kind] { left["\(what).\(kind)"] = Int(n) }
                }
            }
            show.isFailing = s["fail"]?["lookup"] != nil
            let quits = s["quits"] != nil
            let isOpened = apps[s["device"]?.text ?? "a"] == nil
            let app = app(s)
            // Told, not waited for: what is stored by the end of the minute is.
            let task = Task(executorPreference: time.loop) {
                // As the app does when it starts: only then it is known whose rows are kept.
                if isOpened { await app.reporter.outbox.resume(owner: "viewer") }
                do { try await self.run(s, app) } catch is CancellationError {} catch { XCTFail("\(s): \(error)") }
            }
            time.advance(byMs: quits ? 10_000 : 60_000)
            if quits {
                app.quit()
                apps[s["device"]?.text ?? "a"] = nil
            }
            task.cancel()
            time.loop.settle()
            failing = nil
            left = [:]
            show.isFailing = false
        }

        private func run(_ s: JSONValue, _ app: App) async throws {
            let ep = s["episode"]?.text.map { show.episode($0) }
            let reporter = app.reporter
            func save() async {
                await reporter.flush(session(ep!), positionMs: durationMs * Int64(s.int("percent") ?? 0) / 100, durationMs: durationMs)
            }
            switch s.string("do") {
            case "watch":
                if s["chosen"] != nil { await reporter.positionChosen(session(ep!)) } else { _ = await reporter.resumeMs(for: session(ep!)) }
                await save()
            case "on": await save()
            case "finish": await reporter.completed(session(ep!), durationMs: durationMs)
            case "restart": await reporter.outbox.resume(owner: "viewer")
            case "expired": await reporter.outbox.forget()
            case "signOut": await reporter.outbox.signedOut()
            case "notWatched":
                // DELETE /api/user/watched/<id>.
                let id = "series_" + show.id
                remove("watched:" + id)
                for r in all where (r.meta.catalogId ?? "series_" + r.mediaId) == id || (r.meta.type == "series" && r.meta.mediaId == show.id) {
                    remove(r.mediaId)
                }
            case "old": try putAll(file["oldRows"]?[s.string("rows")], ep, s["next"]?.text.map { show.episode($0) })
            case "together":
                isSlow = true
                var tasks: [Task<Void, any Error>] = []
                for x in s.list("steps") {
                    tasks.append(Task(executorPreference: time.loop) { try await self.run(x, app) })
                    // The next one starts once this app was told, not once it is stored.
                    try await time.sleep(.milliseconds(1))
                }
                for task in tasks { try await task.value }
            case "lookUp": _ = await reporter.lookUpNext(series: show.id)
            case "write": try putAll(s["rows"])
            case "markWatched": markWatched()
            case "remove":
                guard let card = ShowProgress.continueRows(rows).first else { return XCTFail("no card to remove") }
                let removal = ShowProgress.removal(of: card.mediaId, from: all)
                removal.remove.forEach(remove)
                removal.write.forEach(put)
            default: XCTFail("unknown step \(s)")
            }
        }

        /// PUT /api/user/watched.
        private func markWatched() {
            let id = "series_" + show.id
            for var r in all where !r.completed && (r.meta.catalogId ?? "series_" + r.mediaId) == id {
                r.completed = true
                put(r)
            }
            var meta = ProgressMeta()
            meta.catalogId = id
            meta.type = "series"
            meta.title = show.title
            meta.markedWatched = true
            put(ProgressRecord(mediaId: "watched:" + id, completed: true, meta: meta))
        }
    }

    // MARK: The cases

    func testAFinishedEpisodeKeepsItsMarkAndTheShowGoesOnWithTheNext() throws {
        let file: JSONValue = try Fixture.read("shared-cases/finished-episode")
        let cases = file.list("cases")
        XCTAssertEqual(cases.count, 89, "the file is Android's, unchanged")
        // Every mismatch of every scenario, told at the end.
        var wrong: [String] = []
        var runs = 0
        for c in cases {
            let only = c["shows"].map { _ in c.list("shows").compactMap(\.text) }
            for json in file.list("shows") {
                let show = Show(json)
                guard only.map({ $0.contains(show.id) }) ?? !show.isOnly else { continue }
                runs += 1
                let viewer = Viewer(file, show, isOldServer: c["oldServer"] != nil, clockAhead: c["clockAheadSec"])
                for s in c.list("steps") { viewer.step(s) }
                viewer.close()
                let found = try mismatches(c, show, viewer)
                guard !found.isEmpty else { continue }
                wrong.append("\(c.string("name")) (\(show.title))")
                wrong += found.map { "    " + $0 }
                wrong += viewer.all.map { "      \($0.mediaId) at \($0.updatedAt ?? "-"): \($0.progress) s, completed \($0.completed), \($0.meta)" }
            }
        }
        print("Finished episodes: \(cases.count) scenarios, \(runs) runs, \(wrong.isEmpty ? "all as wanted" : "\(wrong.count) lines of differences")")
        if !wrong.isEmpty { XCTFail("\n" + wrong.joined(separator: "\n")) }
    }

    private func mismatches(_ c: JSONValue, _ show: Show, _ viewer: Viewer) throws -> [String] {
        var out: [String] = []
        func check<T: Equatable>(_ what: String, _ want: T, _ got: T) {
            if want != got { out.append("\(what): wanted \(want), got \(got)") }
        }
        let rows = viewer.rows
        let cards = ShowProgress.continueRows(rows)
        let wanted = c.list("cards")
        let wantedTexts = wanted.map { w -> String in
            let at = w.int("atSec") ?? 0
            if let other = w["movie"]?.text ?? w["other"]?.text { return "\(other) at \(at)" }
            let episode = show.episode(w.string("episode"))
            return "\(at > 0 ? episode.file : episode.id) at \(at)"
        }
        check("cards", wantedTexts, cards.map { "\(ShowProgress.pointedId($0)) at \(Int($0.progress))" })
        for (card, w) in zip(cards, wanted) {
            guard let key = w["episode"]?.text else { continue }
            let isNotStarted = w.int("atSec") == 0
            check("the card's show", show.id, HomeRules.continueEntry(from: card)?.target.id)
            check("not started", isNotStarted, ShowProgress.isNotStarted(card))
            check("next one to be looked up", w["ended"] == .bool(true), ShowProgress.isEnded(card))
            // A next episode is played from its file's own row.
            if isNotStarted { check("plays at", w.int("playsAtSec") ?? 0, Int(ShowProgress.savedPosition(rows, file: show.episode(key).file))) }
        }
        if case .object(let positions)? = c["positions"] {
            for key in positions.keys.sorted() {
                check("position of \(key)", c["positions"]?.int(key), Int(ShowProgress.savedPosition(rows, file: show.episode(key).file)))
            }
        }

        let isByFile = c["byFile"] == .bool(true)
        let fractions = SeriesProgress.fractions(rows)
        check("watched", c.list("watched").compactMap(\.text).sorted(), show.episodes.filter { fractions[isByFile ? $0.file : $0.id] == 1 }.map(\.key).sorted())

        let row = SeriesProgress.continueRow(rows, series: show.id).flatMap { ShowProgress.isEnded($0) ? nil : $0 }
        let offered = row.flatMap { SeriesProgress.episode(for: $0.meta, in: show.episodes.map(\.item)) }
        check("offered", c["offered"]?.text.map { show.episode($0).id }, offered?.id)

        if let want = c["rows"], case .array(let filled) = try viewer.fill(want) {
            let texts = filled.map { r -> String in
                guard case .array(let parts) = r else { return "?" }
                return parts.map { $0.text ?? "" }.joined(separator: " | ")
            }
            check("rows", texts.sorted(), viewer.all.map { "\($0.mediaId) | \($0.completed) | \(ShowProgress.pointedId($0))" }.sorted())
        }
        return out
    }

    func testTheNextEpisodeInALongSeasonIsFoundInFewRequestsOrNotTold() async throws {
        let long = try XCTUnwrap(Fixture.read("shared-cases/finished-episode", as: JSONValue.self)["longSeason"])
        let cases = long.list("cases")
        XCTAssertFalse(cases.isEmpty)
        for c in cases {
            let inOrder = (1...(long.int("episodes") ?? 1)).map { MediaItem(id: "e\($0)", name: "Episode \($0). Day \($0)") }
            let show = Show(
                season: "long", episodes: c.string("order") == "newest" ? inOrder.reversed() : inOrder, pageSize: long.int("pageSize") ?? 1
            )
            let watched = Set(c.list("watched").compactMap(\.text).map { "e" + $0 })
            let next = await NextEpisode.find(
                after: "e" + c.string("finished"), title: nil, season: "long", loaded: [], isWatched: { watched.contains($0) },
                seasons: { show.allSeasons() }, page: { show.page($0, $1) }
            )
            let got: String?
            switch next {
            case .found(let episode, _): got = episode.id
            case .none: got = nil
            case .unknown: got = "unknown"
            }
            let want: String?
            switch c["next"] {
            case .string(let s)?: want = s
            case .int(let n)?: want = "e\(n)"
            default: want = nil
            }
            XCTAssertEqual(got, want, "\(c)")
            XCTAssertLessThanOrEqual(show.requests, long.int("maxRequests") ?? 0, "\(c)")
        }
    }

    // MARK: What the scenarios do not reach

    /// Rows that wait when it becomes known whose they are; and signing out takes them off the device.
    func testWhatWaitsIsKeptOnceTheViewerIsKnown() async {
        let device = Device()
        let down: @Sendable (ProgressRecord) async throws -> Void = { _ in throw ApiError.network(reason: "down") }
        let reporter = WatchReporter(save: down, read: { throw ApiError.network(reason: "down") }, kept: device)
        await reporter.outbox.put([ProgressRecord(mediaId: "m1", progress: 60)])
        XCTAssertTrue(device.rows.isEmpty, "whose is it?")
        await reporter.outbox.resume(owner: "viewer")
        XCTAssertEqual(device.rows.map(\.row.mediaId), ["m1"])
        await reporter.outbox.signedOut()
        XCTAssertTrue(device.rows.isEmpty)
    }

    /// The player saves while what the last run left is still being read: both are kept.
    func testARowSavedWhileTheOldOnesAreRead() async {
        final class Slow: KeptProgress, @unchecked Sendable {
            private let lock = NSLock()
            private var rows = [Unsent(row: ProgressRecord(mediaId: "old", progress: 60), at: 1)]
            var ids: [String] { lock.withLock { rows.map(\.row.mediaId) } }
            /// Reading begins, and goes on when the test says so: no time decides it.
            let began = AsyncStream<Void>.makeStream()
            let goOn = AsyncStream<Void>.makeStream()
            func load(owner: String) async -> [Unsent] {
                began.continuation.yield()
                for await _ in goOn.stream { break }
                return lock.withLock { rows }
            }
            func keep(_ rows: [Unsent], owner: String) { lock.withLock { self.rows = rows } }
        }
        let device = Slow()
        let reporter = WatchReporter(
            save: { _ in throw ApiError.network(reason: "down") }, read: { throw ApiError.network(reason: "down") }, kept: device
        )
        async let opened: Void = reporter.outbox.resume(owner: "viewer")
        for await _ in device.began.stream { break }
        await reporter.outbox.put([ProgressRecord(mediaId: "new", progress: 60)])
        XCTAssertEqual(device.ids, ["old"], "not written over")
        device.goOn.continuation.yield()
        await opened
        XCTAssertEqual(device.ids.sorted(), ["new", "old"])
        await reporter.outbox.forget()
    }

    func testRemovingACardKeepsWhatWasWatched() async throws {
        actor Rows {
            var all: [ProgressRecord]
            var steps: [String] = []
            init(_ all: [ProgressRecord]) { self.all = all }
            func save(_ row: ProgressRecord) { steps.append("write \(row.mediaId) \(row.completed)") }
            func delete(_ id: String) { steps.append("delete \(id)") }
        }
        var meta = ProgressMeta()
        (meta.type, meta.mediaId, meta.playbackFileId, meta.itemId, meta.catalogId) = ("series", "s1", "f2", "f2", "series_s1")
        var file = ProgressRecord(mediaId: "f2", progress: 300, meta: meta)
        file.meta.watched = true
        let rows = Rows([ProgressRecord(mediaId: "s1", progress: 300, meta: meta), file])
        let reporter = WatchReporter(
            save: { await rows.save($0) }, read: { await rows.all }, store: .init(rows: { await rows.all }, delete: { await rows.delete($0) })
        )
        try await reporter.removeCard("s1")
        let steps = await rows.steps
        XCTAssertEqual(steps, ["delete s1", "write f2 true"], "seen before: it stays watched")
    }

    func testUnsentRowsAreKeptPerViewer() async throws {
        let suite = "test-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let kept = UnsentProgress(defaults)
        let row = Unsent(row: ProgressRecord(mediaId: "m1", progress: 60), at: 5)
        kept.keep([row], owner: "1@http://a.example")
        let own = await kept.load(owner: "1@http://a.example")
        let other = await kept.load(owner: "2@http://a.example")
        XCTAssertEqual(own, [row])
        XCTAssertEqual(other, [])
        kept.keep([], owner: "1@http://a.example")
        let after = await kept.load(owner: "1@http://a.example")
        XCTAssertEqual(after, [])
    }

    func testTheServersTime() throws {
        let time = ServerTime()
        let now = try XCTUnwrap(ServerTime.httpDate("Tue, 22 Dec 2026 12:00:00 GMT"))
        time.read(HTTPResponse(status: 200, headers: ["Date": "Tue, 22 Dec 2026 13:00:00 GMT"]), now: now)
        XCTAssertEqual(time.nowMs(now) - ServerTime.ms(now), 3_601_000)
        XCTAssertEqual(ServerTime.ms("1970-01-01T00:00:01.500Z"), 1_500)
        XCTAssertEqual(ServerTime.ms("1970-01-01T00:00:01Z"), 1_000)
        XCTAssertNil(ServerTime.ms("yesterday"))
    }
}

private extension JSONValue {
    func string(_ key: String) -> String { self[key]?.text ?? "" }
    func int(_ key: String) -> Int? { self[key]?.text.flatMap { Int($0) } }
    func list(_ key: String) -> [JSONValue] {
        if case .array(let l)? = self[key] { return l }
        return []
    }
}
