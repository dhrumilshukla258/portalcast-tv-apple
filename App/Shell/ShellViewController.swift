import OSLog
import PortalCastCore
import PortalCastShelf
import UIKit

/// The tabs across the top and the page under them (Android: ui/home/HomeScreen.kt).
final class ShellViewController: UIViewController {
    private static let lastTabKey = "lastTab"

    private let app: AppEnvironment
    private let server: String?
    private let bar = UIView()
    private let content = UIView()
    private let notice = PillLabel()
    private let offline = PillLabel()
    private let watch: IptvWatch
    private var tabs: [HomeTab: TabButton] = [:]
    private let settings = TabButton(title: "Settings", symbolName: "gearshape.fill")
    private var pages: [HomeTab: any ShellPage] = [:]
    /// Categories opened over a page of Home; Back leads to it.
    private var catalogs: [HomeTab: CatalogPage] = [:]
    /// The category picked last stays.
    private var catalogModels: [CatalogPlace: CatalogModel] = [:]
    private var page: (any ShellPage)? { catalogs[current] ?? pages[current] }
    private var up: FocusStrip?
    private var down: FocusStrip?
    /// Between the last tab and Settings, far from each other.
    private var toSettings: FocusStrip?
    private var pendingSwitch: Task<Void, Never>?
    private var exitWindow: Task<Void, Never>?
    private var opening: Task<Void, Never>?
    private let back = UITapGestureRecognizer()
    /// Where the next focus update goes; the tabs at the start.
    private var isTabsWanted = true
    /// A page was opened that is still loading: focus goes into it once it can, unless the viewer goes elsewhere.
    private var isPageAwaited = false
    /// Settings was opened from its button: focus is on it again afterwards.
    private var isSettingsWanted: Bool

    private(set) var current: HomeTab
    /// Where Cast was opened: it shows the people of that page, and Back leads there.
    private var castFrom = HomeTab.discover
    /// Another theme was picked in Settings: these pages are drawn in the old one.
    var onNewTheme: (() -> Void)?

