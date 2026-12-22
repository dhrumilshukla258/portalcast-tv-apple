import Foundation

/// One item of any catalog answer: a movie, series, season, episode, playable file or Discover
/// card. Never play `cmd`; `stream_icon` and `cover` are the provider's own addresses and are not
/// even read.
public struct MediaItem: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String = ""
    /// Discover: "movie" or "series".
    public var type: String?
    public var category: String?
    /// "movie_<id>" or "series_<id>" when known.
    public var catalogId: String?
    public var title: String?
    public var name: String?
    public var screenshotUri: String?
    public var isSeries: Bool?
    public var isEpisode: Bool?
    /// What movie-link's `series` wants. On a Stalker portal this is the episode, not the season.
    public var seriesNumber: Int?
    public var episodeNum: Int?
    public var seasonNumber: Int?
    /// Do not play. Only says that the item is a file already.
    public var cmd: String?
    public var number: Int?
    public var tvGenreId: String?
    public var categoryId: String?
    public var seriesId: String?
    public var seasonId: String?
    public var streamId: String?
    public var containerExtension: String?
    /// Minutes.
    public var runtime: Int?
    public var time: String?
    public var duration: String?
    public var description: String?
    public var plot: String?
    public var director: String?
    public var actors: String?
    public var cast: String?
    public var year: String?
    public var rating: String?
    public var ratingImdb: String?
    public var ratingMpaa: String?
    /// "1" for a title of the server's own library.
    public var isLocal: String?
    public var versionLabel: String?
    public var quality: String?
    public var tagline: String?
    public var studios: String?
    public var collection: String?
    public var writers: String?
    public var logoPath: String?
    public var ratingBest: String?
    public var ratingSource: String?
    public var rtRating: String?
    public var metascore: String?
    public var country: String?
    public var genresStr: String?
    public var backdropPath: String?
    public var backdropHdPath: String?
    public var network: String?
    public var networkLogo: String?
    public var titleKey: String?
    public var cleanName: String?
    public var trailerKey: String?
    public var variantLabel: String?

    public init(id: String = "", name: String? = nil) {
        self.id = id
        self.name = name
    }

    enum CodingKeys: String, CodingKey {
        case id, type, category, catalogId, title, name, cmd, number, runtime, time, duration, description, plot
        case director, actors, cast, year, rating, quality, tagline, studios, collection, writers, metascore
        case country, network, variantLabel
        case screenshotUri = "screenshot_uri"
        case isSeries = "is_series"
        case isEpisode = "is_episode"
        case seriesNumber = "series_number"
        case episodeNum = "episode_num"
        case seasonNumber = "season_number"
        case tvGenreId = "tv_genre_id"
        case categoryId = "category_id"
        case seriesId = "series_id"
        case seasonId = "season_id"
        case streamId = "stream_id"
        case containerExtension = "container_extension"
        case ratingImdb = "rating_imdb"
        case ratingMpaa = "rating_mpaa"
        case isLocal = "is_local"
        case versionLabel = "version_label"
        case logoPath = "logo_path"
        case ratingBest = "rating_best"
        case ratingSource = "rating_source"
        case rtRating = "rt_rating"
        case genresStr = "genres_str"
        case backdropPath = "backdrop_path"
        case backdropHdPath = "backdrop_hd_path"
        case networkLogo = "network_logo"
        case titleKey = "title_key"
        case cleanName = "clean_name"
        case trailerKey = "trailer_key"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.text(.id) ?? ""
        type = c.text(.type)
        category = c.text(.category)
        catalogId = c.text(.catalogId)
        title = c.text(.title)
        name = c.text(.name)
        screenshotUri = c.text(.screenshotUri)
        isSeries = c.flag(.isSeries)
        isEpisode = c.flag(.isEpisode)
        seriesNumber = c.int(.seriesNumber)
        episodeNum = c.int(.episodeNum)
        seasonNumber = c.int(.seasonNumber)
        cmd = c.text(.cmd)
        number = c.int(.number)
        tvGenreId = c.text(.tvGenreId)
        categoryId = c.text(.categoryId)
        seriesId = c.text(.seriesId)
        seasonId = c.text(.seasonId)
        streamId = c.text(.streamId)
        containerExtension = c.text(.containerExtension)
        runtime = c.int(.runtime)
        time = c.text(.time)
        duration = c.text(.duration)
        description = c.text(.description)
        plot = c.text(.plot)
        director = c.text(.director)
        actors = c.text(.actors)
        cast = c.text(.cast)
        year = c.text(.year)
        rating = c.text(.rating)
        ratingImdb = c.text(.ratingImdb)
        ratingMpaa = c.text(.ratingMpaa)
        isLocal = c.text(.isLocal)
        versionLabel = c.text(.versionLabel)
        quality = c.text(.quality)
        tagline = c.text(.tagline)
        studios = c.text(.studios)
        collection = c.text(.collection)
        writers = c.text(.writers)
        logoPath = c.text(.logoPath)
        ratingBest = c.text(.ratingBest)
        ratingSource = c.text(.ratingSource)
        rtRating = c.text(.rtRating)
        metascore = c.text(.metascore)
        country = c.text(.country)
        genresStr = c.text(.genresStr)
        backdropPath = c.text(.backdropPath)
        backdropHdPath = c.text(.backdropHdPath)
        network = c.text(.network)
        networkLogo = c.text(.networkLogo)
        titleKey = c.text(.titleKey)
        cleanName = c.text(.cleanName)
        trailerKey = c.text(.trailerKey)
        variantLabel = c.text(.variantLabel)
    }
}

