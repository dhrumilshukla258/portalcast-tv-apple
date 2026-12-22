import Foundation

/// Answers kept in memory for a while, per viewer; callers asking for the same thing at the same
/// time share one request (Android: data/repo/KeyedSessionCache.kt).
public actor AnswerCache {
    public static let usualLifetime: TimeInterval = 10 * 60

    private struct Entry {
        let owner: String?
        let at: Date
        let value: any Sendable
    }

    private let limit: Int
    private let now: @Sendable () -> Date
    private var entries: [String: Entry] = [:]
    /// Least recently used first.
    private var order: [String] = []
    private var underWay: [String: Task<any Sendable, any Error>] = [:]

    public init(limit: Int = 300, now: @escaping @Sendable () -> Date = { Date() }) {
        self.limit = limit
        self.now = now
    }

    func value<T: Sendable>(
        _ key: String, owner: String?, lifetime: TimeInterval = AnswerCache.usualLifetime,
        load: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        if let e = entries[key], e.owner == owner, now().timeIntervalSince(e.at) < lifetime, let v = e.value as? T {
            touch(key)
            return v
        }
        let shared = "\(owner ?? "")|\(key)"
        if let running = underWay[shared], let v = try await running.value as? T { return v }
        let task = Task<any Sendable, any Error> { try await load() }
        underWay[shared] = task
        defer { underWay[shared] = nil }
        guard let v = try await task.value as? T else { throw ApiError.malformed(Copy.Errors.unreadable) }
        entries[key] = Entry(owner: owner, at: now(), value: v)
        touch(key)
        if order.count > limit { entries[order.removeFirst()] = nil }
        return v
    }

    /// What is there, however old; asks for nothing.
    func known<T: Sendable>(_ key: String, owner: String?, as type: T.Type = T.self) -> T? {
        guard let e = entries[key], e.owner == owner else { return nil }
        return e.value as? T
    }

    /// What a change answered, in place of the last answer.
    func put(_ value: some Sendable, for key: String, owner: String?) {
        entries[key] = Entry(owner: owner, at: now(), value: value)
        touch(key)
    }

    private func touch(_ key: String) {
        order.removeAll { $0 == key }
        order.append(key)
    }

    func forget(prefix: String = "") {
        entries = entries.filter { !$0.key.hasPrefix(prefix) }
        order.removeAll { $0.hasPrefix(prefix) }
    }
}
