import Foundation

/// A title named from outside the app: `portalcast://open/movie/123` opens its page, `portalcast://play/movie/123` also
/// plays it. Every program can open such an address, so only these words and plain ids are taken.
public struct TitleAddress: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case movie, series }

    /// Also in Config/Info.plist, which tells tvOS.
    public static let scheme = "portalcast"
    static let longestId = 128
    /// What ids are made of, and what needs no escaping in an address.
    private static let idCharacters = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.:=+".utf8)

    public let kind: Kind
    /// Without "movie_" or "series_".
    public let id: String
    public let plays: Bool

    /// nil: not an id.
    public init?(kind: Kind, id: String, plays: Bool = false) {
        guard !id.isEmpty, id.utf8.count <= Self.longestId, id.utf8.allSatisfy(Self.idCharacters.contains) else { return nil }
        self.kind = kind
        self.id = id
        self.plays = plays
    }

    /// nil: anything but the two forms above.
    public init?(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.scheme?.lowercased() == Self.scheme,
              parts.user == nil, parts.password == nil, parts.port == nil, parts.query == nil, parts.fragment == nil,
              let action = parts.host, action == "open" || action == "play" else { return nil }
        let path = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard path.count == 3, path[0].isEmpty, let kind = Kind(rawValue: path[1]) else { return nil }
        self.init(kind: kind, id: path[2], plays: action == "play")
    }

    /// The same title, to be played.
    public var playing: TitleAddress? { TitleAddress(kind: kind, id: id, plays: true) }

    public var url: URL? { URL(string: "\(Self.scheme)://\(plays ? "play" : "open")/\(kind.rawValue)/\(id)") }

    /// The title's id in the server's catalog.
    public var catalogId: String { "\(kind.rawValue)_\(id)" }
}
