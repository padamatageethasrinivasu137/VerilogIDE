import Foundation

/// A bounded, deterministic search of source documents, including open edits.
/// Use NSString line ranges so CRLF and bare CR map to the same lines as TextKit.
public enum ProjectSearch {
    public struct Hit: Identifiable, Sendable {
        public let id = UUID()
        public let url: URL
        public let line: Int
        public let text: String
        /// UTF-16 match relative to the beginning of the line.
        public let match: NSRange?
        public init(url: URL, line: Int, text: String, match: NSRange? = nil) {
            self.match = match
            self.url = url
            self.line = line
            self.text = text
        }
    }
    public struct Result: Sendable {
        public var hits: [Hit] = []
        public var truncated = false
        public var skipped = 0
    }

    public static func find(_ query: String, in root: URL, buffers: [URL: String] = [:],
                            caseSensitive: Bool = false, wholeWord: Bool = false,
                            limit: Int = 500) -> Result {
        var result = Result()
        guard !query.isEmpty, limit > 0 else { return result }
        var candidates = [String: URL]()
        var edits = [String: String]()
        for (url, text) in buffers where DocumentSafety.contains(root, url) {
            let path = url.resolvingSymlinksInPath().path
            candidates[path] = url
            edits[path] = text
        }
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        let ignored: Set<String> = ["build", ".build", ".git", "node_modules", "DerivedData", "simulation"]
        if let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                                                      options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in files {
                if Task.isCancelled { return Result() }
                if candidates.count >= 20_000 { result.truncated = true; break }
                guard let attributes = try? url.resourceValues(forKeys: keys),
                      attributes.isSymbolicLink != true else { continue }
                if attributes.isDirectory == true {
                    if ignored.contains(url.lastPathComponent) { files.skipDescendants() }
                    continue
                }
                guard attributes.isRegularFile == true, !["vcd", "vvp", "fst"].contains(url.pathExtension.lowercased()) else { continue }
                guard (attributes.fileSize ?? Int.max) <= 2_000_000 else { result.skipped += 1; continue }
                let path = url.resolvingSymlinksInPath().path
                if candidates[path] == nil { candidates[path] = url }
            }
        }
        for path in candidates.keys.sorted() {
            if Task.isCancelled { return Result() }
            guard let file = candidates[path], let text = edits[path] ?? (try? DocumentSafety.read(file).text) else {
                result.skipped += 1
                continue
            }
            let source = text as NSString
            var location = 0
            var line = 1
            while location < source.length {
                if Task.isCancelled { return Result() }
                var end = 0, contentEnd = 0
                source.getLineStart(nil, end: &end, contentsEnd: &contentEnd, for: .init(location: location, length: 0))
                guard end > location else { break }
                let row = source.substring(with: NSRange(location: location, length: contentEnd - location))
                let search = EditorSearch(row, query: query, caseSensitive: caseSensitive, wholeWord: wholeWord, limit: 1)
                if let match = search.ranges.first {
                    guard result.hits.count < limit else { result.truncated = true; return result }
                    let string = row as NSString
                    let start = max(0, match.location - 120)
                    let excerpt = string.substring(with: NSRange(location: start, length: min(400, string.length - start)))
                    result.hits.append(.init(url: file, line: line, text: excerpt.trimmingCharacters(in: .whitespaces), match: match))
                }
                location = end
                line += 1
            }
        }
        return result
    }
}
