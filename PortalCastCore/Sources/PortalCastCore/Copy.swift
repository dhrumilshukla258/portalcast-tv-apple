import Foundation

/// The words the app shows, each defined once and the same as on Android TV.
public enum Copy {
    public static let loading = "Loading…"
    public static let retry = "Retry"
    public static let back = "Back"
    public static let cancel = "Cancel"
    public static let seeAll = "See all"
    public static let untitled = "Untitled"
    public static let play = "Play"
    public static let pressBackAgain = "Press Back again to exit"
    public static let iptvOffline = "IPTV is offline · your library still plays"

    public enum Errors {
        public static let noServer = "No server configured. Enter the server address first."
        public static let network = "Can't reach the server. Check the address, the network, and that the server is running."
        public static let rateLimited = "Too many attempts. Wait 5 minutes and try again."
        public static let coldCache = "The server library hasn't synced yet. Ask the admin to refresh it."
        public static let coldCachePanel = "Your server's library hasn't been synced yet. Ask the admin to refresh it."
        public static let coldCacheHome = "Your server's library hasn't been synced yet."
        public static let unknown = "Something went wrong"
        /// Android shows its parser's own words here.
        public static let unreadable = "The server's answer could not be read."
    }

    public enum Server {
        public static let title = "Connect to your server"
        public static let subtitle = "Enter the address of your PortalCast server. The port is needed unless it runs behind https."
        public static let label = "Server address"
        public static let hint = "192.168.1.10:3000 or https://iptv.example.com"
        public static let connect = "Connect"
        public static let connecting = "Connecting…"
        public static let empty = "Enter the server address."

        /// Why `input` did not work (Android: ui/auth/ServerUrlViewModel.kt messageFor).
        public static func message(for error: ApiError, input: String) -> String {
            switch error {
            case .noServer:
                return "\"\(input)\" is not a valid address. Use host:port (192.168.1.10:3000) or a full URL (https://iptv.example.com)."
            case .network(let reason):
                let why = reason.nonBlank.map { "\n(\($0))" } ?? ""
                return "Can't reach \(input). Check the address and that the server is running." + why
            default:
                return error.userMessage
            }
        }
    }

    public enum Pair {
        public static let title = "Pair this TV"
        public static let subtitle = "On your phone or computer, scan the code or open the link, sign in, and confirm the code shown here."
        public static let generating = "Generating code…"
        public static let yourCode = "Your code"
        public static let waiting = "Waiting for approval…"
        public static let expired = "This code has expired."
        public static let authorized = "Approved. Signing in…"
        public static let newCode = "Generate new code"
        public static let usePassword = "Use email and password instead"
        public static let changeServer = "Change server"
        public static func server(_ address: String) -> String { "Server: \(address)" }
    }

    public enum Password {
        public static let title = "Sign in with email"
        public static let subtitle = "Use the account you created on the PortalCast web app."
        public static let email = "Email"
        public static let emailHint = "you@example.com"
        public static let password = "Password"
        public static let signIn = "Sign in"
        public static let signingIn = "Signing in…"
        public static let signedIn = "Signed in"
        public static let useCode = "Use the QR code instead"
        public static let empty = "Enter your email and password."
        /// Under "Wrong email or password".
        public static let noPassword = "No password? Sign in with the code and your phone."

        /// Android: ui/auth/LoginViewModel.kt messageFor.
        public static func message(for error: ApiError) -> String {
            switch error {
            case .unauthorized: return "Wrong email or password"
            case .forbidden(let message): return message.nonBlank ?? "Your account can't sign in right now."
            case .rateLimited: return "Too many attempts, wait 5 minutes"
            default: return error.userMessage
            }
        }
    }

