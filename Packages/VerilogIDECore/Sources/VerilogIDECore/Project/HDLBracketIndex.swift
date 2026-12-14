import Foundation

/// Bounded, UTF-16 indexed lexical bracket matching for the native editor.
/// This is not an HDL parser; macro expansion and inactive branches are not evaluated.
public struct HDLBracketIndex: Sendable {
    public static let maximumLength = 262_144
    public struct Edit: Equatable, Sendable {
        public let replacement: String?
        public let selection: NSRange
    }
    private let units: [UInt16]
    private let boundaries: [Bool]
    private let partners: [Int: Int]

    private static func closing(_ unit: UInt16) -> UInt16? {
        switch unit {
        case 40: return 41
        case 91: return 93
        case 123: return 125
        default: return nil
        }
    }

    public init?(_ text: String) {
        guard text.utf16.count <= Self.maximumLength else { return nil }
        let units = Array(text.utf16)
        var boundaries = Array(repeating: true, count: units.count + 1)
        var partners: [Int: Int] = [:]
        var stack: [(offset: Int, close: UInt16)] = []
        var i = 0
        while i < units.count {
            let c = units[i]
            let next = i + 1 < units.count ? units[i + 1] : 0
            let start = i
            var terminated = true
            if c == 47 && next == 47 {
                i += 2
                while i < units.count && units[i] != 10 && units[i] != 13 { i += 1 }
                // The insertion point before a newline is still in the comment.
                terminated = false
            } else if c == 47 && next == 42 {
                i += 2
                terminated = false
                while i < units.count {
                    if units[i] == 42 && i + 1 < units.count && units[i + 1] == 47 {
                        i += 2; terminated = true; break
                    }
                    i += 1
                }
            } else if c == 34 {
                i += 1
                terminated = false
                while i < units.count {
                    if units[i] == 92 && i + 1 < units.count { i += 2; continue }
                    if units[i] == 34 { i += 1; terminated = true; break }
                    i += 1
                }
            } else if c == 92 {
                // Verilog escaped identifiers end at whitespace.
                i += 1
                while i < units.count && !Self.whitespace(units[i]) { i += 1 }
                terminated = false
            } else {
                if let close = Self.closing(c) {
                    stack.append((i, close))
                } else if c == 41 || c == 93 || c == 125 {
                    if let last = stack.last, last.close == c {
                        stack.removeLast()
                        partners[last.offset] = i
                        partners[i] = last.offset
                    } else {
                        // Do not suggest matches across a mismatched nesting boundary.
                        stack.removeAll(keepingCapacity: true)
                    }
                }
                i += 1
                continue
            }
            let end = terminated ? i - 1 : i
            if start < end {
                for boundary in (start + 1)...end { boundaries[boundary] = false }
            }
        }
        self.units = units
        self.boundaries = boundaries
        self.partners = partners
    }

    private static func whitespace(_ c: UInt16) -> Bool {
        c == 32 || (9...13).contains(c)
    }

    public func matchingRanges(at selection: NSRange) -> [NSRange] {
        guard selection.length == 0, selection.location >= 0,
              selection.location <= units.count else { return [] }
        let caret = selection.location
        for offset in [caret - 1, caret] {
            if let partner = partners[offset] {
                return [min(offset, partner), max(offset, partner)].map { NSRange(location: $0, length: 1) }
            }
        }
        return []
    }

    /// Only explicit single-character keyboard input is eligible.
    /// Nil means use the editor's ordinary insertion behavior.
    public func edit(for character: String, selection: NSRange) -> Edit? {
        guard character.utf16.count == 1, let c = character.utf16.first,
              selection.location >= 0, selection.location <= units.count,
              selection.length >= 0, selection.length <= units.count - selection.location else { return nil }
        let start = selection.location
        let end = start + selection.length
        guard boundaries[start], boundaries[end] else { return nil }
        if let close = Self.closing(c) {
            if selection.length == 0 && start < units.count {
                let next = units[start]
                // Avoid inserting a closing delimiter before an identifier.
                guard Self.whitespace(next) || [41, 93, 125, 44, 59].contains(next) else { return nil }
            }
            let content = String(decoding: units[start..<end], as: UTF16.self)
            return Edit(replacement: character + content + String(decoding: [close], as: UTF16.self),
                        selection: NSRange(location: start + 1, length: selection.length))
        }
        if selection.length == 0, start < units.count, units[start] == c,
           let partner = partners[start], partner < start {
            return Edit(replacement: nil, selection: NSRange(location: start + 1, length: 0))
        }
        return nil
    }
}
