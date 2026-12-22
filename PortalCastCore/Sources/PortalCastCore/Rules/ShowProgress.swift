import Foundation

/// How a show's progress rows are read; the same rule in every app (Android:
/// data/repo/ShowProgress.kt, web: src/utils/showProgress.ts; cases: finished-episode.json).
///
/// - The file row (`mediaId` = the played file's id) says how far that episode is. Finished, it
///   stays `completed`.
/// - The show row (`mediaId` = the series' id) says where the viewer is in the show: the episode
///   playing, or once that is finished the next unwatched one at 0 s ("not started"), or
///   `completed` when there is none. While the next one could not be looked up it stays at the
///   finished episode (`meta.ended`). It alone decides the show's card.
/// - `meta.playbackFileId` is the file, or for an episode not started its own id: its file is
///   looked up when it plays. `meta.episodeCardId` is always the episode's own id.
/// - A file with the series' own id shares the show row: `meta.alsoWatched` keeps its mark there.
public enum ShowProgress {
    public struct EpisodeState: Equatable, Sendable {
        public var isWatched: Bool
        /// How far an episode in progress is, 0...100.
        public var percent: Double?
    }

    private static func rawId(_ id: String?) -> String { (id ?? "").trimmed.removingPrefix("series_") }

    /// A record with what the rule asks of it, worked out once.
    private struct Row {
        let index: Int
        let record: ProgressRecord
        let id: String
        let own: String
        let isSeries: Bool
        /// The server's copy for another version of the show.
        let isMirrored: Bool
        /// The server's "watched" mark for a whole show.
        let isMarked: Bool
        let title: String
        let position: Double
        /// When it was last written: the server's clock, the same for every app; else the app's.
        let at: Int64
        /// The file, or the episode not started, it is about.
        let pointed: String
        let itemId: String
        let episodeIds: [String]
        let isNotStarted: Bool
        let isEnded: Bool
        let alsoWatched: [String]
        /// Web apps before this rule finished an episode by writing "play the next one" into the
        /// finished file's own row, and one under the next episode's id: `itemId` is the finished
        /// one, `playbackFileId` the next.
        let isHandOver: Bool
        let catalogId: String
        /// The show's own row, not one of its episodes'.
        let isShowRow: Bool
        /// Every id it gives its show; never empty.
        let showIds: [String]

        var meta: ProgressMeta { record.meta }
        var isCompleted: Bool { record.completed }

        init(_ record: ProgressRecord, index: Int = 0) {
            let m = record.meta
            self.index = index
            self.record = record
            id = record.mediaId.trimmed
            own = ShowProgress.rawId(id)
            isSeries = m.type == "series" || m.isSeries == 1
            isMirrored = m.mirrorOf?.nonBlank != nil
            isMarked = m.markedWatched == true
            title = (m.title ?? "").trimmed.lowercased()
            position = record.progress != 0 ? record.progress : m.currentTime ?? 0
            at = record.updatedAt.flatMap(ServerTime.ms).flatMap { $0 > 0 ? $0 : nil } ?? m.timestamp ?? 0
            pointed = ([m.playbackFileId, m.itemId, m.id].lazy.compactMap { $0?.nonBlank }.first ?? "").trimmed
            itemId = (m.itemId ?? "").trimmed
            episodeIds = [pointed, (m.episodeCardId ?? "").trimmed].filter { !$0.isEmpty }
            isNotStarted = !record.completed && position <= ProgressRules.resumeAboveSeconds
            isEnded = !record.completed && m.ended == true
            alsoWatched = (m.alsoWatched ?? []).filter { !$0.isBlank }
            isHandOver = isSeries && isNotStarted && m.playbackFileId?.nonBlank != nil && !itemId.isEmpty && pointed != itemId
            let catalog = (m.catalogId ?? "").trimmed
            catalogId = catalog.hasPrefix("series_") ? catalog : ""
            let named = ShowProgress.rawId(m.mediaId)
            isShowRow = isSeries && (isMirrored || isMarked || m.mediaId?.nonBlank == nil || named == own || catalogId == "series_" + own)
            var ids: [String] = []
            let raw = ShowProgress.rawId(catalogId)
            if !raw.isEmpty { ids.append(raw) }
            if !named.isEmpty, raw.isEmpty || named == own { ids.append(named) }
            if isMirrored || ids.isEmpty { ids.append(own) }
            showIds = ids
        }

        static func all(_ records: [ProgressRecord]) -> [Row] { records.enumerated().map { Row($1, index: $0) } }
    }

