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
            for await state in await keeper.states() { self?.show(state) }
        }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { children.last.map { [$0] } ?? [] }

    private func show(_ state: SessionState) {
        let part = Part(state)
        guard part != self.part else { return }
        self.part = part
        switch part {
        case .signIn:
            let flow = SignInFlow(account: app.account, server: state.server)
            signIn = flow
            replaceChild(with: UIHostingController(rootView: SignInView(flow: flow)))
        case .home:
            signIn = nil
            replaceChild(with: HomePlaceholder())
        }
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

/// Until Home is built.
private final class HomePlaceholder: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let label = UILabel()
        label.text = HomeTab.discover.title
        label.font = .app(.headlineLarge)
        label.textColor = UIColor(Theme.current.palette.text)
        label.textAlignment = .center
        label.frame = view.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(label)
    }
}
