import Foundation

// The server's answers mix strings and numbers for the same field and grow without notice
// (portalcast-tv-android docs/api-contract.md, 1): a model reads every field with these, so an
// unexpected value never loses the whole answer.
extension KeyedDecodingContainer {
    private func isGiven(_ key: Key) -> Bool {
        guard contains(key), let isNull = try? decodeNil(forKey: key) else { return false }
        return !isNull
    }

    /// Text that may arrive as a number or a flag.
    func text(_ key: Key) -> String? {
        guard isGiven(key) else { return nil }
        if let v = try? decode(String.self, forKey: key) { return v }
        return (try? decode(JSONValue.self, forKey: key))?.text
    }

    /// `12`, `"12"`, `12.0` or `"12.0"`; anything else that is given is 0.
    func int(_ key: Key) -> Int? {
        guard isGiven(key) else { return nil }
        guard let d = text(key)?.asDouble, abs(d) < 9e15 else { return 0 }
        return Int(d)
    }

    func double(_ key: Key) -> Double? {
        guard isGiven(key) else { return nil }
        return text(key)?.asDouble ?? 0
    }

    /// `true`, `1`, `"1"`, `"true"`, `"yes"`.
    func flag(_ key: Key) -> Bool? {
        guard isGiven(key) else { return nil }
        guard let t = text(key)?.trimmed.lowercased() else { return false }
        if t == "true" || t == "yes" { return true }
        return (t.asDouble ?? 0) != 0
    }

    /// The entries that can be read; none when the list is missing.
    func list<T: Decodable>(_ key: Key) -> [T] {
        guard isGiven(key), let read = try? decode(ReadableList<T>.self, forKey: key) else { return [] }
        return read.items
    }

    func object<T: Decodable>(_ key: Key) -> T? {
        guard isGiven(key) else { return nil }
        return try? decode(T.self, forKey: key)
    }
}

/// A list that skips the entries it cannot read.
struct ReadableList<T: Decodable>: Decodable {
    let items: [T]

    init(from decoder: any Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var out: [T] = []
        while !c.isAtEnd {
            if let v = try? c.decode(T.self) {
                out.append(v)
            } else {
                _ = try c.decode(JSONValue.self)
            }
        }
        items = out
    }
}

extension ReadableList: Sendable where T: Sendable {}