    /// At the same moment unfinished before finished, own before mirrored, then as listed.
    private static func newestFirst(_ rows: [Row]) -> [Row] {
        func order(_ r: Row) -> (Int64, Int, Int, Int) { (-r.at, r.isCompleted ? 1 : 0, r.isMirrored ? 1 : 0, r.index) }
        return rows.sorted { order($0) < order($1) }
    }

    /// Which show each row belongs to.
    private struct Shows {
        private var parent: [String: String] = [:]
        private var titles: [String: Set<String>] = [:]
        private var titlesOf: [String: Set<String>] = [:]
        private var episodes: [String: Set<String>] = [:]
        /// The shows' own rows, newest first.
        private(set) var showRows: [String: [Row]] = [:]
        private(set) var catalogIds: [String: String] = [:]
        /// `isKnown`: another row of that show exists.
        private(set) var handOvers: [(row: Row, key: String, isKnown: Bool)] = []

        init(_ rows: [Row]) {
            let series = rows.filter { $0.isSeries && !$0.isHandOver }
            for r in series {
                for id in r.showIds {
                    let (root, other) = (find(r.showIds[0]), find(id))
                    if other != root { parent[other] = root }
                }
            }
            var known: Set<String> = []
            for r in ShowProgress.newestFirst(series) {
                let key = key(of: r)
                known.insert(key)
                learn(title: r.title, of: key)
                for id in r.episodeIds { Self.learn(&episodes, id, key) }
                if !r.catalogId.isEmpty, catalogIds[key] == nil { catalogIds[key] = r.catalogId }
                if r.isShowRow { showRows[key, default: []].append(r) } else { Self.learn(&episodes, r.id, key) }
            }
            for r in ShowProgress.newestFirst(rows.filter { $0.isHandOver && !$0.isMirrored }) {
                let key = show(ofHandOver: r)
                learn(title: r.title, of: key)
                Self.learn(&episodes, r.itemId, key)
                Self.learn(&episodes, r.pointed, key)
                handOvers.append((r, key, known.contains(key)))
            }
        }

        func find(_ id: String) -> String {
            var at = id
            while let up = parent[at] { at = up }
            return at
        }

        func key(of row: Row) -> String { find(row.showIds[0]) }

        private mutating func learn(title: String, of key: String) {
            Self.learn(&titles, title, key)
            Self.learn(&titlesOf, key, title)
        }

        private static func learn(_ map: inout [String: Set<String>], _ value: String, _ key: String) {
            if !value.isEmpty, !key.isEmpty { map[value, default: []].insert(key) }
        }

        /// A hand-over row does not name its show: it is the one that played the same file, else the
        /// one with the same title; never a guess between two.
        private func show(ofHandOver r: Row) -> String {
            if !r.catalogId.isEmpty { return find(ShowProgress.rawId(r.catalogId)) }
            let titled = titles[r.title] ?? []
            for id in [r.itemId, r.pointed] {
                guard let keys = episodes[id], keys.count == 1, let key = keys.first else { continue }
                if titled.contains(key) || (titlesOf[key] ?? []).isEmpty { return key }
            }
            if titled.count == 1, let key = titled.first { return key }
            return "title:" + (r.title.isEmpty ? r.id : r.title)
        }
    }

    // MARK: One row

    /// The file, or the episode not started, a row is about.
    public static func pointedId(_ record: ProgressRecord) -> String { Row(record).pointed }

    /// The row's episode is chosen but not begun.
    public static func isNotStarted(_ record: ProgressRecord) -> Bool { Row(record).isNotStarted }

    /// The show row is at a finished episode: the next one is still to be looked up.
    public static func isEnded(_ record: ProgressRecord) -> Bool { Row(record).isEnded }

    // MARK: Reading

