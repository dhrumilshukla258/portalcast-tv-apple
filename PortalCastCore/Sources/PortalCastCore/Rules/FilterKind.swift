import Foundation

/// What titles can be filtered by, in the order of the Filters panel (Android:
/// ui/discover/DiscoverFilters.kt FilterDim).
public enum FilterKind: CaseIterable, Sendable {
    case genre, language, country, channel, mood, imdb

    public var title: String {
        switch self {
        case .genre: return "Genre"
        case .language: return "Language"
        case .country: return "Country"
        case .channel: return "Channel / Platform"
        case .mood: return "Mood"
        case .imdb: return "IMDb rating"
        }
    }

    public func options(in facets: DiscoverFacets) -> [FacetValue] {
        let all: [FacetValue]
        switch self {
        case .genre: all = facets.genres.filter { !$0.value.equalsIgnoringCase("Uncategorized") }
        case .language: all = facets.languages
        case .country: all = facets.countries
        case .channel: all = facets.networks
        case .mood: all = facets.themes
        case .imdb: all = facets.imdbRatings
        }
        var seen: Set<String> = []
        return all.filter { !$0.value.isBlank && seen.insert($0.value).inserted }
    }

    /// "hi" is Hindi, 7 is "7+".
    public func display(_ value: String) -> String {
        switch self {
        case .language: return Self.languageName(value)
        case .imdb: return "\(value)+"
        default: return value
        }
    }

    /// Unknown codes stay as they are.
    static func languageName(_ code: String) -> String {
        switch code.lowercased() {
        // TMDB's own: Mandarin is "zh".
        case "cn": return "Cantonese"
        case "xx": return "No language"
        default:
            guard (2...3).contains(code.count) else { return code }
            return Locale(identifier: "en").localizedString(forLanguageCode: code)?.nonBlank ?? code
        }
    }
}

extension DiscoverFilter {
    /// What is set, as the panel shows it; nil when nothing is.
    public func value(of kind: FilterKind) -> String? {
        switch kind {
        case .genre:
            let all = genres + notGenres.map { "not \($0)" }
            return all.isEmpty ? nil : all.joined(separator: ", ")
        case .language: return language?.nonBlank
        case .country: return country?.nonBlank
        case .channel: return network?.nonBlank
        case .mood: return theme?.nonBlank
        case .imdb: return minImdb?.nonBlank
        }
    }

    /// One value; nil is any.
    public func with(_ kind: FilterKind, _ value: String?) -> DiscoverFilter {
        var f = self
        switch kind {
        case .genre:
            f.genres = value.map { [$0] } ?? []
            f.notGenres = []
        case .language: f.language = value
        case .country: f.country = value
        case .channel: f.network = value
        case .mood: f.theme = value
        case .imdb: f.minImdb = value
        }
        return f
    }

    /// Over the titles it finds: "Drama, not Horror · Hindi · IMDb 7+ (1234)". `total`: nil until it is known.
    public func line(total: Int?) -> String {
        let parts = FilterKind.allCases.compactMap { kind in
            value(of: kind).map { (kind == .imdb ? "IMDb " : "") + kind.display($0) }
        }
        return parts.joined(separator: " · ") + (total.map { " (\($0))" } ?? "")
    }
}
