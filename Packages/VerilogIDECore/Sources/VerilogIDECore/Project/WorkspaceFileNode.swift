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

    /// Legacy bounded complete snapshot for non-explorer callers.
    public static func load(_ url: URL, depth: Int = 0) -> WorkspaceFileNode {
        loadTree(url, depth: depth, expanded: nil, showHidden: false, root: true)
    }

    /// The explorer reads the root and expanded directories only. A nil
    /// children array on a directory means it has not been enumerated.
    public static func loadVisible(_ url: URL, expandedDirectories: Set<URL>, showHidden: Bool) -> WorkspaceFileNode {
        let paths = Set(expandedDirectories.map { $0.standardizedFileURL.path })
        return loadTree(url, depth: 0, expanded: paths, showHidden: showHidden, root: true)
    }

    private static func loadTree(_ url: URL, depth: Int, expanded: Set<String>?, showHidden: Bool, root: Bool) -> WorkspaceFileNode {
        let fm = FileManager.default
        let properties: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let values = try? url.resourceValues(forKeys: properties)
        // An explicitly opened root may be a link. Never descend through
        // symbolic links encountered as children, even when they target
        // another directory inside the workspace.
        if !root && values?.isSymbolicLink == true {
            return WorkspaceFileNode(url: url, isDirectory: false, children: nil)
        }
        var rootIsDirectory: ObjCBool = false
        let isDir = root
            ? fm.fileExists(atPath: url.path, isDirectory: &rootIsDirectory) && rootIsDirectory.boolValue
            : values?.isDirectory == true
        guard isDir else { return WorkspaceFileNode(url: url, isDirectory: false, children: nil) }
        if let expanded {
            guard depth < 256, root || expanded.contains(url.standardizedFileURL.path) else {
                return WorkspaceFileNode(url: url, isDirectory: true, children: nil)
            }
        } else if depth >= 8 {
            return WorkspaceFileNode(url: url, isDirectory: true, children: [])
        }
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        let items = (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(properties), options: options)) ?? []
        let nodes = items.compactMap { item -> WorkspaceFileNode? in
            let itemValues = try? item.resourceValues(forKeys: properties)
            if itemValues?.isDirectory == true && ignoredDirectoryNames.contains(item.lastPathComponent) { return nil }
            return loadTree(item, depth: depth + 1, expanded: expanded, showHidden: showHidden, root: false)
        }.sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.name < $1.name : order == .orderedAscending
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
