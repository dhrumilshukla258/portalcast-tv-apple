import Foundation

/// One online subtitle of a search (Android: data/model/Media.kt).
public struct SubtitleResult: Decodable, Equatable, Sendable, Identifiable {
    /// What to download it by: the server's id, or the OpenSubtitles file on older servers.
    public let id: String
    public var source: String?
    public var language: String?
    public var releaseName: String?
    public var downloadCount: Int
    /// Made for exactly the file that plays.
    public var isExactMatch: Bool
    /// Viewers who kept it on for this very title, and the timing they used.
    public var kept: Int
    public var keptDelayMs: Int64

    enum CodingKeys: String, CodingKey {
        case fileId, downloadId, source, language, releaseName, downloadCount, exactMatch, kept, keptDelayMs
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.text(.downloadId)?.nonBlank ?? "os:\(c.int(.fileId) ?? 0)"
        source = c.text(.source)
        language = c.text(.language)
        releaseName = c.text(.releaseName)
        downloadCount = c.int(.downloadCount) ?? 0
        isExactMatch = c.flag(.exactMatch) ?? false
        kept = c.int(.kept) ?? 0
        keptDelayMs = Int64(c.int(.keptDelayMs) ?? 0)
    }

    var isOpenSubtitles: Bool { id.hasPrefix("os:") }

    /// nil when nobody kept it on.
    public var sharedDelayMs: Int64? { kept > 0 ? keptDelayMs : nil }
}

/// A subtitle file beside a library video.
public struct FileSubtitle: Decodable, Equatable, Sendable {
    public var label: String
    public var url: String

    enum CodingKeys: String, CodingKey { case label, url }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = c.text(.label) ?? "Subtitle"
        url = c.text(.url) ?? ""
    }
}

struct SubtitleSearchAnswer: Decodable, Sendable {
    let results: [SubtitleResult]

    enum CodingKeys: String, CodingKey { case results }

    init(from decoder: any Decoder) throws {
        results = try decoder.container(keyedBy: CodingKeys.self).list(.results)
    }
}

struct FileTracksAnswer: Decodable, Sendable {
    let external: [FileSubtitle]

    enum CodingKeys: String, CodingKey { case external }

    init(from decoder: any Decoder) throws {
        external = try decoder.container(keyedBy: CodingKeys.self).list(.external)
    }
}

/// `POST /api/v2/subtitles/kept`.
public struct SubtitleKept: Encodable, Equatable, Sendable {
    public var id: String
    public var lang: String
    public var delayMs: Int64
    public var label: String?

    public init(id: String, lang: String, delayMs: Int64, label: String?) {
        self.id = id
        self.lang = lang
        self.delayMs = delayMs
        self.label = label
    }
}

/// Words and rules of the subtitles panel (Android: ui/player/SubtitlePanel.kt,
/// PlayerViewModel.kt, playback/SubtitlePrefs.kt).
public enum SubtitleRules {
    public static let languages: [(code: String, name: String)] = [
        ("en", "English"), ("hi", "Hindi"), ("es", "Spanish"), ("fr", "French"), ("de", "German"),
        ("ar", "Arabic"), ("pt", "Portuguese"), ("ta", "Tamil"), ("te", "Telugu"), ("ur", "Urdu"),
    ]
    public static let bestMatchTries = 5
    public static let delayStepMs: Int64 = 250
    public static let maxDelayMs: Int64 = 60_000
    /// How often the line on screen is looked up.
    public static let lineTick: Duration = .milliseconds(80)
    /// A changed timing counts once it was left alone for this long.
    public static let delaySettlesMs: Int64 = 60_000

    public static func languageName(_ code: String) -> String { languages.first { $0.code == code }?.name ?? code }

    public static func language(after code: String) -> String {
        let i = languages.firstIndex { $0.code == code } ?? -1
        return languages[(i + 1) % languages.count].code
    }

    public static func clamped(delayMs: Int64) -> Int64 { min(max(delayMs, -maxDelayMs), maxDelayMs) }

    /// An online subtitle that stayed on for this long, playing, was the right one: a quarter of
    /// the title and never under 3 minutes; 10 when the length is unknown.
    public static func keptAfterMs(durationMs: Int64) -> Int64 {
        durationMs > 0 ? max(durationMs / 4, 180_000) : 600_000
    }

    /// Without those that failed. Once one of OpenSubtitles did, its others go last: they tend to
    /// fail together.
    public static func bestMatchOrder(_ results: [SubtitleResult], failed: Set<String>) -> [SubtitleResult] {
        let left = results.filter { !failed.contains($0.id) }
        guard failed.contains(where: { $0.hasPrefix("os:") }) else { return left }
        return left.filter { !$0.isOpenSubtitles } + left.filter(\.isOpenSubtitles)
    }

