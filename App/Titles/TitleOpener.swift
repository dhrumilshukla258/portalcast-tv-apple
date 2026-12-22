import PortalCastCore

/// Opens a card: asks which version when there are several, then looks the title up (Android:
/// ui/discover/DiscoverOpener.kt).
@MainActor
final class TitleOpener {
    struct State: Equatable {
        var isOpening = false
        /// Shown for four seconds.
        var error: String?
        /// The title's versions, to pick one of.
        var versions: [MediaItem]?
    }

    private(set) var state = State() {
        didSet { if state != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?
    /// A title is ready for its page.
    var onOpen: ((MediaItem) -> Void)?

    private let api: PortalApi

    init(api: PortalApi) { self.api = api }

    func open(_ item: MediaItem) {
        if state.isOpening { return }
        state = State(isOpening: true)
        Task {
            let versions = (try? await api.variants(of: item.id)) ?? []
            if versions.count > 1 {
                state = State(versions: versions)
            } else {
                await resolve(item)
            }
        }
    }

    func pick(_ version: MediaItem) {
        state = State(isOpening: true)
        Task { await resolve(version) }
    }

    func dismissVersions() { state.versions = nil }

    private func resolve(_ item: MediaItem) async {
        do {
            let title = try await api.open(item)
            state = State()
            onOpen?(title)
        } catch {
            let message = Copy.Home.couldNotOpen(item.displayTitle, HomeRules.message(for: error.asApiError))
            state = State(error: message)
            try? await Task.sleep(for: .seconds(4))
            if state.error == message { state.error = nil }
        }
    }
}
