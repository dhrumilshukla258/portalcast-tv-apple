import Foundation

/// `GET /api/v2/people/<id>`: a person and their titles in the catalog, newest first (Android:
/// data/model/TitleDetails.kt PersonPage).
public struct PersonPage: Decodable, Equatable, Sendable {
    public var person: PersonInfo
    public var credits: [PersonTitle]

    enum CodingKeys: String, CodingKey { case person, credits }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        person = try c.decode(PersonInfo.self, forKey: .person)
        credits = c.list(.credits)
    }

    /// Under the name: "Known for Acting", "Born 1970-01-01, Leeds", "12 titles here" (Android:
    /// ui/person/PersonScreen.kt).
    public var facts: [String] {
        let born = person.birthday.map { day in "Born \(day)" + (person.placeOfBirth.map { ", \($0)" } ?? "") }
        return [
            person.knownFor.map { "Known for \($0)" }, born, person.deathday.map { "Died \($0)" },
            "\(credits.count) \(credits.count == 1 ? "title" : "titles") here",
        ].compactMap { $0 }
    }
}

public struct PersonInfo: Decodable, Equatable, Sendable {
    public var name: String
    public var photo: String?
    public var biography: String?
    public var knownFor: String?
    public var birthday: String?
    public var deathday: String?
    public var placeOfBirth: String?

    enum CodingKeys: String, CodingKey { case name, photo, biography, knownFor, birthday, deathday, placeOfBirth }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.text(.name) ?? ""
        photo = c.text(.photo)?.nonBlank
        biography = c.text(.biography)?.nonBlank
        knownFor = c.text(.knownFor)?.nonBlank
        birthday = c.text(.birthday)?.nonBlank
        deathday = c.text(.deathday)?.nonBlank
        placeOfBirth = c.text(.placeOfBirth)?.nonBlank
    }
}

/// A title and what the person did in it.
public struct PersonTitle: Decodable, Equatable, Hashable, Sendable {
    public var item: MediaItem
    /// "2019 · The Hero · Director".
    public var line: String

    private struct Role: Decodable {
        let kind: String
        let role: String?

        enum CodingKeys: String, CodingKey { case kind, role }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = c.text(.kind) ?? ""
            role = c.text(.role)?.nonBlank
        }
    }

    enum CodingKeys: String, CodingKey { case roles }

    public init(from decoder: any Decoder) throws {
        item = try MediaItem(from: decoder)
        let roles: [Role] = try decoder.container(keyedBy: CodingKeys.self).list(.roles)
        let words = roles.map { $0.role ?? $0.kind.prefix(1).uppercased() + $0.kind.dropFirst() }
        line = ([item.displayYear].compactMap { $0 } + words).filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The Cast page's chips, as the server names them.
public enum PeopleRole: String, CaseIterable, Sendable {
    case all, actor, actress, director, creator, writer

    public var title: String {
        switch self {
        case .all: return "All"
        case .actor: return "Actors"
        case .actress: return "Actresses"
        case .director: return "Directors"
        case .creator: return "Creators"
        case .writer: return "Writers"
        }
    }

    /// Without those that nobody has; actors and actresses come once the server knows who is which.
    public static func shown(_ counts: [String: Int]) -> [PeopleRole] {
        allCases.filter { $0 == .all || counts.isEmpty || (counts[$0.rawValue] ?? 0) > 0 }
    }
}

extension PersonHit {
    /// "Actor · 112", under a photo in the Cast page.
    public var shortLine: String { [knownFor?.nonBlank, titles > 0 ? String(titles) : nil].compactMap { $0 }.joined(separator: " · ") }

    /// The photo as large as a poster.
    public var largePhoto: String? { photo?.replacingOccurrences(of: "/w185/", with: "/w342/") }
}
