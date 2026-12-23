import PortalCastCore
import UIKit

/// The player's screen: passes the remote's keys to the model and draws its state (Android:
/// ui/player/PlayerScreen.kt).
final class PlayerViewController: UIViewController {
    /// Takes the focus while neither the buttons nor the error panel have it.
    private final class Surface: UIView {
        var takesFocus = true
        override var canBecomeFocused: Bool { takesFocus }
    }

    private let model: PlayerModel
    private let resumeMs: Int64?
    private let surface = Surface()
    private let overlay = UIView()
    private let shade = CAGradientLayer()
    private let heading = UILabel()
    private let subheading = UILabel()
    private let facts = UILabel()
    private let elapsed = UILabel()
    private let remaining = UILabel()
    private let bar = SeekBar(frame: .zero)
    private let buttons = UIStackView()
    private let banner = LiveBanner(frame: .zero)
    private let busy = PillLabel()
    private let paused = PillLabel()
    private let limited = PillLabel()
    private let flash = UIImageView()
    private let panel = UIStackView()
    private let panelText = UILabel()
    private lazy var playButton = PlayerButton(title: Copy.Player.pause, symbolName: "pause.fill") { [weak self] in self?.model.togglePause() }
    private lazy var nextButton = PlayerButton(title: Copy.Player.nextEpisode, symbolName: "forward.end.fill") { [weak self] in
        self?.model.playNextEpisode()
    }
    private lazy var subtitlesButton = PlayerButton(title: Copy.Player.subtitles, symbolName: "captions.bubble.fill") { [weak self] in
        self?.model.subtitles.open()
    }
    private lazy var audioButton = PlayerButton(title: Copy.Player.audio, symbolName: "music.note") { [weak self] in
        self?.model.subtitles.open(audio: true)
    }
    private let subtitleLine = SubtitleLine(frame: .zero)
    private var subtitleLow: NSLayoutConstraint?
    private var subtitleHigh: NSLayoutConstraint?
    /// The button in use: the focus is on it again when the panel it opened closes.
    private weak var lastButton: PlayerButton?
    private var panelPage: UIViewController?
    private lazy var floatingNext = ActionButton(title: Copy.Player.nextEpisode) { [weak self] in self?.model.playNextEpisode() }
    private lazy var retryButton = ActionButton(title: Copy.Player.tryAgain) { [weak self] in self?.model.retry() }

    private enum Place { case video, buttons, next }
    private var place = Place.video
    private var holding: Task<Void, Never>?
    private var idling: Task<Void, Never>?
    private var observers: [any NSObjectProtocol] = []

