import Foundation

/// One line of a downloaded subtitle; the app draws them itself so that their timing can be
/// moved both ways (Android: playback/SubtitleCues.kt).
public struct SubtitleCue: Equatable, Sendable {
    public let startMs: Int64
    public let endMs: Int64
    public let text: String

    private static let time = Pattern(#"(?:(\d{1,2}):)?(\d{1,2}):(\d{2})[.,](\d{1,3})"#)
    private static let tags = Pattern(#"<[^>]+>|\{\\[^}]*\}"#)

    /// WebVTT or SRT, in order of start.
    public static func parse(_ file: String) -> [SubtitleCue] {
        let lines = file.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        var cues: [SubtitleCue] = []
        var i = 0
        while i < lines.count {
            guard let arrow = lines[i].range(of: "-->") else {
                i += 1
                continue
            }
            let start = ms(String(lines[i][..<arrow.lowerBound]))
            let end = ms(String(lines[i][arrow.upperBound...]).trimmed.components(separatedBy: .whitespaces).first ?? "")
            i += 1
            var text: [String] = []
            while i < lines.count, !lines[i].isBlank {
                text.append(tags.replacingAll(in: lines[i], with: "").trimmed)
                i += 1
            }
            let body = text.joined(separator: "\n").trimmed
            if let start, let end, end > start, !body.isEmpty { cues.append(SubtitleCue(startMs: start, endMs: end, text: body)) }
        }
        return cues.enumerated().sorted { ($0.element.startMs, $0.offset) < ($1.element.startMs, $1.offset) }.map { $0.element }
    }

    private static func ms(_ text: String) -> Int64? {
        guard let g = time.first(in: text)?.groups, let min = Int64(g[2] ?? ""), let sec = Int64(g[3] ?? "") else { return nil }
        let hours = Int64(g[1] ?? "") ?? 0
        let fraction = Int64((g[4] ?? "").padding(toLength: 3, withPad: "0", startingAt: 0)) ?? 0
        return ((hours * 60 + min) * 60 + sec) * 1000 + fraction
    }

    /// The line on screen. `delayMs`: later when above 0. Of lines over one another, the one
    /// that started last.
    public static func at(_ positionMs: Int64, delayMs: Int64, in cues: [SubtitleCue]) -> SubtitleCue? {
        let t = positionMs - delayMs
        var (low, high) = (0, cues.count)
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].startMs <= t { low = mid + 1 } else { high = mid }
        }
        return cues[max(low - 4, 0)..<low].last { t < $0.endMs }
    }
}

/// What the online search looks for (Android: PlayerViewModel.kt parseSubtitleQuery).
public struct SubtitleQuery: Equatable, Sendable {
    public var title: String
    public var year: String?
    public var season: Int?
    public var episode: Int?

    private static let episodeCode = Pattern(#"\bS(\d{1,4})\s*E(\d{1,4})\b"#, ignoreCase: true)
    private static let yearInBrackets = Pattern(#"\((\d{4})\)"#)
    private static let spaces = Pattern(#"\s+"#)

    /// "Dark S01E02", "Heat (1995)".
    public init(_ text: String) {
        let code = Self.episodeCode.first(in: text)
        year = Self.yearInBrackets.first(in: text)?.groups[1]
        season = code?.groups[1].flatMap { Int($0) }
        episode = code?.groups[2].flatMap { Int($0) }
        let rest = Self.yearInBrackets.replacingFirst(in: Self.episodeCode.replacingFirst(in: text, with: ""), with: "")
        title = Self.spaces.replacingAll(in: rest, with: " ").trimmed
    }
}
