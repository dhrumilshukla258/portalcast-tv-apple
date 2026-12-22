import Foundation

/// Whether the server reaches the IPTV provider. Every answer says so (`X-IPTV`), so in use nothing is asked
/// for it (Android: ui/components/IptvStatus.kt).
public final class IptvStatus: @unchecked Sendable {
    /// Without any answer for this long, the server is asked.
    public static let quiet: TimeInterval = 5 * 60

    private let lock = NSLock()
    private let now: @Sendable () -> Date
    private var offline = false
    private var heard: Date?

    public init(now: @escaping @Sendable () -> Date = { Date() }) { self.now = now }

    public var isOffline: Bool { lock.withLock { offline } }
    public var isQuiet: Bool { lock.withLock { heard.map { now().timeIntervalSince($0) >= Self.quiet } ?? true } }

    /// "online" or "offline". True when it is another one than before.
    public func report(_ value: String) -> Bool {
        lock.withLock {
            heard = now()
            let next = value.equalsIgnoringCase("offline")
            defer { offline = next }
            return next != offline
        }
    }
}
