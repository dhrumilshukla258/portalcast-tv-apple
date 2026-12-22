import AVFoundation
import UIKit

/// The intro over the app while that is being built: once per start. Any key skips it and does nothing else
/// (Android: MainActivity.kt).
final class IntroViewController: UIViewController {
    /// Takes the focus, and with it every key.
    private final class Cover: UIView {
        var onKey: (() -> Void)?
        override var canBecomeFocused: Bool { true }
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) { onKey?() }
        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {}
    }

    /// The logo has stopped moving: time to build the app. Once, also when skipped.
    var onStill: (() -> Void)?
    var onEnd: (() -> Void)?

    private let logo = IntroLogo(frame: .zero)
    private var tone: AVAudioPlayer?
    private var running: Task<Void, Never>?
    private var leaving: (any NSObjectProtocol)?

    override func loadView() {
        let cover = Cover(frame: .zero)
        cover.onKey = { [weak self] in self?.end(isSkipped: true) }
        view = cover
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        logo.frame = view.bounds
        logo.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(logo)
        // Read now, so that it starts with the picture.
        tone = Bundle.main.url(forResource: "IntroTone", withExtension: "wav").flatMap { try? AVAudioPlayer(contentsOf: $0) }
        tone?.prepareToPlay()
        leaving = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.end(isSkipped: true) }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard running == nil, onEnd != nil else { return }
        logo.play()
        tone?.play()
        running = Task { [weak self] in
            try? await Task.sleep(for: .seconds(IntroLogo.isStill))
            guard !Task.isCancelled else { return }
            self?.tellStill()
            try? await Task.sleep(for: .seconds(IntroLogo.length - IntroLogo.isStill))
            guard !Task.isCancelled else { return }
            self?.end(isSkipped: false)
        }
    }

    private func tellStill() {
        let tell = onStill
        onStill = nil
        tell?()
    }

    private func end(isSkipped: Bool) {
        guard let onEnd else { return }
        self.onEnd = nil
        running?.cancel()
        if isSkipped { tone?.stop() }
        if let leaving { NotificationCenter.default.removeObserver(leaving) }
        tellStill()
        onEnd()
    }
}
