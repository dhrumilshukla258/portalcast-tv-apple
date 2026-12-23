import PortalCastCore
import PortalCastShelf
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
    /// Over everything at a start.
    private var intro: IntroViewController?
    /// What came while the intro's logo moved.
    private var held: SessionState?
    private var isHeld = false
    /// A title pressed on the Top Shelf, until Home can open it.
    private var wanted: TitleAddress?
    /// Home is drawn again in the account's look, which would take an open page away: a title waits for that.
    private var isLookKnown = false
    private weak var shell: ShellViewController?
    private(set) var part: Part?
    private(set) var signIn: SignInFlow?

    init(app: AppEnvironment, hasIntro: Bool = false) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
        if hasIntro { intro = IntroViewController() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Theme.current.palette.background)
        if let intro { play(intro) }
        let keeper = app.keeper
        watching = Task { [weak self] in
            for await state in await keeper.states() {
                self?.app.sessionChanged(state)
                self?.show(state)
            }
        }
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] { (intro ?? children.last).map { [$0] } ?? [] }

    private func play(_ intro: IntroViewController) {
        isHeld = true
        intro.onStill = { [weak self] in
            guard let self else { return }
            self.isHeld = false
            if let state = self.held { self.show(state) }
            self.held = nil
        }
        intro.onEnd = { [weak self] in
            guard let self, let intro = self.intro else { return }
            self.intro = nil
            intro.willMove(toParent: nil)
            intro.view.removeFromSuperview()
            intro.removeFromParent()
            self.setNeedsFocusUpdate()
            self.updateFocusIfNeeded()
        }
        addChild(intro)
        intro.view.frame = view.bounds
        intro.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(intro.view)
        intro.didMove(toParent: self)
    }

    /// A title from the Top Shelf. With nobody signed in it is forgotten: Home comes after signing in, as always.
    func open(_ address: TitleAddress) {
        if part == .signIn { return }
        wanted = address
        openWanted()
    }

    private func openWanted() {
        guard part == .home, isLookKnown, let shell, let address = wanted else { return }
        wanted = nil
        shell.open(address)
    }

    private func show(_ state: SessionState) {
        if isHeld {
            held = state
            return
        }
        let part = Part(state)
        guard part != self.part else { return }
        self.part = part
        switch part {
        case .signIn:
            ahead.stop()
            wanted = nil
            isLookKnown = false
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
                guard self?.part == .home else { return }
                self?.isLookKnown = true
                self?.openWanted()
            }
        }
    }

    private func showHome(server: String?, fromSettings: Bool = false) {
        let shell = ShellViewController(app: app, server: server, fromSettings: fromSettings)
        shell.onNewTheme = { [weak self] in self?.showHome(server: server, fromSettings: true) }
        self.shell = shell
        let navigation = UINavigationController(rootViewController: shell)
        navigation.isNavigationBarHidden = true
        navigation.delegate = transitions
        view.backgroundColor = UIColor(Theme.current.palette.background)
        replaceChild(with: navigation)
    }

    private func replaceChild(with next: UIViewController) {
        for old in children where old !== intro {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        addChild(next)
        next.view.frame = view.bounds
        next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.insertSubview(next.view, at: 0)
        next.didMove(toParent: self)
        setNeedsFocusUpdate()
    }
}
