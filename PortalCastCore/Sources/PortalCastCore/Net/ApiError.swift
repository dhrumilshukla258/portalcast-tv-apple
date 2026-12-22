import Foundation

/// Why a call to the server failed (Android: data/net/ApiError.kt).
public enum ApiError: Error, Equatable, Sendable {
    /// No server chosen, or its address cannot be read.
    case noServer
    /// The server was not reached; `reason` is the system's own words.
    case network(reason: String)
    /// 401 after the token was refreshed, or on a sign-in route.
    case unauthorized(String)
    case forbidden(String)
    /// The server has no library yet: a redirect or a 403 on one of the four list routes.
    case coldCache
    case rateLimited
    /// `code` is the server's own word for it, such as "provider_unavailable".
    case http(status: Int, message: String, code: String?)
    /// An answer without what it should hold.
    case malformed(String)

    /// The IPTV provider behind the server does not answer; trying again shortly can help.
    public var isProviderUnavailable: Bool {
        if case .http(_, _, let code) = self { return code == "provider_unavailable" }
        return false
    }

    private static let listRoutes: Set<String> = [
        "/api/v2/groups", "/api/v2/channels", "/api/v2/movie-groups", "/api/v2/series-groups",
    ]

    static func from(_ response: HTTPResponse, path: String) -> ApiError {
        let body = try? JSONDecoder().decode(JSONValue.self, from: response.body)
        let message = body?["error"]?.text ?? ""
        let isList = listRoutes.contains(path)
        switch response.status {
        case 301, 302, 303, 307, 308:
            return isList ? .coldCache : .http(status: response.status, message: message, code: nil)
        case 401: return .unauthorized(message.nonBlank ?? "Unauthorized")
        case 403: return isList ? .coldCache : .forbidden(message)
        case 429: return .rateLimited
        default: return .http(status: response.status, message: message, code: body?["code"]?.text)
        }
    }

    /// What a screen says about it (Android: ui/components/ErrorText.kt userMessage).
    public var userMessage: String {
        switch self {
        case .noServer: return Copy.Errors.noServer
        case .network: return Copy.Errors.network
        case .rateLimited: return Copy.Errors.rateLimited
        case .coldCache: return Copy.Errors.coldCache
        case .http(let status, let message, _): return message.nonBlank ?? "Server error (\(status))"
        case .unauthorized(let message), .forbidden(let message), .malformed(let message):
            return message.nonBlank ?? Copy.Errors.unknown
        }
    }

    /// The same for a whole page or list (Android: ui/components/Panels.kt panelMessage).
    public var panelMessage: String { self == .coldCache ? Copy.Errors.coldCachePanel : userMessage }
}

extension Error {
    /// Any failure as an `ApiError`.
    public var asApiError: ApiError {
        (self as? ApiError) ?? .http(status: 0, message: localizedDescription, code: nil)
    }
}
