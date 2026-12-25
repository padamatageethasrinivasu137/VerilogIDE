import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Explicit, bounded cleanup of recognizable simulation artifacts. Legacy
/// recognition is not proof of ownership; every candidate requires review.
public enum SimulationCleanup {
    public struct Candidate: Sendable {
        public let relativePath: String
        public let reason: String
        public let isDirectory: Bool
        let identity: Identity
    }
    struct Identity: Equatable, Sendable, Codable {
        let device: UInt64
        let inode: UInt64
        let links: UInt64
        let size: Int64
        let seconds: Int64
        let nanos: Int64
        let changedSeconds: Int64
        let changedNanos: Int64
        let mode: UInt32
        init(_ s: stat) {
            device = UInt64(s.st_dev); inode = UInt64(s.st_ino); size = Int64(s.st_size)
            links = UInt64(s.st_nlink)
            #if canImport(Darwin)
            changedSeconds = Int64(s.st_ctimespec.tv_sec); changedNanos = Int64(s.st_ctimespec.tv_nsec)
            seconds = Int64(s.st_mtimespec.tv_sec); nanos = Int64(s.st_mtimespec.tv_nsec)
            #else
            changedSeconds = Int64(s.st_ctim.tv_sec); changedNanos = Int64(s.st_ctim.tv_nsec)
            seconds = Int64(s.st_mtim.tv_sec); nanos = Int64(s.st_mtim.tv_nsec)
            #endif
            mode = UInt32(s.st_mode) & UInt32(S_IFMT)
        }
        func sameNode(_ other: Identity) -> Bool { device == other.device && inode == other.inode && mode == other.mode }
    }
    public struct Preview: Sendable {
        public let root: URL
        public let candidates: [Candidate]
        public let preserved: Int
        let rootIdentity: Identity

