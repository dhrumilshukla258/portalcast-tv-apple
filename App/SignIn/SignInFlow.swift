import Observation
import PortalCastCore

/// The signed-out screens and the way between them (Android: ui/nav/AppNavHost.kt). Being signed
/// in is not its business: the session appears and RootViewController moves on.
@MainActor
@Observable
final class SignInFlow {
    enum Screen: Equatable {
        case server, pairing, password
    }

    private(set) var screen: Screen
    let server: ServerModel
    private(set) var pairing: PairingModel
    private(set) var password: PasswordModel

    @ObservationIgnored private let account: AccountApi
    @ObservationIgnored private let makePairing: @MainActor () -> Pairing

    /// `server`: the one known already; the address is asked for without it. `pairing` is
    /// another one in tests, which do not wait.
    init(account: AccountApi, server: String?, pairing makePairing: (@MainActor () -> Pairing)? = nil) {
        self.account = account
        let makePairing = makePairing ?? { Pairing(api: account) }
        self.makePairing = makePairing
        screen = server == nil ? .server : .pairing
        self.server = ServerModel(account: account, input: server ?? "")
        pairing = PairingModel(pairing: makePairing())
        password = PasswordModel(account: account)
    }

    func connect() async {
        guard await server.connect() else { return }
        // A code belongs to the server it came from.
        pairing.leave()
        pairing = PairingModel(pairing: makePairing())
        screen = .pairing
    }

    func usePassword() {
        password = PasswordModel(account: account)
        screen = .password
    }

    func useCode() { screen = .pairing }

    func changeServer() { screen = .server }
}

@MainActor
@Observable
final class ServerModel {
    var input: String {
        didSet { if input != oldValue { error = nil } }
    }
    private(set) var isBusy = false
    private(set) var error: String?

    @ObservationIgnored private let account: AccountApi

    init(account: AccountApi, input: String) {
        self.account = account
        self.input = input
    }

    /// True when a server answered there; it is kept then.
    func connect() async -> Bool {
        if isBusy { return false }
        let address = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if address.isEmpty {
            error = Copy.Server.empty
            return false
        }
        isBusy = true
        error = nil
        defer { isBusy = false }
        do {
            try await account.connect(to: address)
            return true
        } catch {
            self.error = Copy.Server.message(for: error.asApiError, input: address)
            return false
        }
    }
}

/// The code on screen. It stays while the password screen is open, but is only asked about while
/// it shows (Android: ui/auth/PairingViewModel.kt).
@MainActor
@Observable
final class PairingModel {
    private(set) var state = PairingState.loading

    @ObservationIgnored private let pairing: Pairing
    @ObservationIgnored private var asking: Task<Void, Never>?

    init(pairing: Pairing) { self.pairing = pairing }

    /// Only a new code helps: the old one is over, or could not be had.
    var needsNewCode: Bool {
        switch state {
        case .expired, .failed: return true
        case .loading, .showing, .authorized: return false
        }
    }

    func enter() {
        guard asking == nil else { return }
        switch state {
        case .loading: ask(resuming: nil)
        case .showing(let code): ask(resuming: code)
        case .expired, .failed, .authorized: break
        }
    }

    func leave() {
        asking?.cancel()
        asking = nil
    }

    func newCode() {
        leave()
        state = .loading
        ask(resuming: nil)
    }

    private func ask(resuming code: DeviceCode?) {
        let states = pairing.states(resuming: code)
        asking = Task { [weak self] in
            for await state in states {
                if Task.isCancelled { return }
                self?.state = state
            }
        }
    }
}

@MainActor
@Observable
final class PasswordModel {
    var email = "" {
        didSet { if email != oldValue { error = nil } }
    }
    var password = "" {
        didSet { if password != oldValue { error = nil } }
    }
    private(set) var isBusy = false
    /// Stays, so that the button does nothing more while the app moves on.
    private(set) var isSignedIn = false
    private(set) var error: String? {
        didSet { if error == nil { isRefused = false } }
    }
    /// Wrong email or password: an account made with Google has none, and the code helps.
    private(set) var isRefused = false

    @ObservationIgnored private let account: AccountApi

    init(account: AccountApi) { self.account = account }

    var buttonTitle: String {
        if isSignedIn { return Copy.Password.signedIn }
        return isBusy ? Copy.Password.signingIn : Copy.Password.signIn
    }

    /// One try a press: the server allows 5 in 5 minutes.
    func signIn() async {
        if isBusy || isSignedIn { return }
        if email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty {
            error = Copy.Password.empty
            return
        }
        isBusy = true
        error = nil
        defer { isBusy = false }
        do {
            try await account.signIn(email: email, password: password)
            isSignedIn = true
        } catch {
            self.error = Copy.Password.message(for: error.asApiError)
            if case .unauthorized = error.asApiError { isRefused = true }
        }
    }
}