    /// The rows as the rule writes them, whichever app wrote them: an older web app's hand-over rows
    /// become the finished episode's completed row and a show row at the next episode. Everything
    /// that reads progress reads these; nothing is written back.
    public static func currentRows(_ records: [ProgressRecord]) -> [ProgressRecord] {
        let rows = Row.all(records)
        guard rows.contains(where: \.isHandOver) else { return records }
        let shows = Shows(rows)
        var replaced: [Int: ProgressRecord] = [:]
        var added: [ProgressRecord] = []
        var done: Set<String> = []
        for h in shows.handOvers {
            let m = h.row.meta
            let own = shows.showRows[h.key] ?? []
            let plain = own.filter { !$0.isMarked }
            let (next, finished, file) = (h.row.pointed, h.row.itemId, h.row.id)
            let named = rawId((plain.first { !$0.isMirrored } ?? plain.first)?.id)
            let showId = named.isEmpty ? h.key : named
            let catalogId = h.isKnown ? shows.catalogIds[h.key] ?? "series_" + showId : nil
            // The finished file's own row; the next one's too when it was watched before (`watched`
            // is the server's).
            if file == finished || m.watched == true {
                var meta = ProgressMeta()
                meta.id = file
                meta.itemId = file
                meta.playbackFileId = file
                meta.mediaId = showId
                meta.catalogId = catalogId
                meta.type = "series"
                meta.isSeries = 1
                meta.title = m.title
                meta.name = m.name
                meta.seasonId = m.seasonId
                meta.categoryId = m.categoryId
                meta.timestamp = m.timestamp
                // Kept by the server: the finished file's episode.
                meta.episodeCardId = file == finished ? m.episodeCardId : nil
                var record = h.row.record
                record.completed = true
                record.meta = meta
                added.append(record)
            }
            guard done.insert(h.key).inserted else { continue }
            // Only the show's newest says where the viewer is. The show's own row was completed for
            // the same episode right before it; else the show went on since, or was removed.
            guard plain.contains(where: { $0.isCompleted && $0.pointed == finished }), let newest = own.first, newest.at <= h.row.at else { continue }
            var pointer = m
            pointer.id = next
            pointer.itemId = next
            pointer.playbackFileId = next
            pointer.episodeCardId = next
            pointer.mediaId = showId
            pointer.catalogId = catalogId
            pointer.currentTime = 0
            for r in plain {
                var record = h.row.record
                record.mediaId = r.record.mediaId
                record.progress = 0
                record.meta = pointer
                record.meta.mirrorOf = r.meta.mirrorOf
                replaced[r.index] = record
            }
        }
        return rows.filter { !$0.isHandOver }.map { replaced[$0.index] ?? $0.record } + added
    }

    /// The unfinished show row of each show the viewer is in the middle of.
    private static func openShows(_ shows: Shows) -> [String: Row] {
        shows.showRows.compactMapValues { own in own.first.flatMap { $0.isCompleted ? nil : $0 } }
    }

    /// Continue Watching: one row per show and per movie, newest activity first. Takes `currentRows`.
    public static func continueRows(_ records: [ProgressRecord]) -> [ProgressRecord] {
        let rows = Row.all(records)
        let open = Set(openShows(Shows(rows)).values.map(\.index))
        let done = Set(rows.filter { $0.isCompleted && !$0.isSeries }.map(\.id))
        var seen: Set<String> = []
        return newestFirst(rows).filter { r in
            if r.isSeries { return open.contains(r.index) }
            if r.isCompleted || r.meta.type == "tv" { return false }
            guard let id = [r.meta.id, r.meta.itemId, r.meta.mediaId, r.id].lazy.compactMap({ $0?.nonBlank }).first else { return false }
            return !done.contains(id) && seen.insert(id).inserted
        }.map(\.record)
    }

    /// Where the viewer is in this show: its row while there is an episode to go on with.
    public static func continueRow(_ records: [ProgressRecord], series: String) -> ProgressRecord? {
        if series.isBlank { return nil }
        let shows = Shows(Row.all(records))
        return openShows(shows)[shows.find(rawId(series))]?.record
    }

    /// Watched marks and progress, by episode id and by file id. Once finished stays watched.
    public static func episodeStates(_ records: [ProgressRecord]) -> [String: EpisodeState] {
        var out: [String: EpisodeState] = [:]
        for r in newestFirst(Row.all(records)).reversed() {
            let m = r.meta
            if r.isMarked || (!r.isSeries && !(m.type ?? "").isEmpty) || r.isHandOver { continue }
            for id in r.alsoWatched { out[id] = EpisodeState(isWatched: true) }
            // A show marked watched before its next episode was begun says nothing about that one.
            if r.isShowRow, r.isCompleted, r.position <= ProgressRules.resumeAboveSeconds { continue }
            let length = m.duration ?? 0
            let percent: Double?
            if let p = m.progressPercent, p > 0 {
                percent = Double(p)
            } else {
                percent = length > 0 && r.position > 0 ? r.position / length * 100 : nil
            }
            let isFinished = r.isCompleted || r.isEnded
            for id in Set(r.isShowRow ? r.episodeIds : r.episodeIds + [r.id]) {
                // On the show's row the server's `watched` is about the show, not this episode.
                let isWatched = isFinished || (!r.isShowRow && m.watched == true) || out[id]?.isWatched == true
                out[id] = EpisodeState(isWatched: isWatched, percent: isFinished ? nil : percent)
            }
        }
        return out
    }

    /// Where an episode's file starts, in seconds: what its own row says. 0 is the start.
    public static func savedPosition(_ records: [ProgressRecord], file: String) -> Double {
        guard let row = records.first(where: { $0.mediaId == file }).map({ Row($0) }) else { return 0 }
        let isOther = row.isSeries && row.pointed != file
        return isOther || row.isCompleted || row.isEnded || row.position <= ProgressRules.resumeAboveSeconds ? 0 : row.position
    }

