import Foundation

public struct WorkspaceFileNode: Identifiable, Equatable, Sendable {
    public let url: URL
    public let isDirectory: Bool
    public let children: [WorkspaceFileNode]?
    public var id: URL { url }
    public var name: String { url.lastPathComponent }
    public init(url: URL, isDirectory: Bool, children: [WorkspaceFileNode]?) {
        self.url = url.standardizedFileURL; self.isDirectory = isDirectory; self.children = children
    }

    private static let ignoredDirectoryNames: Set<String> = [
        "build", "DerivedData", "node_modules", ".build", ".git"
    ]

    public static func load(_ url: URL, depth: Int = 0) -> WorkspaceFileNode {
        let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        guard isDir else { return WorkspaceFileNode(url: url, isDirectory: false, children: nil) }
        guard depth < 8 else { return WorkspaceFileNode(url: url, isDirectory: true, children: []) }
        let items = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let nodes = items.compactMap { item -> WorkspaceFileNode? in
            let itemIsDirectory = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if itemIsDirectory && ignoredDirectoryNames.contains(item.lastPathComponent) { return nil }
            return load(item, depth: depth + 1)
        }.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return WorkspaceFileNode(url: url, isDirectory: true, children: nodes)
    }

    /// The outline is projected from the current immutable snapshot. A
    /// stable row ID is its path, while equality includes descendants.
    public struct VisibleRow: Identifiable, Equatable, Sendable {
        public let node: WorkspaceFileNode
        public let depth: Int
        public var id: URL { node.id }
    }

    public func visibleRows(expandedDirectories: Set<URL>) -> [VisibleRow] {
        // Compare path components by their standardized path spelling, not
        // whether Foundation chose to append a directory URL's trailing slash.
        let expanded = Set(expandedDirectories.map { $0.standardizedFileURL.path })
        var result: [VisibleRow] = []
        func append(_ node: WorkspaceFileNode, depth: Int) {
            result.append(VisibleRow(node: node, depth: depth))
            if node.isDirectory, expanded.contains(node.url.path) {
                for child in node.children ?? [] { append(child, depth: depth + 1) }
            }
        }
        for child in children ?? [] { append(child, depth: 0) }
        return result
    }
}
