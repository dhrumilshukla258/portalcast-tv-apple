import Foundation

/// Everything that writes progress runs here, one step at a time: what is asked first goes first.
@globalActor
public actor ProgressActor {
    public static let shared = ProgressActor()
}

/// Time and tasks of the progress code; the tests bring their own and let hours pass at once.
struct ProgressTiming: Sendable {
    typealias Work = @Sendable @ProgressActor () async -> Void

    var now: @Sendable () -> Date = { Date() }
    var sleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var start: @Sendable (@escaping Work) -> Task<Void, Never> = { work in Task { await work() } }

    /// After a failure, and from the fourth on.
    static let retries: [Duration] = [.seconds(1), .seconds(3), .seconds(10), .seconds(30)]

    static func pause(after failures: Int) -> Duration { retries[min(failures, retries.count - 1)] }
}

/// A row not stored yet, and when it was written (server time).
public struct Unsent: Codable, Equatable, Sendable {
    public var row: ProgressRecord
    public var at: Int64
}

/// Rows kept on this device until they are stored, for each viewer and server.
public protocol KeptProgress: Sendable {
    func load(owner: String) async -> [Unsent]
    func keep(_ rows: [Unsent], owner: String)
}

/// Progress rows on their way to the server: one at a time, the newest of each id only, so a save
/// never lands after the finish that followed it. They are tried until they are stored, also after a
/// restart; what another device wrote meanwhile wins (Android: playback/ProgressOutbox.kt, web:
/// utils/progressWriter.ts).
@ProgressActor
public final class ProgressOutbox {
    /// Rows kept on the device at most, the newest.
    private static let maxKept = 50
    /// The server will never take the row. Any other answer, also a gateway's 403 or 404, is an outage.
    private static let refusals: Set<Int> = [400, 413, 422]

    private let save: @Sendable (ProgressRecord) async throws -> Void
    private let read: @Sendable () async throws -> [ProgressRecord]
    private let kept: (any KeptProgress)?
    private let timing: ProgressTiming
    /// The server's time: what `updatedAt` is compared with.
    private let serverNow: @Sendable () -> Int64

    /// Oldest first; `order` holds the ids.
    private var rows: [String: Unsent] = [:]
    private var order: [String] = []
    /// Another device may have written since `rows` were: compared with the server before they go out.
    private var isStale = false
    private var isSending = false
    private var waiting: [CheckedContinuation<Bool, Never>] = []
    /// When each row was last asked for: a lookup that took longer is out of date.
    private var asked: [String: Int] = [:]
    private var outdated = 0
    private(set) var turn = 0
    private var owner: String?
    /// What the last run left for `owner` is in `rows`.
    private var hasRead = false
    /// Counts sessions: one that ended while its rows were read is not taken up.
    private var sessions = 0
    /// No session: nothing is taken, as the next viewer's would send it.
    private var isClosed = false

    nonisolated init(
        save: @escaping @Sendable (ProgressRecord) async throws -> Void, read: @escaping @Sendable () async throws -> [ProgressRecord],
        kept: (any KeptProgress)?, timing: ProgressTiming, serverNow: @escaping @Sendable () -> Int64
    ) {
        self.save = save
        self.read = read
        self.kept = kept
        self.timing = timing
        self.serverNow = serverNow
    }

    /// Row `id` was asked for after `since`, or a card was removed: what a lookup found is old.
    func isNewer(than since: Int, _ id: String) -> Bool { max(asked[id] ?? 0, outdated) > since }

    func put(_ new: [ProgressRecord]) {
        if isClosed { return }
        for row in new {
            turn += 1
            asked[row.mediaId] = turn
            let last = rows[row.mediaId]
            set(row.mediaId, Unsent(row: last.map { ShowProgress.keepingMarks(of: $0.row, in: row) } ?? row, at: serverNow()))
        }
        keep()
        send()
    }

    /// In the place of the last one with this id, else at the end.
    private func set(_ id: String, _ row: Unsent) {
        if rows.updateValue(row, forKey: id) == nil { order.append(id) }
    }

    private func remove(_ id: String) {
        rows[id] = nil
        order.removeAll { $0 == id }
    }

