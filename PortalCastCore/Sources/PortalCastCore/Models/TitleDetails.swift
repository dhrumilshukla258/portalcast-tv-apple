import Foundation

public struct PersonCredit: Decodable, Equatable, Hashable, Sendable {
    /// Without one (older servers) there is no page to open.
    public var id: Int?
    public var name: String
    /// The character or the job.
    public var role: String?
    public var photo: String?

    enum CodingKeys: String, CodingKey { case id, name, role, photo }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.int(.id)
        name = c.text(.name) ?? ""
        role = c.text(.role)
        photo = c.text(.photo)
    }
}

/// `GET /api/v2/discover/details`: what a title's page shows beyond its card. All of it can be
/// missing (Android: data/model/TitleDetails.kt).
public struct TitleDetails: Decodable, Equatable, Sendable {
    public var tagline: String?
    public var ageRating: String?
    public var studios: String?
    public var collection: String?
    public var writers: String?
    public var logo: String?
    public var cast: [PersonCredit]
    public var directors: [PersonCredit]
    public var creators: [PersonCredit]
    public var writersPeople: [PersonCredit]

    enum CodingKeys: String, CodingKey {
        case tagline, ageRating, studios, collection, writers, logo, cast, directors, creators, writersPeople
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tagline = c.text(.tagline)
        ageRating = c.text(.ageRating)
        studios = c.text(.studios)
        collection = c.text(.collection)
        writers = c.text(.writers)
        logo = c.text(.logo)
        cast = c.list(.cast)
        directors = c.list(.directors)
        creators = c.list(.creators)
        writersPeople = c.list(.writersPeople)
    }
}

/// The words of a title's page (Android: ui/components/TitleDetails.kt, PeopleRow.kt,
/// ui/movies/MovieDetailScreen.kt).
public enum TitlePageRules {
    public struct Credit: Equatable, Hashable, Sendable {
        public let person: PersonCredit
        /// Under the name: the character or the job.
        public let line: String?
    }

    /// Cast first, then creators, directors and writers.
    public static func people(of details: TitleDetails?) -> [Credit] {
        guard let details else { return [] }
        let all = details.cast.prefix(20).map { Credit(person: $0, line: $0.role?.nonBlank) }
            + details.creators.map { Credit(person: $0, line: "Creator") }
            + details.directors.map { Credit(person: $0, line: "Director") }
            + details.writersPeople.prefix(4).map { Credit(person: $0, line: $0.role?.nonBlank ?? "Writer") }
        var seen: Set<String> = []
        return all.filter { seen.insert("\($0.person.id.map(String.init) ?? $0.person.name)|\($0.line ?? "")").inserted }
    }

    /// "PG-13  ·  Columbia Pictures  ·  The Dark Knight Collection".
    public static func facts(item: MediaItem, details: TitleDetails?) -> String {
        let studios = (details?.studios ?? item.studios)?.split(separator: ",").prefix(2)
            .map { String($0).trimmed }.joined(separator: ", ")
        return [details?.ageRating ?? item.ratingMpaa, studios, details?.collection ?? item.collection]
            .compactMap { $0?.nonBlank }.joined(separator: "  ·  ")
    }

    private static func real(_ text: String?) -> String? {
        guard let t = text?.trimmed, !t.isEmpty, t != "-", t != "N/A" else { return nil }
        return t
    }

    /// "Director: …", "Cast: …", "Country: …", those that are known.
    public static func credits(item: MediaItem, details: TitleDetails?) -> [String] {
        let named = details?.cast.map { p in p.role?.nonBlank.map { "\(p.name) (\($0))" } ?? p.name } ?? []
        let cast = named.isEmpty ? real(item.actors ?? item.cast) : named.joined(separator: ", ")
        return [
            real(item.director).map { "Director: \($0)" }, cast.map { "Cast: \($0)" }, real(item.country).map { "Country: \($0)" },
        ].compactMap { $0 }
    }

    public static func overview(of item: MediaItem) -> String? { real(item.overview) }

    /// Everything about the title in one text, for reading in full.
    public static func about(item: MediaItem, details: TitleDetails?) -> String {
        ([overview(of: item)] + credits(item: item, details: details) + [details?.studios?.nonBlank.map { "Studio: \($0)" }])
            .compactMap { $0 }.joined(separator: "\n\n")
    }
}
