import Foundation

/// Non-overwriting file transfers; callers authorize workspace paths.
public enum WorkspaceTransfer {
    public struct Identity: Equatable, Sendable {
        public let device: UInt64
        public let inode: UInt64
    }
    public enum Failure: LocalizedError {
        case invalidItem, collision, recursiveTransfer, recoveryRequired(URL)
        public var errorDescription: String? {
            switch self {
            case .invalidItem: return "The item is missing, unsupported, or a symbolic link."
            case .collision: return "An item with that name already exists."
            case .recursiveTransfer: return "Cannot transfer a folder into itself."
            case .recoveryRequired(let url): return "Rename rollback failed. The original item is preserved at \(url.path)."
            }
        }
    }
    public static func identity(_ url: URL) throws -> Identity {
        guard url.isFileURL else { throw Failure.invalidItem }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let type = attrs[.type] as? FileAttributeType,
              type == .typeRegular || type == .typeDirectory,
              let device = attrs[.systemNumber] as? NSNumber,
              let inode = attrs[.systemFileNumber] as? NSNumber else { throw Failure.invalidItem }
        return Identity(device: device.uint64Value, inode: inode.uint64Value)
    }
    public static func topLevel(_ urls: [URL]) -> [URL] {
        var seen = Set<String>()
        let unique = urls.filter(\.isFileURL).map(\.standardizedFileURL)
            .filter { seen.insert($0.path).inserted }.sorted { $0.path < $1.path }
        return unique.filter { item in
            !unique.contains { other in
                other.path != item.path && item.path.hasPrefix(other.path == "/" ? "/" : other.path + "/")
            }
        }
    }
    private static func exists(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
            || FileManager.default.fileExists(atPath: url.path)
    }
    public static func copy(_ source: URL, into directory: URL, alwaysDuplicate: Bool = false) throws -> URL {
        let fm = FileManager.default
        _ = try identity(source)
        guard try directory.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw Failure.invalidItem }
        guard !DocumentSafety.contains(source, directory) else { throw Failure.recursiveTransfer }
        let isDirectory = try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true
        let ext = isDirectory ? "" : source.pathExtension
        let base = ext.isEmpty ? source.lastPathComponent : source.deletingPathExtension().lastPathComponent
        var destination = directory.appendingPathComponent(source.lastPathComponent)
        if alwaysDuplicate || exists(destination) {
            var n = 1
            repeat {
                destination = directory.appendingPathComponent(base + " copy" + (n == 1 ? "" : " \(n)") + (ext.isEmpty ? "" : "." + ext))
                n += 1
            } while exists(destination)
        }
        try fm.copyItem(at: source, to: destination)
        return destination.standardizedFileURL
    }
    public static func move(_ source: URL, to destination: URL) throws {
        let fm = FileManager.default
        let original = try identity(source)
        guard source.standardizedFileURL.path != destination.standardizedFileURL.path else { return }
        guard !DocumentSafety.contains(source, destination.deletingLastPathComponent()) else { throw Failure.recursiveTransfer }
        if !exists(destination) {
            try fm.moveItem(at: source, to: destination)
            return
        }
        let parent = source.deletingLastPathComponent()
        // Same directory entry, not a separate hard link or unrelated file.
        guard parent.standardizedFileURL.path == destination.deletingLastPathComponent().standardizedFileURL.path,
              source.lastPathComponent.compare(destination.lastPathComponent, options: .caseInsensitive) == .orderedSame,
              try identity(destination) == original else { throw Failure.collision }
        let names = try fm.contentsOfDirectory(atPath: parent.path)
        guard names.contains(source.lastPathComponent), !names.contains(destination.lastPathComponent) else { throw Failure.collision }
        // Two no-replace moves; rollback on failure. Report the recovery path
        // rather than destroying a file if rollback itself fails.
        let temporary = parent.appendingPathComponent(".verilogide-rename-\(UUID().uuidString)")
        try fm.moveItem(at: source, to: temporary)
        do { try fm.moveItem(at: temporary, to: destination) }
        catch {
            do { try fm.moveItem(at: temporary, to: source) }
            catch { throw Failure.recoveryRequired(temporary) }
            throw error
        }
    }
}