    private func send() {
        if isSending || rows.isEmpty { return }
        isSending = true
        _ = timing.start { [self] in
            var failures = 0
            while !rows.isEmpty {
                if Task.isCancelled { return }
                if await sendOne() { continue }
                tell(false)
                do { try await timing.sleep(ProgressTiming.pause(after: failures)) } catch { return }
                failures += 1
            }
            isSending = false
            tell(true)
        }
    }

    /// One attempt; false: the server cannot be reached now.
    private func sendOne() async -> Bool {
        if isStale {
            guard let now = try? await read() else { return false }
            isStale = false
            for id in order {
                guard let x = rows[id] else { continue }
                if let row = ShowProgress.keptRow(x.row, at: x.at, stored: now) { rows[id]?.row = row } else { remove(id) }
            }
            keep()
            return true
        }
        guard let id = order.first, let next = rows[id] else { return true }
        do {
            try await save(next.row)
        } catch {
            guard case .http(let status, _, _) = error.asApiError, Self.refusals.contains(status) else {
                isStale = true
                // One the server fails on must not hold up other titles: its show's rows go last, in
                // their order.
                let show = next.row.meta.mediaId
                let last = order.filter { rows[$0]?.row.meta.mediaId == show }
                order = order.filter { !last.contains($0) } + last
                return false
            }
        }
        // Unless a newer one took its place.
        if rows[id] == next {
            remove(id)
            keep()
        }
        return true
    }

    private func tell(_ isStored: Bool) {
        let told = waiting
        waiting = []
        told.forEach { $0.resume(returning: isStored) }
    }

    private func keep() {
        guard let owner, hasRead else { return }
        kept?.keep(order.suffix(Self.maxKept).compactMap { rows[$0] }, owner: owner)
    }

    /// True once nothing is left to store; false when the server cannot be reached now.
    public func stored() async -> Bool {
        if rows.isEmpty { return true }
        return await withCheckedContinuation { waiting.append($0) }
    }

    /// Before a card is removed: everything is stored, and no lookup under way brings it back.
    func settle() async -> Bool {
        let isStored = await stored()
        turn += 1
        outdated = turn
        return isStored
    }

    /// The app starts, or somebody signs in: what the last run could not store for this viewer. Nothing is
    /// kept on the device before this, as it is not known whose it is.
    public func resume(owner: String) async {
        self.owner = owner
        isClosed = false
        // Not written over before they are read.
        hasRead = false
        sessions += 1
        let session = sessions
        let mine = await kept?.load(owner: owner) ?? []
        guard session == sessions else { return }
        hasRead = true
        for x in mine {
            let id = x.row.mediaId
            set(id, rows[id].map { Unsent(row: ShowProgress.keepingMarks(of: x.row, in: $0.row), at: $0.at) } ?? x)
        }
        if rows.isEmpty { return }
        keep()
        if !mine.isEmpty { isStale = true }
        send()
    }

    /// The session ended: nothing is sent any more. What is kept on the device stays.
    public func forget() {
        rows = [:]
        order = []
        isClosed = true
        sessions += 1
    }

    /// The viewer signs out: also what is kept on the device goes.
    public func signedOut() {
        forget()
        if let owner { kept?.keep([], owner: owner) }
    }
}

/// `KeptProgress` in the app's settings, one entry per viewer and server (Android:
/// data/store/UnsentProgress.kt). Not in a file: an Apple TV clears an app's files when it needs room.
public final class UnsentProgress: KeptProgress, @unchecked Sendable {
    // UserDefaults may be used from any thread.
    private let defaults: UserDefaults

    public init(_ defaults: UserDefaults) { self.defaults = defaults }

    private static func key(_ owner: String) -> String { "unsent-progress:" + owner }

    public func load(owner: String) async -> [Unsent] {
        defaults.data(forKey: Self.key(owner)).flatMap { try? JSONDecoder().decode([Unsent].self, from: $0) } ?? []
    }

    public func keep(_ rows: [Unsent], owner: String) {
        if rows.isEmpty {
            defaults.removeObject(forKey: Self.key(owner))
        } else if let data = try? JSONEncoder().encode(rows) {
            defaults.set(data, forKey: Self.key(owner))
        }
    }
}
