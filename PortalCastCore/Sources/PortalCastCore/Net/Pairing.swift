import Foundation

public enum PairingState: Equatable, Sendable {
    /// Asking for a code.
    case loading
    case showing(DeviceCode)
    /// Used up or older than 5 minutes; waits for "Generate new code".
    case expired
    /// Waits for "Generate new code".
    case failed(String)
    /// Signed in: the session is there and the app moves on by itself.
    case authorized
}

/// Pairing with a code confirmed on a phone (Android: ui/auth/PairingViewModel.kt). One question
/// at a time, every 4 seconds, until the server says yes or the code is over.
public struct Pairing: Sendable {
    public static let pollEvery: Duration = .seconds(4)

    let api: AccountApi
    let wait: @Sendable (Duration) async throws -> Void

    public init(api: AccountApi, wait: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.api = api
        self.wait = wait
    }

    /// Runs until the pairing is over; ending the stream (or its task) stops the questions.
    /// `code`: one already on screen, to go on with.
    public func states(resuming code: DeviceCode? = nil) -> AsyncStream<PairingState> {
        AsyncStream { continuation in
            let task = Task {
                await run(resuming: code) { continuation.yield($0) }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(resuming old: DeviceCode?, tell: @Sendable (PairingState) -> Void) async {
        do {
            let code: DeviceCode
            if let old {
                code = old
            } else {
                tell(.loading)
                code = try await api.deviceCode()
            }
            tell(.showing(code))
            while true {
                try await wait(Self.pollEvery)
                let poll = try await api.poll(code)
                if poll.status == "authorized", let access = poll.accessToken, let refresh = poll.refreshToken {
                    // The server forgets the code with this answer: a second question would read "expired".
                    await api.client.keeper.signIn(accessToken: access, refreshToken: refresh, user: poll.user ?? User())
                    return tell(.authorized)
                }
                if poll.status == "expired" { return tell(.expired) }
                if poll.status != "pending" {
                    return tell(.failed(poll.error ?? "Unexpected reply from the server (\(poll.status))."))
                }
            }
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled { tell(.failed(error.asApiError.userMessage)) }
        }
    }
}
