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

    /// The account as it is now, and its preferences. A 401 here means the session is over.
    @discardableResult
    public func refreshProfile() async throws -> Preferences {
        do {
            let profile = try await client.get("/api/user/profile", as: Profile.self)
            await client.keeper.setUser(profile.user)
            return profile.preferences ?? Preferences()
        } catch ApiError.unauthorized(let message) {
            await client.keeper.signOut()
            throw ApiError.unauthorized(message)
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
