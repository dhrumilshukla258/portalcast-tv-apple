import Observation
import PortalCastCore

/// A series' page: seasons, the picked one's episodes, and where the viewer is (Android:
/// ui/series/SeriesDetailViewModel.kt).
@MainActor
@Observable
final class SeriesModel {
    struct State: Equatable {
        var series: MediaItem
        var isLoadingSeasons = true
        var seasonsError: String?
        var seasons: [MediaItem] = []
        var seasonId: String?
        var episodes = PagedItems()
        var isLoadingEpisodes = false
        var episodesError: String?
        var isProgressKnown = false
        /// How far each episode is, by its id and its file's.
        var fractions: [String: Double] = [:]
        var continueRow: ProgressRecord?
        /// The loaded episode `continueRow` points at, when its season is the picked one.
        var continueEpisode: MediaItem?
        /// Why there is nothing to go on with after a finished episode.
        var nextNotice: String?
        var isStarting = false
        var playError: String?

        var seasonIndex: Int? { seasons.firstIndex { $0.id == seasonId } }

        /// "Resume S1E3 · 12:34". The number comes from the season list: a portal's own can be
        /// the episode's.
        var resumeTitle: String? {
            guard let continueRow else { return nil }
            let season = SeasonIds.find(continueRow.meta.seasonId, in: seasons)
            let index = seasons.firstIndex { $0.id == season?.id }
            let number = index.map { EpisodeInfo.seasonNumber(of: seasons[$0], at: $0) }
            return SeriesProgress.resumeLabel(
                meta: continueRow.meta, episode: continueEpisode, resumeMs: ProgressRules.resumeMs(of: continueRow), season: number,
                number: continueEpisode.flatMap { EpisodeInfo.hasOwnNumber($0) ? EpisodeInfo.number(of: $0, at: 0) : nil }
            )
        }

        fileprivate mutating func findContinueEpisode() {
            guard let meta = continueRow?.meta else {
                continueEpisode = nil
                return
            }
            let isHere = meta.seasonId == nil || SeasonIds.matches(seasonId, wanted: meta.seasonId)
            continueEpisode = isHere ? SeriesProgress.episode(for: meta, in: episodes.items) : nil
        }
    }

    /// Where focus belongs when the page has just opened, or shows again.
    enum FocusPlace: Equatable { case episode(String), resume, retry }

    private static let progressWaits: Duration = .seconds(3)

    private(set) var state: State
    let extras: TitleExtras
    /// For the part of the page that is not SwiftUI.
    @ObservationIgnored var onChange: (() -> Void)?
    /// The player opens; nil: from where the account left it.
    @ObservationIgnored var onPlay: ((PlaybackSession, Int64?) -> Void)?
    @ObservationIgnored var lastFocusedEpisode: String?
    /// Opened to be played: it does so once, when the episode to go on with is known.
    @ObservationIgnored var playsAtOnce = false

    @ObservationIgnored private let api: PortalApi
    @ObservationIgnored private let reporter: WatchReporter
    /// The show's row at a finished episode, until its next one is looked up.
    @ObservationIgnored private var endedRow: ProgressRecord?
    @ObservationIgnored private var isLookingUp = false
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var generation = 0
    /// Progress that arrives later does not move the viewer's own choice.
    @ObservationIgnored private var hasPickedSeason = false

    init(item: MediaItem, api: PortalApi, reporter: WatchReporter) {
        self.reporter = reporter
        state = State(series: item)
        self.api = api
        extras = TitleExtras(item: item, kind: "series", api: api)
    }

    private func change(_ edit: (inout State) -> Void) {
        var next = state
        edit(&next)
        guard next != state else { return }
        state = next
        onChange?()
        resumeIfWanted()
    }

    /// Its season has to be there, as for a press on Resume. A show with nothing to go on with only shows its page.
    private func resumeIfWanted() {
        guard playsAtOnce, let row = state.continueRow, !state.isLoadingSeasons, !state.isLoadingEpisodes,
              state.episodes.hasLoaded || state.episodesError != nil else { return }
        let wanted = SeasonIds.find(row.meta.seasonId, in: state.seasons)?.id
        if wanted == nil || wanted == state.seasonId { resume() }
    }

    private var id: String { state.series.id }

    private var category: String? {
        guard let c = state.series.categoryId, !c.isEmpty, c != ChannelGroup.allId else { return nil }
        return c
    }

    // MARK: Loading

    func appear() {
        guard !isLoaded else {
            Task { await loadProgress() }
            return
        }
        isLoaded = true
        // Seasons do not wait for progress. When that lands it moves to the season being watched.
        Task {
            await loadProgress()
            guard !hasPickedSeason, let wanted = SeasonIds.find(currentSeason, in: state.seasons)?.id,
                  wanted != state.seasonId else { return }
            show(season: wanted)
        }
        // Focus does not wait for it for ever.
        Task {
            try? await Task.sleep(for: Self.progressWaits)
            change { $0.isProgressKnown = true }
        }
        loadSeasons()
        extras.load()
        Task { await fillFromCard() }
    }

