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

    /// 0...1 for a card's bar.
    public static func fraction(of row: ProgressRecord) -> Double? {
        if row.completed { return 1 }
        if let p = row.meta.progressPercent, p > 0 { return min(Double(p) / 100, 1) }
        guard let d = row.meta.duration, d > 0 else { return nil }
        return min(max(row.progress / d, 0), 1)
    }

    /// A movie's row: under its id, else one under its file's id that names it as its title.
    public static func movieRow(in rows: [ProgressRecord], movie id: String) -> ProgressRecord? {
        if id.isBlank { return nil }
        let title = "movie_" + id.removingPrefix("movie_")
        return rows.first { $0.mediaId == id } ?? rows.first { $0.meta.catalogId == title }
    }

    /// Unfinished and not Live TV, newest first, one per title.
    public static func continueWatching(_ rows: [ProgressRecord]) -> [ProgressRecord] {
        let done = Set(rows.filter(\.completed).map(\.mediaId))
        var seen: Set<String> = []
        return rows.enumerated().filter { !$1.completed && $1.meta.type != "tv" }
            .sorted { ($1.element.meta.timestamp ?? 0, $0.offset) < ($0.element.meta.timestamp ?? 0, $1.offset) }
            .map { $0.element }
            .filter { row in
                let ids = [row.meta.id, row.meta.itemId, row.meta.mediaId, row.mediaId]
                guard let id = ids.lazy.compactMap({ $0?.nonBlank }).first else { return false }
                return !done.contains(id) && seen.insert(id).inserted
            }
    }
}

/// A series' own row and its episodes' (Android: ui/series/SeriesProgress.kt).
public enum SeriesProgress {
    /// Episodes a season is loaded up to, in pages of 14.
    public static let maxEpisodePages = 15

    /// How far each episode is, by its id and its file's.
    public static func fractions(_ rows: [ProgressRecord], series: String) -> [String: Double] {
        var out: [String: Double] = [:]
        for row in rows {
            guard let f = ProgressRules.fraction(of: row) else { continue }
            if row.mediaId != series { out[row.mediaId] = f }
            guard row.meta.type == "series", row.meta.mediaId == series else { continue }
            for id in [row.meta.id, row.meta.itemId].compactMap({ $0?.nonBlank }) where out[id] == nil { out[id] = f }
        }
        return out
    }

    /// The unfinished row saved under the series itself.
    public static func continueRow(_ rows: [ProgressRecord], series: String) -> ProgressRecord? {
        guard !series.isBlank, let row = rows.first(where: { $0.mediaId == series }), !row.completed else { return nil }
        return row
    }

    /// By id, then by title.
    public static func episode(for meta: ProgressMeta, in episodes: [MediaItem]) -> MediaItem? {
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

    private static let digits = Pattern(#"(\d+)"#)

    /// What movie-link gets as `series` when the episode has none of its own.
    public static func linkSeason(of season: MediaItem?, at index: Int) -> Int {
        if let n = season?.number, n > 0 { return n }
        if let n = season.flatMap({ digits.first(in: $0.displayTitle)?.groups[1] }).flatMap({ Int($0) }) { return n }
        return index + 1
    }
}
