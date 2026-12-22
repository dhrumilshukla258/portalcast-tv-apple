import Foundation

/// Where a picture is loaded from (Android: util/ImageUrl.kt, util/ImageSizes.kt).
public enum ImageAddress {
    public static let cardPoster = "w342"
    public static let wideCard = "w780"
    public static let hero = "w1280"

    /// An address as it is; the provider's own path through the server's image relay.
    public static func resolved(_ path: String?, server: String?) -> String? {
        guard let p = path?.trimmed, !p.isEmpty else { return nil }
        if p.hasPrefix("http://") || p.hasPrefix("https://") { return p }
        guard let server else { return nil }
        return server + "/api/images" + (p.hasPrefix("/") ? p : "/" + p)
    }

    /// A stream address of the server, given without its origin.
    static func stream(_ cmd: String, server: String) -> String {
        if cmd.hasPrefix("http://") || cmd.hasPrefix("https://") { return cmd }
        return server + (cmd.hasPrefix("/") ? cmd : "/" + cmd)
    }

    private static let tmdbSize = Pattern(#"(/api/images/tmdb/|image\.tmdb\.org/t/p/)(w\d+|original)/"#)

    /// The same picture no wider than `size` ("w342"); never a larger one. The library's own art
    /// is asked for at that width.
    public static func downsized(_ url: String?, to size: String) -> String? {
        guard let url else { return nil }
        guard let want = Int(size.dropFirst()) else { return url }
        if url.contains("/api/images/local?"), !url.contains("&w=") { return "\(url)&w=\(want)" }
        guard let match = tmdbSize.first(in: url), let current = match.groups[2], let range = match.groupRanges[2] else {
            return url
        }
        let have = current == "original" ? Int.max : Int(current.dropFirst()) ?? 0
        return have <= want ? url : url.replacingCharacters(in: range, with: size)
    }
}