    public static func sourceName(_ source: String?) -> String {
        switch source {
        case "subdl": return "SubDL"
        case "gestdown": return "Gestdown"
        case "jellyfin": return "Jellyfin"
        default: return "OpenSubtitles"
        }
    }

    /// "Loading…  ·  SubDL  ·  Kept on by 2 viewers  ·  EN  ·  exact match  ·  120↓".
    public static func detail(of result: SubtitleResult, isLoading: Bool, hasFailed: Bool) -> String {
        [
            isLoading ? Copy.loading : hasFailed ? "Didn't load" : nil, sourceName(result.source),
            result.kept > 0 ? "Kept on by \(result.kept) \(result.kept == 1 ? "viewer" : "viewers")" : nil,
            result.language?.nonBlank?.uppercased(), result.isExactMatch ? "exact match" : nil,
            result.downloadCount > 0 ? "\(result.downloadCount)↓" : nil,
        ].compactMap { $0 }.joined(separator: "  ·  ")
    }

    /// What a failed pick says; `isShowing`: another one is on and stays.
    public static func failure(of id: String, isShowing: Bool, results: [SubtitleResult]?, failed: Set<String>) -> String {
        let isOpenSubtitles = id.hasPrefix("os:")
        let what = isOpenSubtitles ? "OpenSubtitles didn't send that file." : "That subtitle didn't load."
        if isShowing { return what + " Your current subtitles stay on." }
        var others: [String] = []
        for r in results ?? [] where !r.isOpenSubtitles && !failed.contains(r.id) && !others.contains(sourceName(r.source)) {
            others.append(sourceName(r.source))
        }
        if isOpenSubtitles, !others.isEmpty { return what + " Try one from \(others.joined(separator: " or "))." }
        return what + " Try another one."
    }

    /// "In sync", "Later by 0.50 s", "Earlier by 1.25 s".
    public static func delayLabel(_ ms: Int64) -> String {
        if ms == 0 { return "In sync" }
        let hundredths = (abs(ms) + 5) / 10
        let rest = String(hundredths % 100 + 100).dropFirst()
        return "\(ms > 0 ? "Later" : "Earlier") by \(hundredths / 100).\(rest) s"
    }

    /// The search the panel starts with: "Heat (1995)", "Dark S01E02".
    public static func query(for session: PlaybackSession) -> String {
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        switch session {
        case .live: return ""
        case .movie(let m): return [m.item.displayTitle, m.item.displayYear?.nonBlank.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")
        case .episode(let e):
            guard let season = e.seasonNumber else { return e.series.displayTitle }
            return "\(e.series.displayTitle) S\(two(season))E\(two(EpisodeInfo.number(of: e.episode, at: e.index)))"
        }
    }

    /// The playing address's token: it names the file to the server.
    public static func token(of url: String) -> String? {
        URLComponents(string: url)?.queryItems?.first { $0.name == "t" }?.value
    }

    /// Only a library's file has subtitle files beside it, played from this server or, `lib=1`,
    /// straight from Jellyfin.
    public static func isLibraryFile(_ url: String) -> Bool {
        url.contains("/api/local/") || URLComponents(string: url)?.queryItems?.contains { $0.name == "lib" && $0.value == "1" } == true
    }
}

/// "English  ·  5.1  ·  Dolby Digital" (Android: PlayerViewModel.kt audioTracks).
public enum AudioTrackRules {
    public static func label(name: String?, at index: Int, channels: Int?, codec: String?) -> String {
        [name?.nonBlank ?? "Track \(index + 1)", channels.flatMap(channelName), codec.flatMap(codecName)]
            .compactMap { $0 }.joined(separator: "  ·  ")
    }

    static func channelName(_ count: Int) -> String? {
        switch count {
        case ...0: return nil
        case 1: return "Mono"
        case 2: return "Stereo"
        case 6: return "5.1"
        case 8: return "7.1"
        default: return "\(count) ch"
        }
    }

    /// From the format's four letters.
    static func codecName(_ code: String) -> String? {
        switch code.trimmed.lowercased() {
        case "aac", "aach", "aacp", "mp4a": return "AAC"
        case "ac-3": return "Dolby Digital"
        case "ec-3", "ec+3": return "Dolby Digital Plus"
        case "mlpa": return "TrueHD"
        case "dtsc", "dtsh", "dtsl", "dtse": return "DTS"
        case "opus": return "Opus"
        case ".mp3": return "MP3"
        case "flac": return "FLAC"
        default: return nil
        }
    }
}
