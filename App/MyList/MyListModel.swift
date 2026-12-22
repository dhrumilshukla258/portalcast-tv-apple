import Foundation
import PortalCastCore

/// What the viewer keeps: saved titles, watched ones, those not wanted on Home, favourite channels
/// (Android: ui/mylist/MyListScreen.kt).
@MainActor
final class MyListModel {
    enum Section: CaseIterable {
        case list, watched, hidden, channels

        var title: String {
            switch self {
            case .list: return HomeTab.mylist.title
            case .watched: return Copy.Title.watched
            case .hidden: return "Not interested"
            case .channels: return "Favourite channels"
            }
        }

        var hint: String? {
            switch self {
            case .list: return nil
            case .watched: return "Hold OK on a title for Not watched."
            case .hidden: return "Hold OK on a title for Show on Home again."
            case .channels: return "Hold OK on a channel to remove its star."
            }
        }

        var emptyText: String {
            switch self {
            case .list: return "Nothing here yet. Choose \"+ My List\" on a movie or series, or hold OK on its poster."
            case .watched: return "Titles you finish, or mark as watched (hold OK on a poster), show here."
            case .hidden: return "Titles you mark Not interested (hold OK on a poster) show here, so you can bring them back."
            case .channels: return "Star channels in Live TV (hold OK on one) to keep them here."
            }
        }
    }

    struct State: Equatable {
        var section = Section.list
        var isLoading = true
        var error: String?
        /// nil until the section's first answer.
        var items: [MediaItem]?
        var channels: [Channel]?

        var isEmpty: Bool { section == .channels ? channels?.isEmpty ?? true : items?.isEmpty ?? true }
        var hasAnswer: Bool { section == .channels ? channels != nil : items != nil }
    }

    private(set) var state = State() {
        didSet { if state != oldValue { onChange?() } }
    }
    var onChange: (() -> Void)?
    let opener: TitleOpener
    private let api: PortalApi

    init(api: PortalApi) {
        self.api = api
        opener = TitleOpener(api: api)
    }

    func select(_ section: Section) {
        guard section != state.section else { return }
        state = State(section: section)
        load()
    }

    /// Each time the page shows, as it changes from anywhere. A failure keeps what is shown.
    func load() {
        let section = state.section
        state.isLoading = true
        state.error = nil
        Task {
            var next: State
            do {
                if section == .channels {
                    let favourites = Set(try await api.preferences(fresh: true).favorites ?? [])
                    let channels = try await api.channels().filter { favourites.contains($0.id) }
                    next = state
                    next.channels = channels
                } else {
                    let items: [MediaItem]
                    switch section {
                    case .watched: items = try await api.watchedTitles()
                    case .hidden: items = try await api.hiddenTitles()
                    case .list, .channels: items = try await api.myList()
                    }
                    next = state
                    next.items = items
                }
            } catch {
                next = state
                if !next.hasAnswer { next.error = error.asApiError.panelMessage }
            }
            guard state.section == section else { return }
            next.isLoading = false
            state = next
        }
    }

    func unstar(_ channel: Channel) {
        state.channels?.removeAll { $0.id == channel.id }
        Task { if (try? await api.setFavourite(channel.id, false)) == nil { load() } }
    }

    func play(_ channel: Channel) -> PlaybackSession {
        Task { await api.remember(channel: channel.id, group: channel.groupId) }
        return .live(channel, list: state.channels ?? [channel])
    }
}
