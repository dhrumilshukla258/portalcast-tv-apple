import Foundation

/// The envelope of `/movies`, `/series` and their category lists: 14 items a page.
public struct Paged<Item: Decodable & Sendable>: Decodable, Sendable {
    public var totalItems: Int?
    public var data: [Item]

    public init(data: [Item], totalItems: Int? = nil) {
        self.data = data
        self.totalItems = totalItems
    }

    enum CodingKeys: String, CodingKey {
        case data
        case totalItems = "total_items"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalItems = c.int(.totalItems)
        data = c.list(.data)
    }
}

/// One choice of a Discover filter and how many titles it has.
public struct FacetValue: Codable, Equatable, Sendable {
    public var value: String
    public var count: Int
    public var logo: String?

    public init(value: String, count: Int = 0) {
        self.value = value
        self.count = count
    }

    enum CodingKeys: String, CodingKey { case value, count, logo }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        value = c.text(.value) ?? ""
        count = c.int(.count) ?? 0
        logo = c.text(.logo)
    }
}

public struct DiscoverFacets: Codable, Equatable, Sendable {
    public var genres: [FacetValue] = []
    public var countries: [FacetValue] = []
    public var themes: [FacetValue] = []
    public var languages: [FacetValue] = []
    public var networks: [FacetValue] = []
    public var imdbRatings: [FacetValue] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case genres, countries, themes, languages, networks, imdbRatings }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        genres = c.list(.genres)
        countries = c.list(.countries)
        themes = c.list(.themes)
        languages = c.list(.languages)
        networks = c.list(.networks)
        imdbRatings = c.list(.imdbRatings)
    }
}

/// `GET /api/v2/discover/browse`: 40 a page.
public struct BrowsePage: Codable, Equatable, Sendable {
    public var data: [MediaItem]
    public var totalItems: Int?

    public init(data: [MediaItem] = [], totalItems: Int? = nil) {
        self.data = data
        self.totalItems = totalItems
    }

    enum CodingKeys: String, CodingKey {
        case data
        case totalItems = "total_items"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        data = c.list(.data)
        totalItems = c.int(.totalItems)
    }

    public func hasMore(after shown: Int) -> Bool { (totalItems ?? 0) > shown }
}

/// `GET /api/v2/discover/recommendations`, for servers without `/home`.
public struct Recommendations: Decodable, Sendable {
    public var data: [MediaItem]
    public var basedOnTitle: String?

    public init(data: [MediaItem], basedOnTitle: String?) {
        self.data = data
        self.basedOnTitle = basedOnTitle
    }

    enum CodingKeys: String, CodingKey { case data, basedOnTitle }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        data = c.list(.data)
        basedOnTitle = c.text(.basedOnTitle)
    }
}

/// `GET /api/v2/home`: the viewer's own rows, and their genres, most watched first.
public struct HomeAnswer: Codable, Equatable, Sendable {
    public struct Row: Codable, Equatable, Sendable {
        public var key: String
        public var title: String
        public var data: [MediaItem]

        public init(key: String, title: String, data: [MediaItem]) {
            self.key = key
            self.title = title
            self.data = data
        }

        enum CodingKeys: String, CodingKey { case key, title, data }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = c.text(.key) ?? ""
            title = c.text(.title) ?? ""
            data = c.list(.data)
        }
    }

    public var rows: [Row]
    public var genreOrder: [String]

    public init(rows: [Row] = [], genreOrder: [String] = []) {
        self.rows = rows
        self.genreOrder = genreOrder
    }

    enum CodingKeys: String, CodingKey { case rows, genreOrder }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rows = c.list(.rows)
        genreOrder = c.list(.genreOrder)
    }
}

struct Variants: Decodable, Sendable {
    let variants: [MediaItem]

    enum CodingKeys: String, CodingKey { case variants }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        variants = c.list(.variants)
    }
}

struct Cards: Decodable, Sendable {
    let data: [MediaItem]

    enum CodingKeys: String, CodingKey { case data }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        data = c.list(.data)
    }
}

struct ContentIds: Decodable, Sendable {
    let ids: [String]

    enum CodingKeys: String, CodingKey { case ids }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ids = c.list(.ids)
    }
}

/// Someone found by name or shown in the Cast row.
public struct PersonHit: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var photo: String?
    public var knownFor: String?
    public var titles: Int

    enum CodingKeys: String, CodingKey { case id, name, photo, knownFor, titles }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = c.text(.name) ?? ""
        photo = c.text(.photo)
        knownFor = c.text(.knownFor)
        titles = c.int(.titles) ?? 0
    }

    /// "SR", where there is no photo.
    public var initials: String {
        name.split(separator: " ").prefix(2).compactMap { $0.first.map(String.init) }.joined()
    }
}

extension PersonHit {
    /// "Actor · 12 titles".
    public var line: String? {
        [knownFor?.nonBlank, titles > 0 ? "\(titles) \(titles == 1 ? "title" : "titles")" : nil].compactMap { $0 }.joined(separator: " · ").nonBlank
    }
}

/// The person a query clearly names, with their best-known titles.
public struct FeaturedPerson: Decodable, Equatable, Sendable {
    public var id: Int
    public var name: String
    public var credits: [MediaItem]

    enum CodingKeys: String, CodingKey { case id, name, credits }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        name = c.text(.name) ?? ""
        credits = c.list(.credits)
    }
}

/// `GET /api/v2/search/people`.
public struct PeopleSearch: Decodable, Sendable {
    public var people: [PersonHit]
    public var featured: FeaturedPerson?

    enum CodingKeys: String, CodingKey { case people, featured }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        people = c.list(.people)
        featured = c.object(.featured)
    }
}

public struct PeoplePage: Decodable, Sendable {
    public var data: [PersonHit]
    public var total: Int
    /// People per role; nil until the server has counted them.
    public var counts: [String: Int]?

    enum CodingKeys: String, CodingKey { case data, total, counts }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        data = c.list(.data)
        total = c.int(.total) ?? 0
        counts = c.object(.counts)
    }
}
