import Foundation

extension String {
    var isBlank: Bool { allSatisfy(\.isWhitespace) }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    /// Itself, or nil when there is nothing to read in it.
    var nonBlank: String? { isBlank ? nil : self }

    func removingPrefix(_ prefix: String) -> String {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : self
    }

    func equalsIgnoringCase(_ other: String) -> Bool { lowercased() == other.lowercased() }

    /// The number the text is, spaces around it allowed.
    var asDouble: Double? {
        guard let d = Double(trimmed), d.isFinite else { return nil }
        return d
    }
}

/// A regular expression, compiled once. The patterns are the Android app's own, so both apps
/// read a name the same way.
struct Pattern: @unchecked Sendable {
    // NSRegularExpression is immutable and safe to share between threads.
    private let regex: NSRegularExpression

    struct Match {
        let range: Range<String.Index>
        /// Group 0 is the whole match; a group that took no part is nil.
        let groups: [String?]
        let groupRanges: [Range<String.Index>?]
    }

    init(_ pattern: String, ignoreCase: Bool = false) {
        do {
            regex = try NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : [])
        } catch {
            preconditionFailure("Bad pattern: \(pattern)")
        }
    }

    func matches(in text: String) -> [Match] {
        regex.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text)).compactMap { result in
            guard let range = Range(result.range, in: text) else { return nil }
            let ranges = (0..<result.numberOfRanges).map { Range(result.range(at: $0), in: text) }
            return Match(range: range, groups: ranges.map { r in r.map { String(text[$0]) } }, groupRanges: ranges)
        }
    }

    func first(in text: String) -> Match? { matches(in: text).first }

    func isFound(in text: String) -> Bool { first(in: text) != nil }

    func replacingAll(in text: String, with replacement: String) -> String {
        replacingAll(in: text) { _ in replacement }
    }

    func replacingAll(in text: String, _ replacement: (Match) -> String) -> String {
        var out = ""
        var at = text.startIndex
        for m in matches(in: text) {
            out += text[at..<m.range.lowerBound]
            out += replacement(m)
            at = m.range.upperBound
        }
        out += text[at...]
        return out
    }

    func replacingFirst(in text: String, with replacement: String) -> String {
        guard let m = first(in: text) else { return text }
        return text.replacingCharacters(in: m.range, with: replacement)
    }
}
