import PortalCastShelf
import TVServices

/// The Top Shelf: what the app wrote last (App/TopShelfUpdater.swift). It asks no server; tvOS loads the pictures. With
/// nothing to show tvOS shows the app's own picture.
final class ContentProvider: TVTopShelfContentProvider {
    override func loadTopShelfContent(completionHandler: @escaping ((any TVTopShelfContent)?) -> Void) {
        completionHandler(Self.content())
    }

    private static func content() -> (any TVTopShelfContent)? {
        guard let shelf = TopShelfFile.shared()?.read(), !shelf.titles.isEmpty else { return nil }
        let section = TVTopShelfItemCollection(items: shelf.titles.map(item))
        section.title = shelf.heading
        return TVTopShelfSectionedContent(sections: [section])
    }

    private static func item(_ title: TopShelf.Title) -> TVTopShelfSectionedItem {
        let item = TVTopShelfSectionedItem(identifier: title.address.catalogId)
        item.title = title.name
        item.imageShape = .hdtv
        item.playbackProgress = title.progress
        let picture = title.picture.flatMap(URL.init(string:))
        item.setImageURL(picture, for: .screenScale1x)
        item.setImageURL(picture, for: .screenScale2x)
        item.displayAction = title.address.url.map { TVTopShelfAction(url: $0) }
        item.playAction = title.address.playing?.url.map { TVTopShelfAction(url: $0) }
        return item
    }
}
