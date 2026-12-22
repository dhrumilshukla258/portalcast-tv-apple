import Foundation

/// The last Home a viewer saw: shown at once at the next start, while a new one loads (Android:
/// ui/discover/HomeSnapshot.kt). Genre rows are not in it, as they are only asked for when they come near.
public struct SavedHome: Codable, Equatable, Sendable {
    public var home: HomeAnswer?
    public var whatsNew: BrowsePage?
    public var watching: [ProgressRecord] = []

    public init() {}
}

/// One file per page (Home, Movies, Series). It says whose it is: nobody sees another viewer's or
/// server's. A broken one is not used. tvOS may delete them, which only makes a start slower.
public actor SavedHomes {
    private struct File: Codable {
        let owner: String
        let saved: SavedHome
    }

    private let folder: URL
    private let keeper: SessionKeeper

    public init(folder: URL, keeper: SessionKeeper) {
        self.folder = folder
        self.keeper = keeper
    }

    /// `type`: "movie", "series" or nil for Home.
    private func file(_ type: String?) -> URL { folder.appendingPathComponent("home-\(type ?? "all").json") }

    public func read(_ type: String?) async -> SavedHome? {
        guard let owner = await keeper.state.owner else { return nil }
        return stored(type, owner: owner)
    }

    private func stored(_ type: String?, owner: String) -> SavedHome? {
        guard let data = try? Data(contentsOf: file(type)), let read = try? JSONDecoder().decode(File.self, from: data),
              read.owner == owner else { return nil }
        return read.saved
    }

    /// Changes what is there. The same again is not written.
    public func change(_ type: String?, _ edit: @Sendable (inout SavedHome) -> Void) async {
        guard let owner = await keeper.state.owner else { return }
        let old = stored(type, owner: owner)
        var new = old ?? SavedHome()
        edit(&new)
        guard new != old, let data = try? JSONEncoder().encode(File(owner: owner, saved: new)) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(type), options: .atomic)
    }

    /// The viewer signed out: nothing of theirs stays.
    public func clear() { try? FileManager.default.removeItem(at: folder) }
}
