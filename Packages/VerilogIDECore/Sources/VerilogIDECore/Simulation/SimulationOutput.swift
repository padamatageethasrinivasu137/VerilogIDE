import Foundation
import Darwin

/// A run never opens a previous waveform for writing. Keep the runtime
/// directory at the same depth as the configured output so ../programs,
/// ../src etc. still resolve from the testbench's working directory.
struct SimulationOutput {
    struct Receipt: Equatable {
        let file: URL
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let changed: timespec

        init?(_ file: URL) {
            var info = stat()
            guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1 else { return nil }
            self.file = file
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            changed = info.st_ctimespec
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.file == rhs.file && lhs.device == rhs.device && lhs.inode == rhs.inode &&
            lhs.size == rhs.size && lhs.changed.tv_sec == rhs.changed.tv_sec &&
            lhs.changed.tv_nsec == rhs.changed.tv_nsec
        }
    }

    let plan: SimulationPlan
    let workingDirectory: URL
    let staged: URL?

    /// Make each path component separately, refusing links, existing run IDs
    /// and paths outside the project. The runtime still executes trusted HDL.
    private static func prepare(_ directory: URL, under root: URL, exclusive: Bool = false) throws {
        let base = root.standardizedFileURL
        let target = directory.standardizedFileURL
        guard base.path != "/", target.path.hasPrefix(base.path + "/") else {
            throw SimulationError.ioError("Invalid simulation output directory.")
        }
        let parts = target.pathComponents.dropFirst(base.pathComponents.count)
        var fd = open(base.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { throw SimulationError.ioError("Cannot open project directory.") }
        defer { close(fd) }
        for (index, part) in parts.enumerated() {
            guard DocumentSafety.validName(part),
                  mkdirat(fd, part, 0o700) == 0 || (errno == EEXIST && !(exclusive && index == parts.count - 1)) else {
                throw SimulationError.ioError("Cannot create a safe output directory at \(target.path).")
            }
            let next = openat(fd, part, O_RDONLY | O_NOFOLLOW | O_DIRECTORY | O_CLOEXEC)
            guard next >= 0 else { throw SimulationError.ioError("Output path is inaccessible or linked: \(target.path)") }
            close(fd)
            fd = next
        }
    }

    static func prepareBuild(_ plan: SimulationPlan) throws {
        try prepare(plan.buildDir, under: plan.projectRoot, exclusive: true)
        try prepare(plan.simulationDir, under: plan.projectRoot)
    }

    init(_ plan: SimulationPlan) throws {
        self.plan = plan
        workingDirectory = plan.simulationDir.deletingLastPathComponent()
            .appendingPathComponent(".verilogide-run-" + UUID().uuidString, isDirectory: true)
        try Self.prepare(workingDirectory, under: plan.projectRoot, exclusive: true)
        if let target = plan.expectedVCD {
            let suffix = String(target.path.dropFirst(plan.simulationDir.path.count + 1))
            let file = workingDirectory.appendingPathComponent(suffix)
            staged = file
            if file.deletingLastPathComponent().path != workingDirectory.path {
                try Self.prepare(file.deletingLastPathComponent(), under: workingDirectory)
            }
        } else { staged = nil }
    }

    /// Remove empty staging directories only. Additional testbench files
    /// and partial results are retained with this run for inspection.
    func finish(onLog: (LogLine) -> Void) {
        var folder = staged?.deletingLastPathComponent() ?? workingDirectory
        while folder.path.hasPrefix(workingDirectory.path + "/") {
            guard rmdir(folder.path) == 0 else { break }
            folder.deleteLastPathComponent()
        }
        guard rmdir(workingDirectory.path) != 0, errno != ENOENT else { return }
        let retained = plan.buildDir.appendingPathComponent("output", isDirectory: true)
        let moved = renameatx_np(AT_FDCWD, workingDirectory.path, AT_FDCWD, retained.path, UInt32(RENAME_EXCL)) == 0
        onLog(LogLine("Additional run output retained in \((moved ? retained : workingDirectory).path)", .info))
    }

    func publish(previous: Receipt?, cancelled: () -> Bool) throws -> (VCDInfo, Receipt) {
        guard let requested = plan.expectedVCD, let staged,
              let source = Receipt(staged), DocumentSafety.contains(workingDirectory, staged) else {
            throw SimulationError.ioError("Simulation produced no regular, unlinked waveform.")
        }
        let info = try WaveformManager.inspect(staged, cancelled: cancelled)
        if cancelled() { throw CancellationError() }
        let folder = requested.deletingLastPathComponent()
        try Self.prepare(folder, under: plan.projectRoot)
        guard Receipt(staged) == source else { throw SimulationError.ioError("Waveform changed during validation.") }

        // Only reuse an unchanged file that this manager actually published.
        // On a collision, including a directory or a changed file, publish
        // under a unique name without replacing the existing entry.
        let destination: URL
        if let previous, previous.file.deletingLastPathComponent().path == folder.path,
           Receipt(previous.file) == previous {
            destination = previous.file
            guard rename(staged.path, destination.path) == 0 else {
                throw SimulationError.ioError("Could not update the verified waveform.")
            }
        } else {
            func publishNew(_ file: URL) -> Bool {
                renameatx_np(AT_FDCWD, staged.path, AT_FDCWD, file.path, UInt32(RENAME_EXCL)) == 0
            }
            if publishNew(requested) {
                destination = requested
            } else {
                let collision = errno == EEXIST || errno == EISDIR || errno == ENOTEMPTY
                let alternative = folder.appendingPathComponent("wave-\(plan.buildDir.lastPathComponent).vcd")
                guard collision, publishNew(alternative) else {
                    throw SimulationError.ioError("Could not publish the waveform without replacing existing data.")
                }
                destination = alternative
            }
        }
        guard let receipt = Receipt(destination), receipt.inode == source.inode, receipt.device == source.device else {
            throw SimulationError.ioError("The published waveform changed unexpectedly.")
        }
        return (VCDInfo(url: destination, bytes: info.bytes, timescale: info.timescale,
                        variables: info.variables, endTime: info.endTime, trace: info.trace), receipt)
    }
}
