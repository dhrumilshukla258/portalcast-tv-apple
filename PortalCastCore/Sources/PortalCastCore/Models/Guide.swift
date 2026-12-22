import Foundation

/// The TV guide by channel, from now to six hours ahead, at most four programmes each (Android:
/// data/net/EpgStream.kt, ui/live/LiveEpg.kt). Read once off the main thread; a lookup is one hash.
public struct Guide: Sendable {
    static let aheadMs: Int64 = 6 * 3_600_000
    static let perChannel = 4

    private let byChannel: [String: [Programme]]

    public init(_ byChannel: [String: [Programme]] = [:]) {
        self.byChannel = byChannel.mapValues { $0.sorted { $0.startMs < $1.startMs } }
    }

    /// nil when the server has none yet: it answers `[]` then.
    init?(answer: Data, nowMs: Int64) {
        // Foundation's plain reader: with 10,000 channels a Decodable per programme takes several
        // times as long.
        guard let top = try? JSONSerialization.jsonObject(with: answer) as? [String: Any],
              let channels = top["data"] as? [String: Any] else { return nil }
        func ms(_ value: Any?) -> Int64? {
            let seconds = (value as? String).flatMap { Int64($0) } ?? (value as? NSNumber)?.int64Value
            return seconds.map { $0 * 1000 }
        }
        var read: [String: [Programme]] = [:]
        read.reserveCapacity(channels.count)
        for (id, list) in channels {
            guard let list = list as? [Any] else { continue }
            var kept: [Programme] = []
            for case let item as [String: Any] in list {
                guard let start = ms(item["start_timestamp"]), let stop = ms(item["stop_timestamp"]),
                      stop > nowMs, start < nowMs + Self.aheadMs else { continue }
                kept.append(Programme(startMs: start, stopMs: stop, name: item["name"] as? String))
            }
            if kept.isEmpty { continue }
            kept.sort { $0.startMs < $1.startMs }
            read[id] = Array(kept.prefix(Self.perChannel))
        }
        byChannel = read
    }

    public var isEmpty: Bool { byChannel.isEmpty }

    /// By start.
    public subscript(_ channel: String) -> [Programme] { byChannel[channel] ?? [] }

    public func nowNext(_ channel: String, at nowMs: Int64) -> (now: Programme?, next: Programme?) {
        LiveRules.nowNext(self[channel], at: nowMs)
    }
}
