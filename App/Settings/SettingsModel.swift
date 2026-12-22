import Observation
import PortalCastCore

/// Who is signed in, how Live TV comes, and the viewer's own subtitle accounts (Android:
/// ui/settings/SettingsViewModel.kt).
@MainActor
@Observable
final class SettingsModel {
    private(set) var user: User?
    private(set) var isDirectLive: Bool

    private(set) var accounts: SubtitleAccounts?
    /// The server is too old for subtitle accounts.
    private(set) var hasNoAccounts = false
    var userName = ""
    var password = ""
    var apiKey = ""
    var subdlKey = ""
    private(set) var isBusy = false
    private(set) var message: String?

    @ObservationIgnored private let app: AppEnvironment

    init(app: AppEnvironment) {
        self.app = app
        isDirectLive = app.isDirectLive
        Task { user = await app.keeper.state.session?.user }
        Task { await readAccounts() }
    }

    private func readAccounts() async {
        do {
            accounts = try await app.account.subtitleAccounts()
            hasNoAccounts = false
        } catch {
            if case .http(let status, _, _) = error.asApiError, status == 404 { hasNoAccounts = true }
        }
    }

    // MARK: Subtitle accounts

    /// What was typed is sent once and not shown again: the server keeps it encrypted.
    private func run(_ done: String, _ work: @escaping @Sendable (AccountApi) async throws -> Void) {
        if isBusy { return }
        isBusy = true
        message = nil
        let account = app.account
        Task {
            do {
                try await work(account)
                (password, apiKey, subdlKey) = ("", "", "")
                message = done
                isBusy = false
                await readAccounts()
            } catch {
                message = error.asApiError.userMessage
                isBusy = false
            }
        }
    }

    private static func given(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    func saveOpenSubtitles() {
        let (name, key) = (Self.given(userName), Self.given(apiKey))
        guard name != nil || key != nil else {
            message = "Enter your OpenSubtitles login or API key."
            return
        }
        let password = password.isEmpty ? nil : password
        run("OpenSubtitles saved.") { try await $0.linkOpenSubtitles(userName: name, password: password, apiKey: key) }
    }

    func removeOpenSubtitles() { run("OpenSubtitles removed.") { try await $0.unlinkOpenSubtitles() } }

    func saveSubdl() {
        guard let key = Self.given(subdlKey) else {
            message = "Enter your SubDL API key."
            return
        }
        run("SubDL key saved.") { try await $0.setSubdlKey(key) }
    }

    func removeSubdl() { run("SubDL key removed.") { try await $0.setSubdlKey(nil) } }

    // MARK: The rest

    func toggleDirectLive() {
        isDirectLive.toggle()
        app.isDirectLive = isDirectLive
    }

    func choose(_ theme: ThemeId) { app.choose(theme) }

    func signOut() { Task { await app.signOut() } }
}
