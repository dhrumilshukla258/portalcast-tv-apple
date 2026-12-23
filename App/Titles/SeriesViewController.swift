import PortalCastCore
import SwiftUI
import UIKit

/// A series' page: the show left, its episodes right, More Like This under both (Android:
/// ui/series/SeriesDetailScreen.kt).
final class SeriesViewController: UIViewController {
    private let server: String?
    private let model: SeriesModel
    private let onOpenPerson: (PersonCredit) -> Void
    private let wish = SeriesPage.FocusWish()
    /// Everything but the row underneath; it moves up when that is shown.
    private let page = UIView()
    private let episodes: EpisodesView
    private var about: UIHostingController<SeriesPage>?
    private var more: UIHostingController<SimilarRow>?
    private var between: FocusStrip?
    private var overMore: FocusStrip?
    private var picker: ExtrasPicker?
    private let back = UITapGestureRecognizer()
    private var hasPlacedFocus = false
    private var isMoreShown = false
    /// The page closes for good: nothing in it takes focus any more.
    private var isLeaving = false

    private static let moreHeight = Layout.points(290)

    /// `plays`: the episode to go on with plays by itself, once it is known.
    init(
        item: MediaItem, app: AppEnvironment, server: String?, plays: Bool = false, onOpen: @escaping (MediaItem) -> Void,
        onOpenPerson: @escaping (PersonCredit) -> Void
    ) {
        self.server = server
        self.onOpenPerson = onOpenPerson
        model = SeriesModel(item: item, api: app.portal, reporter: app.watched)
        model.playsAtOnce = plays
        episodes = EpisodesView(server: server)
        super.init(nibName: nil, bundle: nil)
        model.extras.opener.onOpen = onOpen
        model.onChange = { [weak self] in self?.update() }
        model.onPlay = { [weak self] session, resumeMs in
            self?.navigationController?.pushViewController(app.makePlayer(for: session, resumeMs: resumeMs), animated: true)
        }
        picker = ExtrasPicker(model.extras, server: server, on: self)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Theme.current.palette.background)
        view.clipsToBounds = true
        page.frame = view.bounds
        page.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(page)

