import Foundation
import PortalCastCore

/// Groups, channels and guide of Live TV (Android: ui/live/LiveViewModel.kt).
@MainActor
final class LiveModel {
    struct State: Equatable {
        var isLoading = true
        var error: String?
        var groups = LiveRules.groups(from: [])
        var groupId = ChannelGroup.allId
        var favourites: Set<String> = []
        /// Counts up when `visible` is another list: comparing 10,000 channels is not free.
        var listVersion = 0
        var guideVersion = 0
        /// A favourite could not be saved; shown for four seconds.
        var notice: String?

        var group: ChannelGroup? { groups.first { $0.id == groupId } }
    }

    static let guideEvery: Duration = .seconds(30 * 60)
    static let clockEvery: Duration = .seconds(30)

    private(set) var state = State() {
        didSet { if state != oldValue { onChange?() } }
    }
    private(set) var channels: [Channel] = []
    /// The picked group's channels.
    private(set) var visible: [Channel] = []
    private(set) var guide = Guide()
    var onChange: (() -> Void)?
    /// Where the list starts: the channel in use, at first the account's last one.
    var lastFocused: String?

    private let api: PortalApi
    private var recent: [String] = []
    private var guideRead: ContinuousClock.Instant?
    private var isRefreshing = false
    /// Counts the stars set or taken: an older answer does not have the later ones yet.
    private var starTurn = 0

    init(api: PortalApi) { self.api = api }

    // MARK: Loading

    /// The page shows again: what changed meanwhile is taken over (the addresses after a refused one, groups
    /// that could not be read), and a list older than ten minutes is checked with the server.
    func refresh() {
        if !state.isLoading { load() }
        Task { if await api.renewChannels() { load() } }
    }

    /// What cannot be read leaves what is shown.
    func load(fresh: Bool = false) {
        state.isLoading = channels.isEmpty
        state.error = nil
        // Beside the channels, not after them.
        if fresh || guide.isEmpty { Task { await loadGuide(fresh: fresh) } }
        Task {
            async let groups = try? api.groups(fresh: fresh)
            async let preferences = try? api.preferences()
            async let provider = api.providerKey()
            let all: [Channel]
            do {
                all = try await api.channels(fresh: fresh)
            } catch {
                state.isLoading = false
                state.error = error.asApiError.panelMessage
                return
            }
            let (own, key) = (await preferences, await provider)
            let isFirst = channels.isEmpty
            let read = await groups
            let shown = read.map { LiveRules.groups(from: $0) } ?? state.groups
            channels = all
            if let own { recent = own.recentChannels ?? [] }
            if lastFocused == nil { lastFocused = key.flatMap { own?.lastSelectedTvChannel?[$0] } }
            var next = state
            next.isLoading = false
            next.groups = shown
            // A group picked meanwhile stays; else the account's last one.
            if isFirst || next.group == nil { next.groupId = LiveRules.restoredGroup(key.flatMap { own?.lastSelectedTvGroup?[$0] }, in: shown) }
            if let own { next.favourites = Set(own.favorites ?? []) }
            state = refiltered(next)
        }
    }

    /// Every half hour while the page is on screen, and at once when it comes back after longer.
    func refreshGuideIfOld() async {
        if let guideRead, ContinuousClock.now - guideRead < Self.guideEvery { return }
        await loadGuide(fresh: true)
    }

    /// A server that has none yet leaves the last one.
    private func loadGuide(fresh: Bool) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        guard let read = try? await api.guide(fresh: fresh) else { return }
        guide = read
        guideRead = .now
        state.guideVersion += 1
    }

    private func refiltered(_ state: State) -> State {
        var next = state
        let list = LiveRules.channels(channels, in: next.groupId, favourites: next.favourites, recent: recent)
        // Other addresses are used, but nothing on screen is drawn again for them.
        let looksSame = list.count == visible.count && (list == visible || zip(list, visible).allSatisfy { $0.looks(like: $1) })
        visible = list
        if !looksSame { next.listVersion += 1 }
        return next
    }

    // MARK: Choosing

    func select(group: String) {
        guard group != state.groupId else { return }
        var next = state
        next.groupId = group
        state = refiltered(next)
    }

    /// What the player gets; the account remembers the channel and its group.
    func play(_ channel: Channel) -> PlaybackSession {
        lastFocused = channel.id
        let own = [ChannelGroup.recentId, ChannelGroup.favouritesId]
        let group = own.contains(state.groupId) ? channel.groupId : state.groupId
        let list = visible.isEmpty ? [channel] : visible
        Task {
            await api.remember(channel: channel.id, group: group)
            // Only now, so that Recent does not move under the viewer's thumb.
            recent = LiveRules.recent(recent, playing: channel.id)
            state = refiltered(state)
        }
        return .live(channel, list: list)
    }

    /// At once, and back when the server says no.
    func toggleFavourite(_ channel: Channel) {
        func set(_ favourites: inout Set<String>, _ isOn: Bool) {
            if isOn { favourites.insert(channel.id) } else { favourites.remove(channel.id) }
        }
        let isFavourite = !state.favourites.contains(channel.id)
        starTurn += 1
        let turn = starTurn
        var next = state
        next.notice = nil
        set(&next.favourites, isFavourite)
        state = refiltered(next)
        Task {
            var problem: String?
            var saved: [String]?
            do {
                saved = try await api.setFavourite(channel.id, isFavourite)
            } catch {
                problem = Copy.Live.favouritesNotSaved(error.asApiError.panelMessage)
            }
            // As it is now: another group may have been picked meanwhile, or another star set.
            var after = state
            if problem != nil {
                set(&after.favourites, !isFavourite)
                after.notice = problem
            } else if let saved, turn == starTurn {
                after.favourites = Set(saved)
            }
            state = refiltered(after)
            guard let notice = problem else { return }
            try? await Task.sleep(for: .seconds(4))
            if state.notice == notice { state.notice = nil }
        }
    }

    var emptyText: String {
        switch state.groupId {
        case ChannelGroup.favouritesId: return Copy.Live.noFavourites
        case ChannelGroup.recentId: return Copy.Live.noRecent
        default: return Copy.Live.noChannels
        }
    }
}
