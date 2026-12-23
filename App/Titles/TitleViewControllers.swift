import PortalCastCore
import SwiftUI
import UIKit

/// The movie's page in the navigation: opens the player, people and other titles from it.
final class MovieViewController: UIHostingController<MoviePage> {
    private var picker: ExtrasPicker?

    /// `plays`: the player opens by itself, once it is known where the viewer stopped.
    init(
        item: MediaItem, app: AppEnvironment, server: String?, plays: Bool = false, onOpen: @escaping (MediaItem) -> Void,
        onOpenPerson: @escaping (PersonCredit) -> Void
    ) {
        let model = MovieModel(item: item, api: app.portal)
        model.playsAtOnce = plays
        // The page's reading view is presented by this controller, which exists only after init.
        let reader = Reader()
        super.init(rootView: MoviePage(model: model, server: server, onOpenPerson: onOpenPerson) { [title = item.displayTitle] in
            reader.owner?.present(ReadMoreViewController(title: title, text: $0), animated: true)
        })
        reader.owner = self
        model.extras.opener.onOpen = onOpen
        model.onPlay = { [weak self] session, resumeMs in
            self?.navigationController?.pushViewController(app.makePlayer(for: session, resumeMs: resumeMs), animated: true)
        }
        picker = ExtrasPicker(model.extras, server: server, on: self)
    }

    private final class Reader { weak var owner: UIViewController? }

    @available(*, unavailable)
    required dynamic init?(coder: NSCoder) { fatalError("Not from a storyboard") }
}

/// Several versions of a title from "More Like This": the same picker as on Home.
@MainActor
final class ExtrasPicker {
    private weak var presented: UIViewController?

    init(_ extras: TitleExtras, server: String?, on owner: UIViewController) {
        extras.onOpening = { [weak self, weak extras, weak owner] in
            guard let self, let extras, let owner else { return }
            self.update(extras, server: server, on: owner)
        }
    }

    private func update(_ extras: TitleExtras, server: String?, on owner: UIViewController) {
        guard let versions = extras.opening.versions else {
            presented?.dismiss(animated: true)
            presented = nil
            return
        }
        guard presented == nil else { return }
        let picker = VersionPicker.controller(
            versions: versions, server: server, onPick: { [weak extras] in extras?.opener.pick($0) },
            onDismiss: { [weak extras] in extras?.opener.dismissVersions() }
        )
        presented = picker
        owner.present(picker, animated: true)
    }
}

/// A text in full; Up and Down scroll it, Back closes (Android: ui/components/ReadMore.kt).
final class ReadMoreViewController: UIViewController {
    private final class Page: FocusControl {
        var onStep: ((CGFloat) -> Void)?

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            switch presses.first?.type {
            case .downArrow: onStep?(1)
            case .upArrow: onStep?(-1)
            default: super.pressesBegan(presses, with: event)
            }
        }
    }

    private let heading: String
    private let text: String
    private let page = Page(frame: .zero)
    private let scroller = UIScrollView()

    init(title: String, text: String) {
        heading = title
        self.text = text
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        view.backgroundColor = UIColor(palette.glassScrim)
        page.backgroundColor = UIColor(palette.surface)
        page.layer.cornerRadius = Layout.points(16)
        page.isAccessibilityElement = true
        page.accessibilityLabel = heading
        page.onStep = { [weak self] in self?.scroll(by: $0) }
        // A thumb on the remote's surface: its touches go to what has the focus, which is the page.
        scroller.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        page.addGestureRecognizer(scroller.panGestureRecognizer)
        func label(_ text: String, _ size: TextSize, _ color: ARGB) -> UILabel {
            let label = UILabel()
            label.text = text
            label.font = .app(size)
            label.textColor = UIColor(color)
            label.numberOfLines = 0
            label.translatesAutoresizingMaskIntoConstraints = false
            return label
        }
        let title = label(heading, .headlineSmall, palette.text)
        let body = label(text, .bodyLarge, palette.text)
        let hint = label(Copy.Title.readHint, .labelMedium, palette.textMuted)
        scroller.translatesAutoresizingMaskIntoConstraints = false
        page.translatesAutoresizingMaskIntoConstraints = false
        scroller.addSubview(body)
        for v in [title, scroller, hint] as [UIView] { page.addSubview(v) }
        view.addSubview(page)
        let edge = Layout.points(32)
        NSLayoutConstraint.activate([
            page.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            page.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            page.widthAnchor.constraint(equalToConstant: Layout.points(900)),
            page.heightAnchor.constraint(equalTo: view.heightAnchor, multiplier: 0.85),
            title.topAnchor.constraint(equalTo: page.topAnchor, constant: edge),
            title.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: edge),
            title.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -edge),
            scroller.topAnchor.constraint(equalTo: title.bottomAnchor, constant: Layout.points(14)),
            scroller.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            scroller.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            scroller.bottomAnchor.constraint(equalTo: hint.topAnchor, constant: -Layout.points(12)),
            body.topAnchor.constraint(equalTo: scroller.contentLayoutGuide.topAnchor),
            body.leadingAnchor.constraint(equalTo: scroller.contentLayoutGuide.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: scroller.contentLayoutGuide.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: scroller.contentLayoutGuide.bottomAnchor),
            body.widthAnchor.constraint(equalTo: scroller.frameLayoutGuide.widthAnchor),
            hint.leadingAnchor.constraint(equalTo: title.leadingAnchor),
            hint.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -edge),
        ])
    }

    private func scroll(by direction: CGFloat) {
        let end = max(scroller.contentSize.height - scroller.bounds.height, 0)
        let y = min(max(scroller.contentOffset.y + direction * Layout.points(130), 0), end)
        scroller.setContentOffset(CGPoint(x: 0, y: y), animated: true)
    }
}
