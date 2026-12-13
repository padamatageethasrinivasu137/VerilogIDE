import Foundation

/// Recovery snapshots are independent of source files. Restoring a snapshot
/// preserves its original byte baseline, so normal conflict guards still apply.
public struct DocumentRecovery: Codable, Equatable, Sendable {
    public let id: UUID
    public let path: String
    public let text: String
    public let baseline: Data
    public let encoding: UInt
    public let updatedAt: Date

    public init(id: UUID, url: URL, text: String, baseline: Data,
                encoding: String.Encoding, updatedAt: Date = Date()) {
        self.id = id
        self.path = url.standardizedFileURL.path
        self.text = text
        self.baseline = baseline
        self.encoding = encoding.rawValue
        self.updatedAt = updatedAt
    }

    public var url: URL { URL(fileURLWithPath: path).standardizedFileURL }
    public var originalEncoding: String.Encoding { String.Encoding(rawValue: encoding) }
    public var baselineText: String? { String(data: baseline, encoding: originalEncoding) }

    public var isValid: Bool {
        path.hasPrefix("/") && !path.contains("\0") &&
        (originalEncoding == .utf8 || originalEncoding == .isoLatin1) &&
        baseline.count <= 16 * 1024 * 1024 &&
        text.utf8.count <= 16 * 1024 * 1024 &&
        baselineText != nil
    }
}

public struct DocumentRecoveryStore: Sendable {
    public enum Failure: LocalizedError {
        case invalidSnapshot, unsafeDirectory, unsafeRecord
        public var errorDescription: String? {
            switch self {
            case .invalidSnapshot: return "The recovery snapshot is invalid or exceeds the editor size limit."
            case .unsafeDirectory: return "The recovery directory is not a regular private directory."
            case .unsafeRecord: return "The recovery entry is not a regular snapshot file."
            }
        }
    }

    public let directory: URL
    public init(directory: URL) { self.directory = directory.standardizedFileURL }

    private func prepare(create: Bool) throws -> Bool {
        let fm = FileManager.default
        do {
            _ = try fm.attributesOfItem(atPath: directory.path)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
            guard create else { return false }
            try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        }
        let attrs = try fm.attributesOfItem(atPath: directory.path)
        guard attrs[.type] as? FileAttributeType == .typeDirectory else { throw Failure.unsafeDirectory }
        if create { try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
        return true
    }

    private func recordURL(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".plist", isDirectory: false)
    }

    public func identifiers() throws -> [UUID] {
        guard try prepare(create: false) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".plist") }
            .compactMap { UUID(uuidString: String($0.dropLast(6))) }
            .sorted { $0.uuidString < $1.uuidString }
    }

    public func write(_ snapshot: DocumentRecovery) throws {
        guard snapshot.isValid else { throw Failure.invalidSnapshot }
        _ = try prepare(create: true)
        let url = recordURL(snapshot.id)
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           attrs[.type] as? FileAttributeType != .typeRegular { throw Failure.unsafeRecord }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let bytes = try encoder.encode(snapshot)
        guard bytes.count <= 64 * 1024 * 1024 else { throw Failure.invalidSnapshot }
        try bytes.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public func read(_ id: UUID) throws -> DocumentRecovery {
        guard try prepare(create: false) else { throw Failure.unsafeRecord }
        let url = recordURL(id)
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, size.uint64Value <= 64 * 1024 * 1024 else {
            throw Failure.unsafeRecord
        }
        let bytes = try Data(contentsOf: url)
        guard bytes.count <= 64 * 1024 * 1024 else { throw Failure.invalidSnapshot }
        let snapshot = try PropertyListDecoder().decode(DocumentRecovery.self, from: bytes)
        guard snapshot.id == id, snapshot.isValid else { throw Failure.invalidSnapshot }
        return snapshot
    }

    public func remove(_ id: UUID) throws {
        guard try prepare(create: false) else { return }
        let url = recordURL(id)
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular else { throw Failure.unsafeRecord }
            try FileManager.default.removeItem(at: url)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain &&
            (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError) {
            return
        }
    }
}
