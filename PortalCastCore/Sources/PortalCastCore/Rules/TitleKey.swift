import Foundation

/// What makes two names the same title, and what tells its versions apart: the server's own rules
/// (portalcast-server content/titleClean.ts), used when an answer has no `title_key`
/// (Android: util/TitleKey.kt).
public enum TitleKey {
    private static let languages: [(name: String, aliases: [String])] = [
        ("Hindi", ["hindi", "hin", "south dub", "south dubbed", "eng dub", "english dub"]),
        ("Tamil", ["tamil", "tam"]), ("Telugu", ["telugu", "tel"]), ("Malayalam", ["malayalam", "mal"]),
        ("Kannada", ["kannada", "kan", "kann"]), ("Bengali", ["bengali", "bangla", "ben", "bangali"]),
        ("Punjabi", ["punjabi", "pun"]), ("Marathi", ["marathi", "mar"]), ("Odia", ["odia", "oriya"]),
        ("Gujarati", ["gujarati", "gujrati", "guj"]), ("Assamese", ["assamese", "asm"]), ("Urdu", ["urdu"]),
        ("Bhojpuri", ["bhojpuri", "bhoj"]), ("Sindhi", ["sindhi"]), ("English", ["english", "eng", "en"]),
        ("French", ["french"]), ("Spanish", ["spanish", "es"]), ("German", ["german"]), ("Italian", ["italian"]),
        ("Portuguese", ["portuguese", "porteguese", "pt"]), ("Russian", ["russian"]), ("Arabic", ["arabic"]),
        ("Chinese", ["chinese"]), ("Japanese", ["japanese"]), ("Korean", ["korean"]),
    ]

    private static let qualityTags = [
        #"Dual\s*Audio"#, "Dubbed", "Dubb?", "Multi", "TriAudio", "4K", "UHD", "FHD", "HD", "SD", "SDR", "HDR",
        "HDRip", "HDTV", "HDCAM", "BluRay", "Blu-?Ray", "BRRip", "WEBRip", "WEB-?DL", "DVDRip", "DVD-?Rip",
        "CAM", "HDTS", "TS", "PDVD", "480p", "720p", "1080p", "2160p", "CC", "Natok", "Notok", #"Web\s*Series"#,
    ]

    private static let languageOf: [String: String] = {
        var out: [String: String] = [:]
        for l in languages { for a in l.aliases { out[a] = l.name } }
        return out
    }()

    /// Longest first, so "south dubbed" is not read as "south dub"; equal lengths in list order.
    private static func alternatives(_ words: [String]) -> String {
        words.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }
            .map { $0.element }.joined(separator: "|")
    }

    private static let aliases = languages.flatMap(\.aliases)
    private static let languageWords = alternatives(aliases)
    private static let variant = Pattern(
        #"\b("# + alternatives(aliases + qualityTags + ["(?:\(languageWords))" + #"\s+Sub(?:bed|titled)?"#]) + #")\b"#, ignoreCase: true
    )
    private static let language = Pattern(#"\b("# + languageWords + #")\b"#, ignoreCase: true)
    private static let quality = Pattern(#"\b("# + alternatives(qualityTags) + #")\b"#, ignoreCase: true)

    private static let channelPrefix = Pattern(
        [
            #"^(Colors(?:\s+(?:Kannada|Tamil|Gujarati|Bangla|Marathi|Odia|Punjabi|Rishtey|Super|Infinity))?"#,
            #"|Zee(?:\s+(?:TV|Telugu|Tamil|Kannada|Marathi|Bangla|Punjabi|Malayalam|Cafe|Cinema|News|Anmol|Bollywood|Classic|Action|World))?"#,
            #"|Star(?:\s+(?:Plus|Vijay|Jalsha|Pravah|Suvarna|Maa|Bharat|Utsav|Gold|World|Movies|Sports))?"#,
            #"|Sony(?:\s+(?:TV|SAB|Liv|Max|Aath|Rox|Marathi))?|Sun(?:\s+(?:TV|Bangla|Marathi|Neo|Life))?"#,
            #"|Gemini(?:\s+(?:TV|Music|Movies))?|Maa(?:\s+(?:TV|Gold|Movies))?|ETV(?:\s+(?:Telugu|Plus|Andhra))?"#,
            #"|Life\s+OK|Asianet|Vijay\s*TV|SAB\s*TV|Rishtey|Big\s+Magic|Aaj\s+Tak|Republic\s*TV|NDTV|CNN|BBC|Discovery"#,
            #"|National\s+Geographic|Nat\s+Geo|HUM\s*TV|ARY\s*Digital|Har\s*Pal\s*Geo|MUN\s*TV|Dangal\s*TV|And\s*TV|MTV"#,
            #"|Express\s*Tv|Urdu\s*Tv\s*Show|Urdu\s*1|Untold(?:\s+UK)?)\b\s*([:|\-])?\s*"#,
        ].joined(),
        ignoreCase: true
    )
    private static let emptyBrackets = Pattern(#"[\[(]\s*[\])]"#)
    private static let spaces = Pattern(#"\s+"#)
    private static let edges = Pattern(#"^[\s\-:|,]+|[\s\-:|,]+$"#)
    private static let colon = Pattern(#"\s*:\s*"#)

    /// The name without a channel in front and without language and quality words. A one-word
    /// channel only counts before ":" or "|": "Star Wars" keeps its Star.
    public static func cleaned(_ name: String) -> String {
        var t = channelPrefix.replacingAll(in: name) { m in
            let separator = m.groups[2]
            let isChannel = separator == ":" || separator == "|" || (m.groups[1] ?? "").trimmed.contains(" ")
            return isChannel ? "" : m.groups[0] ?? ""
        }
        t = variant.replacingAll(in: t, with: "")
        t = emptyBrackets.replacingAll(in: t, with: " ")
        t = spaces.replacingAll(in: t, with: " ")
        return edges.replacingAll(in: t, with: "").trimmed
    }

    public static func key(for name: String) -> String {
        let t = colon.replacingAll(in: cleaned(name).lowercased(), with: " ")
        return spaces.replacingAll(in: t, with: " ").trimmed.nonBlank ?? name.trimmed.lowercased()
    }

    /// "Hindi · 4K" for one version; the whole name when it has no such words.
    public static func versionLabel(for name: String) -> String {
        var parts: [String] = []
        for m in language.matches(in: name) {
            if let l = languageOf[(m.groups[0] ?? "").lowercased()], !parts.contains(l) { parts.append(l) }
        }
        var seen: Set<String> = []
        for m in quality.matches(in: language.replacingAll(in: name, with: " ")) {
            let tag = (m.groups[0] ?? "").trimmed
            if seen.insert(tag.uppercased()).inserted { parts.append(tag) }
        }
        return parts.isEmpty ? name.trimmed : parts.joined(separator: " · ")
    }
}
