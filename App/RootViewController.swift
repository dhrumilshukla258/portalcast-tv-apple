import PortalCastCore
import SwiftUI
import UIKit

/// Shows the part of the app that fits the session: signing in, or Home. A session that comes or
/// goes later moves on by itself (Android: ui/nav/AppNavHost.kt).
final class RootViewController: UIViewController {
    enum Part: Equatable {
        case signIn, home

        init(_ state: SessionState) { self = state.session == nil ? .signIn : .home }
    }

    private let app: AppEnvironment
    private var watching: Task<Void, Never>?
    private let ahead = FetchAhead()
    private let transitions = TitleTransitions()
    private(set) var part: Part?
    private(set) var signIn: SignInFlow?

    init(app: AppEnvironment) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Theme.current.palette.background)
        let keeper = app.keeper
        watching = Task { [weak self] in
            for await state in await keeper.states() {
                self?.app.sessionChanged(state)
                self?.show(state)
            }
        }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { children.last.map { [$0] } ?? [] }

    private func show(_ state: SessionState) {
        let part = Part(state)
        guard part != self.part else { return }
        self.part = part
        switch part {
        case .signIn:
            ahead.stop()
            let flow = SignInFlow(account: app.account, server: state.server)
            signIn = flow
            replaceChild(with: UIHostingController(rootView: SignInView(flow: flow)))
        case .home:
            signIn = nil
            showHome(server: state.server)
            ahead.start(app.portal)
            // The account's look, picked on any device; Home is drawn again when it is another one.
            Task { [weak self, app] in
                if await app.loadTheme(), self?.part == .home { self?.showHome(server: state.server) }
            }
        }
    }

    private func showHome(server: String?) {
        let shell = ShellViewController(app: app, server: server)
        shell.onNewTheme = { [weak self] in self?.showHome(server: server) }
        let navigation = UINavigationController(rootViewController: shell)
        navigation.isNavigationBarHidden = true
        navigation.delegate = transitions
        view.backgroundColor = UIColor(Theme.current.palette.background)
        replaceChild(with: navigation)
    }

    private func replaceChild(with next: UIViewController) {
        for old in children {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        addChild(next)
        next.view.frame = view.bounds
        next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(next.view)
        next.didMove(toParent: self)
        setNeedsFocusUpdate()
    }
}
