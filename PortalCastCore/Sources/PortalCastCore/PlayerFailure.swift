import Foundation

/// Why a stream does not play, in terms the player acts on and the viewer reads.
public struct PlayerFailure: Error, Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// An HTTP answer that is no stream; `status` says which.
        case refused
        case network
        /// The container or a codec in it is none this device's player opens.
        case unsupported
        /// What came is no stream at all.
        case unreadable
        case other
    }

    public var kind: Kind
    public var status: Int?
    /// The system's own words, as a last resort on screen. They can hold an address: never logged.
    public var detail: String
    /// The system's domain and number for it, for the log.
    public var source = ""

    public init(kind: Kind, status: Int? = nil, detail: String = "") {
        self.kind = kind
        self.status = status
        self.detail = detail
    }

    private static let http = Pattern(#"\bHTTP (\d{3})\b"#)
    /// Core Media's numbers for an HTTP answer; Apple does not document them.
    private static let coreMedia = [-12660: 403, -12937: 401, -12938: 404]

    /// From what AVFoundation reports: the error, and the last line of the item's error log, which
    /// alone names the HTTP answer.
    public static func read(domain: String, code: Int, text: String, logStatus: Int? = nil, logComment: String? = nil) -> PlayerFailure {
        var failure = meaning(domain: domain, code: code, text: text, logStatus: logStatus, logComment: logComment)
        failure.source = "\(domain) \(code)"
        return failure
    }

    private static func meaning(domain: String, code: Int, text: String, logStatus: Int?, logComment: String?) -> PlayerFailure {
        let inComment = logComment.flatMap { http.first(in: $0)?.groups[1] }.flatMap { Int($0) }
        let numbers = [logStatus, code].compactMap { $0 }
        let status = inComment ?? logStatus.flatMap { (400...599).contains($0) ? $0 : nil }
            ?? numbers.lazy.compactMap { coreMedia[$0] }.first
        if let status { return PlayerFailure(kind: .refused, status: status, detail: text) }
        switch (domain, code) {
        case ("NSURLErrorDomain", _): return PlayerFailure(kind: .network, detail: text)
        // AVError: file format not recognized, decoder not found, incompatible asset.
        case ("AVFoundationErrorDomain", -11828), ("AVFoundationErrorDomain", -11833), ("AVFoundationErrorDomain", -11848):
            return PlayerFailure(kind: .unsupported, detail: text)
        // AVError: file failed to parse, failed to parse; decode failed, undecodable media data.
        case ("AVFoundationErrorDomain", -11829), ("AVFoundationErrorDomain", -11853),
             ("AVFoundationErrorDomain", -11821), ("AVFoundationErrorDomain", -11855):
            return PlayerFailure(kind: .unreadable, detail: text)
        default: return PlayerFailure(kind: .other, detail: text)
        }
    }

    /// What the error panel says (Android: ui/player/PlayerViewModel.kt messageFor).
    public func message(isLive: Bool, container: String? = nil) -> String {
        if let status, let text = PlayerRules.message(status: status, isLive: isLive) { return text }
        switch kind {
        case .network: return Copy.Player.networkError
        case .unsupported: return Copy.Player.unsupported(container)
        case .unreadable: return Copy.Player.unreadable
        case .refused, .other: return detail.nonBlank ?? Copy.Player.failed
        }
    }
}
