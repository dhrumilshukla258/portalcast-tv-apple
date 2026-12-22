import PortalCastCore
import UIKit

extension Notification.Name {
    static let iptvChanged = Notification.Name("iptvChanged")
}

/// What the pages show of `IptvStatus`: titles of the provider dimmed, those of My library not.
@MainActor
enum IptvOffline {
    static let dimmed: CGFloat = 0.35
    private(set) static var isOn = false

    static func set(_ isOffline: Bool) {
        guard isOffline != isOn else { return }
        isOn = isOffline
        NotificationCenter.default.post(name: .iptvChanged, object: nil)
    }
}

/// While the tabs are on screen: asks the server after five quiet minutes, looked at every minute and when the app
/// comes back. A server that does not know the question counts as online.
@MainActor
final class IptvWatch {
    private let api: PortalApi
    private let status: IptvStatus
    private var running: Task<Void, Never>?
    private var returning: (any NSObjectProtocol)?

    init(api: PortalApi, status: IptvStatus) {
        self.api = api
        self.status = status
    }

    func start() {
        guard running == nil else { return }
        if returning == nil {
            returning = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.running != nil else { return }
                    self.running?.cancel()
                    self.running = nil
                    self.start()
                }
            }
        }
        running = Task { [api, status] in
            while !Task.isCancelled {
                if status.isQuiet, UIApplication.shared.applicationState != .background {
                    let answer = try? await api.iptvHealth()
                    _ = status.report(answer ?? "online")
                    IptvOffline.set(status.isOffline)
                }
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func stop() {
        running?.cancel()
        running = nil
        if let returning { NotificationCenter.default.removeObserver(returning) }
        returning = nil
    }
}
