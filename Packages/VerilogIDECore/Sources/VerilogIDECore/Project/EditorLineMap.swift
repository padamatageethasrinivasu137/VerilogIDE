import Foundation

/// UTF-16 line offsets match NSTextView and diagnostic navigation. CRLF is one
/// line break, lone CR is supported, and a trailing newline creates an empty line.
public struct EditorLineMap: Sendable {
    public let starts: [Int]
    public let length: Int
    public init(_ text: String) {
        // Stream UTF-16 units rather than allocating a second full buffer.
        var lines = [0]
        var offset = 0
        var previousCR = false
        for unit in text.utf16 {
            offset += 1
            if unit == 13 {
                lines.append(offset)
            } else if unit == 10 {
                if previousCR { lines[lines.count - 1] = offset }
                else { lines.append(offset) }
            }
            previousCR = unit == 13
        }
        starts = lines; length = offset
    }
    public func position(at offset: Int) -> (line: Int, column: Int) {
        let target = max(0, min(length, offset))
        var low = 0, high = starts.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if starts[middle] <= target { low = middle } else { high = middle - 1 }
        }
        return (low + 1, target - starts[low] + 1)
    }
    public func range(forLine line: Int) -> NSRange {
        let i = max(0, min(starts.count - 1, line <= 0 ? 0 : line - 1))
        let end = i + 1 < starts.count ? starts[i + 1] : length
        return NSRange(location: starts[i], length: end - starts[i])
    }
}

/// Bound full-document lexical coloring on the UI thread. Plain editing,
/// line numbers, search and native undo remain available above this size.
public enum EditorRenderingBudget {
    public static let maximumSyntaxUTF16 = 262_144
    public static func allowsSyntaxHighlighting(utf16Length: Int) -> Bool {
        utf16Length >= 0 && utf16Length <= maximumSyntaxUTF16
    }
}
