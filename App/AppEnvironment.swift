import PortalCastCore
import PortalCastShelf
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
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        return AppEnvironment(saved: caches?.appendingPathComponent("answers"), topShelf: TopShelfFile.shared())
    }

    let account: AccountApi
    let portal: PortalApi
    let keeper: SessionKeeper
    let streams: StreamResolver
    let watched: WatchReporter
    /// Of Home, Movies and Series together.
    let filters = SharedFilter()
    let iptv = IptvStatus()
    /// The last Home and Sports, for the next start; nil keeps none.
    let saved: SavedAnswers?
    /// nil: a build without the container it shares with its Top Shelf.
    let topShelf: TopShelfUpdater?
    private let userAgent: String
    private let directLive: DirectLive
    /// What this device remembers: the last tab, the last look.
    let defaults: UserDefaults

    init(
        storage: any SessionStorage = KeychainSessionStorage(), transport: any HTTPTransport = URLSessionTransport(),
        defaults: UserDefaults = .standard, saved folder: URL? = nil, topShelf shelf: TopShelfFile? = nil
    ) {
        self.defaults = defaults
        userAgent = ApiClient.userAgent(
            version: Self.version, system: UIDevice.current.systemVersion, model: UIDevice.current.model
        )
        keeper = SessionKeeper(storage: storage, transport: transport, userAgent: userAgent)
        if let folder { saved = SavedAnswers(folder: folder, keeper: keeper) } else { saved = nil }
        let client = ApiClient(keeper: keeper, transport: transport, userAgent: userAgent) { [iptv] answer in
            guard let value = answer.headers["x-iptv"], iptv.report(value) else { return }
            Task { @MainActor in IptvOffline.set(iptv.isOffline) }
        }
        account = AccountApi(client: client)
        portal = PortalApi(client: client, saved: saved)
        let choice = DirectLive(defaults: defaults)
        directLive = choice
        streams = StreamResolver(api: portal, wantsDirectLive: { choice.isOn })
        watched = WatchReporter(api: portal, kept: UnsentProgress(defaults))
        topShelf = shelf.map { [keeper, portal, watched] in
            TopShelfUpdater(file: $0, sessions: keeper, api: portal, outbox: watched.outbox)
        }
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
        topShelf?.sessionChanged(owner: state.owner)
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
        await topShelf?.signedOut()
        await watched.outbox.signedOut()
        await account.signOut()
        // Last, when nothing can be saved for them any more.
        await saved?.clear()
    }

    /// Settings: Live TV straight from the provider, where the server allows it. This device's own.
    var isDirectLive: Bool {
        get { directLive.isOn }
        set { directLive.isOn = newValue }
    }

    /// Read where the streams are asked for, which is on no particular thread; UserDefaults allows that.
    private final class DirectLive: @unchecked Sendable {
        private static let key = "directLive"
        private let defaults: UserDefaults

        init(defaults: UserDefaults) { self.defaults = defaults }

        var isOn: Bool {
            get { defaults.bool(forKey: Self.key) }
            set { defaults.set(newValue, forKey: Self.key) }
        }
    }

    /// Picked in Settings: shown at once, kept on this device and with the account.
    func choose(_ theme: ThemeId) {
        guard theme != Theme.current.id else { return }
        Theme.current.use(theme)
        defaults.set(theme.rawValue, forKey: Self.themeKey)
        var change = Preferences()
        change.theme = theme.rawValue
        let sent = change
        Task { _ = try? await portal.update(sent) }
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
