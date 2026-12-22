import Foundation
import XCTest
@testable import PortalCastCore

enum Fixture {
    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: XCTUnwrap(Bundle.module.resourceURL).appendingPathComponent("Fixtures/\(name).json"))
    }

    static func read<T: Decodable>(_ name: String, as type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(type, from: data(name))
    }
}

/// A server that answers from a script and remembers what it was asked.
actor FakeServer: HTTPTransport {
    typealias Answer = @Sendable (HTTPRequest) throws -> HTTPResponse

    private(set) var requests: [HTTPRequest] = []
    private var answer: Answer

    init(_ answer: @escaping Answer) { self.answer = answer }

    func set(_ answer: @escaping Answer) { self.answer = answer }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        // Lets other callers in, so that shared work is really shared.
        await Task.yield()
        return try answer(request)
    }

    func asked(_ part: String) -> [HTTPRequest] { requests.filter { $0.url.contains(part) } }
}

extension HTTPResponse {
    static func json(_ text: String, status: Int = 200, headers: [String: String] = [:]) -> HTTPResponse {
        HTTPResponse(status: status, headers: headers, body: Data(text.utf8))
    }
}

final class MemoryStorage: SessionStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var server: String?
    private var session: Session?

    init(server: String? = nil, session: Session? = nil) {
        self.server = server
        self.session = session
    }

    func readServer() -> String? { lock.withLock { server } }
    func writeServer(_ server: String?) { lock.withLock { self.server = server } }
    func readSession() -> Session? { lock.withLock { session } }
    func writeSession(_ session: Session?) { lock.withLock { self.session = session } }
}

enum Sample {
    static let server = "http://192.168.1.10:3000"
    static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// A token that ends `seconds` after `start`.
    static func token(endsIn seconds: Int, name: String = "a") -> String {
        let payload = Data(#"{"exp":\#(1_800_000_000 + seconds),"name":"\#(name)"}"#.utf8).base64EncodedString()
        return "h.\(payload.replacingOccurrences(of: "=", with: "")).s"
    }

    static func session(token: String = Sample.token(endsIn: 3600)) -> Session {
        Session(accessToken: token, refreshToken: "refresh-1", refreshIssuedAt: start, user: User(id: 1, email: "tv@example.com"))
    }

    static func client(_ fake: FakeServer, session: Session? = Sample.session(), server: String? = Sample.server) -> ApiClient {
        client(over: fake, session: session, server: server)
    }

    static func client(over fake: any HTTPTransport, session: Session? = Sample.session(), server: String? = Sample.server) -> ApiClient {
        let storage = MemoryStorage(server: server, session: session)
        let keeper = SessionKeeper(storage: storage, transport: fake, userAgent: "test", now: { start })
        return ApiClient(keeper: keeper, transport: fake, userAgent: "test")
    }
}

/// The error an async call throws, as an ApiError.
func apiError(_ call: () async throws -> Void) async -> ApiError? {
    do {
        try await call()
        return nil
    } catch {
        return error.asApiError
    }
}
