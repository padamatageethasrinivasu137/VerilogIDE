import Foundation

/// Literal UTF-16 search with bounded results. Never replace a truncated set.
public struct EditorSearch: Sendable {
    public let ranges: [NSRange]
    public let truncated: Bool
    public init(_ text: String, query: String, caseSensitive: Bool = false, wholeWord: Bool = false, limit: Int = 10_000) {
        let source = text as NSString
        guard !query.isEmpty, limit > 0 else { ranges = []; truncated = false; return }
        var results: [NSRange] = []
        var offset = 0
        var overflow = false
        func identifier(_ c: UInt16) -> Bool {
            (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c) || c == 95 || c == 36 || c >= 128
        }
        while offset < source.length {
            let found = source.range(of: query, options: caseSensitive ? [.literal] : [.literal, .caseInsensitive], range: NSRange(location: offset, length: source.length - offset))
            guard found.location != NSNotFound, found.length > 0 else { break }
            offset = NSMaxRange(found)
            if wholeWord && ((found.location > 0 && identifier(source.character(at: found.location - 1))) || (offset < source.length && identifier(source.character(at: offset)))) { continue }
            if results.count == limit { overflow = true; break }
            results.append(found)
        }
        ranges = results; truncated = overflow
    }
    public func next(from selection: NSRange, backwards: Bool = false) -> Int? {
        guard !ranges.isEmpty else { return nil }
        if let exact = ranges.firstIndex(of: selection) {
            return (exact + (backwards ? ranges.count - 1 : 1)) % ranges.count
        }
        if backwards { return ranges.lastIndex { NSMaxRange($0) <= selection.location } ?? ranges.count - 1 }
        return ranges.firstIndex { $0.location >= NSMaxRange(selection) } ?? 0
    }
    /// Caller constructs and applies one native undoable edit using the same source snapshot.
    public static func replacingAll(_ text: String, query: String, replacement: String, caseSensitive: Bool = false, wholeWord: Bool = false, maximumUTF16: Int = 16 * 1024 * 1024) -> String? {
        let search = Self(text, query: query, caseSensitive: caseSensitive, wholeWord: wholeWord)
        guard !search.truncated, !search.ranges.isEmpty else { return nil }
        var length = text.utf16.count
        for range in search.ranges {
            length -= range.length
            guard replacement.utf16.count <= maximumUTF16 - length else { return nil }
            length += replacement.utf16.count
        }
        let updated = NSMutableString(string: text)
        for range in search.ranges.reversed() { updated.replaceCharacters(in: range, with: replacement) }
        return updated as String
    }
}
