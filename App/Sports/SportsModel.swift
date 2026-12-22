import Foundation
import Observation
import PortalCastCore

/// Games to come and the viewer's leagues (Android: ui/sports/SportsScreen.kt SportsViewModel).
@MainActor
final class SportsModel {
    struct State: Equatable {
        var isLoading = true
        var error: String?
        var schedule: SportsSchedule?
        /// Counts up when the channel names came.
        var channelsVersion = 0
        /// nil: all.
        var sport: String?
        /// A game with several channels, to pick one of.
        var picking: SportsGame?
    }

    private(set) var state = State() {
        didSet { if state != oldValue { onChange?() } }
    }
    private(set) var channels: [String: Channel] = [:]
    var onChange: (() -> Void)?
    var onPlay: ((PlaybackSession) -> Void)?
    /// No channel is known for it: looks for this among Live TV.
    var onFind: ((String) -> Void)?

    private let api: PortalApi
    private let pause: Duration
    private var asks = 0

    init(api: PortalApi, pause: Duration = SportsRules.asksAgain) {
        self.api = api
        self.pause = pause
    }

    /// Each time the page shows, as what is live changes. A failure keeps what is there.
    func load(fresh: Bool = false) {
        state.isLoading = true
        state.error = nil
        if channels.isEmpty {
            Task {
                guard let all = try? await api.channels() else { return }
                channels = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                state.channelsVersion += 1
            }
        }
        Task {
            if state.schedule == nil, let known = await api.knownSports(), state.schedule == nil { state.schedule = known }
            do {
                let schedule = try await api.sports(fresh: fresh)
                var next = state
                next.isLoading = false
                next.schedule = schedule
                if let sport = next.sport, !SportsRules.sports(in: schedule).contains(sport) { next.sport = nil }
                state = next
                guard schedule.isLoading, asks < SportsRules.maxAsks else { return }
                asks += 1
                try? await Task.sleep(for: pause)
                load(fresh: true)
            } catch {
                var next = state
                next.isLoading = false
                if next.schedule == nil { next.error = SportsRules.message(for: error.asApiError) }
                state = next
            }
        }
    }

    func select(sport: String?) { state.sport = sport }

    func open(_ game: SportsGame) {
        let own = SportsRules.channels(of: game, in: channels)
        switch own.count {
        case 0: onFind?(SportsRules.findQuery(for: game))
        case 1: play(own[0], of: own)
        default: state.picking = game
        }
    }

    /// Channel up and down go through the game's channels.
    func play(_ channel: Channel, of own: [Channel]) {
        state.picking = nil
        Task { await api.remember(channel: channel.id, group: channel.groupId) }
        onPlay?(.live(channel, list: own))
    }

    func dismissPicking() { state.picking = nil }

    /// Other leagues were saved.
    func leaguesChanged() {
        state.sport = nil
        asks = 0
        load(fresh: true)
    }
}

/// "Choose sports": every league, and the viewer's, for all their devices.
@MainActor
@Observable
final class LeaguesModel {
    private(set) var leagues: [SportsLeague] = []
    private(set) var chosen: [String] = []
    private(set) var max = 20
    private(set) var isLoading = true
    private(set) var isSaving = false
    private(set) var error: String?
    @ObservationIgnored var onSaved: (() -> Void)?
    @ObservationIgnored private let api: PortalApi

    init(api: PortalApi) {
        self.api = api
        Task {
            do {
                let all = try await api.sportsLeagues()
                (leagues, chosen, max) = (all.leagues, all.chosen, all.max)
            } catch {
                self.error = error.asApiError.userMessage
            }
            isLoading = false
        }
    }

    struct Group: Identifiable {
        let sport: String
        let leagues: [SportsLeague]
        var id: String { sport }
    }

    /// In the order the server lists them.
    var bySport: [Group] {
        var order: [String] = []
        let all = Dictionary(grouping: leagues, by: \.sport)
        for league in leagues where !order.contains(league.sport) { order.append(league.sport) }
        return order.map { Group(sport: $0, leagues: all[$0] ?? []) }
    }

    func toggle(_ id: String) {
        if let i = chosen.firstIndex(of: id) { chosen.remove(at: i) } else if chosen.count < max { chosen.append(id) }
    }

    func save() {
        guard !chosen.isEmpty, !isSaving else { return }
        isSaving = true
        error = nil
        var change = Preferences()
        change.sportsLeagues = chosen
        let sent = change
        Task {
            do {
                try await api.update(sent)
                onSaved?()
            } catch {
                self.error = "Couldn't save: \(error.asApiError.userMessage)"
            }
            isSaving = false
        }
    }
}
