import PortalCastShelf
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        AppEnvironment.shared.useLastTheme()
        let window = UIWindow(windowScene: scene)
        var hasIntro = !UIAccessibility.isReduceMotionEnabled
        #if DEBUG
        // The focus tests start the app many times; the intro has tests of its own.
        if ProcessInfo.processInfo.arguments.contains(CannedServer.launchArgument) { hasIntro = false }
        #endif
        let address = Self.address(in: options.urlContexts)
        // Whoever pressed a title waits for that.
        if address != nil { hasIntro = false }
        let root = RootViewController(app: AppEnvironment.shared, hasIntro: hasIntro)
        if let address { root.open(address) }
        window.rootViewController = root
        window.makeKeyAndVisible()
        self.window = window
    }

    /// The app was running already.
    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        guard let address = Self.address(in: contexts) else { return }
        (window?.rootViewController as? RootViewController)?.open(address)
    }

    private static func address(in contexts: Set<UIOpenURLContext>) -> TitleAddress? {
        contexts.lazy.compactMap { TitleAddress($0.url) }.first
    }
}
