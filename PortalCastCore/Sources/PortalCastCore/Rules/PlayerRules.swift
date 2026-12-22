import Foundation

/// The player's times, speeds, retries and words (Android: ui/player/PlayerViewModel.kt,
/// PlayerScreen.kt, playback/PlayerFactory.kt).
public enum PlayerRules {
    public static let seekStepMs: Int64 = 10_000
    public static let tick: Duration = .seconds(1)
    public static let overlayHides: Duration = .seconds(4)
    public static let controlsHide: Duration = .seconds(6)
    /// Channel up and down tunes this long after the last press, so that flipping through does
    /// not open every channel on the way.
    public static let channelSettles: Duration = .milliseconds(800)
    /// Away longer than this, the stream is asked for again.
    public static let staleAfter: Duration = .seconds(30)
    /// A held key starts to move the bar after this long, then this often: Android's key repeat.
    public static let holdStarts: Duration = .milliseconds(500)
    public static let holdRepeats: Duration = .milliseconds(50)

    /// The button shows for the last 5 % of an episode, 30 to 90 seconds.
    public static func nextEpisodeWindowMs(durationMs: Int64) -> Int64 { min(max(durationMs / 20, 30_000), 90_000) }

    /// How far the bar moves for `sinceLastMs` of a key held for `heldMs`: 30 times real time at
    /// first, after 3 seconds fast enough to cross the title in 10 (at least 120 times).
    public static func scrubStepMs(heldMs: Int64, sinceLastMs: Int64, durationMs: Int64) -> Int64 {
        let start: Float = 30
        let top = max(120, Float(durationMs) / 10_000)
        let ramp = min(max(Float(heldMs) / 3_000, 0), 1)
        let speed = start + (top - start) * ramp * ramp
        return Int64(speed * Float(min(max(sinceLastMs, 0), 250)))
    }

    /// How long until the stream is tried again after `failures` answers of this status; nil to
    /// stop. 401 and 403 are not tried again: the address is asked for anew, once.
    public static func retryAfterMs(status: Int, failures: Int) -> Int64? {
        let limit: Int
        switch status {
        case 404, 500: limit = 3
        case 429, 502, 503: limit = 10
        default: return nil
        }
        guard failures <= limit else { return nil }
        return min(1_000 << Int64(min(max(failures - 1, 0), 12)), 5_000)
    }

    /// The same for any failure. A server that is not reached is tried again for half a minute, which a restart
    /// takes: ExoPlayer's own pauses, as often as Android allows.
    public static func retryAfterMs(_ failure: PlayerFailure, failures: Int) -> Int64? {
        if let status = failure.status { return retryAfterMs(status: status, failures: failures) }
        guard failure.kind == .network, failures <= 10 else { return nil }
        return min(Int64(max(failures - 1, 0)) * 1_000, 5_000)
    }

    /// What the error panel says about an HTTP answer of the stream.
    public static func message(status: Int, isLive: Bool) -> String? {
        switch status {
        case 429: return Copy.Player.rateLimited
        case 401, 403: return "Stream authorization expired (HTTP \(status))"
        case 404: return "This \(isLive ? "channel" : "title") isn't available from your provider right now."
        case 500...: return "Your provider couldn't start this stream (error \(status)). Try again later."
        default: return nil
        }
    }

    public static func channelExpired(status: Int) -> String {
        "Channel authorization expired (HTTP \(status)). Reopen the channel."
    }

    public static func nextFailed(_ why: String) -> String { "Could not load the next episode: \(why)" }

    /// "1:10:00  ·  +0:30": where the bar is going and how far that is.
    public static func scrubLabel(toMs: Int64, fromMs: Int64) -> String {
        "\(Formatting.playerTime(ms: toMs))  ·  \(toMs >= fromMs ? "+" : "−")\(Formatting.playerTime(ms: abs(toMs - fromMs)))"
    }

    /// "-41:10  ·  1:51:10".
    public static func remainingLabel(positionMs: Int64, durationMs: Int64) -> String {
        durationMs > 0 ? "-\(Formatting.playerTime(ms: durationMs - positionMs))  ·  \(Formatting.playerTime(ms: durationMs))" : ""
    }
}

/// What the player does again by itself for one stream, and when that starts anew: after a minute of playing.
/// That it opened is not enough: one that opens and is refused, or ends, each time would go round without end
/// (Android: playback/StreamTries.kt).
public struct StreamTries: Equatable, Sendable {
    public static let steadyMs: Int64 = 60_000

    private var hasAskedAnew = false
    private var ends = 0
    private var playedMs: Int64 = 0

    public init() {}

    public mutating func opened() { playedMs = 0 }

    public mutating func played(ms: Int64) {
        playedMs += ms
        guard playedMs >= Self.steadyMs else { return }
        hasAskedAnew = false
        ends = 0
    }

    /// A refused address is asked for anew once.
    public mutating func mayAskAnew() -> Bool {
        defer { hasAskedAnew = true }
        return !hasAskedAnew
    }

    /// A live stream ended: 1, 2, 4 ... 30 s until it is opened again.
    public mutating func reopenPauseMs() -> Int64 {
        defer { ends += 1 }
        return min(1_000 << Int64(min(ends, 5)), 30_000)
    }
}

/// The picture being played, in words (Android: ui/player/VideoStats.kt).
public enum VideoStats {
    public static func label(width: Int, height: Int) -> String {
        // The height a 16:9 picture of this width has: 1920 x 800 is 1080p.
        let h = max(height, Int((Double(width) * 9 / 16 + 0.5).rounded(.down)))
        switch h {
        case 2000...: return "2160p"
        case 1300...: return "1440p"
        case 1000...: return "1080p"
        case 700...: return "720p"
        case 560...: return "576p"
        case 460...: return "480p"
        default: return "SD"
        }
    }

    /// From a sample's four letters ("avc1", "hvc1").
    public static func codecName(_ code: String) -> String? {
        let c = code.lowercased()
        if c.hasPrefix("avc") { return "H.264" }
        if c.hasPrefix("hvc") || c.hasPrefix("hev") || c.hasPrefix("dvh") { return "HEVC" }
        if c.hasPrefix("av01") { return "AV1" }
        if c.hasPrefix("vp09") { return "VP9" }
        if c.hasPrefix("mp2v") { return "MPEG-2" }
        return nil
    }

    /// 23.976, 25, 59.94.
    public static func fps(_ fps: Double) -> String {
        let thousandths = Int((fps * 1000).rounded())
        let rest = thousandths % 1000
        if rest == 0 { return "\(thousandths / 1000)" }
        var digits = String(rest + 1000).dropFirst()
        while digits.hasSuffix("0") { digits.removeLast() }
        return "\(thousandths / 1000).\(digits)"
    }

    /// "1080p · 23.976 fps · H.264 · 1920×1080".
    public static func describe(width: Int, height: Int, fps: Double?, codec: String?) -> String {
        [label(width: width, height: height), fps.map { "\(Self.fps($0)) fps" }, codec, "\(width)×\(height)"]
            .compactMap { $0 }.joined(separator: " · ")
    }
}
