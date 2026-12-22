import Foundation

/// Reads the server's tokens; it does not verify them, the server does that.
public enum Jwt {
    /// `exp` in unix seconds, nil when it cannot be read.
    public static func expiry(of token: String) -> Int64? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, let data = base64Url(String(parts[1])),
              let payload = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .int(let exp)? = payload["exp"] else { return nil }
        return exp
    }

    public static func expires(_ token: String, within seconds: Int64, now: Int64) -> Bool {
        guard let exp = expiry(of: token) else { return false }
        return exp - now <= seconds
    }

    static func base64Url(_ text: String) -> Data? {
        var t = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.hasSuffix("=") { t.removeLast() }
        t += String(repeating: "=", count: (4 - t.count % 4) % 4)
        return Data(base64Encoded: t)
    }
}
