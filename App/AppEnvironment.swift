import PortalCastCore
import UIKit

/// The parts of the app that live as long as it does, put together once.
@MainActor
final class AppEnvironment {
    static let shared = makeShared()

    private static func makeShared() -> AppEnvironment {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains(CannedServer.launchArgument) {
            return AppEnvironment(storage: CannedServer.Viewer(), transport: CannedServer(), defaults: CannedServer.freshDefaults())
        }
        #endif
        return AppEnvironment()
    }

    let account: AccountApi
    let portal: PortalApi
    let keeper: SessionKeeper
    let streams: StreamResolver
    let watched: WatchReporter
    private let userAgent: String
    /// What this device remembers: the last tab, the last look.
    let defaults: UserDefaults

    init(
        storage: any SessionStorage = KeychainSessionStorage(), transport: any HTTPTransport = URLSessionTransport(),
        defaults: UserDefaults = .standard
    ) {
        self.defaults = defaults
        userAgent = ApiClient.userAgent(
            version: Self.version, system: UIDevice.current.systemVersion, model: UIDevice.current.model
        )
        keeper = SessionKeeper(storage: storage, transport: transport, userAgent: userAgent)
        let client = ApiClient(keeper: keeper, transport: transport, userAgent: userAgent)
        account = AccountApi(client: client)
        portal = PortalApi(client: client)
        streams = StreamResolver(api: portal)
        watched = WatchReporter(api: portal, kept: UnsentProgress(defaults))
    }

    /// `resumeMs`: 0 starts over, nil goes on where the account left it.
    func makePlayer(for session: PlaybackSession, resumeMs: Int64? = nil) -> PlayerViewController {
        let engine = SystemPlayerEngine(userAgent: userAgent)
        let model = PlayerModel(session: session, engine: engine, api: portal, resolver: streams, reporter: watched, memory: SubtitleMemory(defaults))
        return PlayerViewController(model: model, resumeMs: resumeMs)
    }

    private var owner: String?

    /// Somebody signed in, or the session ended: progress on its way belongs to one viewer (Android:
    /// di/AppContainer.kt).
    func sessionChanged(_ state: SessionState) {
        guard state.owner != owner else { return }
        owner = state.owner
        let outbox = watched.outbox
        Task { [owner] in
            await outbox.forget()
            if let owner { await outbox.resume(owner: owner) }
        }
    }

    /// The viewer signs out: nothing of theirs stays on this Apple TV.
    func signOut() async {
        await watched.outbox.signedOut()
        await account.signOut()
    }

    private static let themeKey = "theme"

    /// The look used here last, before anything is drawn.
    func useLastTheme() {
        if let theme = defaults.string(forKey: Self.themeKey).flatMap(ThemeId.init(rawValue:)) {
            Theme.current.use(theme)
        }
    }

    /// The account's look; true when it is another one than now (Android: ui/theme/ThemeSync.kt).
    func loadTheme() async -> Bool {
        guard let theme = try? await account.refreshProfile().theme.flatMap(ThemeId.init(rawValue:)) else { return false }
        defaults.set(theme.rawValue, forKey: Self.themeKey)
        guard theme != Theme.current.id else { return false }
        Theme.current.use(theme)
        return true
    }

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
}
