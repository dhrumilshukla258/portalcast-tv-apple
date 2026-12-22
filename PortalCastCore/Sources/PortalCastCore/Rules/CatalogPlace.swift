import Foundation

/// A list of categories to browse: the provider's own, or the files of My library (Android:
/// ui/movies/CatalogViewModel.kt, ui/discover/DiscoverScreen.kt filterSources).
public struct CatalogPlace: Hashable, Sendable {
    public let shelf: PortalApi.Shelf
    public let isLibrary: Bool

    /// The category of My library's titles.
    static let library = "local"

    public init(shelf: PortalApi.Shelf, isLibrary: Bool) {
        self.shelf = shelf
        self.isLibrary = isLibrary
    }

    /// What Filters offers for a page: `type` "movie" or "series", nil both.
    public static func sources(for type: String?) -> [CatalogPlace] {
        let shelves: [PortalApi.Shelf] = type == "movie" ? [.movies] : type == "series" ? [.series] : [.movies, .series]
        return [true, false].flatMap { isLibrary in shelves.map { CatalogPlace(shelf: $0, isLibrary: isLibrary) } }
    }

    public var name: String { isLibrary ? Copy.Catalog.library : Copy.Catalog.provider }
    /// "IPTV categories · Movies".
    public var title: String { "\(name) · \((shelf == .series ? HomeTab.series : HomeTab.movies).title)" }
    public var detail: String { isLibrary ? Copy.Catalog.libraryDetail : Copy.Catalog.providerDetail }

    /// The category it begins with.
    public var firstCategory: String { isLibrary ? Self.library : ChannelGroup.allId }

    /// My library is only itself, and not among the provider's.
    public func shown(_ groups: [ChannelGroup]) -> [ChannelGroup] {
        if isLibrary {
            let own = groups.filter { $0.id == Self.library }
            return own.isEmpty ? [ChannelGroup(id: Self.library, title: Copy.Catalog.library)] : own
        }
        let others = groups.filter { $0.id != Self.library && !$0.displayTitle.trimmed.equalsIgnoringCase(Copy.Catalog.library) }
        return others.isEmpty ? [ChannelGroup(id: ChannelGroup.allId, title: "All")] : others
    }

    /// A title with what its page needs: which kind it is, and a real category where it has none.
    public func opened(_ item: MediaItem, in category: String) -> MediaItem {
        var item = item
        item.isSeries = shelf == .series
        item.type = shelf == .series ? "series" : "movie"
        if item.categoryId?.nonBlank == nil, !category.isEmpty, category != ChannelGroup.allId { item.categoryId = category }
        return item
    }
}
