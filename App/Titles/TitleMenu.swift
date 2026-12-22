import Observation
import PortalCastCore
import SwiftUI

extension Notification.Name {
    /// Watched, not interested, My List or Continue Watching changed: what shows titles reads again.
    static let titlesChanged = Notification.Name("titlesChanged")
}

/// What the title menu was opened for.
struct TitleMenuTarget {
    var item: MediaItem
    /// From My List's Watched: the menu offers to undo it.
    var isWatched = false
    /// The card's id, on Continue Watching.
    var continueCard: String?
}

/// The menu of a title, opened by holding OK on its card (Android: ui/components/TitleMenu.kt).
@MainActor
@Observable
final class TitleMenuModel {
    enum Action: Hashable, CaseIterable {
        case list, watched, hidden, remove, cancel
    }

    let title: String
    private(set) var isInList: Bool?
    private(set) var isHidden = false
    private(set) var isBusy = false
    private(set) var message: String?
    /// nil: a card that is no title of the catalog.
    @ObservationIgnored let id: String?
    @ObservationIgnored var onClose: (() -> Void)?
    @ObservationIgnored private let target: TitleMenuTarget
    @ObservationIgnored private let api: PortalApi
    @ObservationIgnored private let reporter: WatchReporter
    /// How long what was done stays to be read.
    @ObservationIgnored private let reading: Duration

    init(_ target: TitleMenuTarget, api: PortalApi, reporter: WatchReporter, reading: Duration = .milliseconds(800)) {
        self.target = target
        self.api = api
        self.reporter = reporter
        self.reading = reading
        title = target.item.displayTitle
        id = target.item.contentId
        guard let id else { return }
        Task { if let ids = try? await api.listIds() { isInList = ids.contains(id) } }
        Task { if let ids = try? await api.hiddenIds() { isHidden = ids.contains(id) } }
    }

    var actions: [Action] {
        guard id != nil else { return [.cancel] }
        return Action.allCases.filter { ($0 != .list || isInList != nil) && ($0 != .remove || target.continueCard != nil) }
    }

    func label(of action: Action) -> String {
        switch action {
        case .list: return isInList == true ? "Remove from My List" : "Add to My List"
        case .watched: return target.isWatched ? "Not watched" : "Mark as watched"
        case .hidden: return isHidden ? "Show on Home again" : "Not interested"
        case .remove: return "Remove from Continue Watching"
        case .cancel: return id == nil ? "Close" : Copy.cancel
        }
    }

    func press(_ action: Action) {
        guard let id, action != .cancel else {
            onClose?()
            return
        }
        if isBusy { return }
        let (api, reporter, card) = (api, reporter, target.continueCard)
        switch action {
        case .list:
            let isIn = isInList == true
            run(isIn ? "Removed from My List" : "Added to My List") { try await api.setInList(id, !isIn) }
        case .watched:
            let isWatched = !target.isWatched
            run(isWatched ? "Marked as watched" : "Marked as not watched") { try await api.setWatched(id, isWatched) }
        case .hidden:
            let hides = !isHidden
            run(hides ? "Got it: you won't see it on Home" : "It can show on Home again") { try await api.setHidden(id, hides) }
        case .remove:
            guard let card else { return }
            run(nil) { try await reporter.removeCard(card) }
        case .cancel: break
        }
    }

    /// `done`: said for a moment; nil closes at once.
    private func run(_ done: String?, _ work: @escaping @Sendable () async throws -> Void) {
        isBusy = true
        message = nil
        Task {
            do {
                try await work()
                NotificationCenter.default.post(name: .titlesChanged, object: nil)
                message = done
                if done != nil { try? await Task.sleep(for: reading) }
                onClose?()
            } catch {
                message = "Couldn't do that. Try again."
                isBusy = false
            }
        }
    }
}

struct TitleMenu: View {
    let model: TitleMenuModel
    @FocusState private var focus: TitleMenuModel.Action?

    static func controller(_ model: TitleMenuModel) -> UIViewController {
        let controller = UIHostingController(rootView: TitleMenu(model: model))
        controller.modalPresentationStyle = .overFullScreen
        controller.modalTransitionStyle = .crossDissolve
        controller.view.backgroundColor = .clear
        model.onClose = { [weak controller] in controller?.dismiss(animated: true) }
        return controller
    }

    var body: some View {
        let palette = Theme.current.palette
        let shape = RoundedRectangle(cornerRadius: Layout.points(16))
        ZStack {
            Color(palette.glassScrim)
            VStack(alignment: .leading, spacing: Layout.points(10)) {
                Text(model.title).font(.app(.titleLarge)).foregroundStyle(Color(palette.text)).lineLimit(2)
                if let message = model.message { Text(message).font(.app(.bodyMedium)).foregroundStyle(Color(palette.primary)) }
                if model.id == nil {
                    Text("Nothing to do for this one.").font(.app(.bodyLarge)).foregroundStyle(Color(palette.textMuted))
                }
                ForEach(Array(model.actions.enumerated()), id: \.element) { i, action in
                    Button(model.label(of: action)) { model.press(action) }
                        .buttonStyle(FormButtonStyle(kind: i == 0 ? .primary : .secondary, isWorking: model.isBusy))
                        .focused($focus, equals: action)
                }
            }
            .padding(Layout.points(28))
            .frame(width: Layout.points(520))
            .background(Color(palette.background), in: shape)
            .overlay { shape.strokeBorder(Color(FixedColor.glassBorder), lineWidth: Layout.points(1)) }
        }
        .ignoresSafeArea()
        .defaultFocus($focus, model.id == nil ? .cancel : .watched)
        .onExitCommand { model.onClose?() }
    }
}