    /// Opened from Continue Watching the item is only a title and a poster.
    private func fillFromCard() async {
        let s = state.series
        if s.overview != nil, s.year != nil, s.backdropPath != nil || s.backdropHdPath != nil { return }
        guard let contentId = s.contentId, let versions = try? await api.variants(of: contentId),
              let full = versions.first(where: { $0.id == contentId }) ?? versions.first else { return }
        change { state in
            var filled = state.series.filled(from: full)
            // Its requests keep the category it was opened with.
            filled.categoryId = state.series.categoryId
            filled.logoPath = filled.logoPath ?? full.logoPath
            filled.catalogId = filled.catalogId ?? full.catalogId
            state.series = filled
        }
    }

    private var currentSeason: String? { (state.continueRow ?? endedRow)?.meta.seasonId }

    private func loadProgress() async {
        let rows = try? await api.progress(fresh: true)
        let row = rows.flatMap { SeriesProgress.continueRow($0, series: id) }
        if rows != nil { endedRow = row.flatMap { ShowProgress.isEnded($0) ? $0 : nil } }
        change { state in
            // Where the viewer is comes with the lookup.
            state.isProgressKnown = endedRow == nil
            guard let rows else { return }
            state.continueRow = endedRow == nil ? row : nil
            state.nextNotice = nil
            state.fractions = SeriesProgress.fractions(rows)
            state.findContinueEpisode()
        }
        lookUpNext()
    }

    /// `endedRow` and its season is on screen: finds what comes next, and goes on to its season.
    private func lookUpNext() {
        guard let row = endedRow, !isLookingUp, !state.isLoadingEpisodes, state.episodes.hasLoaded else { return }
        isLookingUp = true
        let season = state.seasonId
        let loaded = SeasonIds.matches(season, wanted: row.meta.seasonId) ? state.episodes.items : []
        Task {
            let next = await reporter.lookUpNext(series: id, loaded: loaded)
            isLookingUp = false
            if next != .unknown { endedRow = nil }
            change { state in
                state.isProgressKnown = true
                switch next {
                case .next(let found):
                    state.nextNotice = nil
                    state.continueRow = found
                    state.findContinueEpisode()
                case .finished: state.nextNotice = Copy.Continue.allWatched
                case .unknown: state.nextNotice = Copy.Continue.nextNotFound
                }
            }
            guard case .next(let found) = next, !hasPickedSeason, state.seasonId == season,
                  let wanted = SeasonIds.find(found.meta.seasonId, in: state.seasons)?.id, wanted != season else { return }
            show(season: wanted)
        }
    }

    func loadSeasons() {
        change {
            $0.isLoadingSeasons = true
            $0.seasonsError = nil
        }
        Task {
            do {
                let seasons = EpisodeInfo.sorted(seasons: try await api.seasons(of: id, category: category))
                change {
                    $0.isLoadingSeasons = false
                    $0.seasons = seasons
                }
                let wanted = SeasonIds.find(currentSeason, in: seasons) ?? seasons.first
                if let wanted { show(season: wanted.id) }
            } catch {
                let message = error.asApiError.panelMessage
                change {
                    $0.isLoadingSeasons = false
                    $0.seasonsError = message
                }
            }
        }
    }

    func pick(season: String) {
        playsAtOnce = false
        hasPickedSeason = true
        if season != state.seasonId { show(season: season) }
    }

    private func show(season: String) {
        generation += 1
        change {
            $0.seasonId = season
            $0.episodes = PagedItems()
            $0.isLoadingEpisodes = false
            $0.episodesError = nil
            $0.continueEpisode = nil
        }
        loadEpisodes()
    }

    /// The whole season at once, up to a limit: portals list the newest first, and only all of it
    /// can be put in order. After an error it goes on where it stopped.
    func loadEpisodes() {
        guard let season = state.seasonId, !state.isLoadingEpisodes, !state.episodes.isAtEnd else { return }
        let current = generation
        change {
            $0.isLoadingEpisodes = true
            $0.episodesError = nil
        }
        Task {
            do {
                repeat {
                    let page = try await api.episodes(of: id, season: season, page: state.episodes.nextPage, category: category)
                    guard current == generation else { return }
                    change {
                        $0.episodes.append(page, sort: { EpisodeInfo.sorted(episodes: $0) })
                        $0.findContinueEpisode()
                    }
                } while !state.episodes.isAtEnd && state.episodes.nextPage <= SeriesProgress.maxEpisodePages
                change { $0.isLoadingEpisodes = false }
                lookUpNext()
            } catch {
                guard current == generation else { return }
                let message = error.asApiError.panelMessage
                change {
                    $0.isLoadingEpisodes = false
                    $0.episodesError = message
                }
            }
        }
    }

