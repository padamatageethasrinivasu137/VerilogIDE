import Foundation
import Darwin

/// A nonblocking advisory lock on the project directory coordinates runs
/// and removals across cooperating instances without writing a lock file.
final class ProjectRunLease {
    let fd: Int32

    init(_ root: URL) throws {
        let path = root.resolvingSymlinksInPath().standardizedFileURL.path
        fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw SimulationCleanup.Failure.unsafeDirectory }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            throw SimulationCleanup.Failure.busy
        }
    }

    deinit { close(fd) }
}

extension SimulationCleanup {
    /// Local per-user receipts. A project cannot grant itself deletion rights
    /// by supplying a manifest in its checkout or a convincing file header.
    struct Manifest: Codable {
        struct Run: Codable {
            let id: String
            let directory: Identity
            var files: [String: Identity]
        }
        let root: Identity
        var runs: [Run] = []

        static func key(_ root: URL) -> String {
            "verilogIDE.artifacts.v1." + root.resolvingSymlinksInPath().standardizedFileURL.path
        }

        static func load(_ root: URL, identity: Identity) -> Manifest {
            guard let data = UserDefaults.standard.data(forKey: key(root)),
                  data.count <= 1024 * 1024,
                  let catalog = try? JSONDecoder().decode(Self.self, from: data),
                  catalog.root.sameNode(identity), catalog.runs.count <= 128 else {
                return Manifest(root: identity)
            }
            return catalog
        }
    }

    /// Called under the run lease at the moment the IDE creates an artifact.
    /// Never enumerate the run directory and adopt whatever happens to be there.
    static func record(_ file: URL, plan: SimulationPlan, lease: ProjectRunLease) -> Bool {
        let root = plan.projectRoot.standardizedFileURL
        let path = file.standardizedFileURL.path
        let run = plan.buildDir.lastPathComponent
        let directory = "build/sim/" + run
        guard path.hasPrefix(root.path + "/"), let base = identity(lease.fd),
              let folder = withParent(lease.fd, path: directory, { identity($0, $1) }),
              folder.device == base.device, folder.mode == UInt32(S_IFDIR) else { return false }
        let relative = String(path.dropFirst(root.path.count + 1))
        guard let entry = withParent(lease.fd, path: relative, { identity($0, $1) }),
              entry.mode == UInt32(S_IFREG), entry.links == 1, entry.device == base.device else { return false }
        var manifest = Manifest.load(root, identity: base)
        var latest = Manifest.Run(id: run, directory: folder, files: [:])
        if let last = manifest.runs.last, last.id == run, last.directory.sameNode(folder) {
            latest = manifest.runs.removeLast()
        }
        latest.files[relative] = entry
        manifest.runs.append(latest)
        // Losing an old receipt only removes permission to clean its files.
        manifest.runs = Array(manifest.runs.suffix(128))
        guard let data = try? JSONEncoder().encode(manifest), data.count <= 1024 * 1024 else { return false }
        UserDefaults.standard.set(data, forKey: Manifest.key(root))
        return true
    }

    /// Normal Clean shows only outputs with verified receipts. Retention is
    /// strictly narrower: only older compiler binaries and generated wrappers.
    public static func verifiedPreview(root: URL, protecting: [URL] = [],
                                       keepingRecentBuilds keep: Int? = nil, mode: Mode? = nil) throws -> Preview {
        let root = root.resolvingSymlinksInPath().standardizedFileURL
        guard root.path != "/" else { throw Failure.unsafeDirectory }
        let lease = try ProjectRunLease(root)
        defer { withExtendedLifetime(lease) {} }
        let fd = lease.fd
        guard let base = identity(fd) else { throw Failure.unsafeDirectory }
        let catalog = Manifest.load(root, identity: base)
        let protectedPaths = Set(protecting.map { $0.resolvingSymlinksInPath().standardizedFileURL.path })
        var candidates: [Candidate] = []
        var preserved = 0
        var seen = Set<String>()
        for run in catalog.runs.dropLast(keep.map { max(1, $0) } ?? 0) {
            guard run.id.range(of: #"^\d{8}-\d{6}-[0-9a-f]{4}$"#, options: .regularExpression) != nil else { continue }
            let folder = "build/sim/" + run.id
            let dir = withParent(fd, path: folder) { identity($0, $1) }
            let intact = dir?.sameNode(run.directory) == true
            var included = Set<String>()
            for (path, expected) in run.files.sorted(by: { $0.key < $1.key }) {
                let build = path == folder + "/simulation.vvp" || path == folder + "/__ide_wave_dump.v"
                if (mode == .build && !build) || (mode == .waveforms && build) { continue }
                guard build ? intact : (keep == nil && !path.hasPrefix("build/") && path.lowercased().hasSuffix(".vcd")),
                      expected.mode == UInt32(S_IFREG), expected.links == 1, expected.device == base.device,
                      !protectedPaths.contains(root.appendingPathComponent(path).path),
                      let why = withParent(fd, path: path, { parent, name -> String? in
                          guard let text = prefix(parent, name, expected: expected) else { return nil }
                          return reason(name, text, build: build, size: expected.size)
                      }), seen.insert(path).inserted else { preserved += 1; continue }
                if build { included.insert(path) }
                let description = build ? why : "Icarus waveform"
                candidates.append(Candidate(relativePath: path, reason: "\(description) · verified run \(run.id)",
                                            isDirectory: false, identity: expected))
            }
            guard intact, let dir, !included.isEmpty,
                  !protectedPaths.contains(root.appendingPathComponent(folder).path),
                  let children = try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(folder).path),
                  children.allSatisfy({ included.contains(folder + "/" + $0) }) else { continue }
            candidates.append(Candidate(relativePath: folder, reason: "Verified run folder if empty",
                                        isDirectory: true, identity: dir))
        }
        // Only manual build/all cleanup can prune these two known empty
        // containers. Retention and wave-only cleanup retain their old scope.
        if keep == nil && (mode == .build || mode == .all) {
            try appendEmptyBuildParents(root: root, fd: fd, base: base, protectedPaths: protectedPaths, candidates: &candidates)
        }
        guard candidates.count <= 512 else { throw Failure.scanLimit }
        return Preview(root: root, candidates: candidates, preserved: preserved, rootIdentity: base)
    }
}
