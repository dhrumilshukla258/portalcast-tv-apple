import Foundation

/// The last Home a viewer saw: shown at once at the next start, while a new one loads (Android:
/// ui/discover/HomeSnapshot.kt). Genre rows are not in it, as they are only asked for when they come near.
public struct SavedHome: Codable, Equatable, Sendable {
    public var home: HomeAnswer?
    public var whatsNew: BrowsePage?
    public var watching: [ProgressRecord] = []

    public init() {}
}

/// What a start shows before the server has answered: a file per page of Home, and the last Sports answer. A file says
/// whose it is: nobody sees another viewer's or server's. A broken one is not used. tvOS may delete them, which only
/// makes a start slower.
public actor SavedAnswers {
    private struct File: Codable {
        let owner: String
        let saved: SavedHome
    }

    /// An answer as the server sent it.
    private struct Body: Codable {
        let owner: String
        let body: Data
    }

    /// Larger ones are not kept.
    static let maxBytes = 4 * 1024 * 1024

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
        write(data, to: file(type))
    }

    private func write(_ data: Data, to file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    // MARK: Whole answers

    private func bodyFile(_ name: String) -> URL { folder.appendingPathComponent("\(name).json") }

    private func storedBody(_ name: String, owner: String) -> Data? {
        guard let data = try? Data(contentsOf: bodyFile(name)), let read = try? JSONDecoder().decode(Body.self, from: data),
              read.owner == owner else { return nil }
        return read.body
    }

    func body(_ name: String) async -> Data? {
        guard let owner = await keeper.state.owner else { return nil }
        return storedBody(name, owner: owner)
    }

    /// `owner`: who asked; an answer that comes after they left is not kept. The same again is not written.
    func keep(_ body: Data, as name: String, owner: String?) async {
        guard let owner, await keeper.state.owner == owner, body.count <= Self.maxBytes, storedBody(name, owner: owner) != body,
              let data = try? JSONEncoder().encode(Body(owner: owner, body: body)) else { return }
        write(data, to: bodyFile(name))
    }

    /// The viewer signed out: nothing of theirs stays.
    public func clear() { try? FileManager.default.removeItem(at: folder) }
}
