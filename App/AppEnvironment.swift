import PortalCastCore
import UIKit

/// The parts of the app that live as long as it does, put together once.
@MainActor
final class AppEnvironment {
    static let shared = AppEnvironment()

    let account: AccountApi
    let portal: PortalApi
    let keeper: SessionKeeper

    init(storage: any SessionStorage = KeychainSessionStorage(), transport: any HTTPTransport = URLSessionTransport()) {
        let userAgent = ApiClient.userAgent(
            version: Self.version, system: UIDevice.current.systemVersion, model: UIDevice.current.model
        )
        keeper = SessionKeeper(storage: storage, transport: transport, userAgent: userAgent)
        let client = ApiClient(keeper: keeper, transport: transport, userAgent: userAgent)
        account = AccountApi(client: client)
        portal = PortalApi(client: client)
    }

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
}
