import Foundation

/// What the Top Shelf shows, written by the app and read by its extension. There is no token in it: only the app
/// talks to the server.
public struct TopShelf: Codable, Equatable, Sendable {
    public struct Title: Codable, Equatable, Sendable {
        public var address: TitleAddress
        public var name: String
        public var picture: String?
        /// 0...1.
        public var progress: Double

        public init(address: TitleAddress, name: String, picture: String?, progress: Double) {
            self.address = address
            self.name = name
            self.picture = picture
            self.progress = progress
        }
    }

    /// Whose it is: the account and its server.
    public var owner: String
    public var heading: String
    public var titles: [Title]

    public init(owner: String, heading: String, titles: [Title]) {
        self.owner = owner
        self.heading = heading
        self.titles = titles
    }
}

/// The two files both of them know, in one folder: the shelf, and a mark that says who is signed in. The shelf is shown only
/// while the mark names its owner, so one that could not be taken away is still not shown to the next viewer.
public struct TopShelfFile: Sendable {
    let shelf: URL
    let mark: URL

    public init(folder: URL) {
        shelf = folder.appendingPathComponent("top-shelf.json")
        mark = folder.appendingPathComponent("top-shelf-viewer")
    }

    #if !os(Linux)
    /// In the container the app shares with its extension, whose name is in both their Info.plists. nil in a build without
    /// it. An Apple TV lets nothing be written there but caches, which it may delete: then the shelf shows the app's
    /// picture until the app runs again.
    public static func shared(in bundle: Bundle = .main) -> TopShelfFile? {
        guard let group = bundle.object(forInfoDictionaryKey: "AppGroup") as? String,
              let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return TopShelfFile(folder: folder.appendingPathComponent("Library/Caches"))
    }
    #endif

    /// What is to be shown; nil: nothing.
    public func read() -> TopShelf? { stored().flatMap { $0.owner == viewer() ? $0 : nil } }

    /// What is there, whoever's it is; nil also when it cannot be read.
    public func stored() -> TopShelf? {
        (try? Data(contentsOf: shelf)).flatMap { try? JSONDecoder().decode(TopShelf.self, from: $0) }
    }

    /// nil takes it away.
    public func write(_ new: TopShelf?) { Self.put(new.flatMap { try? JSONEncoder().encode($0) }, at: shelf) }

    private func viewer() -> String? { (try? Data(contentsOf: mark)).map { String(decoding: $0, as: UTF8.self) } }

    /// Who is signed in; nil: nobody.
    public func setViewer(to owner: String?) {
        if owner != viewer() { Self.put(owner.map { Data($0.utf8) }, at: mark) }
    }

    /// What cannot be deleted is emptied: that needs leave for the file only, not for its folder.
    private static func put(_ data: Data?, at url: URL) {
        let files = FileManager.default
        if let data {
            try? files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        } else if files.fileExists(atPath: url.path) {
            do { try files.removeItem(at: url) } catch { try? Data().write(to: url) }
        }
    }
}
