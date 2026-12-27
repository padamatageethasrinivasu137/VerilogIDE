import Foundation

/// Shared, testable guardrails for editing ordinary text files.
public enum DocumentSafety {
    public enum Failure: LocalizedError {
        case notText, tooLarge, changedOnDisk, symbolicLink, invalidName
        public var errorDescription: String? {
            switch self {
            case .notText: return "This item is not a supported regular text file."
            case .tooLarge: return "This file exceeds the 16 MiB editor limit."
            case .changedOnDisk: return "The file has changed on disk or is missing. Use Save As to preserve your edits, or explicitly reload the disk version."
            case .symbolicLink: return "Saving through a symbolic link is not supported. Open the real file or use Save As."
            case .invalidName: return "Use a single valid file or folder name."
            }
        }
    }
    public static func validName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        name != "." && name != ".." &&
        !name.contains("/") && !name.contains("\\") && !name.contains(":") &&
        !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
    @discardableResult
    public static func ensureSubdirectory(_ name: String, in root: URL) throws -> URL {
        guard root.isFileURL, validName(name) else { throw Failure.invalidName }
        let folder = root.appendingPathComponent(name, isDirectory: true)
        let fm = FileManager.default
        if !fm.fileExists(atPath: folder.path) {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        }
        let attributes = try fm.attributesOfItem(atPath: folder.path)
        guard attributes[.type] as? FileAttributeType == .typeDirectory, contains(root, folder) else {
            throw Failure.symbolicLink
        }
        return folder
    }

    public static func contains(_ root: URL, _ item: URL) -> Bool {
        let a = root.resolvingSymlinksInPath().standardizedFileURL.path
        let b = item.resolvingSymlinksInPath().standardizedFileURL.path
        return a == b || b.hasPrefix(a == "/" ? "/" : a + "/")
    }
    public static func read(_ url: URL) throws -> (text: String, encoding: String.Encoding, data: Data) {
        let values = try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isSymbolicLink != true else { throw Failure.symbolicLink }
        guard values.isRegularFile == true else { throw Failure.notText }
        guard (values.fileSize ?? 0) <= 16 * 1024 * 1024 else { throw Failure.tooLarge }
        let data = try Data(contentsOf: url)
        guard data.count <= 16 * 1024 * 1024 else { throw Failure.tooLarge }
        let encoding: String.Encoding = String(data: data, encoding: .utf8) != nil ? .utf8 : .isoLatin1
        guard let text = String(data: data, encoding: encoding),
              !text.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0) &&
                  ![9, 10, 12, 13].contains(Int($0.value))
              }) else { throw Failure.notText }
        return (text, encoding, data)
    }
    /// Reject missing files, symlinks and external content changes rather than
    /// overwriting them. The byte baseline is captured when opened or saved.
    public static func save(_ data: Data, to url: URL, expected: Data) throws {
        guard data.count <= 16 * 1024 * 1024 else { throw Failure.tooLarge }
        let values = try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        guard values?.isSymbolicLink != true else { throw Failure.symbolicLink }
        guard values?.isRegularFile == true,
              let current = try? read(url).data, current == expected else { throw Failure.changedOnDisk }
        try data.write(to: url, options: .atomic)
    }
}
