import Foundation

/// Grouping of results and the recent searches (Android: ui/search/SearchViewModel.kt).
public enum SearchRules {
    public static let minLetters = 2
    public static let maxRecent = 6
    public static let maxChannels = 60
    public static let typingPause: Duration = .milliseconds(400)

    /// One title and all its versions, in the order they came.
    public struct Group: Equatable, Sendable {
        public let key: String
        public let title: String
        public var versions: [MediaItem]

        /// The first version under the title's clean name.
        public var display: MediaItem {
            var item = versions.first ?? MediaItem()
            item.title = title
            item.name = title
            return item
        }

        /// "3 versions", else the year.
        public var label: String? { versions.count > 1 ? "\(versions.count) versions" : versions.first?.displayYear }
    }

    /// Adds a page: a later one can bring versions of a title already shown.
    public static func grouped(_ items: [MediaItem], into existing: [Group] = []) -> [Group] {
        var groups = existing
        var place = Dictionary(existing.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { a, _ in a })
        for item in items {
            let name = item.displayTitle
            let key = item.titleKey?.nonBlank ?? TitleKey.key(for: name)
            if let i = place[key] {
                if !groups[i].versions.contains(where: { $0.id == item.id }) { groups[i].versions.append(item) }
            } else {
                place[key] = groups.count
                let title = item.cleanName?.nonBlank ?? TitleKey.cleaned(name).nonBlank ?? name
                groups.append(Group(key: key, title: title, versions: [item]))
            }
        }
        return groups
    }

    /// By name, or by exactly its number.
    public static func channels(_ all: [Channel], matching query: String) -> [Channel] {
        let q = query.trimmed.lowercased()
        if q.isEmpty { return [] }
        let number = Int(q)
        return Array(all.lazy.filter { (number != nil && $0.number == number) || $0.displayName.lowercased().contains(q) }.prefix(maxChannels))
    }

    public static func recent(_ recent: [String], adding query: String) -> [String] { cleaned([query] + recent) }

    /// Newest first, without short ones, repeats and beginnings of longer ones.
    public static func cleaned(_ list: [String]) -> [String] {
        let terms = list.map(\.trimmed)
        var out: [String] = []
        for term in terms where term.count >= minLetters {
            let low = term.lowercased()
            if out.contains(where: { $0.lowercased() == low }) { continue }
            if terms.contains(where: { $0.count > term.count && $0.lowercased().hasPrefix(low) }) { continue }
            out.append(term)
        }
        return Array(out.prefix(maxRecent))
    }
}
