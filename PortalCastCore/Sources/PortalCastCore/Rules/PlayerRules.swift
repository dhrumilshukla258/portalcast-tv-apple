import Foundation

/// The player's times, speeds and words (Android: ui/player/PlayerViewModel.kt,
/// PlayerScreen.kt, playback/PlayerFactory.kt).
public enum PlayerRules {
    public static let seekStepMs: Int64 = 10_000
    public static let tick: Duration = .seconds(1)
    public static let overlayHides: Duration = .seconds(4)
    public static let controlsHide: Duration = .seconds(6)
    /// Channel up and down tunes this long after the last press, so that flipping through does
    /// not open every channel on the way.
    public static let channelSettles: Duration = .milliseconds(800)
    /// A stream of which nothing more comes for this long while it should play has failed: Apple's player waits without end.
    /// (Android's gives up on a silent server after as long.)
    public static let stallsAfter: Duration = .seconds(30)
    /// The same before it is open, when the player tells nothing of what comes: what Android gives one try (15 s to
    /// connect, 30 s to answer).
    public static let opensWithin: Duration = .seconds(45)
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

    /// What the error panel says about an HTTP answer of the stream.
    public static func message(status: Int, isLive: Bool) -> String? {
        switch status {
        case 429: return Copy.Player.tooManyRequests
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

/// What the player does again by itself for one title or channel whose stream stops, how fast, and when it gives up. The rule is
/// shared with the Android and web apps (Fixtures/shared-cases/stream-tries.json; Android: playback/StreamTries.kt).
/// It starts anew after a minute of playing: that a stream opened is not enough, one that opens and ends, or is
/// refused, each time would go round without end. Times are a clock's that never goes back.
public struct StreamTries: Equatable, Sendable {
    private static let steadyMs: Int64 = 60_000
    private static let giveUpMs: Int64 = 60_000
    private static let pausesMs: [Int64] = [0, 1_000, 2_000, 5_000, 10_000, 20_000]
    /// 404: it is not there. The first pauses only.
    private static let missingTries = 4
    /// Before the first picture ever came.
    private static let firstTries = 5

    private var hasAskedAnew = false
    private var hasPlayed = false
    private var tries = 0
    private var missing = 0
    /// Since the first failure, without the time it played.
    private var spentMs: Int64 = 0
    private var failedAt: Int64?
    private var playsSince: Int64?

    public init() {}

    /// It is open or playing at `now`.
    public mutating func plays(at now: Int64) {
        hasPlayed = true
        if let failedAt { spentMs += now - failedAt }
        failedAt = nil
        let since = playsSince ?? now
        playsSince = since
        if now - since >= Self.steadyMs { startAnew() }
    }

    /// It failed, ended or stalled: how long until it is opened again; nil: give up.
    public mutating func failed(at now: Int64, status: Int? = nil) -> Int64? {
        stopped(at: now)
        if let failedAt { spentMs += now - failedAt }
        failedAt = now
        if status == 404 {
            missing += 1
            if missing > Self.missingTries { return nil }
        }
        let pause = Self.pausesMs[min(tries, Self.pausesMs.count - 1)]
        if spentMs + pause > Self.giveUpMs || (!hasPlayed && tries >= Self.firstTries) { return nil }
        tries += 1
        return pause
    }

    /// A refused address is asked for anew once.
    public mutating func mayAskAnew(at now: Int64) -> Bool {
        stopped(at: now)
        defer { hasAskedAnew = true }
        return !hasAskedAnew
    }

    /// A film got further since it last failed: it goes on as long as it does, a second apart (Android: ExoPlayer
    /// counts the failures of a file anew when some of it came).
    public mutating func advanced() {
        tries = min(tries, 1)
        missing = 0
        spentMs = 0
        failedAt = nil
    }

    /// The viewer wants it again, or it played for a minute.
    public mutating func startAnew() {
        let hadPlayed = hasPlayed
        self = StreamTries()
        hasPlayed = hadPlayed
    }

    private mutating func stopped(at now: Int64) {
        if playsSince != nil { plays(at: now) }
        playsSince = nil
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