        /// Restrict the original snapshot by row. Never rebuild identities from
        /// the filesystem after review or accept additional paths from the UI.
        public func selecting(_ rows: IndexSet) -> Preview {
            let selected = candidates.indices.filter { rows.contains($0) }.map { candidates[$0] }
            return Preview(root: root, candidates: selected,
                           preserved: preserved + candidates.count - selected.count,
                           rootIdentity: rootIdentity)
        }
    }
    public struct Result: Sendable {
        public var removed: [String] = []
        public var skipped: [String] = []
    }
    public enum Failure: LocalizedError {
        case unsafeDirectory, scanLimit, busy
        public var errorDescription: String? {
            switch self {
            case .busy: return "The project is in use or cannot be locked. Retry when the simulation or cleanup has finished."
            case .unsafeDirectory: return "Output directory is outside the project, protected, or traverses a symbolic link."
            case .scanLimit: return "Cleanup scan exceeds 4,096 entries or 512 candidates. No files were removed; narrow the output directory."
            }
        }
    }
    private static let protected: Set<String> = ["src", "rtl", "hdl", "design", "source", "sources", "tb", "test", "tests", "testbench", "testbenches", "programs", "scripts", "verilog-runner", "node_modules", "reports", "build", "deriveddata"]
    private static func components(_ path: String) -> [String] { path.split(separator: "/").map(String.init) }
    private static func safe(_ part: String) -> Bool { !part.isEmpty && part != "." && part != ".." && !part.hasPrefix(".") && !part.contains("/") }
    static func identity(_ fd: Int32) -> Identity? { var s = stat(); return fstat(fd, &s) == 0 ? Identity(s) : nil }
    static func identity(_ fd: Int32, _ name: String) -> Identity? {
        var s = stat(); return fstatat(fd, name, &s, AT_SYMLINK_NOFOLLOW) == 0 ? Identity(s) : nil
    }
    /// Resolve every descendant component via a directory descriptor, never
    /// through a symlink. Final removal is relative to that same descriptor.
    static func withParent<T>(_ root: Int32, path: String, _ body: (Int32, String) -> T?) -> T? {
        let parts = components(path)
        guard !path.hasPrefix("/"), parts.allSatisfy(safe), let name = parts.last else { return nil }
        var fd = dup(root)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        for part in parts.dropLast() {
            let next = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard next >= 0 else { return nil }
            close(fd); fd = next
        }
        return body(fd, name)
    }
    static func prefix(_ parent: Int32, _ name: String, expected: Identity) -> String? {
        let fd = openat(parent, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard identity(fd) == expected else { return nil }
        var buffer = [UInt8](repeating: 0, count: 32_768)
        let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
        guard count >= 0, identity(fd) == expected else { return nil }
        return String(bytes: buffer.prefix(count), encoding: .utf8)
    }
    static func reason(_ name: String, _ text: String, build: Bool, size: Int64) -> String? {
        let lower = name.lowercased()
        let lines = text.split(maxSplits: 2, omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        let vvp = lines.count >= 2 && lines[0].hasPrefix("#!") &&
            lines[0].dropFirst(2).trimmingCharacters(in: .whitespaces).hasSuffix("/vvp") &&
            lines[1].hasPrefix(":ivl_version \"")
        if build {
            if name == "simulation.vvp" && vvp { return "IDE Icarus executable" }
            if name == "__ide_wave_dump.v" && text.hasPrefix("// Generated by Verilog IDE. Not part of your project;") { return "IDE waveform wrapper" }
            return nil
        }
        if vvp && (URL(fileURLWithPath: name).pathExtension.isEmpty || lower.hasSuffix(".vvp")) { return "Legacy Icarus executable" }
        if lower.hasSuffix(".vcd"), text.range(
            of: #"^\s*(?:\$date\s+[^$]*\$end\s+)?\$version\s+Icarus Verilog\s+\$end(?:\s|$)"#,
            options: .regularExpression
        ) != nil { return "Icarus waveform (review)" }
        if lower.hasSuffix(".ide.gtkw") && text.hasPrefix("[*]\n[*] Generated by Verilog IDE\n") { return "IDE GTKWave save file" }
        if lower.hasSuffix(".ide.gtkwaverc") && size == Int64(text.utf8.count) && text == "do_initial_zoom_fit 1\nzoom_base 2.0\n" { return "IDE GTKWave zoom configuration" }
        if lower.hasSuffix(".tcl") && text.hasPrefix("# Generated by Verilog IDE\n") && text.contains("gtkwave::") { return "Marked generated GTKWave script" }
        return nil
    }
    public static func preview(root: URL, waveformDirectory: URL, protecting: [URL] = []) throws -> Preview {
        let inputRoot = root.standardizedFileURL
        let root = inputRoot.resolvingSymlinksInPath().standardizedFileURL
        guard root.path != "/" else { throw Failure.unsafeDirectory }
        let lease = try ProjectRunLease(root)
        defer { withExtendedLifetime(lease) {} }
        let fd = lease.fd
        guard let rootIdentity = identity(fd) else { throw Failure.unsafeDirectory }
        let fm = FileManager.default
        // Do not resolve descendant symlinks; keep the configured path spelling.
        let output = waveformDirectory.standardizedFileURL
        let originalRoot = root.path + "/"
        let inputPrefix = inputRoot.path + "/"
        let relative: String
        if output.path.hasPrefix(inputPrefix) { relative = String(output.path.dropFirst(inputPrefix.count)) }
        else if output.path.hasPrefix(originalRoot) { relative = String(output.path.dropFirst(originalRoot.count)) }
        else { throw Failure.unsafeDirectory }
        let parts = components(relative)
        guard !parts.isEmpty, parts.allSatisfy({ safe($0) && !protected.contains($0.lowercased()) }) else { throw Failure.unsafeDirectory }
        let protectedPaths = Set(protecting.map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
        var candidates: [Candidate] = [], preserved = 0, entries = 0
        var scannedDirectories: [(String, Identity)] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
        for (directory, build) in [(relative, false), ("build/sim", true)] {
            let base = root.appendingPathComponent(directory)
            // Validate all existing components, including the output root itself.
            var current = ""
            var missing = false
            for part in components(directory) {
                current = current.isEmpty ? part : current + "/" + part
                let found = withParent(fd, path: current) { parent, name in identity(parent, name) }
                if let found {
                    guard found.mode == UInt32(S_IFDIR), found.device == rootIdentity.device else { throw Failure.unsafeDirectory }
                } else { missing = true; break }
            }
            if missing { continue }
            var scanFailed = false
            guard let en = fm.enumerator(at: base, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles], errorHandler: { _, _ in scanFailed = true; return false }) else { throw Failure.unsafeDirectory }
            for case let url as URL in en {
                // On Darwin, calling skipDescendants on a leaf can suppress
                // traversal of the next directory returned by the enumerator.
                func preserveEntry() throws {
                    preserved += 1
                    let values = try url.resourceValues(forKeys: Set(keys))
                    if values.isDirectory == true && values.isSymbolicLink != true { en.skipDescendants() }
                }
                entries += 1; guard entries <= 4096 else { throw Failure.scanLimit }
                let path = url.standardizedFileURL.path
                guard path.hasPrefix(originalRoot) else { throw Failure.unsafeDirectory }
                let rel = String(path.dropFirst(originalRoot.count))
                let local = components(String(rel.dropFirst(directory.count + 1)))
                guard !local.isEmpty, local.allSatisfy(safe), !protectedPaths.contains(path),
                      let id = withParent(fd, path: rel, { parent, name in identity(parent, name) }), id.device == rootIdentity.device else { try preserveEntry(); continue }
                if build {
                    guard let run = local.first, run.range(of: #"^\d{8}-\d{6}-[0-9a-f]{4}$"#, options: .regularExpression) != nil, local.count <= 2 else { try preserveEntry(); continue }
                } else if local.contains(where: { protected.contains($0.lowercased()) }) { try preserveEntry(); continue }
                if id.mode == UInt32(S_IFDIR) {
                    if build && local.count != 1 { try preserveEntry(); continue }
                    scannedDirectories.append((rel, id)); continue
                }
                let lower = url.lastPathComponent.lowercased()
                let plausible = build ? ["simulation.vvp", "__ide_wave_dump.v"].contains(url.lastPathComponent) :
                    (url.pathExtension.isEmpty || [".vvp", ".vcd", ".ide.gtkw", ".ide.gtkwaverc", ".tcl"].contains(where: { lower.hasSuffix($0) }))
                guard id.mode == UInt32(S_IFREG), id.links == 1, plausible, (!build || local.count == 2),
                      let why = withParent(fd, path: rel, { parent, name -> String? in
                          guard let data = prefix(parent, name, expected: id) else { return nil }
                          return reason(name, data, build: build, size: id.size)
                      }) else { try preserveEntry(); continue }
                candidates.append(Candidate(relativePath: rel, reason: why, isDirectory: false, identity: id))
                guard candidates.count <= 512 else { throw Failure.scanLimit }
            }
            if scanFailed { throw Failure.unsafeDirectory }
        }
        // Only propose a nested directory if all immediate children will be
        // removed. Hidden/unknown children prevent removal. Never remove roots.
        var planned = Set(candidates.map(\.relativePath))
        for (path, id) in scannedDirectories.sorted(by: { components($0.0).count > components($1.0).count }) {
            guard let children = try? fm.contentsOfDirectory(atPath: root.appendingPathComponent(path).path), children.allSatisfy({ planned.contains(path + "/" + $0) }) else { continue }
            candidates.append(Candidate(relativePath: path, reason: "Empty output folder after cleanup", isDirectory: true, identity: id))
            planned.insert(path)
            guard candidates.count <= 512 else { throw Failure.scanLimit }
        }
        return Preview(root: root, candidates: candidates, preserved: preserved, rootIdentity: rootIdentity)
    }
    /// Removes only the reviewed entries, never recursively. A changed file,
    /// replacement symlink or nonempty folder is preserved and reported.
    public static func execute(_ preview: Preview, protecting: [URL] = []) -> Result {
        var result = Result()
        guard let lease = try? ProjectRunLease(preview.root) else {
            result.skipped = preview.candidates.map(\.relativePath)
            return result
        }
        defer { withExtendedLifetime(lease) {} }
        let fd = lease.fd
        guard let current = identity(fd), current.sameNode(preview.rootIdentity) else { result.skipped = preview.candidates.map(\.relativePath); return result }
        let protectedPaths = Set(protecting.map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
        let openFiles = protecting.compactMap { url -> Identity? in
            var info = stat()
            return stat(url.path, &info) == 0 ? Identity(info) : nil
        }
        for item in preview.candidates {
            let path = preview.root.appendingPathComponent(item.relativePath).path
            let success = !protectedPaths.contains(path) && !openFiles.contains(where: { $0.sameNode(item.identity) }) && (withParent(fd, path: item.relativePath) { parent, name -> Bool? in
                guard let current = identity(parent, name), item.isDirectory ? current.sameNode(item.identity) : current == item.identity else { return false }
                return unlinkat(parent, name, item.isDirectory ? AT_REMOVEDIR : 0) == 0
            } ?? false)
            if success { result.removed.append(item.relativePath) } else { result.skipped.append(item.relativePath) }
        }
        return result
    }
}