    /// `fromSettings`: made anew in another theme, which was picked there; focus is on its button then, as without one.
    init(app: AppEnvironment, server: String?, fromSettings: Bool = false) {
        isSettingsWanted = fromSettings
        self.app = app
        self.server = server
        watch = IptvWatch(api: app.portal, status: app.iptv)
        current = app.defaults.string(forKey: Self.lastTabKey).flatMap(HomeTab.init(rawValue:)) ?? .discover
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        let palette = Theme.current.palette
        view.backgroundColor = UIColor(palette.background)
        let side = Layout.points(Design.sidePadding)

        let header = Theme.current.style.header
        let mark = UIImage(named: "Logo")
        let logo = UIImageView(image: header.logoTint == nil ? mark : mark?.withRenderingMode(.alwaysTemplate))
        if let tint = header.logoTint { logo.tintColor = UIColor(tint) }
        logo.contentMode = .scaleAspectFit
        // Centred tabs stand by themselves, on their tray; else the logo leads their row.
        let row = UIStackView(arrangedSubviews: header.centred ? [] : [logo])
        row.alignment = .center
        row.spacing = Layout.points(6)
        if !header.centred { row.setCustomSpacing(Layout.points(28), after: logo) }
        for tab in HomeTab.top {
            let button = TabButton(title: tab.title)
            button.onSelect = { [weak self] in self?.select(tab) }
            button.onFocus = { [weak self] in self?.rest(on: tab) }
            tabs[tab] = button
            row.addArrangedSubview(button)
        }
        settings.onSelect = { [weak self] in self?.openSettings() }
        settings.onFocus = { [weak self] in self?.pendingSwitch?.cancel() }
        notice.font = .app(.bodyLarge)
        notice.textColor = UIColor(palette.text)
        notice.backgroundColor = UIColor(palette.surfaceVariant)
        notice.layer.cornerRadius = Layout.points(16)
        notice.clipsToBounds = true
        notice.isHidden = true

        offline.text = Copy.iptvOffline
        offline.font = .app(.labelLarge, .medium)
        offline.textColor = .white
        offline.backgroundColor = UIColor(FixedColor.offlineBanner)
        offline.padding = UIEdgeInsets(top: Layout.points(8), left: Layout.points(16), bottom: Layout.points(8), right: Layout.points(16))
        offline.layer.cornerRadius = Layout.points(10)
        offline.clipsToBounds = true
        NotificationCenter.default.addObserver(self, selector: #selector(updateOffline), name: .iptvChanged, object: nil)
        updateOffline()
        NotificationCenter.default.addObserver(self, selector: #selector(moveFailed), name: UIFocusSystem.movementDidFailNotification, object: nil)

        for v in [row, settings] { bar.addSubview(v) }
        for v in [content, bar, offline, notice] { view.addSubview(v) }
        for v in [row, settings, bar, content, offline, notice] { v.translatesAutoresizingMaskIntoConstraints = false }
        let page: UIView = view
        if header.centred {
            let tray = PillView()
            tray.backgroundColor = UIColor(header.tray)
            for v in [logo, tray] { v.translatesAutoresizingMaskIntoConstraints = false }
            bar.addSubview(logo)
            bar.insertSubview(tray, belowSubview: row)
            let room = Layout.points(header.trayPadding)
            NSLayoutConstraint.activate([
                logo.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: side),
                logo.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
                row.centerXAnchor.constraint(equalTo: bar.centerXAnchor),
                tray.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: -room),
                tray.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: room),
                tray.topAnchor.constraint(equalTo: row.topAnchor, constant: -room),
                tray.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: room),
            ])
        } else {
            row.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: side).isActive = true
        }
        if let edge = EdgeLine.themed() {
            bar.addSubview(edge)
            NSLayoutConstraint.activate([
                edge.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
                edge.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
                edge.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: page.topAnchor),
            bar.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: Layout.points(Design.tabBarHeight)),
            logo.heightAnchor.constraint(equalToConstant: Layout.points(26)),
            logo.widthAnchor.constraint(equalTo: logo.heightAnchor, multiplier: 1592.0 / 384),
            row.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            settings.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -side),
            settings.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            content.topAnchor.constraint(equalTo: bar.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: page.bottomAnchor),
            offline.centerXAnchor.constraint(equalTo: page.centerXAnchor),
            offline.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: Layout.points(8)),
            notice.centerXAnchor.constraint(equalTo: page.centerXAnchor),
            notice.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -Layout.points(40)),
        ])
        let barView = bar
        func strip(_ edge: @escaping (UILayoutGuide) -> NSLayoutConstraint) -> FocusStrip {
            FocusStrip(in: page) { guide in
                [
                    guide.leadingAnchor.constraint(equalTo: page.leadingAnchor),
                    guide.trailingAnchor.constraint(equalTo: page.trailingAnchor),
                    guide.heightAnchor.constraint(equalToConstant: Layout.points(3)),
                    edge(guide),
                ]
            }
        }
        up = strip { $0.bottomAnchor.constraint(equalTo: barView.bottomAnchor) }
        down = strip { $0.topAnchor.constraint(equalTo: barView.bottomAnchor) }
        toSettings = FocusStrip.between(row, settings, in: page)

        back.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        back.addTarget(self, action: #selector(goBack))
        view.addGestureRecognizer(back)
        showPage()
    }

    /// The internet is down: the library still plays.
    @objc private func updateOffline() { offline.isHidden = !IptvOffline.isOn }

    // MARK: Tabs

    /// OK on a tab, or a chip.
    func select(_ tab: HomeTab) {
        pendingSwitch?.cancel()
        isPageAwaited = false
        guard tab != current else { return }
        current = tab
        app.defaults.set(tab.rawValue, forKey: Self.lastTabKey)
        showPage()
    }

    /// Focus rests on a tab: its page comes after a moment. Home stays on the section that is
    /// open, as those are Home's.
    private func rest(on tab: HomeTab) {
        pendingSwitch?.cancel()
        guard tab != current.topTab else { return }
        isPageAwaited = false
        pendingSwitch = Task { [weak self] in
            try? await Task.sleep(for: Design.tabSwitchDelay)
            if !Task.isCancelled { self?.select(tab) }
        }
    }

    private func press(chip: HomeTab) {
        select(current.section(pressing: chip))
        guard let home = pages[current] as? HomeViewController else { return }
        home.focus(chip: chip)
        focusPage()
    }

    private func showPage() {
        for tab in HomeTab.top { tabs[tab]?.isCurrent = tab == current.topTab }
        let page = self.page ?? makePage(for: current)
        if catalogs[current] == nil { pages[current] = page }
        for old in children where old !== page {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
        }
        if page.parent == nil {
            addChild(page)
            page.view.frame = content.bounds
            page.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            content.addSubview(page.view)
            page.didMove(toParent: self)
        }
        updateStrips()
    }

    private func makePage(for tab: HomeTab) -> any ShellPage {
        switch tab {
        case .discover, .movies, .series:
            let page = HomeViewController(app: app, server: server, tab: tab) { [weak self] in self?.open($0) }
            page.onChip = { [weak self] in self?.press(chip: $0) }
            page.onOpenPerson = { [weak self] in self?.openPerson($0.id) }
            page.onHold = { [weak self] in self?.openMenu(of: $0) }
            page.onOpenCast = { [weak self] in self?.openCast() }
            page.onOpenCatalog = { [weak self] in self?.openCatalog($0) }
            return page
        case .live: return LivePage(app: app, server: server)
        case .search:
            let page = SearchPage(
                app: app, server: server, onOpen: { [weak self] in self?.open($0) }, onOpenPerson: { [weak self] in self?.openPerson($0.id) }
            )
            page.onHold = { [weak self] in self?.openMenu(of: $0) }
            return page
        case .mylist:
            return MyListPage(app: app, server: server, onOpen: { [weak self] in self?.open($0) }, onHold: { [weak self] in self?.openMenu(of: $0) })
        case .sports: return SportsPage(app: app) { [weak self] in self?.findChannel($0) }
        case .people:
            let kind = castFrom == .movies ? "movie" : castFrom == .series ? "series" : nil
            let page = CastPage(app: app, server: server, kind: kind) { [weak self] in self?.openPerson($0) }
            page.onChip = { [weak self] in self?.press(chip: $0) }
            page.onLeave = { [weak self] in self?.leaveCast() }
            return page
        }
    }

    // MARK: Categories

    private func openCatalog(_ place: CatalogPlace) {
        let model = catalogModels[place] ?? CatalogModel(api: app.portal, place: place)
        catalogModels[place] = model
        let tab = current
        catalogs[tab] = CatalogPage(model: model, server: server, onOpen: { [weak self] in self?.open($0) }, onLeave: { [weak self] in
            self?.catalogs[tab] = nil
            (self?.pages[tab] as? HomeViewController)?.focusFilters()
            self?.showPage()
            self?.focusPage()
        })
        showPage()
        focusPage()
    }

    // MARK: People

    private func openPerson(_ id: Int) {
        let page = PersonViewController(id: id, app: app, server: server) { [weak self] in self?.open($0) }
        navigationController?.pushViewController(page, animated: true)
    }

    /// "See all" of a page's Cast row: everyone of its kind.
    private func openCast() {
        castFrom = current
        pages[.people] = nil
        select(.people)
        focusPage()
    }

    /// Back to the page it was opened from, its Cast row as it was.
    private func leaveCast() {
        select(castFrom)
        focusPage()
    }

    private func focusPage() {
        isPageAwaited = page?.isWaiting == true
        isTabsWanted = false
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    /// From the Top Shelf: the title's page in place of what is open, and its player when it is to be played.
    func open(_ address: TitleAddress) {
        opening?.cancel()
        if navigationController?.presentedViewController != nil { navigationController?.dismiss(animated: false) }
        // A player saves its place as it goes.
        navigationController?.popToRootViewController(animated: false)
        say(Copy.Home.opening)
        opening = Task { [weak self, api = app.portal] in
            let found: Result<MediaItem, ApiError>
            do { found = .success(try await api.title(at: address)) } catch { found = .failure(error.asApiError) }
            guard !Task.isCancelled, let self else { return }
            self.unsay(Copy.Home.opening)
            switch found {
            case .success(let item):
                // Not over what the viewer went to meanwhile.
                guard let navigation = self.navigationController, navigation.topViewController === self,
                      navigation.presentedViewController == nil else { return }
                navigation.pushViewController(self.titlePage(of: item, plays: address.plays), animated: false)
            case .failure(let error):
                let message = HomeRules.message(for: error)
                self.say(message)
                try? await Task.sleep(for: .seconds(4))
                self.unsay(message)
            }
        }
    }

    private func say(_ text: String) {
        notice.text = text
        notice.isHidden = false
    }

    /// Unless something else is said by now.
    private func unsay(_ text: String) { if notice.text == text { notice.isHidden = true } }

    private func open(_ item: MediaItem) {
        navigationController?.pushViewController(titlePage(of: item), animated: true)
    }

    private func titlePage(of item: MediaItem, plays: Bool = false) -> UIViewController {
        let isSeries = item.isSeries == true || item.discoverType == "series"
        let onOpen: (MediaItem) -> Void = { [weak self] in self?.open($0) }
        let onOpenPerson: (PersonCredit) -> Void = { [weak self] in if let id = $0.id { self?.openPerson(id) } }
        return isSeries
            ? SeriesViewController(item: item, app: app, server: server, plays: plays, onOpen: onOpen, onOpenPerson: onOpenPerson)
            : MovieViewController(item: item, app: app, server: server, plays: plays, onOpen: onOpen, onOpenPerson: onOpenPerson)
    }

    /// From Sports: the search page looks for it among Live TV.
    private func findChannel(_ query: String) {
        select(.search)
        (pages[.search] as? SearchPage)?.findChannel(query)
        focusPage()
    }

    private func openMenu(of target: TitleMenuTarget) {
        guard presentedViewController == nil else { return }
        present(TitleMenu.controller(TitleMenuModel(target, api: app.portal, reporter: app.watched)), animated: true)
    }

    /// The page has something to focus now, or no longer.
    func pageChanged() {
        updateStrips()
        if isPageAwaited, page?.isWaiting == false { focusPage() }
    }

    private func openSettings() {
        pendingSwitch?.cancel()
        isSettingsWanted = true
        let page = SettingsViewController(app: app, server: server) { [weak self] in self?.onNewTheme?() }
        navigationController?.pushViewController(page, animated: true)
    }

    // MARK: Focus

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        watch.stop()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        watch.start()
        let isStart = !hasAppeared
        hasAppeared = true
        #if DEBUG
        FocusTrace.shared?.onChange = { [weak self] in self?.settings.accessibilityValue = $0 }
        FocusTrace.shared?.note(isStart ? "tabs appear, start" : "tabs appear again")
        #endif
        Task { [weak self] in
            // The system moves it by itself, a moment later.
            try? await Task.sleep(for: .milliseconds(150))
            self?.bringFocusBack(isStart: isStart)
        }
    }

    /// Without focus the remote is dead, so a page that closed must never leave none behind. At a start there was none to
    /// lose: the system may only not have placed it yet.
    private func bringFocusBack(isStart: Bool) {
        guard let window = viewIfLoaded?.window, navigationController?.topViewController === self, presentedViewController == nil,
              let system = UIFocusSystem.focusSystem(for: window) else { return }
        if window.holds(system.focusedItem) { return }
        #if DEBUG
        FocusTrace.shared?.note("no focus after 150 ms, on \(FocusTrace.name(system.focusedItem))")
        #endif
        if isStart { return system.requestFocusUpdate(to: self) }
        Self.log.error("focus was gone when the tabs came back")
        #if DEBUG
        // For the focus tests, which fail on it: the page that closed is what needs correcting.
        settings.accessibilityIdentifier = "focus-was-gone"
        #endif
        system.requestFocusUpdate(to: self)
    }

    private var hasAppeared = false

    private static let log = Logger(subsystem: "stream.portalcast.tv", category: "focus")

    /// A press found nothing in its direction. `shouldUpdateFocus` is not asked then.
    @objc private func moveFailed(_ notification: Notification) {
        guard let context = notification.userInfo?[UIFocusSystem.focusUpdateContextUserInfoKey] as? UIFocusUpdateContext else { return }
        (page as? any ListUnderChips)?.upFailed(context.focusHeading)
    }

    private var isFocusInTabs: Bool {
        guard let focused = UIFocusSystem.focusSystem(for: view)?.focusedItem as? UIView else { return false }
        return focused.isDescendant(of: bar)
    }

    private var currentTab: [any UIFocusEnvironment] { tabs[current.topTab].map { [$0] } ?? [] }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        #if DEBUG
        FocusTrace.shared?.note("tabs asked")
        #endif
        if isSettingsWanted, navigationController?.topViewController === self { return [settings] + currentTab }
        guard !isTabsWanted, let page, !page.entrance.isEmpty else { return currentTab }
        return [page as any UIFocusEnvironment] + currentTab
    }

    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        isTabsWanted = isFocusInTabs
        // Not while it is still the button that is being pressed.
        if navigationController?.topViewController === self, isFocusInTabs { isSettingsWanted = false }
        updateStrips()
    }

    /// Up from the page lands on the current tab, wherever it came from; Down from any tab goes
    /// into the page.
    private func updateStrips() {
        let inTabs = isFocusInTabs
        up?.lead(to: inTabs ? [] : currentTab)
        down?.lead(to: inTabs ? page?.entrance ?? [] : [])
        let last: [any UIFocusEnvironment] = HomeTab.top.last.flatMap { tabs[$0] }.map { [$0] } ?? []
        toSettings?.lead(to: !inTabs ? [] : settings.isFocused ? last : [settings])
        // From outside only the current tab can be reached.
        for tab in HomeTab.top { tabs[tab]?.isEnabled = inTabs || isTabsWanted || tab == current.topTab }
        // While its page is open too, or focus could not come back to it.
        settings.isEnabled = inTabs || isTabsWanted || isSettingsWanted
    }

    private func focusTabs() {
        isPageAwaited = false
        isTabsWanted = true
        updateStrips()
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    // MARK: Back

    /// Page, tabs, Home, then out: the second Back within two seconds is left to the system, as
    /// an app cannot close itself.
    @objc private func goBack() {
        if let page, !isFocusInTabs, page.handleBack() { return }
        if current != .discover {
            if isFocusInTabs { select(.discover) }
            return focusTabs()
        }
        if !isFocusInTabs { focusTabs() }
        notice.text = Copy.pressBackAgain
        notice.isHidden = false
        back.isEnabled = false
        exitWindow?.cancel()
        exitWindow = Task { [weak self] in
            try? await Task.sleep(for: Design.exitBackWindow)
            guard !Task.isCancelled, let self else { return }
            self.back.isEnabled = true
            self.notice.isHidden = true
        }
    }
}
