#if DEBUG
import Foundation
import PortalCastCore

/// Answers Home's requests out of the app itself, for the focus tests in UITests: no server, drawn
/// pictures (DrawnPictures), and the same titles every time. Not part of a release build.
struct CannedServer: HTTPTransport {
    static let launchArgument = "-canned-answers"

    /// A signed-in viewer, kept nowhere.
    struct Viewer: SessionStorage {
        func readServer() -> String? { "http://canned.invalid" }
        func writeServer(_ server: String?) {}
        func readSession() -> Session? {
            Session(accessToken: "canned", refreshToken: "canned", refreshIssuedAt: Date(), user: User(id: 1, email: "tv@example.com"))
        }
        func writeSession(_ session: Session?) {}
    }

    /// Settings of a first start.
    static func freshDefaults() -> UserDefaults {
        let suite = "canned-answers"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        return UserDefaults(suiteName: suite) ?? .standard
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let url = URLComponents(string: request.url) else { throw ApiError.noServer }
        func value(_ name: String) -> String? { url.queryItems?.first { $0.name == name }?.value }
        let body: String
        switch url.path {
        case "/api/v2/home":
            body = #"{"rows":[{"key":"top","title":"Row Alpha","data":\#(Self.titles("Alpha"))},{"key":"more","title":"Row Beta","data":\#(Self.titles("Beta"))}],"genreOrder":["Drama"]}"#
        case "/api/v2/discover/browse":
            body = #"{"data":\#(Self.titles(value("genre") ?? "Gamma")),"total_items":10}"#
        case "/api/v2/discover/facets":
            body = #"{"genres":[{"value":"Drama","count":10},{"value":"Crime","count":10}]}"#
        case "/api/v2/discover/variants":
            body = value("id") == "movie_Alpha-3" ? Self.twoVersions : #"{"variants":[]}"#
        case "/api/v2/series" where value("search") != nil:
            body = #"{"data":[],"total_items":0}"#
        case "/api/v2/series" where value("seasonId") != nil:
            body = #"{"data":[{"id":"e1","name":"Episode 1. Part 1"},{"id":"e2","name":"Episode 2. Part 2"},{"id":"e3","name":"Episode 3. Part 3"}],"total_items":3}"#
        case "/api/v2/series":
            body = #"{"data":[{"id":"s1","name":"Season 1"},{"id":"s2","name":"Season 2"}]}"#
        case "/api/v2/movies" where value("search") != nil:
            body = #"{"data":\#(Self.titles("Found")),"total_items":10}"#
        case "/api/v2/movies" where value("movieId") == nil:
            body = #"{"data":\#(Self.titles("Shelf")),"total_items":10}"#
        case "/api/v2/movie-groups":
            body = #"{"data":[{"id":"*","title":"All"},{"id":"1","title":"Category 1"}]}"#
        case "/api/v2/movies":
            body = #"{"data":[{"id":"file","name":"1080p"}]}"#
        case "/api/v2/people/1":
            body = #"{"person":{"id":1,"name":"Person 1","knownFor":"Acting"},"credits":\#(Self.titles("Credit"))}"#
        case "/api/v2/people":
            let people = (1...6).map { #"{"id":\#($0),"name":"Person \#($0)"}"# }
            body = #"{"data":[\#(people.joined(separator: ","))],"total":6}"#
        case "/api/user/progress":
            let rows = (1...3).map(Self.watched)
            body = "[" + rows.joined(separator: ",") + "]"
        case "/api/v2/channels":
            let channels = (1...4).map { #"{"id":"\#($0)","name":"Channel \#($0)","number":\#($0),"cmd":"/live.m3u8?t=\#($0)"}"# }
            body = "[" + channels.joined(separator: ",") + "]"
        case "/api/v2/sports":
            let start = Int64(Date().timeIntervalSince1970 * 1000)
            let games = (1...12).map { n in
                let channels = n == 1 ? #"[{"channelId":"1"},{"channelId":"2"}]"# : "[]"
                return #"{"id":"g\#(n)","sport":"\#(n % 2 == 0 ? "Cricket" : "Football")","start":\#(start),"title":"Game \#(n)","broadcast":["Channel 3"],"channels":\#(channels)}"#
            }
            body = #"{"guide":true,"leagues":[],"games":[\#(games.joined(separator: ","))]}"#
        case "/api/user/list":
            body = #"{"data":\#(Self.titles("Saved"))}"#
        case "/api/user/list/ids":
            body = #"{"ids":[]}"#
        case "/api/user/hidden":
            body = #"{"ids":[]}"#
        case "/api/user/profile":
            body = #"{"id":1,"email":"tv@example.com","preferences":{"recentSearches":["found"]}}"#
        default:
            return HTTPResponse(status: 404, body: Data(#"{"error":"Not Found"}"#.utf8))
        }
        return HTTPResponse(status: 200, body: Data(body.utf8))
    }

    /// Ten movies named "Alpha 1" to "Alpha 10"; "Gamma 1" is a series. From the sixth on there are a picture, a rating
    /// and a name too long for its card.
    private static func titles(_ name: String) -> String {
        let items = (1...10).map { n in
            let poster = DrawnPictures.address(width: 342, height: 513, n + name.count)
            let more = n < 6 ? "" : #", a name too long for its card","screenshot_uri":"\#(poster)","rating_best":"\#(n).\#(n - 1)"#
            let type = name == "Gamma" && n == 1 ? "series" : "movie"
            return #"{"id":"\#(type)_\#(name)-\#(n)","type":"\#(type)","name":"\#(name) \#(n)\#(more)"}"#
        }
        return "[" + items.joined(separator: ",") + "]"
    }

    /// "Alpha 3" is there twice.
    private static let twoVersions =
        #"{"variants":[{"id":"movie_a","type":"movie","name":"Alpha 3","variantLabel":"Hindi 4K"},"#
            + #"{"id":"movie_b","type":"movie","name":"Alpha 3","variantLabel":"Tamil"}]}"#

    private static func watched(_ n: Int) -> String {
        #"{"mediaId":"w\#(n)","progress":600,"completed":false,"meta":{"id":"w\#(n)","mediaId":"w\#(n)","type":"movie","title":"Watching \#(n)","currentTime":600,"duration":3600,"progressPercent":16,"timestamp":\#(100 - n),"catalogId":"movie_w\#(n)"}}"#
    }
}
#endif
