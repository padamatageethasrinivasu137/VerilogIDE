import Foundation

/// UTF-16 line offsets match NSTextView and diagnostic navigation. CRLF is one
/// line break, lone CR is supported, and a trailing newline creates an empty line.
public struct EditorLineMap: Sendable {
    public let starts: [Int]
    public let length: Int
    public init(_ text: String) {
        let units = Array(text.utf16)
        var lines = [0]
        var i = 0
        while i < units.count {
            if units[i] == 13 {
                i += 1
                if i < units.count && units[i] == 10 { i += 1 }
                lines.append(i)
            } else if units[i] == 10 {
                i += 1; lines.append(i)
            } else { i += 1 }
        }
        starts = lines; length = units.count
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
