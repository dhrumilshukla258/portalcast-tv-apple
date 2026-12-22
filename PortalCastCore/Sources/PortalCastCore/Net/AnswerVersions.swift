import Foundation

/// The server names the version of its catalog and of the viewer's Home in every answer. A read
/// that carries that version may be kept for a year; when the version moves, the address changes,
/// so only what is opened again is fetched (Android: data/net/AnswerVersions.kt).
public struct AnswerVersions: Equatable, Sendable {
    public private(set) var catalog: String?
    public private(set) var home: String?
    /// When the newest answer read was made, by the server's clock.
    private var newest: Date?

    public init() {}

    private static let catalogPaths = Pattern(
        #"^/api/v2/(discover/(facets|details|variants|browse)|people/\d+|search/people|movie-groups|series-groups|groups|movies|series)$"#
    )
    private static let personalPaths = Pattern(#"^/api/v2/(home|discover/(rows|recommendations))$"#)

    /// From an answer of the server. One without the headers clears the versions. An answer out
    /// of the local cache is older than the newest one and says nothing.
    public mutating func read(_ response: HTTPResponse, path: String) {
        guard path.hasPrefix("/api/") else { return }
        if let made = response.headers["date"].flatMap(Self.date(from:)) {
            if let newest, made < newest { return }
            newest = made
        }
        catalog = response.headers["x-catalog-version"]
        home = response.headers["x-home-version"]
    }

    /// The query with `v` when the read may be kept. A title's own answer never is: it holds
    /// play links.
    public func pinned(_ query: Query, path: String) -> Query {
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        if value("v") != nil { return query }
        let version: String?
        if Self.personalPaths.isFound(in: path) {
            version = home
        } else if Self.catalogPaths.isFound(in: path) {
            version = catalog
        } else {
            version = nil
        }
        guard let version else { return query }
        if let movie = value("movieId"), movie != "0" { return query }
        if value("seasonId") != nil || value("episodeId") != nil { return query }
        return query + [(name: "v", value: version)]
    }

    public static func == (a: AnswerVersions, b: AnswerVersions) -> Bool { a.catalog == b.catalog && a.home == b.home }

    /// "Tue, 22 Dec 2026 10:15:00 GMT".
    static func date(from header: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f.date(from: header)
    }
}