    // MARK: Writing

    /// `after` with the marks of the row it replaces, as the server keeps them.
    static func keepingMarks(of before: ProgressRecord, in after: ProgressRecord) -> ProgressRecord {
        let (old, new) = (Row(before), Row(after))
        let hasMark = !new.isShowRow && (old.isCompleted || old.meta.watched == true)
        var kept = after
        if hasMark, !new.isCompleted { kept.meta.watched = true }
        // The episode the mark belongs to, when the newer row is about the same file and does not say.
        if hasMark, new.meta.episodeCardId?.nonBlank == nil, new.itemId == old.itemId, let card = old.meta.episodeCardId {
            kept.meta.episodeCardId = card
        }
        let also = distinct(old.alsoWatched + new.alsoWatched)
        if !also.isEmpty { kept.meta.alsoWatched = also }
        return kept
    }

    /// What to send for a row this device could not store at `at` (server time): the row itself, or,
    /// when another device wrote a newer one since, that one with this one's marks; nil when it has
    /// them.
    static func keptRow(_ kept: ProgressRecord, at: Int64, stored: [ProgressRecord]) -> ProgressRecord? {
        guard let now = stored.lazy.map({ Row($0) }).first(where: { $0.record.mediaId == kept.mediaId && !$0.isMirrored }), now.at > at else {
            return kept
        }
        let merged = keepingMarks(of: kept, in: now.record.asSent)
        let marks = Row(merged)
        let isSame = marks.meta.watched == now.meta.watched && marks.meta.episodeCardId == now.meta.episodeCardId
            && marks.alsoWatched.count == now.alsoWatched.count
        return isSame ? nil : merged
    }

    /// `meta.alsoWatched` of the show's stored row, which every write of it carries on.
    static func alsoWatched(_ records: [ProgressRecord], series: String) -> [String] {
        guard let row = records.first(where: { $0.mediaId == series }).map({ Row($0) }), row.isSeries else { return [] }
        return row.alsoWatched
    }

    static func distinct(_ ids: [String]) -> [String] {
        var seen: Set<String> = []
        return ids.filter { seen.insert($0).inserted }
    }

    // MARK: Removing a card

    public struct Removal: Equatable, Sendable {
        /// Rows to delete, in this order: the show's own first, for without one no other makes a card.
        public var remove: [String] = []
        /// Rows to write back finished: they hold a watched mark.
        public var write: [ProgressRecord] = []
    }

    /// What to do with the stored rows when the viewer removes a Continue Watching card.
    public static func removal(of card: String, from stored: [ProgressRecord]) -> Removal {
        guard let shown = continueRows(currentRows(stored)).first(where: { $0.mediaId == card }).map({ Row($0) }) else { return Removal() }
        let rows = Row.all(stored)
        guard shown.isSeries else {
            // A movie's rows only: a series can have the same id.
            let target = shown.meta.id?.nonBlank ?? card
            return Removal(remove: rows.filter { r in
                !r.isSeries && (r.id == card || [r.id, r.meta.id, r.meta.itemId, r.meta.mediaId].contains(target))
            }.map(\.record.mediaId))
        }
        let shows = Shows(rows)
        let key = shows.key(of: shown)
        let isHandedOver = shows.handOvers.contains { $0.key == key }
        let isInProgress = !shown.isNotStarted && !shown.isEnded
        var own: [String] = []
        var files: [String] = []
        var write: [ProgressRecord] = []
        for r in rows where r.isSeries && !r.isHandOver && !r.isMarked && shows.key(of: r) == key {
            var record = r.record.asSent
            if r.isShowRow {
                if r.isCompleted, !isHandedOver { continue }
                if r.alsoWatched.isEmpty {
                    own.append(r.record.mediaId)
                } else {
                    record.progress = 0
                    record.completed = true
                    record.meta.currentTime = 0
                    record.meta.ended = nil
                    write.append(record)
                }
            } else if isInProgress, !r.isCompleted, r.id == shown.pointed || r.pointed == shown.pointed {
                if r.meta.watched != true {
                    files.append(r.record.mediaId)
                } else {
                    if let length = r.meta.duration, length > 0 { record.progress = length }
                    record.completed = true
                    record.meta.watched = nil
                    write.append(record)
                }
            }
        }
        return Removal(remove: own + files, write: write)
    }
}

extension ProgressRecord {
    /// Without what only the server adds.
    var asSent: ProgressRecord {
        var record = self
        record.updatedAt = nil
        record.backdropPath = nil
        return record
    }
}
