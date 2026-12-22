import Foundation

/// What `discover/browse` is asked for (Android: data/model/Discover.kt DiscoverQuery).
public struct DiscoverFilter: Equatable, Sendable {
    /// "movie", "series" or nil for both.
    public var type: String?
    /// All of these.
    public var genres: [String] = []
    /// None of these.
    public var notGenres: [String] = []
    public var country: String?
    public var language: String?
    public var theme: String?
    public var network: String?
    /// "7" is 7 and up.
    public var minImdb: String?

    public init(type: String? = nil, genres: [String] = []) {
        self.type = type
        self.genres = genres
    }

    var query: Query {
        [
            ("type", type), ("genre", genres.isEmpty ? nil : genres.joined(separator: ",")),
            ("country", country?.nonBlank), ("language", language?.nonBlank), ("theme", theme?.nonBlank),
            ("network", network?.nonBlank), ("notGenre", notGenres.isEmpty ? nil : notGenres.joined(separator: ",")),
            ("minImdb", minImdb?.nonBlank),
        ]
    }

    /// How many are set; the "Filters · n" button.
    public var activeCount: Int {
        genres.count + notGenres.count + [country, language, theme, network, minImdb].filter { $0?.nonBlank != nil }.count
    }

    /// A genre pressed in its list: required, then left out, then off.
    public mutating func cycle(genre: String) {
        if genres.contains(genre) {
            genres.removeAll { $0 == genre }
            notGenres.append(genre)
        } else if notGenres.contains(genre) {
            notGenres.removeAll { $0 == genre }
        } else {
            genres.append(genre)
        }
    }

    private static let toSeries = [
        "Action": "Action & Adventure", "Adventure": "Action & Adventure", "Science Fiction": "Sci-Fi & Fantasy",
        "Fantasy": "Sci-Fi & Fantasy", "War": "War & Politics",
    ]
    private static let toMovie = [
        "Action & Adventure": "Action", "Sci-Fi & Fantasy": "Science Fiction", "War & Politics": "War",
    ]

    /// The same choices for another section: genres have other names for series, and channels
    /// are a series thing (Android: ui/discover/SharedFilter.kt).
    public func carried(to type: String?) -> DiscoverFilter {
        let names = type == "series" ? Self.toSeries : type == "movie" ? Self.toMovie : [:]
        func renamed(_ list: [String]) -> [String] {
            var seen: Set<String> = []
            return list.map { names[$0] ?? $0 }.filter { seen.insert($0).inserted }
        }
        var f = self
        f.type = type
        f.genres = renamed(genres)
        f.notGenres = renamed(notGenres).filter { !f.genres.contains($0) }
        if type == "movie" { f.network = nil }
        return f
    }
}

/// The order of a category's titles; the button goes to the other one (Android:
/// ui/movies/CatalogViewModel.kt CatalogSort).
public enum CatalogSort: String, CaseIterable, Sendable {
    case latest, alphabetic

    public var label: String {
        switch self {
        case .latest: return "Latest"
        case .alphabetic: return "A–Z"
        }
    }

    public var toggled: CatalogSort { self == .latest ? .alphabetic : .latest }
}
