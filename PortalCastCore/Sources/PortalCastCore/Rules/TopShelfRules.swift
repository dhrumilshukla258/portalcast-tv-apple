import Foundation
import PortalCastShelf

/// Continue Watching on the Top Shelf. Android has no counterpart.
public enum TopShelfRules {
    public static let limit = 10

    /// Home's cards in Home's order, without the titles the viewer does not want to see. `records`: as
    /// `PortalApi.progress` gives them.
    public static func shelf(from records: [ProgressRecord], hidden: Set<String>, owner: String, server: String?) -> TopShelf {
        let titles = entries(in: records).compactMap { entry -> TopShelf.Title? in
            guard let address = address(of: entry), !hidden.contains(address.catalogId),
                  !hidden.contains(entry.target.contentId ?? "") else { return nil }
            let wide = ImageAddress.downsized(ImageAddress.resolved(entry.widePath, server: server), to: ImageAddress.wideCard)
            let poster = ImageAddress.downsized(ImageAddress.resolved(entry.target.screenshotUri, server: server), to: ImageAddress.wideCard)
            return TopShelf.Title(address: address, name: entry.title, picture: wide ?? poster, progress: Double(entry.progressPercent) / 100)
        }
        return TopShelf(owner: owner, heading: Copy.Home.continueWatching, titles: Array(titles.prefix(limit)))
    }

    /// The card an address names, while it is in Continue Watching.
    static func entry(for address: TitleAddress, in records: [ProgressRecord]) -> ContinueEntry? {
        entries(in: records).first { $0.isSeries == (address.kind == .series) && $0.target.rawId == address.id }
    }

    private static func entries(in records: [ProgressRecord]) -> [ContinueEntry] {
        HomeRules.continueEntries(from: ShowProgress.continueRows(records), type: nil)
    }

    private static func address(of entry: ContinueEntry) -> TitleAddress? {
        TitleAddress(kind: entry.isSeries ? .series : .movie, id: entry.target.rawId)
    }
}

extension PortalApi {
    /// The title an address names: as Continue Watching has it, else out of the catalog.
    public func title(at address: TitleAddress) async throws -> MediaItem {
        if let entry = TopShelfRules.entry(for: address, in: try await progress()) { return entry.target }
        let versions = try await variants(of: address.catalogId)
        guard let card = versions.first(where: { $0.id == address.catalogId }) ?? versions.first else {
            throw ApiError.malformed(Copy.Home.titleGone)
        }
        return try await open(card)
    }
}

/// Writes the shelf's file, for the viewer signed in now and for nobody else. The answers say whether the shelf is
/// another one now.
public actor TopShelfKeeper {
    private let file: TopShelfFile
    private var owner: String?

    public init(file: TopShelfFile) { self.file = file }

    /// Who is signed in; nil: nobody. What is there of somebody else goes: the mark first, which alone hides it.
    public func viewer(_ owner: String?) -> Bool {
        self.owner = owner
        let before = file.read()
        file.setViewer(to: owner)
        if let old = file.stored(), old.owner != owner { file.write(nil) }
        return file.read() != before
    }

    /// One for a viewer who left meanwhile is not written, nor the same again.
    public func keep(_ shelf: TopShelf) -> Bool {
        guard shelf.owner == owner else { return false }
        let before = file.read()
        guard before != shelf else { return false }
        file.setViewer(to: owner)
        file.write(shelf.titles.isEmpty ? nil : shelf)
        return file.read() != before
    }
}
