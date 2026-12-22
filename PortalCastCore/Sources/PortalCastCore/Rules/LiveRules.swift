import Foundation

/// Groups, order and guide lookups of Live TV (Android: ui/live/LiveFilter.kt, LiveEpg.kt).
public enum LiveRules {
    public static let maxRecent = 20

    /// Recent, Favourites and All, then the server's groups.
    public static func groups(from server: [ChannelGroup]) -> [ChannelGroup] {
        let own = [
            ChannelGroup(id: ChannelGroup.recentId, title: "Recent"),
            ChannelGroup(id: ChannelGroup.favouritesId, title: "Favourites"),
            ChannelGroup(id: ChannelGroup.allId, title: "All"),
        ]
        return own + server.filter { group in !group.isPortalAll && !own.contains { $0.id == group.id } }
    }

    /// TV order: by number, those without one last by name; the first of two with one id.
    /// Done once per list, not on the main thread.
    public static func prepared(_ channels: [Channel]) -> [Channel] {
        let keyed = channels.enumerated().map { i, c in
            (channel: c, number: c.number == nil || c.number == 0 ? Int.max : c.number!, name: c.displayName.lowercased(), index: i)
        }
        var seen: Set<String> = []
        return keyed.sorted { ($0.number, $0.name, $0.index) < ($1.number, $1.name, $1.index) }
            .map { $0.channel }.filter { seen.insert($0.id).inserted }
    }

    public static func channels(_ all: [Channel], in group: String, favourites: Set<String>, recent: [String]) -> [Channel] {
        switch group {
        case ChannelGroup.recentId:
            let byId = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            var seen: Set<String> = []
            return recent.filter { seen.insert($0).inserted }.compactMap { byId[$0] }
        case ChannelGroup.favouritesId: return all.filter { favourites.contains($0.id) }
        case ChannelGroup.allId: return all
        default: return all.filter { $0.groupId == group }
        }
    }

    /// The saved group when it is still there, else All.
    public static func restoredGroup(_ saved: String?, in groups: [ChannelGroup]) -> String {
        guard let saved = saved?.nonBlank, groups.contains(where: { $0.id == saved }) else { return ChannelGroup.allId }
        return saved
    }

    public static func recent(_ recent: [String], playing id: String, max: Int = maxRecent) -> [String] {
        Array(([id] + recent.filter { $0 != id }).prefix(max))
    }

    /// The programme on now and the one after it. `sorted` by start.
    public static func nowNext(_ sorted: [Programme], at nowMs: Int64) -> (now: Programme?, next: Programme?) {
        guard let i = sorted.firstIndex(where: { $0.isOn(at: nowMs) }) else {
            return (nil, sorted.first { $0.startMs > nowMs })
        }
        return (sorted[i], i + 1 < sorted.count ? sorted[i + 1] : nil)
    }

    public static func upcoming(_ sorted: [Programme], at nowMs: Int64, count: Int = 3) -> [Programme] {
        guard count > 0 else { return [] }
        let from: Int?
        if let i = sorted.firstIndex(where: { $0.isOn(at: nowMs) }) {
            from = i + 1
        } else {
            from = sorted.firstIndex { $0.startMs > nowMs }
        }
        guard let from else { return [] }
        return Array(sorted.dropFirst(from).prefix(count))
    }

    /// "14:05" or "2:05 PM".
    public static func clock(ms: Int64, use24h: Bool, zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let t = calendar.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: Double(ms) / 1000))
        let (h, m) = (t.hour ?? 0, t.minute ?? 0)
        let mm = m < 10 ? "0\(m)" : "\(m)"
        if use24h { return (h < 10 ? "0\(h)" : "\(h)") + ":" + mm }
        return "\(h % 12 == 0 ? 12 : h % 12):\(mm) " + (h < 12 ? "AM" : "PM")
    }

    public static func title(of p: Programme) -> String { p.name?.trimmed.nonBlank ?? "Untitled programme" }

    /// "14:00 – 15:30".
    public static func timeRange(of p: Programme, use24h: Bool, zone: TimeZone = .current) -> String {
        let start = clock(ms: p.startMs, use24h: use24h, zone: zone)
        return p.stopMs > p.startMs ? "\(start) – \(clock(ms: p.stopMs, use24h: use24h, zone: zone))" : start
    }

    /// "Next 15:00 · News".
    public static func nextLine(of p: Programme, use24h: Bool, zone: TimeZone = .current) -> String {
        "Next \(clock(ms: p.startMs, use24h: use24h, zone: zone)) · \(title(of: p))"
    }
}
