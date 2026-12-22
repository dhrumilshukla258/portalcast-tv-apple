import Foundation

/// A Live TV group, or a movie or series category.
public struct ChannelGroup: Codable, Equatable, Sendable, Identifiable {
    public static let allId = "*"
    public static let favouritesId = "fav"
    public static let recentId = "recent"

    public var id: String
    public var title: String?
    public var name: String?

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    enum CodingKeys: String, CodingKey { case id, title, name }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.text(.id) ?? ""
        title = c.text(.title)
        name = c.text(.name)
    }

    public var displayTitle: String { title?.nonBlank ?? name ?? "" }
    /// The provider's own "all" group: the app adds one itself.
    public var isPortalAll: Bool { id == "*" || id == "0" || displayTitle.equalsIgnoringCase("all") }
}

public struct Channel: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String?
    public var number: Int?
    public var groupId: String?
    public var logo: String?
    public var screenshotUri: String?
    /// The channel's own HLS address on this server; played as it is.
    public var cmd: String?

    public init(id: String, name: String? = nil, number: Int? = nil, groupId: String? = nil, cmd: String? = nil) {
        self.id = id
        self.name = name
        self.number = number
        self.groupId = groupId
        self.cmd = cmd
    }

    enum CodingKeys: String, CodingKey {
        case id, name, number, logo, cmd
        case groupId = "tv_genre_id"
        case screenshotUri = "screenshot_uri"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.text(.id) ?? ""
        name = c.text(.name)
        number = c.int(.number)
        groupId = c.text(.groupId)
        logo = c.text(.logo)
        screenshotUri = c.text(.screenshotUri)
        cmd = c.text(.cmd)
    }

    public var displayName: String { name ?? "" }
    public var artwork: String? { screenshotUri ?? logo }

    /// The same but for its address.
    public func looks(like other: Channel) -> Bool {
        var other = other
        other.cmd = cmd
        return self == other
    }
}

/// One programme of the guide; the server sends unix seconds as text.
public struct Programme: Decodable, Equatable, Sendable {
    public var startMs: Int64
    public var stopMs: Int64
    public var name: String?
    public var description: String?

    public init(startMs: Int64, stopMs: Int64, name: String? = nil) {
        self.startMs = startMs
        self.stopMs = stopMs
        self.name = name
    }

    enum CodingKeys: String, CodingKey {
        case name, description
        case start = "start_timestamp"
        case stop = "stop_timestamp"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startMs = (Int64(c.text(.start) ?? "") ?? 0) * 1000
        stopMs = (Int64(c.text(.stop) ?? "") ?? 0) * 1000
        name = c.text(.name)
        description = c.text(.description)
    }

    public func isOn(at nowMs: Int64) -> Bool { startMs <= nowMs && nowMs < stopMs }

    public func progress(at nowMs: Int64) -> Double {
        let length = stopMs - startMs
        guard length > 0 else { return 0 }
        return min(max(Double(nowMs - startMs) / Double(length), 0), 1)
    }
}