    init(model: PlayerModel, resumeMs: Int64?) {
        self.model = model
        self.resumeMs = resumeMs
        super.init(nibName: nil, bundle: nil)
        model.onChange = { [weak self] in self?.update() }
        model.onFinished = { [weak self] in self?.close() }
        model.subtitles.onChange = { [weak self] in self?.updateSubtitles() }
        model.subtitles.onLine = { [weak self] in self?.subtitleLine.show($0) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Not from a storyboard") }

    // MARK: Layout

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        let palette = Theme.current.palette
        for v in [model.engine.view, surface] {
            v.frame = view.bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(v)
        }
        buildOverlay(palette)
        buildPills(palette)
        buildPanel(palette)

        let menu = UITapGestureRecognizer(target: self, action: #selector(goBack))
        menu.allowedPressTypes = [NSNumber(value: UIPress.PressType.menu.rawValue)]
        view.addGestureRecognizer(menu)
        for direction in [UISwipeGestureRecognizer.Direction.up, .down] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
            swipe.direction = direction
            view.addGestureRecognizer(swipe)
        }
        func on(_ name: Notification.Name, _ act: @escaping @MainActor (PlayerModel) -> Void) {
            let model = model
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { act(model) }
            })
        }
        on(UIApplication.didEnterBackgroundNotification) { $0.appHidden() }
        on(UIApplication.willEnterForegroundNotification) { $0.appShown() }
        update()
        model.start(resumeMs: resumeMs)
    }

    private func buildOverlay(_ palette: Palette) {
        shade.colors = [0, 0.55, 0.92].map { UIColor(white: 0, alpha: $0).cgColor }
        shade.locations = [0, 0.35, 1]
        overlay.layer.addSublayer(shade)
        heading.font = .app(.headlineMedium, .semibold)
        heading.textColor = UIColor(palette.text)
        subheading.font = .app(.bodyLarge)
        subheading.textColor = UIColor(palette.textMuted)
        facts.font = .app(.labelMedium, .medium)
        facts.textColor = UIColor(palette.textMuted).withAlphaComponent(0.7)
        for label in [elapsed, remaining] { label.font = .monospacedDigitSystemFont(ofSize: Layout.points(14), weight: .regular) }
        elapsed.textColor = UIColor(palette.text)
        remaining.textColor = UIColor(palette.textMuted)

        let step = PlayerRules.seekStepMs
        let backward = PlayerButton(title: "Back \(step / 1000) s", symbolName: "gobackward.10") { [weak self] in self?.model.seek(byMs: -step) }
        let forward = PlayerButton(title: "Forward \(step / 1000) s", symbolName: "goforward.10") { [weak self] in self?.model.seek(byMs: step) }
        for button in [playButton, backward, forward, nextButton, subtitlesButton, audioButton] {
            button.onFocus = { [weak self, weak button] in
                self?.lastButton = button
                self?.buttonsUsed()
            }
            buttons.addArrangedSubview(button)
        }
        buttons.spacing = Layout.points(4)
        let times = UIStackView(arrangedSubviews: [elapsed, UIView(), remaining])
        let column = UIStackView(arrangedSubviews: [heading, subheading, facts, buttons, bar, times])
        column.axis = .vertical
        column.alignment = .leading
        column.spacing = Layout.points(2)
        column.setCustomSpacing(Layout.points(10), after: facts)
        column.setCustomSpacing(Layout.points(8), after: buttons)
        column.setCustomSpacing(Layout.points(8), after: bar)
        for v in [overlay, column] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false }
        overlay.addSubview(column)
        view.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            overlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            column.topAnchor.constraint(equalTo: overlay.topAnchor, constant: Layout.points(72)),
            column.leadingAnchor.constraint(equalTo: overlay.leadingAnchor, constant: Layout.points(56)),
            column.trailingAnchor.constraint(equalTo: overlay.trailingAnchor, constant: -Layout.points(56)),
            column.bottomAnchor.constraint(equalTo: overlay.bottomAnchor, constant: -Layout.points(16)),
            bar.widthAnchor.constraint(equalTo: column.widthAnchor),
            times.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
    }

    private func buildPills(_ palette: Palette) {
        for pill in [busy, paused, limited] {
            pill.font = .app(.bodyLarge)
            pill.textColor = UIColor(palette.text)
            pill.backgroundColor = UIColor(palette.background).withAlphaComponent(0.8)
            pill.layer.cornerRadius = Layout.points(8)
            pill.clipsToBounds = true
        }
        paused.text = Copy.Player.paused
        limited.text = Copy.Player.rateLimited
        limited.textColor = UIColor(palette.error)
        flash.contentMode = .center
        flash.tintColor = .white
        flash.backgroundColor = UIColor(white: 0, alpha: 0.45)
        flash.layer.cornerRadius = Layout.points(56)
        flash.alpha = 0
        for v in [subtitleLine, banner, busy, paused, limited, flash, floatingNext] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        let low = subtitleLine.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Layout.points(64))
        subtitleLow = low
        // Over the title of the overlay, whose buttons are where the line is otherwise.
        subtitleHigh = subtitleLine.bottomAnchor.constraint(equalTo: overlay.topAnchor, constant: Layout.points(64))
        NSLayoutConstraint.activate([
            subtitleLine.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            low,
            subtitleLine.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor, constant: -Layout.points(192)),
            banner.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Layout.points(40)),
            banner.topAnchor.constraint(equalTo: view.topAnchor, constant: Layout.points(40)),
            banner.widthAnchor.constraint(lessThanOrEqualToConstant: Layout.points(640)),
            busy.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            busy.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            paused.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Layout.safeSide),
            paused.topAnchor.constraint(equalTo: view.topAnchor, constant: Layout.points(32)),
            limited.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Layout.safeSide),
            limited.topAnchor.constraint(equalTo: view.topAnchor, constant: Layout.points(32)),
            flash.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            flash.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            flash.widthAnchor.constraint(equalToConstant: Layout.points(112)),
            flash.heightAnchor.constraint(equalToConstant: Layout.points(112)),
            floatingNext.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Layout.points(48)),
            floatingNext.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Layout.points(48)),
        ])
    }

    private func buildPanel(_ palette: Palette) {
        let title = UILabel()
        title.text = Copy.Player.problem
        title.font = .app(.headlineSmall, .semibold)
        title.textColor = UIColor(palette.error)
        panelText.font = .app(.bodyLarge)
        panelText.textColor = UIColor(palette.text)
        panelText.numberOfLines = 0
        panelText.textAlignment = .center
        let back = ActionButton(title: Copy.back) { [weak self] in self?.close() }
        let row = UIStackView(arrangedSubviews: [retryButton, back])
        row.spacing = Layout.points(16)
        panel.axis = .vertical
        panel.alignment = .center
        panel.spacing = Layout.points(12)
        panel.isLayoutMarginsRelativeArrangement = true
        let margin = Layout.points(32)
        panel.directionalLayoutMargins = NSDirectionalEdgeInsets(top: margin, leading: margin, bottom: margin, trailing: margin)
        panel.backgroundColor = UIColor(palette.surface)
        panel.layer.cornerRadius = Layout.points(16)
        for v in [title, panelText, row] as [UIView] { panel.addArrangedSubview(v) }
        panel.setCustomSpacing(Layout.points(24), after: panelText)
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            panel.widthAnchor.constraint(lessThanOrEqualToConstant: Layout.points(720)),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = overlay.bounds
        CATransaction.commit()
    }

    // MARK: Drawing

    private func update() {
        guard isViewLoaded else { return }
        let state = model.state
        let hasError = state.error != nil
        let isLive = state.session.isLive

        overlay.isHidden = isLive || hasError || !state.isOverlayShown
        // First the one that goes: both at once contradict each other.
        let (goes, comes) = overlay.isHidden ? (subtitleHigh, subtitleLow) : (subtitleLow, subtitleHigh)
        goes?.isActive = false
        comes?.isActive = true
        heading.text = state.session.title
        subheading.text = state.session.subtitle
        subheading.isHidden = state.session.subtitle.isEmpty
        facts.text = state.picture
        facts.isHidden = state.picture == nil
        let shown = state.scrubMs ?? state.positionMs
        bar.fraction = state.durationMs > 0 ? Double(shown) / Double(state.durationMs) : 0
        bar.buffered = state.durationMs > 0 ? Double(state.bufferedMs) / Double(state.durationMs) : 0
        bar.isActive = place == .video
        bar.destination = state.scrubMs.map { PlayerRules.scrubLabel(toMs: $0, fromMs: state.positionMs) }
        elapsed.text = Formatting.playerTime(ms: shown)
        remaining.text = PlayerRules.remainingLabel(positionMs: shown, durationMs: state.durationMs)
        playButton.show(title: model.playsOrWill ? Copy.Player.pause : Copy.play, symbolName: model.playsOrWill ? "pause.fill" : "play.fill")

        if case .live(let channel, _) = state.session {
            banner.isHidden = hasError || !(state.isOverlayShown || state.pendingChannel != nil)
            let (shown, nowMs) = (state.pendingChannel ?? channel, GuideClock.nowMs)
            banner.show(
                shown, isPending: state.pendingChannel != nil, picture: state.picture,
                programmes: model.guide.nowNext(shown.id, at: nowMs), at: nowMs
            )
        } else {
            banner.isHidden = true
        }
        busy.isHidden = hasError || !state.isBusy
        busy.text = state.isReauthorizing ? Copy.Player.reauthorizing : state.isReopening ? Copy.Player.reopening
            : state.isRetrying ? Copy.Player.tryingAgain : state.status == .loading ? Copy.loading : Copy.Player.buffering
        paused.isHidden = hasError || isLive || state.status != .paused
        limited.isHidden = hasError || !state.isRateLimited

        var hasNext = false
        if case .episode(let episode) = state.session {
            hasNext = episode.next != nil
            let name = episode.nextTitle ?? Copy.Player.nextEpisode
            floatingNext.title = state.isLoadingNext ? Copy.loading : place == .next ? "Play next: \(name)" : "▼  Next episode: \(name)"
        }
        nextButton.isHidden = !hasNext
        // With the overlay up it is one of the buttons.
        floatingNext.isHidden = hasError || !state.offersNextEpisode || state.isOverlayShown

        panel.isHidden = !hasError
        panelText.text = state.error
        if place == .next, floatingNext.isHidden { place = .video }
        if place == .buttons, overlay.isHidden { place = .video }
        updateFocusPlace()
    }

    private func updateSubtitles() {
        let state = model.subtitles.state
        subtitlesButton.isOn = state.isExternal
        subtitlesButton.show(
            title: state.isExternal ? Copy.Player.subtitlesOnline : Copy.Player.subtitles, symbolName: "captions.bubble.fill"
        )
        if state.panel != nil, panelPage == nil {
            idling?.cancel()
            let page = SubtitlesPanel.controller(model.subtitles)
            panelPage = page
            present(page, animated: true)
        } else if state.panel == nil, let page = panelPage {
            panelPage = nil
            page.dismiss(animated: true)
            if place == .buttons { buttonsUsed() }
        }
    }

    /// Only what may have the focus can take it; then it follows by itself.
    private func updateFocusPlace() {
        let hasError = model.state.error != nil
        let takesFocus = !hasError && place == .video
        guard surface.takesFocus != takesFocus || buttons.isUserInteractionEnabled != (place == .buttons)
            || floatingNext.isEnabled != (place == .next) else { return }
        surface.takesFocus = takesFocus
        buttons.isUserInteractionEnabled = place == .buttons
        for case let button as PlayerButton in buttons.arrangedSubviews { button.isEnabled = place == .buttons }
        floatingNext.isEnabled = place == .next
        // The panel may have come just now: what has no size yet cannot take the focus.
        view.layoutIfNeeded()
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    override var preferredFocusEnvironments: [any UIFocusEnvironment] {
        if model.state.error != nil { return [retryButton] }
        switch place {
        case .video: return [surface]
        case .buttons: return [lastButton ?? playButton]
        case .next: return [floatingNext]
        }
    }

    /// OK or Play/Pause: the new state, large, growing and fading.
    private func showFlash(isPlaying: Bool) {
        flash.image = UIImage(
            systemName: isPlaying ? "play.fill" : "pause.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: Layout.points(48))
        )
        flash.layer.removeAllAnimations()
        flash.alpha = 1
        flash.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
        UIView.animate(withDuration: 0.65, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.flash.alpha = 0
            self.flash.transform = CGAffineTransform(scaleX: 1.3, y: 1.3)
        }
    }

    // MARK: Keys

    private func toggle() {
        if !model.state.session.isLive { showFlash(isPlaying: !model.state.isPlaying) }
        model.togglePlay()
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard model.state.error == nil, let type = presses.first?.type else { return super.pressesBegan(presses, with: event) }
        let isLive = model.state.session.isLive
        if type == .playPause {
            if !isLive { showFlash(isPlaying: !model.playsOrWill) }
            return model.togglePause()
        }
        if type == .pageUp || type == .pageDown {
            if isLive { model.stepChannel(by: type == .pageUp ? 1 : -1) }
            return
        }
        switch (place, type) {
        case (.video, .select): toggle()
        case (.video, .leftArrow): hold(forward: false)
        case (.video, .rightArrow): hold(forward: true)
        case (.video, .upArrow):
            if isLive { model.stepChannel(by: -1) } else { enterButtons() }
        case (.video, .downArrow):
            if isLive {
                model.stepChannel(by: 1)
            } else if !floatingNext.isHidden {
                move(to: .next)
            } else {
                model.showOverlay()
            }
        case (.buttons, .downArrow): leaveButtons(hides: false)
        case (.next, .upArrow): move(to: .video)
        default:
            if place == .buttons { buttonsUsed() }
            super.pressesBegan(presses, with: event)
        }
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        endHold()
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        endHold()
        super.pressesCancelled(presses, with: event)
    }

    /// 10 seconds at once; held on, the bar runs until the key is let go.
    private func hold(forward: Bool) {
        holding?.cancel()
        if model.state.session.isLive { return model.showOverlay() }
        model.seek(byMs: forward ? PlayerRules.seekStepMs : -PlayerRules.seekStepMs)
        holding = Task { [weak self] in
            try? await Task.sleep(for: PlayerRules.holdStarts)
            while !Task.isCancelled, let self {
                self.model.scrub(forward: forward)
                try? await Task.sleep(for: PlayerRules.holdRepeats)
            }
        }
    }

    private func endHold() {
        guard let holding else { return }
        holding.cancel()
        self.holding = nil
        model.endScrub()
    }

    /// The remote's surface opens and closes the buttons. It does not change channels: a thumb
    /// that rests on it would.
    @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
        guard model.state.error == nil, !model.state.session.isLive else { return }
        if swipe.direction == .up, place == .video { enterButtons() }
        if swipe.direction == .down, place == .buttons { leaveButtons(hides: false) }
    }

    private func move(to place: Place) {
        self.place = place
        update()
    }

    private func enterButtons() {
        model.showOverlay(hides: false)
        model.isInControls = true
        lastButton = playButton
        move(to: .buttons)
        buttonsUsed()
    }

    private func leaveButtons(hides: Bool) {
        idling?.cancel()
        move(to: .video)
        model.isInControls = false
        if hides { model.hideOverlay() } else { model.showOverlay() }
    }

    /// Six seconds without a key and the buttons go, while it plays.
    private func buttonsUsed() {
        idling?.cancel()
        idling = Task { [weak self] in
            try? await Task.sleep(for: PlayerRules.controlsHide)
            guard !Task.isCancelled, let self, self.place == .buttons, self.panelPage == nil, self.model.state.status == .playing else { return }
            self.leaveButtons(hides: true)
        }
    }

    @objc private func goBack() {
        if place == .buttons, model.state.error == nil { leaveButtons(hides: true) } else { close() }
    }

    private func close() {
        model.leave()
        navigationController?.popViewController(animated: true)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || navigationController == nil {
            model.leave()
            for task in [holding, idling] { task?.cancel() }
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
        }
    }
}
