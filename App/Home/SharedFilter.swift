import PortalCastCore

/// The filters set last, on whichever of Home, Movies and Series: the others take them over when they
/// come on screen (Android: ui/discover/SharedFilter.kt).
@MainActor
final class SharedFilter {
    private(set) var filter: DiscoverFilter?
    /// Counts the changes.
    private(set) var version = 0

    func set(_ filter: DiscoverFilter?) {
        self.filter = filter
        version += 1
    }
}