        let about = UIHostingController(rootView: SeriesPage(
            model: model, server: server, wish: wish, onReadAbout: { [weak self] in self?.readAbout() },
            onOpenPeople: { [weak self] in self?.openPeople() }, onShowMore: { [weak self] in self?.setMoreShown(true) }
        ))
        self.about = about
        add(about, in: page)
        about.view.frame = page.bounds
        about.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        episodes.onSeason = { [weak self] in self?.model.pick(season: $0) }
        episodes.onPlay = { [weak self] in self?.model.play($0) }
        episodes.onFocus = { [weak self] in self?.model.lastFocusedEpisode = $0.id }
        episodes.onRetry = { [weak self] in
            guard let model = self?.model else { return }
            if model.state.seasonsError != nil { model.loadSeasons() } else { model.loadEpisodes() }
        }
        episodes.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(episodes)
        let left = Layout.points(56 + SeriesPage.columnWidth + 28)
        let area = page
        NSLayoutConstraint.activate([
            episodes.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: left),
            episodes.trailingAnchor.constraint(equalTo: area.trailingAnchor, constant: -Layout.points(40)),
            episodes.topAnchor.constraint(equalTo: area.topAnchor, constant: Layout.points(40)),
            episodes.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -Layout.points(28)),
        ])
        between = FocusStrip(in: area) { guide in
            [
                guide.leadingAnchor.constraint(equalTo: area.leadingAnchor, constant: left - Layout.points(14)),
                guide.widthAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.topAnchor.constraint(equalTo: area.topAnchor),
                guide.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            ]
        }

        back.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        back.addTarget(self, action: #selector(closeMore))
        back.isEnabled = false
        view.addGestureRecognizer(back)
        update()
    }

    private func add(_ child: UIViewController, in parent: UIView) {
        addChild(child)
        child.view.backgroundColor = .clear
        parent.addSubview(child.view)
        child.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.appear()
    }

    /// The strips are aimed anew whenever focus moves, so also as it leaves: they would lead it back into a
    /// page that is being taken away.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        model.playsAtOnce = false
        guard isMovingFromParent else { return }
        #if DEBUG
        FocusTrace.shared?.restart("series page closes, focus on \(FocusTrace.name(UIFocusSystem.focusSystem(for: view)?.focusedItem))")
        #endif
        isLeaving = true
        episodes.leave()
        updateStrips()
        view.isUserInteractionEnabled = false
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        placeFocus()
        updateStrips()
    }

    private func update() {
        guard isViewLoaded else { return }
        var target: String?
        if case .episode(let id) = model.focusPlace { target = id }
        episodes.show(model.state, target: target)
        placeFocus()
        updateStrips()
    }

    /// Once, when it is known where: from then on the viewer moves it.
    private func placeFocus() {
        guard !hasPlacedFocus, viewIfLoaded?.window != nil, let place = model.focusPlace else { return }
        // The list takes no focus while pages come in.
        if case .episode = place, model.state.isLoadingEpisodes { return }
        hasPlacedFocus = true
        if place == .resume {
            wish.field = .resume
        } else {
            view.layoutIfNeeded()
            setNeedsFocusUpdate()
            updateFocusIfNeeded()
        }
    }

    // MARK: Focus

    private var aboutPage: [any UIFocusEnvironment] { about.map { [$0] } ?? [] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        #if DEBUG
        FocusTrace.shared?.note("series page asked")
        #endif
        if isMoreShown, let more { return [more] }
        if model.focusPlace == .resume || episodes.entrance.isEmpty { return aboutPage }
        return [episodes as any UIFocusEnvironment] + aboutPage
    }

    private func isFocus(in area: UIView?) -> Bool { area?.holds(UIFocusSystem.focusSystem(for: view)?.focusedItem) ?? false }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        if isMoreShown, isFocus(in: page) { setMoreShown(false) }
        updateStrips()
    }

    /// Left and Right between the two sides, whatever lies level with what; Up from the row
    /// underneath to the page.
    private func updateStrips() {
        if isLeaving {
            between?.lead(to: [])
            overMore?.lead(to: [])
            return
        }
        between?.lead(to: isFocus(in: episodes) ? aboutPage : episodes.entrance.isEmpty ? [] : [episodes])
        overMore?.lead(to: isMoreShown && isFocus(in: more?.view) ? aboutPage : [])
    }

    // MARK: More Like This, people, the text in full

    /// The row lies under the page, which moves up to show it.
    private func setMoreShown(_ isShown: Bool) {
        guard isShown != isMoreShown else { return }
        if isShown, more == nil { makeMore() }
        isMoreShown = isShown
        back.isEnabled = isShown
        let lift = isShown ? CGAffineTransform(translationX: 0, y: -Self.moreHeight) : .identity
        UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
            self.page.transform = lift
            self.more?.view.transform = lift
        } completion: { _ in
            // Its tiles may not have been there yet the first time.
            if self.isMoreShown, !self.isFocus(in: self.more?.view) { self.sendFocus() }
        }
        if isShown { sendFocus() }
        updateStrips()
    }

    private func sendFocus() {
        more?.view.layoutIfNeeded()
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    private func makeMore() {
        let row = UIHostingController(rootView: SimilarRow(extras: model.extras, server: server))
        add(row, in: view)
        let side = Layout.points(56)
        row.view.frame = CGRect(x: side, y: view.bounds.height, width: view.bounds.width - 2 * side, height: Self.moreHeight)
        more = row
        let (root, height) = (view as UIView, Self.moreHeight)
        overMore = FocusStrip(in: root) { guide in
            [
                guide.leadingAnchor.constraint(equalTo: root.leadingAnchor),
                guide.trailingAnchor.constraint(equalTo: root.trailingAnchor),
                guide.heightAnchor.constraint(equalToConstant: Layout.points(3)),
                guide.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -height),
            ]
        }
    }

    @objc private func closeMore() {
        setMoreShown(false)
        // Back on the button that opened it.
        wish.field = .more
    }

    private func readAbout() {
        let series = model.state.series
        let text = TitlePageRules.seriesAbout(item: series, details: model.extras.details)
        present(ReadMoreViewController(title: series.displayTitle, text: text), animated: true)
    }

    private func openPeople() {
        let people = UIHostingController(rootView: PeoplePage(
            title: model.state.series.displayTitle, credits: TitlePageRules.people(of: model.extras.details), server: server,
            onOpen: { [weak self] person in self?.dismiss(animated: true) { self?.onOpenPerson(person) } }
        ))
        people.view.backgroundColor = .clear
        people.modalPresentationStyle = .overFullScreen
        people.modalTransitionStyle = .crossDissolve
        present(people, animated: true)
    }
}
