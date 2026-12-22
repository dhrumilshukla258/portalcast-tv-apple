import Foundation

/// Times and small labels (Android: ui/components/Formatting.kt).
public enum Formatting {
    private static func two(_ n: Int64) -> String { n < 10 ? "0\(n)" : "\(n)" }

    /// "05:03", "1:02:03": resume buttons.
    public static func clock(ms: Int64) -> String {
        let total = max(ms, 0) / 1000
        let (h, m, s) = (total / 3600, total % 3600 / 60, total % 60)
        return h > 0 ? "\(h):\(two(m)):\(two(s))" : "\(two(m)):\(two(s))"
    }

    /// "5:03", "1:02:03": the player's bar (Android: ui/player/PlayerScreen.kt formatTime).
    public static func playerTime(ms: Int64) -> String {
        let total = max(ms, 0) / 1000
        let (h, m, s) = (total / 3600, total % 3600 / 60, total % 60)
        return h > 0 ? "\(h):\(two(m)):\(two(s))" : "\(m):\(two(s))"
    }

    public static func resumeFrom(ms: Int64) -> String { "Resume from \(clock(ms: ms))" }

    /// "S1E3"; "E3" when the season is unknown; nil without an episode.
    public static func episodeCode(season: Int?, episode: Int?) -> String? {
        guard let episode else { return nil }
        guard let season else { return "E\(episode)" }
        return "S\(season)E\(episode)"
    }

    /// "1h 52m", "45m", "2h".
    public static func minutes(_ min: Int?) -> String? {
        guard let min, min > 0 else { return nil }
        let (h, m) = (min / 60, min % 60)
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    public static func runtime(_ item: MediaItem) -> String? {
        if let t = minutes(item.runtime) { return t }
        if let t = item.time, let t = minutes(Int(t.trimmed)) { return t }
        guard let d = item.duration?.trimmed, !["", "0", "-", "00:00:00"].contains(d) else { return nil }
        return d
    }

    /// "2019  ·  ★ 7.8 IMDb  ·  🍅 94%  ·  Drama  ·  1h 52m", without what is missing.
    public static func metaLine(_ item: MediaItem) -> String {
        [item.displayYear, item.displayRating, item.criticsRating, item.displayGenres, runtime(item)]
            .compactMap { $0 }.joined(separator: "  ·  ")
    }

    /// "23 min left", "1h 12m left"; nil under a minute.
    public static func timeLeft(seconds: Double) -> String? {
        guard seconds.isFinite, seconds >= 60, seconds < 1e9 else { return nil }
        let min = Int(seconds / 60)
        return min < 60 ? "\(min) min left" : "\(min / 60)h \(min % 60)m left"
    }
}
