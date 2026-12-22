import Foundation

/// Server address, pairing, password sign-in, profile (Android: DefaultAuthRepository.kt).
public struct AccountApi: Sendable {
    let client: ApiClient

    public init(client: ApiClient) { self.client = client }

    /// Keeps the server when something answers there, whatever it answers.
    public func connect(to input: String) async throws {
        guard let server = WebAddress.server(from: input) else { throw ApiError.noServer }
        try await client.probe(server)
        await client.keeper.setServer(server)
    }

    public func deviceCode() async throws -> DeviceCode {
        try ApiClient.decode(try await client.send("POST", "/api/auth/device/code"), as: DeviceCode.self)
    }

    func poll(_ code: DeviceCode) async throws -> DevicePoll {
        try await client.post("/api/auth/device/poll", ["deviceCode": code.deviceCode])
    }

    /// Never tried again by itself: the server allows 5 in 5 minutes.
    public func signIn(email: String, password: String) async throws {
        // "tv" is what gives the 180-day refresh token.
        let body = ["email": email.trimmed, "password": password, "clientType": "tv"]
        let answer = try await client.post("/api/auth/login", body, as: SignInAnswer.self)
        await client.keeper.signIn(accessToken: answer.accessToken, refreshToken: answer.refreshToken, user: answer.user)
    }

    /// The account as it is now, and its preferences. A 401 with a token just renewed means the session is over;
    /// with the old one still there the server could not renew it now, which ends nothing.
    @discardableResult
    public func refreshProfile() async throws -> Preferences {
        let before = await client.keeper.state.session
        do {
            let profile = try await client.get("/api/user/profile", as: Profile.self)
            if await isStill(before) { await client.keeper.setUser(profile.user) }
            return profile.preferences ?? Preferences()
        } catch ApiError.unauthorized(let message) {
            if await isStill(before), await client.keeper.state.session?.accessToken != before?.accessToken { await client.keeper.signOut() }
            throw ApiError.unauthorized(message)
        }
    }

    /// Not signed out or paired anew since: an answer is about the session it was asked for.
    private func isStill(_ session: Session?) async -> Bool {
        guard let session, let now = await client.keeper.state.session else { return false }
        return now.refreshIssuedAt == session.refreshIssuedAt
    }

    // MARK: The viewer's own subtitle accounts

    public func subtitleAccounts() async throws -> SubtitleAccounts { try await client.get("/api/user/opensubtitles") }

    /// What is nil is left as it is.
    public func linkOpenSubtitles(userName: String?, password: String?, apiKey: String?) async throws {
        let body = ["username": userName, "password": password, "apiKey": apiKey].compactMapValues { $0 }
        _ = try await client.put("/api/user/opensubtitles", body)
    }

    public func unlinkOpenSubtitles() async throws { try await client.send("DELETE", "/api/user/opensubtitles") }

    /// nil takes it away.
    public func setSubdlKey(_ key: String?) async throws {
        if let key {
            _ = try await client.put("/api/user/subdl", ["apiKey": key])
        } else {
            try await client.send("DELETE", "/api/user/subdl")
        }
    }

    /// Ends the session on the server too; leaving never waits for that to work.
    public func signOut() async {
        if let token = await client.keeper.state.session?.refreshToken,
           let body = try? JSONEncoder().encode(["refreshToken": token]) {
            _ = try? await client.send("POST", "/api/auth/logout", body: body)
        }
        await client.keeper.signOut()
    }
}
