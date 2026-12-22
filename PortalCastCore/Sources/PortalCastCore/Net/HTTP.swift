import Foundation

public struct HTTPRequest: Equatable, Sendable {
    public var method: String
    public var url: String
    public var headers: [String: String]
    public var body: Data?

    public init(method: String = "GET", url: String, headers: [String: String] = [:], body: Data? = nil) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
    }
}

public struct HTTPResponse: Sendable {
    public var status: Int
    /// Names in lower case.
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
        self.body = body
    }
}

/// Sends one request. It must not follow redirects: a 302 on a list route is how the server says
/// its library is not there yet. A failure to reach the server is thrown as `ApiError.network`.
public protocol HTTPTransport: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

public typealias Query = [(name: String, value: String?)]

public enum WebAddress {
    // `*` stays readable: it is the "all" category.
    private static let plain = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~*".utf8)

    /// `text` as one path part or query value.
    public static func escaped(_ text: String) -> String {
        text.utf8.map { plain.contains($0) ? String(UnicodeScalar($0)) : hex($0) }.joined()
    }

    private static func hex(_ byte: UInt8) -> String {
        let digits = String(byte, radix: 16, uppercase: true)
        return "%" + (digits.count == 1 ? "0" + digits : digits)
    }

    /// `?a=1&b=2` without the nil ones; empty when there is none.
    static func query(_ items: Query) -> String {
        let parts = items.compactMap { item in item.value.map { "\(escaped(item.name))=\(escaped($0))" } }
        return parts.isEmpty ? "" : "?" + parts.joined(separator: "&")
    }

    /// The server's origin from what the viewer typed, without a slash at the end; nil when it is
    /// no address. No scheme means http (Android: DynamicBaseUrlInterceptor.kt normalize).
    public static func server(from input: String) -> String? {
        var text = input.trimmed
        while text.hasSuffix("/") { text.removeLast() }
        if text.isEmpty { return nil }
        if !text.hasPrefix("http://") && !text.hasPrefix("https://") { text = "http://" + text }
        guard var parts = URLComponents(string: text), let scheme = parts.scheme, let host = parts.encodedHost,
              !host.isEmpty, !host.contains("%"), !host.contains(where: \.isWhitespace) else { return nil }
        if let port = parts.port, !(1...65535).contains(port) { return nil }
        parts.encodedHost = host.lowercased()
        parts.query = nil
        parts.fragment = nil
        if (scheme == "http" && parts.port == 80) || (scheme == "https" && parts.port == 443) { parts.port = nil }
        return parts.string
    }
}
