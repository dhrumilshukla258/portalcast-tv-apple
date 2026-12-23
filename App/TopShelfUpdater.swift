import PortalCastCore
import PortalCastShelf
import TVServices
import UIKit

/// Keeps the Top Shelf's file at what Continue Watching is: some time after a start, when a title was changed in its menu,
/// and when the app is left, which is when the shelf comes into view. Only the app asks the server: two that renew one
/// session would sign the viewer out.
@MainActor
final class TopShelfUpdater {
    /// A start has enough to load.
    private static let startWaits: Duration = .seconds(10)
    /// The player hears that the app is left in the same moment, and saves its place first.
    private static let playerSaves: Duration = .milliseconds(300)
    private static let storingTakes: Duration = .seconds(5)

    private let keeper: TopShelfKeeper
    private let sessions: SessionKeeper
    private let api: PortalApi
    private let outbox: ProgressOutbox
    private var isViewerKnown = false
    private var owner: String?
    private var update: Task<Void, Never>?

    init(file: TopShelfFile, sessions: SessionKeeper, api: PortalApi, outbox: ProgressOutbox) {
        keeper = TopShelfKeeper(file: file)
        self.sessions = sessions
        self.api = api
        self.outbox = outbox
        on(.titlesChanged) { $0.refresh() }
        on(UIApplication.didEnterBackgroundNotification) { $0.appHidden() }
    }

    private func on(_ name: Notification.Name, _ act: @escaping @MainActor @Sendable (TopShelfUpdater) -> Void) {
        NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { act(self) } }
        }
    }

    /// At the start too: what is there may be of a session that ended since.
    func sessionChanged(owner: String?) {
        guard !isViewerKnown || owner != self.owner else { return }
        isViewerKnown = true
        self.owner = owner
        update?.cancel()
        Task { [keeper] in Self.tell(await keeper.viewer(owner)) }
        if owner != nil { refresh(after: Self.startWaits) }
    }

    /// Before the server is told, which can take long.
    func signedOut() async {
        update?.cancel()
        Self.tell(await keeper.viewer(nil))
    }

    func refresh(after delay: Duration = .zero) { refresh(after: delay, during: nil) }

    /// `time`: what tvOS gives the app after it was left; handed back however this ends, also when a newer one takes its place.
    private func refresh(after delay: Duration, during time: BackgroundTime?) {
        update?.cancel()
        update = Task { [keeper, sessions, api, outbox] in
            defer { time?.end() }
            if delay > .zero { try? await Task.sleep(for: delay) }
            if Task.isCancelled { return }
            await Self.wait(for: outbox)
            let state = await sessions.state
            // Without the hidden titles nothing is written: one of them could be among these.
            guard !Task.isCancelled, let owner = state.owner, let rows = try? await api.progress(),
                  let hidden = try? await api.hiddenIds(), !Task.isCancelled else { return }
            Self.tell(await keeper.keep(TopShelfRules.shelf(from: rows, hidden: hidden, owner: owner, server: state.server)))
        }
    }

    /// Until the places on their way are stored, `storingTakes` at most, or until the task is cancelled. The outbox itself
    /// waits as long as the server is away.
    private static func wait(for outbox: ProgressOutbox) async {
        let (over, end) = AsyncStream.makeStream(of: Void.self)
        Task {
            _ = await outbox.stored()
            end.finish()
        }
        let limit = Task {
            try? await Task.sleep(for: storingTakes)
            end.finish()
        }
        for await _ in over {}
        limit.cancel()
    }

    private func appHidden() {
        if owner != nil { refresh(after: Self.playerSaves, during: BackgroundTime()) }
    }

    /// Ended once: by the work it was asked for, or by tvOS when it takes too long.
    @MainActor
    private final class BackgroundTime {
        private var id = UIBackgroundTaskIdentifier.invalid

        init() {
            id = UIApplication.shared.beginBackgroundTask(withName: "top shelf") { [weak self] in self?.end() }
        }

        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }

    private static func tell(_ isOther: Bool) {
        if isOther { TVTopShelfContentProvider.topShelfContentDidChange() }
    }
}
