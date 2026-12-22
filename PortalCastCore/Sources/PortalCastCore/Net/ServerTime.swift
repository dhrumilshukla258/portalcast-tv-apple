import Foundation

/// The server's time, from the `Date` of its answers: an Apple TV's own clock can be off (Android:
/// data/net/ServerClock.kt).
public final class ServerTime: @unchecked Sendable {
    private let lock = NSLock()
    private var aheadMs: Int64 = 0

    /// Only for answers that are never kept on disk: a stored one has the date it was stored.
    func read(_ response: HTTPResponse, now: Date = Date()) {
        guard let text = response.headers["date"], let date = Self.httpDate(text) else { return }
        // Whole seconds, so rounded up.
        let ahead = Int64(date.timeIntervalSince1970 * 1000) + 1000 - Self.ms(now)
        lock.withLock { aheadMs = ahead }
    }

    func nowMs(_ now: Date = Date()) -> Int64 { Self.ms(now) + lock.withLock { aheadMs } }

    static func ms(_ date: Date) -> Int64 { Int64((date.timeIntervalSince1970 * 1000).rounded()) }

    /// "Tue, 22 Dec 2026 13:26:02 GMT".
    static func httpDate(_ text: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "GMT")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return format.date(from: text)
    }

    /// "2026-12-22T13:26:02.123Z", with or without the fraction.
    static func ms(_ text: String) -> Int64? {
        let date = (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: Date.ISO8601FormatStyle()))
        return date.map(ms)
    }
}