// What an item shows (Android: data/model/Media.kt).
extension MediaItem {
    public var displayTitle: String { title?.nonBlank ?? name ?? "" }

    public var overview: String? {
        guard let t = description ?? plot, !t.isBlank, t != "-", t != "No description available" else { return nil }
        return t
    }

    public var displayYear: String? {
        guard let y = year, !y.isBlank, y != "-", y != "0" else { return nil }
        return y
    }

    public var displayGenres: String? {
        guard let g = genresStr, !g.isBlank, g != "-" else { return nil }
        return g
    }

    /// A rating as the server writes it; nil for blank, "-" and a number not above 0.
    static func ratingText(_ rating: String?) -> String? {
        guard let rating, !rating.isBlank, rating != "-" else { return nil }
        if let number = rating.asDouble, number <= 0 { return nil }
        return rating
    }

    /// The one rating a title shows, with whose it is: "★ 7.8 IMDb".
    public var displayRating: String? {
        if let r = Self.ratingText(ratingBest) { return "★ \(r)" + (ratingSource.map { " \($0)" } ?? "") }
        if let r = Self.ratingText(ratingImdb) { return "★ \(r) IMDb" }
        if let r = Self.ratingText(rating) { return "★ \(r)" }
        return nil
    }

    /// "🍅 94%  ·  Metacritic 74".
    public var criticsRating: String? {
        var parts: [String] = []
        if let rt = rtRating?.nonBlank { parts.append("🍅 \(rt)") }
        if let m = metascore, let score = Int(m), score > 0 { parts.append("Metacritic \(m)") }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }

    /// The number in a poster's rating pill; nil when it is no real rating.
    public var badgeRating: String? {
        guard let r = ratingBest?.trimmed, (r.asDouble ?? 0) > 0 else { return nil }
        return r
    }

    /// "Local", or "Local · 4K" when its best file is 4K.
    public var localBadge: String? {
        guard isLocal == "1" else { return nil }
        return quality?.contains("4K") == true ? "Local · 4K" : "Local"
    }

    /// The id without Discover's `movie_` / `series_`.
    public var rawId: String { id.removingPrefix("movie_").removingPrefix("series_") }

    public var discoverType: String? {
        if let type { return type }
        if id.hasPrefix("movie_") { return "movie" }
        if id.hasPrefix("series_") { return "series" }
        return nil
    }

    /// What movie-link gets as `category`, for the admin's "who's watching".
    public var labelCategory: String? { genresStr?.nonBlank ?? tvGenreId?.nonBlank ?? categoryId?.nonBlank }

    /// The catalog id ("movie_123") My List and the title menu use.
    public var contentId: String? {
        func isPrefixed(_ s: String) -> Bool { s.hasPrefix("movie_") || s.hasPrefix("series_") }
        if isPrefixed(id) { return id }
        if let catalogId, isPrefixed(catalogId) { return catalogId }
        if id.isBlank { return nil }
        let series = isSeries == true || discoverType == "series"
        return (series ? "series_" : "movie_") + rawId
    }

    /// The hero's picture: the regular backdrop before the HD one, else the poster.
    public var heroArtPath: String? { backdropPath?.nonBlank ?? backdropHdPath?.nonBlank ?? screenshotUri?.nonBlank }

    /// The list item with its gaps filled from the resolved file; title, id and art stay its own,
    /// as a file's name is often only "1080p" (Android: MovieDetailViewModel.kt mergedWith).
    public func filled(from file: MediaItem) -> MediaItem {
        var m = self
        m.description = description ?? file.description
        m.plot = plot ?? file.plot
        m.director = director ?? file.director
        m.actors = actors ?? file.actors
        m.cast = cast ?? file.cast
        m.year = year ?? file.year
        m.rating = rating ?? file.rating
        m.ratingImdb = ratingImdb ?? file.ratingImdb
        m.ratingBest = ratingBest ?? file.ratingBest
        m.ratingSource = ratingSource ?? file.ratingSource
        m.rtRating = rtRating ?? file.rtRating
        m.metascore = metascore ?? file.metascore
        m.genresStr = genresStr ?? file.genresStr
        m.country = country ?? file.country
        m.duration = duration ?? file.duration
        m.runtime = runtime ?? file.runtime
        m.screenshotUri = screenshotUri ?? file.screenshotUri
        m.backdropPath = backdropPath ?? file.backdropPath
        m.backdropHdPath = backdropHdPath ?? file.backdropHdPath
        m.trailerKey = trailerKey ?? file.trailerKey
        m.categoryId = categoryId ?? file.categoryId
        return m
    }

    /// A Discover card with everything its file knows laid over it, but the card's title and
    /// poster kept, and cast and director from whichever has them (Android:
    /// DefaultDiscoverRepository.kt mergeDiscoverItem).
    public func overlaid(with file: MediaItem) throws -> MediaItem {
        guard case .object(let base) = try JSONValue.of(self), case .object(var top) = try JSONValue.of(file) else {
            return self
        }
        if file.id.isEmpty { top["id"] = nil }
        var merged = try JSONValue.object(base.merging(top) { _, new in new }).decoded(as: MediaItem.self)
        if let t = displayTitle.nonBlank {
            merged.title = t
            merged.name = t
        }
        merged.screenshotUri = screenshotUri?.nonBlank ?? merged.screenshotUri
        merged.actors = file.actors?.nonBlank ?? actors
        merged.director = file.director?.nonBlank ?? director
        return merged
    }
}
