import PortalCastCore
import UIKit

/// Shows the part of the app that fits the session: server address, pairing or Home. A session
/// that comes or goes later moves on by itself (Android: ui/nav/AppNavHost.kt).
final class RootViewController: UIViewController {
    enum Part: Equatable {
        case server, pairing, home

        init(_ state: SessionState) {
            if state.session != nil {
                self = .home
            } else {
                self = state.server == nil ? .server : .pairing
            }
        }
    }

    private let app: AppEnvironment
    private let label = UILabel()
    private var watching: Task<Void, Never>?
    private(set) var part: Part?

    init(app: AppEnvironment) {
        self.app = app
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Theme.current.palette.background)
        label.font = .app(.headlineLarge)
        label.textColor = UIColor(Theme.current.palette.text)
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        let keeper = app.keeper
        watching = Task { [weak self] in
            for await state in await keeper.states() { self?.show(Part(state)) }
        }
    }

    // The screens come with the next steps; until then each part is its title.
    private func show(_ part: Part) {
        guard part != self.part else { return }
        self.part = part
        switch part {
        case .server: label.text = Copy.Server.title
        case .pairing: label.text = Copy.Pair.title
        case .home: label.text = HomeTab.discover.title
        }
    }
}