    /// nil while it is not known yet: focus would settle in the wrong place and stay there.
    var focusPlace: FocusPlace? {
        let episodes = state.episodes.items
        if let last = lastFocusedEpisode, episodes.contains(where: { $0.id == last }) { return .episode(last) }
        if state.seasonsError != nil { return .retry }
        guard state.isProgressKnown else { return nil }
        if let id = state.continueEpisode?.id { return .episode(id) }
        if state.isLoadingEpisodes || !(state.episodes.hasLoaded || state.episodesError != nil) { return nil }
        if state.continueRow != nil { return .resume }
        if let first = episodes.first { return .episode(first.id) }
        return state.episodesError == nil ? nil : .retry
    }

    // MARK: Playing

    /// movie-link's `series` needs the season's number.
    private static func numbered(_ episode: MediaItem, in season: MediaItem?) -> MediaItem {
        guard episode.seriesNumber == nil, let season else { return episode }
        var numbered = episode
        numbered.seriesNumber = EpisodeInfo.realSeasonNumber(of: season)
        return numbered
    }

    private func open(_ episode: MediaItem, file: MediaItem, seasonId: String, siblings: [MediaItem], resumeMs: Int64?) {
        let season = SeasonIds.find(seasonId, in: state.seasons)
        let index = state.seasons.firstIndex { $0.id == season?.id }
        let session = PlaybackSession.Episode(
            series: state.series, seasonId: seasonId, episode: Self.numbered(episode, in: season), file: file,
            siblings: siblings.map { Self.numbered($0, in: season) }, category: category,
            seasonNumber: index.map { EpisodeInfo.seasonNumber(of: state.seasons[$0], at: $0) }
        )
        onPlay?(.episode(session), resumeMs)
    }

    private func beginStarting() {
        change {
            $0.isStarting = true
            $0.playError = nil
        }
    }

    func play(_ episode: MediaItem) {
        playsAtOnce = false
        guard let seasonId = state.seasonId, !state.isStarting else { return }
        lastFocusedEpisode = episode.id
        let siblings = state.episodes.items
        beginStarting()
        Task {
            do {
                let file = try await api.episodeFile(series: id, season: seasonId, episode: episode.id)
                change { $0.isStarting = false }
                open(episode, file: file.id.isEmpty ? episode : file, seasonId: seasonId, siblings: siblings, resumeMs: nil)
            } catch {
                let message = error.asApiError.panelMessage
                change {
                    $0.isStarting = false
                    $0.playError = message
                }
            }
        }
    }

    /// The episode of `continueRow`: from its place, the next one from the start. Looked up are only the
    /// season's episodes when another season is open, and the file of one not started.
    func resume() {
        playsAtOnce = false
        guard let row = state.continueRow, !state.isStarting else { return }
        let meta = row.meta
        let own = meta.seasonId.flatMap { $0.isEmpty ? nil : $0 }
        guard let seasonId = own ?? state.seasonId else { return }
        beginStarting()
        Task {
            var episodes = state.episodes.items
            if !SeasonIds.matches(state.seasonId, wanted: seasonId) || !state.episodes.hasLoaded {
                let page = try? await api.episodes(of: id, season: seasonId, page: 1, category: category)
                episodes = EpisodeInfo.sorted(episodes: page?.data ?? [])
            }
            let match = SeriesProgress.episode(for: meta, in: episodes)
            let known = [meta.playbackFileId, meta.id, match?.id, row.mediaId == id ? nil : row.mediaId]
            guard let fileId = known.compactMap({ $0 }).first(where: { !$0.isEmpty }) else {
                change {
                    $0.isStarting = false
                    $0.playError = Copy.Player.noEpisode
                }
                return
            }
            let isNotStarted = ShowProgress.isNotStarted(row)
            var file = MediaItem(id: fileId)
            if isNotStarted, let found = try? await api.episodeFile(series: id, season: seasonId, episode: match?.id ?? fileId), !found.id.isEmpty {
                file = found
            }
            change { $0.isStarting = false }
            var episode = match ?? MediaItem(id: meta.episodeCardId.flatMap { $0.isEmpty ? nil : $0 } ?? fileId)
            if match == nil {
                episode.title = meta.episodeTitle
                episode.seriesNumber = meta.seriesNumber
                episode.isEpisode = true
            }
            lastFocusedEpisode = match?.id ?? lastFocusedEpisode
            // Alone when it is not in the list: "next" would be the season's first.
            // The next one may have been begun earlier: the player reads its file's own place.
            let place = isNotStarted ? nil : ProgressRules.resumeMs(of: row) ?? meta.currentTime.map { Int64($0 * 1000) }
            open(episode, file: file, seasonId: seasonId, siblings: match == nil ? [episode] : episodes, resumeMs: place)
        }
    }
}
