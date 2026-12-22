import Foundation

/// Every call to the server goes through here: address, token, one retry after a 401, answer
/// versions, errors.
public actor ApiClient {
    public let keeper: SessionKeeper
    private let transport: any HTTPTransport
    private let userAgent: String
    private let onAnswer: @Sendable (HTTPResponse) -> Void
    private var versions = AnswerVersions()
    nonisolated let serverTime = ServerTime()

    /// `onAnswer` sees every answer (the app reads `X-IPTV` from it).
    public init(
        keeper: SessionKeeper, transport: any HTTPTransport, userAgent: String,
        onAnswer: @escaping @Sendable (HTTPResponse) -> Void = { _ in }
    ) {
        self.keeper = keeper
        self.transport = transport
        self.userAgent = userAgent
        self.onAnswer = onAnswer
    }

    /// "PortalcastTV/1.0 (tvOS 26.1; AppleTV14,1)". The server treats a client whose name holds
    /// one of these words as a TV browser and stops relaying live streams for it.
    public static func userAgent(version: String, system: String, model: String) -> String {
        Pattern("Tizen|SMART-TV|SmartTV|Web0S|WebOS", ignoreCase: true)
            .replacingAll(in: "PortalcastTV/\(version) (tvOS \(system); \(model))", with: "TV")
    }

    func get<T: Decodable & Sendable>(_ path: String, _ query: Query = [], as type: T.Type = T.self) async throws -> T {
        try Self.decode(try await send("GET", path, query), as: type)
    }

    func post<T: Decodable & Sendable>(_ path: String, _ body: some Encodable & Sendable, as type: T.Type = T.self) async throws -> T {
        try Self.decode(try await send("POST", path, body: try JSONEncoder().encode(body)), as: type)
    }

    func put(_ path: String, _ body: some Encodable & Sendable) async throws -> HTTPResponse {
        try await send("PUT", path, body: try JSONEncoder().encode(body))
    }

    static func decode<T: Decodable>(_ response: HTTPResponse, as type: T.Type) throws -> T {
        do {
            return try JSONDecoder().decode(type, from: response.body)
        } catch {
            throw ApiError.malformed(Copy.Errors.unreadable)
        }
    }

    @discardableResult
    func send(_ method: String, _ path: String, _ query: Query = [], body: Data? = nil) async throws -> HTTPResponse {
        guard let server = await keeper.state.server else { throw ApiError.noServer }
        let asked = method == "GET" ? versions.pinned(query, path: path) : query
        var request = HTTPRequest(method: method, url: server + path + WebAddress.query(asked), body: body)
        request.headers["User-Agent"] = userAgent
        if body != nil { request.headers["Content-Type"] = "application/json" }

        var token: String?
        if !path.hasPrefix("/api/auth/") { token = await keeper.accessToken() }
        if let token { request.headers["Authorization"] = "Bearer \(token)" }

        var response = try await transport.send(request)
        if response.status == 401, let used = token, let fresh = await keeper.renewed(instead: used), fresh != used {
            request.headers["Authorization"] = "Bearer \(fresh)"
            response = try await transport.send(request)
        }
        versions.read(response, path: path)
        // The account's own answers are never kept on disk, so their date is now.
        if path.hasPrefix("/api/user/") { serverTime.read(response) }
        onAnswer(response)
        guard (200..<300).contains(response.status) else { throw ApiError.from(response, path: path) }
        return response
    }

    /// Whether anything answers at this address; which status it answers does not matter.
    func probe(_ server: String) async throws {
        _ = try await transport.send(HTTPRequest(url: server + "/api/v2/provider-key", headers: ["User-Agent": userAgent]))
    }
}
