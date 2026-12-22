import PortalCastCore
import UIKit

// Pages that come with later steps (docs/plan.md); each goes when its page is there.

/// A tab without its page yet: nothing in it takes focus.
final class PagePlaceholder: UIViewController, ShellPage {
    var entrance: [any UIFocusEnvironment] { [] }

    init(title: String) {
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    func handleBack() -> Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        let label = UILabel(frame: view.bounds)
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        label.text = title
        label.font = .app(.headlineLarge)
        label.textColor = UIColor(Theme.current.palette.textMuted)
        label.textAlignment = .center
        view.addSubview(label)
    }
}

/// A title or a person: name and text only.
final class DetailPlaceholder: UIViewController {
    private let text: String?

    init(title: String, text: String?) {
        self.text = text
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        view.backgroundColor = UIColor(palette.background)
        let name = UILabel()
        name.text = title
        name.font = .app(.headlineLarge, .bold)
        name.textColor = UIColor(palette.text)
        let body = UILabel()
        body.text = text
        body.font = .app(.bodyLarge)
        body.textColor = UIColor(palette.text)
        body.numberOfLines = 0
        let back = ActionButton(title: Copy.back) { [weak self] in self?.navigationController?.popViewController(animated: true) }
        let column = UIStackView(arrangedSubviews: [name, body, back])
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = Layout.points(16)
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Layout.points(56)),
            column.topAnchor.constraint(equalTo: view.topAnchor, constant: Layout.points(48)),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: Layout.points(780)),
        ])
    }
}

/// Server and signing out; the rest of Settings comes with its step.
final class SettingsPage: UIViewController {
    private let app: AppEnvironment
    private let server: String?

    init(app: AppEnvironment, server: String?) {
        self.app = app
        self.server = server
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        view.backgroundColor = UIColor(palette.background)
        func label(_ text: String?, _ size: TextSize, _ color: ARGB) -> UILabel {
            let label = UILabel()
            label.text = text
            label.font = .app(size)
            label.textColor = UIColor(color)
            return label
        }
        let account = app.account
        let column = UIStackView(arrangedSubviews: [
            label("Settings", .headlineLarge, palette.text),
            label("Server", .labelLarge, palette.textMuted),
            label(server ?? "Not set", .titleMedium, palette.text),
            ActionButton(title: "Sign out") { Task { await account.signOut() } },
            label("PortalCast \(AppEnvironment.version)", .bodySmall, palette.textMuted),
        ])
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = Layout.points(16)
        column.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(column)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            column.topAnchor.constraint(equalTo: view.topAnchor, constant: Layout.points(40)),
            column.widthAnchor.constraint(equalToConstant: Layout.points(656)),
        ])
    }
}
