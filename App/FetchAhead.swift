import PortalCastCore
import UIKit

/// Live TV and Sports are ready before they are opened: a few seconds after Home came, one after another
/// so that Home keeps the network and the processor. Left before that, the app fetches nothing
/// (Android: ui/nav/AppNavHost.kt).
@MainActor
final class FetchAhead {
    static let after: Duration = .seconds(3)

    private var running: Task<Void, Never>?
    private var leaving: (any NSObjectProtocol)?

    func start(_ api: PortalApi, after pause: Duration = FetchAhead.after) {
        stop()
        leaving = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
        running = Task.detached(priority: .utility) {
            try? await Task.sleep(for: pause)
            let steps: [@Sendable () async throws -> Void] = [
                { _ = try await api.channels() }, { _ = try await api.groups() }, { _ = try await api.guide() }, { _ = try await api.sports() },
            ]
            for step in steps {
                if Task.isCancelled { return }
                // What fails is asked for again where it is needed.
                try? await step()
            }
        }
    }

    func stop() {
        running?.cancel()
        running = nil
        if let leaving { NotificationCenter.default.removeObserver(leaving) }
        leaving = nil
    }
}