    public enum Home {
        public static let filters = "Filters"
        public static let continueWatching = "Continue Watching"
        public static let whatsNew = "What's new"
        public static let recommended = "Recommended for you"
        public static let cast = "Cast"
        public static let castNoneYet = "No cast to show yet."
        public static func castMessage(for error: ApiError) -> String {
            if case .http(let status, _, _) = error, status == 404 {
                return "This server has no Cast page yet. Update the PortalCast server to get it."
            }
            return error.userMessage
        }
        public static let opening = "Opening…"
        /// Pressed on the Top Shelf, and the catalog has it no longer.
        public static let titleGone = "This title is no longer there."
        public static let clearFilters = "Clear filters"
        public static let noMatch = "Nothing matches these filters."
        public static func availableVersions(_ count: Int) -> String { "Available in \(count) versions. Pick one:" }
        public static let nothingYet = "Nothing to discover yet. Discover needs TMDB enrichment on the server; ask the admin to run it."
        public static func becauseYouWatched(_ title: String) -> String { "Because you watched \(title)" }
        public static func couldNotOpen(_ title: String, _ why: String) -> String { "Couldn't open \"\(title)\": \(why)" }
    }

    /// The provider's categories and My library.
    public enum Catalog {
        public static let library = "My library"
        public static let libraryDetail = "Files on your NAS"
        public static let provider = "IPTV categories"
        public static let providerDetail = "Your provider's own categories"
        public static let empty = "Nothing in this category yet."
    }

    public enum Search {
        public static let field = "Search"
        public static let hint = "Movies, series, actors, channels…"
        public static let start = "Search every category at once. Press OK on the field to type."
        public static let recent = "Recent searches"
        public static let searching = "Searching…"
    }

    /// Going on with a show whose last episode was finished.
    public enum Continue {
        public static let allWatched = "You've watched every episode."
        public static let nextNotFound = "Couldn't find the next episode. Try again later."
    }

    public enum Live {
        public static func favouritesNotSaved(_ why: String) -> String { "Couldn't update favourites: \(why)" }
        public static let noFavourites = "No favourites yet. Hold OK on a channel to add it."
        public static let noRecent = "Channels you watch will show up here."
        public static let noChannels = "No channels in this group."
        public static let pickChannel = "Pick a channel to see what's on."
        public static let noGuide = "No guide information for this channel."
        /// The remote has no Menu key for favourites as Android's has.
        public static let keys = "Press OK to watch · Hold OK: favourite"
    }

    public enum Title {
        public static let addToList = "+ My List"
        public static let inList = "✓ In My List"
        public static let listFailed = "Couldn't update My List"
        public static let castAndCrew = "Cast & crew"
        public static let moreLikeThis = "More Like This"
        public static let moreAboutShow = "OK: more about the show"
        public static let noSeasons = "No seasons found."
        public static let noEpisodes = "No episodes found for this season."
        public static let continueWatching = "▶ Continue watching"
        public static let watched = "Watched"
        public static let moreAboutFilm = "OK: more about the film"
        public static let readHint = "Up / Down to scroll · Back to close"
    }

    public enum Player {
        public static let problem = "Playback problem"
        public static let reauthorizing = "Re-authorizing stream…"
        public static let reopening = "The channel stopped. Trying again…"
        public static let keepsStopping = "This channel keeps stopping. Try again later."
        public static let tryingAgain = "Trying again…"
        public static let tryAgain = "Try again"
        public static let buffering = "Buffering…"
        public static let paused = "Paused"
        public static let rateLimited = "Server is rate limiting, retrying…"
        /// The same once it gave up.
        public static let tooManyRequests = "The server is getting too many requests. Try again in a minute."
        public static let switching = "Switching…"
        public static let subtitles = "Subtitles"
        public static let subtitlesOnline = "Subtitles · online"
        public static let audio = "Audio"
        public static let nextEpisode = "Next episode"
        public static let pause = "Pause"
        public static let networkError = "Network error while streaming"
        public static let unreadable = "The stream could not be parsed"
        public static let failed = "Playback failed"
        /// Apple's player opens fewer formats than Android's; `container`: "mkv", when it is known.
        public static func unsupported(_ container: String?) -> String {
            "This Apple TV app can't play this file format yet" + (container.map { " (\($0.uppercased()))." } ?? ".")
        }
        public static let noFile = "This movie has no playable file."
        public static let noEpisode = "Couldn't find the episode to resume."
        public static let playFromStart = "Play from start"
        public static let starting = "Starting…"
    }
}
