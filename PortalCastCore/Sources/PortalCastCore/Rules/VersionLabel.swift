import Foundation

/// A version's label for the picker: the language large, the rest as chips (Android:
/// ui/discover/VariantLabels.kt). "Hindi (+ English Subtitles) 4K HDR" is "Hindi" with
/// "English subs", "4K" and "HDR".
public struct VersionLabel: Equatable, Sendable {
    public enum ChipKind: String, Sendable { case quality, subtitles }

    public struct Chip: Equatable, Sendable {
        public let text: String
        public let kind: ChipKind
    }

    public let primary: String
    public let chips: [Chip]

    private static let subtitles = Pattern(#"\(\s*(?:\+\s*)?([^()]*?)\s+Subtitles\s*\)"#, ignoreCase: true)
    private static let spaces = Pattern(#"\s+"#)
    private static let trailingQuality: Pattern = {
        let tags = [
            #"Dual\s*Audio"#, "Dubbed", "Dubb?", "Multi", "TriAudio", "4K", "UHD", "FHD", "HD", "SD", "SDR", "HDR",
            "HDRip", "HDTV", "HDCAM", "BluRay", "Blu-?Ray", "BRRip", "WEBRip", "WEB-?DL", "DVDRip", "DVD-?Rip",
            "CAM", "HDTS", "TS", "PDVD", #"HDR10\+?"#, "HLG", #"Dolby\s*Vision"#, "DV",
            "480p", "576p", "720p", "1080p", "1440p", "2160p", "CC",
        ]
        let longestFirst = tags.sorted { $0.count > $1.count }.joined(separator: "|")
        return Pattern(#"(?:^|\s)("# + longestFirst + #")\s*$"#, ignoreCase: true)
    }()

    public init(_ label: String?) {
        var rest = (label ?? "").trimmed
        var chips: [Chip] = []
        if let m = Self.subtitles.first(in: rest) {
            if let language = m.groups[1]?.trimmed.nonBlank { chips.append(Chip(text: "\(language) subs", kind: .subtitles)) }
            rest = Self.spaces.replacingAll(in: rest.replacingCharacters(in: m.range, with: " "), with: " ").trimmed
        }
        var tags: [String] = []
        while let m = Self.trailingQuality.first(in: rest), let tag = m.groups[1] {
            tags.insert(tag, at: 0)
            rest = String(rest[..<m.range.lowerBound]).trimmed
        }
        if rest.isEmpty {
            primary = tags.isEmpty ? "Version" : tags.joined(separator: " ")
            self.chips = chips
        } else {
            primary = rest
            self.chips = chips + tags.map { Chip(text: $0, kind: .quality) }
        }
    }
}
