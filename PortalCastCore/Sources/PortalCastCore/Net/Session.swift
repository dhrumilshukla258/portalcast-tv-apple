import Foundation

public struct Session: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String
    /// When it was made; it ends 180 days later and is never made longer.
    public var refreshIssuedAt: Date
    public var user: User

    public init(accessToken: String, refreshToken: String, refreshIssuedAt: Date, user: User) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.refreshIssuedAt = refreshIssuedAt
        self.user = user
    }
}

/// Where the server's address and the session are kept between starts. The app keeps the session
/// in the Keychain; tests in memory.
public protocol SessionStorage: Sendable {
    func readServer() -> String?
    func writeServer(_ server: String?)
    func readSession() -> Session?
    func writeSession(_ session: Session?)
}

/// What the app shows depends on: signed in, a server but no session, or neither.
public struct SessionState: Equatable, Sendable {
    public var server: String?
    public var session: Session?

    public init(server: String?, session: Session?) {
        self.server = server
        self.session = session
    }

    /// Whose answers a cache holds; another viewer or server never sees them.
    public var owner: String? {
        guard let session, let server else { return nil }
        return "\(session.user.id)@\(server)"
    }
}

/// Holds the session, hands out its token and renews it: once at a time, however many calls ask
/// (Android: data/net/TokenRefresher.kt, data/store/SessionStore.kt).
public actor SessionKeeper {
    /// A token this close to its end is renewed before it is used.
    public static let renewWithinSeconds: Int64 = 5 * 60

    public private(set) var state: SessionState
    private let storage: any SessionStorage
    private let transport: any HTTPTransport
    private let userAgent: String
    private let now: @Sendable () -> Date
    private var renewing: Task<String?, Never>?
    private var listeners: [UUID: AsyncStream<SessionState>.Continuation] = [:]

    public init(
        storage: any SessionStorage, transport: any HTTPTransport, userAgent: String,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.storage = storage
        self.transport = transport
        self.userAgent = userAgent
        self.now = now
        state = SessionState(server: storage.readServer(), session: storage.readSession())
    }

    /// The state now, then every change.
    public func states() -> AsyncStream<SessionState> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: SessionState.self)
        continuation.yield(state)
        continuation.onTermination = { [weak self] _ in
            Task { await self?.stopListening(id) }
        }
        listeners[id] = continuation
        return stream
    }

    private func stopListening(_ id: UUID) { listeners[id] = nil }

    private func change(_ new: SessionState) {
        guard new != state else { return }
        state = new
        listeners.values.forEach { $0.yield(new) }
    }

    /// Another server ends the session: its tokens belong to the old one.
    func setServer(_ server: String) {
        let isOther = state.server != nil && state.server != server
        storage.writeServer(server)
        if isOther { storage.writeSession(nil) }
        change(SessionState(server: server, session: isOther ? nil : state.session))
    }

    func signIn(accessToken: String, refreshToken: String, user: User) {
        let session = Session(accessToken: accessToken, refreshToken: refreshToken, refreshIssuedAt: now(), user: user)
        storage.writeSession(session)
        change(SessionState(server: state.server, session: session))
    }

    /// The server stays, so the next pairing does not ask for it again.
    func signOut() {
        storage.writeSession(nil)
        change(SessionState(server: state.server, session: nil))
    }

    func setUser(_ user: User) {
        guard var session = state.session else { return }
        session.user = user
        storage.writeSession(session)
        change(SessionState(server: state.server, session: session))
    }

    /// The token to use now, renewed first when it is about to end; nil when signed out.
    func accessToken() async -> String? {
        guard let token = state.session?.accessToken else { return nil }
        let seconds = Int64(now().timeIntervalSince1970)
        guard Jwt.expires(token, within: Self.renewWithinSeconds, now: seconds) else { return token }
        return await renewed(instead: token) ?? token
    }

    /// A token other than `stale`; nil when there is none to be had. A refused refresh token
    /// signs out; a server that cannot be reached changes nothing.
    func renewed(instead stale: String) async -> String? {
        guard let session = state.session else { return nil }
        if session.accessToken != stale { return session.accessToken }
        if let renewing { return await renewing.value }
        let task = Task { await self.renew(session) }
        renewing = task
        let token = await task.value
        renewing = nil
        return token
    }

    private func renew(_ session: Session) async -> String? {
        guard let server = state.server, let body = try? JSONEncoder().encode(["refreshToken": session.refreshToken]) else {
            return nil
        }
        let request = HTTPRequest(
            method: "POST", url: server + "/api/auth/refresh",
            headers: ["User-Agent": userAgent, "Content-Type": "application/json"], body: body
        )
        guard let response = try? await transport.send(request) else { return nil }
        // Signed out or paired anew while this was under way: the answer is about the old session.
        guard var current = state.session, current.refreshToken == session.refreshToken else { return nil }
        if response.status == 400 || response.status == 401 {
            signOut()
            return nil
        }
        guard (200..<300).contains(response.status),
              let answer = try? JSONDecoder().decode(RefreshAnswer.self, from: response.body) else { return nil }
        current.accessToken = answer.accessToken
        current.refreshToken = answer.refreshToken ?? session.refreshToken
        storage.writeSession(current)
        change(SessionState(server: state.server, session: current))
        return answer.accessToken
    }
}
