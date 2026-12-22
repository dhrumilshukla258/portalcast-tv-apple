import Foundation

/// When a position is saved, resumed and counted as watched (Android:
/// playback/DefaultProgressReporter.kt, ui/components/ProgressRows.kt, DefaultUserRepository.kt).
public enum ProgressRules {
    public static let saveEveryMs: Int64 = 30_000
    /// Moved less than this since the last save: nothing new to tell.
    public static let minMoveMs: Int64 = 5_000
    public static let watchedShare = 0.9
    public static let resumeAboveSeconds = 2.0

    public static func isSavable(positionMs: Int64, durationMs: Int64) -> Bool {
        durationMs > 0 && Double(positionMs) > resumeAboveSeconds * 1000 && !isWatched(positionMs: positionMs, durationMs: durationMs)
    }

    public static func isWatched(positionMs: Int64, durationMs: Int64) -> Bool {
        durationMs > 0 && Double(positionMs) / Double(durationMs) >= watchedShare
    }

    /// Where to go on, nil from the start.
    public static func resumeMs(of row: ProgressRecord?) -> Int64? {
        guard let row, !row.completed, row.progress > resumeAboveSeconds else { return nil }
        return Int64(row.progress * 1000)
    }

    /// A movie's row: under its id, else one under its file's id that names it as its title.
    public static func movieRow(in rows: [ProgressRecord], movie id: String) -> ProgressRecord? {
        if id.isBlank { return nil }
        let title = "movie_" + id.removingPrefix("movie_")
        return rows.first { $0.mediaId == id } ?? rows.first { $0.meta.catalogId == title }
    }
}

/// A series' own row and its episodes' (Android: ui/series/SeriesProgress.kt).
public enum SeriesProgress {
    /// Episodes a season is loaded up to, in pages of 14.
    public static let maxEpisodePages = 15

    /// How far each episode is, by its id and its file's: 1 for a finished one, also while it is watched
    /// again.
    public static func fractions(_ rows: [ProgressRecord]) -> [String: Double] {
        ShowProgress.episodeStates(rows).compactMapValues { state in
            state.isWatched ? 1 : state.percent.map { min(max($0 / 100, 0), 1) }
        }
    }

    /// The show's row while there is an episode to go on with.
    public static func continueRow(_ rows: [ProgressRecord], series: String) -> ProgressRecord? {
        ShowProgress.continueRow(rows, series: series)
    }

    /// By the episode's id, then its file's, then by title.
    public static func episode(for meta: ProgressMeta, in episodes: [MediaItem]) -> MediaItem? {
        if let card = meta.episodeCardId, let match = episodes.first(where: { $0.id == card }) { return match }
        let ids = [meta.id, meta.itemId, meta.playbackFileId].compactMap { $0?.nonBlank }
        if let match = episodes.first(where: { ids.contains($0.id) }) { return match }
        guard let title = meta.episodeTitle?.trimmed.nonBlank else { return nil }
        return episodes.first { $0.displayTitle.trimmed.equalsIgnoringCase(title) }
    }

    /// "Resume S1E3 · 12:34". `season` and `number`: the picked season and the number read from
    /// the name, as a portal's `series_number` can be the episode.
    public static func resumeLabel(
        meta: ProgressMeta?, episode: MediaItem?, resumeMs: Int64?, season: Int? = nil, number: Int? = nil
    ) -> String {
        let code = Formatting.episodeCode(
            season: season ?? episode?.seriesNumber ?? meta?.seriesNumber, episode: number ?? episode?.episodeNum
        )
        let title = meta?.episodeTitle?.trimmed.nonBlank
        let what = code ?? (title == meta?.title ? nil : title)
        let start = ["Resume", what].compactMap { $0 }.joined(separator: " ")
        guard let resumeMs, resumeMs > 0 else { return start }
        return "\(start) · \(Formatting.clock(ms: resumeMs))"
    }
}
