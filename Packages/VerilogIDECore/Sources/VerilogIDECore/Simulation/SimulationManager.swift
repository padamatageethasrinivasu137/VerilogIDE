import Foundation

public enum DumpPolicy: String, Codable, Sendable { case ask, generateWrapper, skip }

public struct SimulationOptions: Sendable {
    public var testbenchModule: String?
    public var languageStandard = "2012"
    public var includeDirs: [String] = []
    public var defines: [String] = []          // "NAME" or "NAME=VALUE"
    public var orderedSources: [String] = []
    public var extraFlags: [String] = []
    public var timeoutSeconds: TimeInterval = 60
    public var compileTimeout: TimeInterval = 120
    public var plusargs: [String] = []
    public var dumpPolicy: DumpPolicy = .ask
    public var waveformDir = "simulation"      // relative to the project, or absolute
    public init() {}
}

public enum SimulationError: LocalizedError {
    case toolMissing(String)
    case noTestbench
    case multipleTestbenches([TestbenchCandidate])
    case testbenchNotFound(String)
    case waveformDumpMissing(String)
    case ioError(String)
    public var errorDescription: String? {
        switch self {
        case .toolMissing(let t): return "\(t) was not found. Install it (brew install icarus-verilog) or set its path in Settings ▸ Tools."
        case .noTestbench: return "No testbench found. Create or select a Verilog testbench before running the simulation."
        case .multipleTestbenches: return "Multiple testbenches found. Select the one to run."
        case .testbenchNotFound(let n): return "Testbench module '\(n)' was not found in the project."
        case .waveformDumpMissing(let n): return "Testbench '\(n)' does not call $dumpfile and $dumpvars, so no waveform will be produced."
        case .ioError(let m): return m
        }
    }
}

public struct LogLine: Identifiable, Sendable {
    public enum Kind: Sendable { case command, output, error, info, success }
    public let id = UUID()
    public let text: String
    public let kind: Kind
    public init(_ text: String, _ kind: Kind) { self.text = text; self.kind = kind }
}

public struct SimulationPlan: Sendable {
    public var projectRoot: URL
    public var testbench: VerilogModule
    public var sourceFiles: [URL]
    public var iverilog: String
    public var vvp: String
    public var buildDir: URL
    public var simulationDir: URL
    public var vvpFile: URL
    public var expectedVCD: URL?
    public var wrapperFile: URL?
    public var wrapperSource: String?
    public var compileArguments: [String]
    public var runArguments: [String]
    public var timeout: TimeInterval
    public var compileTimeout: TimeInterval
    public var warnings: [String]
}

public struct SimulationOutcome: Sendable {
    public var success: Bool
    public var compileExitCode: Int32
    public var runExitCode: Int32?
    public var timedOut: Bool
    public var cancelled: Bool
    public var duration: TimeInterval
    public var diagnostics: [Diagnostic]
    public var vcd: VCDInfo?
    public var vcdProblem: String?
    public var failureMarkers: Int
    public var summary: String
}

public final class SimulationManager: @unchecked Sendable {
    private let locator: ToolLocator
    private let lock = NSLock()
    private var current: ProcessHandle?
    private var stopRequested = false
    private var executing = false
    private var published: [String: SimulationOutput.Receipt] = [:]
    public init(locator: ToolLocator = .shared) { self.locator = locator }

    // MARK: Planning (pure; no disk writes)

    public func plan(index: SourceIndex, projectRoot: URL, options: SimulationOptions) throws -> SimulationPlan {
        try options.validate()
        guard let iverilog = locator.locate(.iverilog) else { throw SimulationError.toolMissing("Icarus Verilog (iverilog)") }
        guard let vvp = locator.locate(.vvp) else { throw SimulationError.toolMissing("VVP (vvp)") }

        let candidates = TestbenchDetector.candidates(in: index)
        let tb: VerilogModule
        if let name = options.testbenchModule, !name.isEmpty {
            guard let m = index.module(named: name) else { throw SimulationError.testbenchNotFound(name) }
            tb = m
        } else if candidates.isEmpty { throw SimulationError.noTestbench }
        else if candidates.count > 1 { throw SimulationError.multipleTestbenches(candidates) }
        else { tb = candidates[0].module }

        guard let deps = index.dependencies(of: tb.name) else { throw SimulationError.testbenchNotFound(tb.name) }
        let root = projectRoot.standardizedFileURL
        let sources: [URL]
        var warnings: [String]
        if options.orderedSources.isEmpty {
            sources = deps.files
            warnings = deps.warnings
        } else {
            sources = try options.orderedSources.map { path in
                let file = (path.hasPrefix("/") ? URL(fileURLWithPath: path) : root.appendingPathComponent(path)).standardizedFileURL
                guard DocumentSafety.contains(root, file), SourceIndex.compileExtensions.contains(file.pathExtension.lowercased()),
                      try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw SimulationError.ioError("Invalid ordered simulation source: \(path)")
                }
                return file
            }
            let paths = sources.map { $0.resolvingSymlinksInPath().path }
            guard Set(paths).count == sources.count, paths.contains(tb.file.resolvingSymlinksInPath().path) else {
                throw SimulationError.ioError("List each source once, including the selected testbench.")
            }
            warnings = []
        }
        let simDir = (options.waveformDir.hasPrefix("/") ? URL(fileURLWithPath: options.waveformDir)
                                                        : root.appendingPathComponent(options.waveformDir)).standardizedFileURL
        guard simDir.path.hasPrefix(root.path + "/"),
              !options.waveformDir.split(separator: "/").contains("..") else {
            throw SimulationError.ioError("Use a waveform directory within this project.")
        }
        func isInsideProject(_ candidate: URL) -> Bool {
            let projectPath = root.resolvingSymlinksInPath().standardizedFileURL.path
            let candidatePath = candidate.resolvingSymlinksInPath().standardizedFileURL.path
            return candidatePath.hasPrefix(projectPath + "/")
        }
        guard isInsideProject(simDir) else {
            throw SimulationError.ioError("The waveform output directory must be a subfolder of the HDL project so generated files can be cleaned safely.")
        }
        let stamp = Self.timestamp()
        let buildDir = root.appendingPathComponent("build/sim/\(stamp)")
        guard isInsideProject(buildDir) else {
            throw SimulationError.ioError("The simulation build directory resolves outside the HDL project. Check the build/sim folder and its symlinks.")
        }
        let vvpFile = buildDir.appendingPathComponent("simulation.vvp")

        // Waveform handling: never touch the user's testbench; use a generated wrapper when dumping is missing.
        var wrapperFile: URL?, wrapperSource: String?
        var expected: URL?
        // A dynamic or second dump path cannot be safely redirected by
        // changing the working directory. Never guess an output filename.
        if tb.hasDumpfile {
            guard let name = tb.dumpfileName, !name.hasPrefix("/"),
                  name.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({ $0 == "." || DocumentSafety.validName(String($0)) }),
                  name.split(separator: "/").last != ".",
                  tb.body.components(separatedBy: "$dumpfile").count == 2,
                  tb.body.range(of: #"\$dumpfile\s*\(\s*"[^"]+"\s*\)"#, options: .regularExpression) != nil else {
                throw SimulationError.ioError("Use one literal relative $dumpfile path without parent traversal.")
            }
        }
        let declaresDump = tb.hasDumpfile && tb.hasDumpvars
        func vcdPath(_ name: String) -> URL { simDir.appendingPathComponent(name).standardizedFileURL }
        if declaresDump { expected = vcdPath(tb.dumpfileName ?? "dump.vcd") }
        else {
            switch options.dumpPolicy {
            case .ask: throw SimulationError.waveformDumpMissing(tb.name)
            case .skip: warnings.append("No waveform will be generated (testbench has no $dumpfile/$dumpvars).")
            case .generateWrapper:
                let target = vcdPath(tb.dumpfileName ?? "waveform.vcd")
                expected = target
                wrapperFile = buildDir.appendingPathComponent("__ide_wave_dump.v")
                let escapedTargetPath = (tb.dumpfileName ?? "waveform.vcd")
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                wrapperSource = """
                // Generated by Verilog IDE. Not part of your project; your testbench is unchanged.
                module __ide_wave_dump;
                  initial begin
                    $dumpfile("\(escapedTargetPath)");
                    $dumpvars(0, \(tb.name));
                  end
                endmodule

                """
                warnings.append("Waveform dumping is injected through a generated wrapper module.")
            }
        }

        if let expected {
            let simulationPath = simDir.resolvingSymlinksInPath().standardizedFileURL.path
            let outputPath = expected.resolvingSymlinksInPath().standardizedFileURL.path
            guard outputPath.hasPrefix(simulationPath + "/") else {
                throw SimulationError.ioError("The testbench waveform path must resolve inside the configured waveform directory so Clean can remove it safely. Update $dumpfile or the waveform directory before running.")
            }
            if sources.contains(where: { $0.resolvingSymlinksInPath().standardizedFileURL.path == outputPath }) {
                throw SimulationError.ioError("The waveform output path points to a Verilog source file. Simulation was stopped to protect project sources.")
            }
        }

        var args = ["-g\(options.languageStandard)", "-s", tb.name]
        if wrapperFile != nil { args += ["-s", "__ide_wave_dump"] }
        args += ["-o", vvpFile.path]
        var inc = options.includeDirs + deps.includeDirs.map { relativePath($0, to: root) }
        inc += sources.map { $0.deletingLastPathComponent().path }
        var seen = Set<String>()
        for d in inc where seen.insert(d).inserted { args += ["-I", d] }
        for d in options.defines { args += ["-D", d] }
        args += options.extraFlags
        if let w = wrapperFile { args.append(w.path) }
        args += sources.map { $0.path }

        return SimulationPlan(projectRoot: root, testbench: tb, sourceFiles: sources, iverilog: iverilog, vvp: vvp,
                              buildDir: buildDir, simulationDir: simDir, vvpFile: vvpFile, expectedVCD: expected,
                              wrapperFile: wrapperFile, wrapperSource: wrapperSource, compileArguments: args,
                              runArguments: ["-n", vvpFile.path] + options.plusargs, timeout: options.timeoutSeconds,
                              compileTimeout: options.compileTimeout, warnings: warnings)
    }

    static func timestamp() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date()) + "-" + String(UUID().uuidString.prefix(4)).lowercased()
    }

    // MARK: Execution

    /// Begin a new UI request before indexing. A Stop received during
    /// preparation must survive the handoff to execute.
    public func beginPreparation() {
        lock.withLock { if !executing { stopRequested = false } }
    }

    public func stop() {
        lock.lock(); stopRequested = true; let h = current; lock.unlock()
        h?.terminate()
    }
    private func setCurrent(_ h: ProcessHandle?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        current = h
        return stopRequested
    }

    public func execute(_ plan: SimulationPlan, onLog: @escaping @Sendable (LogLine) -> Void) async -> SimulationOutcome {
        let start = Date()
        let fm = FileManager.default
        func fail(_ summary: String, compile: Int32 = 0, run: Int32? = nil, diags: [Diagnostic] = [],
                  timedOut: Bool = false, cancelled: Bool = false) -> SimulationOutcome {
            SimulationOutcome(success: false, compileExitCode: compile, runExitCode: run, timedOut: timedOut, cancelled: cancelled,
                              duration: Date().timeIntervalSince(start), diagnostics: diags, vcd: nil, vcdProblem: nil,
                              failureMarkers: 0, summary: summary)
        }
        guard lock.withLock({ if executing { return false }; executing = true; return true }) else {
            return fail("A simulation is already running.")
        }
        defer { lock.withLock { current = nil; executing = false; stopRequested = false } }
        if lock.withLock({ stopRequested }) { return fail("Stopped.", cancelled: true) }
        let lease: ProjectRunLease
        do { lease = try ProjectRunLease(plan.projectRoot) }
        catch { return fail(error.localizedDescription) }
        defer { withExtendedLifetime(lease) {} }
        func register(_ url: URL) {
            if !SimulationCleanup.record(url, plan: plan, lease: lease) {
                onLog(LogLine("No cleanup receipt for \(url.path). Automatic retention will preserve it.", .info))
            }
        }
        do {
            try SimulationOutput.prepareBuild(plan)
            if let w = plan.wrapperFile, let src = plan.wrapperSource {
                try Data(src.utf8).write(to: w, options: .withoutOverwriting)
                register(w)
            }
        } catch { return fail("Could not prepare build directory: \(error.localizedDescription)") }

        for w in plan.warnings { onLog(LogLine("⚠︎ \(w)", .info)) }

        // 1. Compile
        onLog(LogLine("$ " + displayCommand(plan.iverilog, plan.compileArguments), .command))
        let ch = ProcessHandle()
        if setCurrent(ch) { return fail("Stopped.", cancelled: true) }
        let compile = await ProcessRunner.run(executable: plan.iverilog, arguments: plan.compileArguments, cwd: plan.projectRoot,
                                              timeout: plan.compileTimeout, handle: ch, captureLimit: 4 * 1024 * 1024) { stream, text in
            onLog(LogLine(text.trimmingCharacters(in: .newlines), stream == .stderr ? .error : .output))
        }
        var diags = DiagnosticParser.parseIcarus(compile.stderr + "\n" + compile.stdout, baseDir: plan.projectRoot)
        if compile.timedOut { return fail("Compilation timed out.", compile: compile.exitCode, diags: diags, timedOut: true) }
        if compile.cancelled || lock.withLock({ stopRequested }) { return fail("Stopped.", compile: compile.exitCode, diags: diags, cancelled: true) }
        if compile.exitCode != 0 || !fm.fileExists(atPath: plan.vvpFile.path) {
            onLog(LogLine("Compilation failed (exit \(compile.exitCode)). GTKWave was not launched.", .error))
            return fail("Compilation failed", compile: compile.exitCode, diags: diags)
        }
        register(plan.vvpFile)
        onLog(LogLine("Compiled in \(String(format: "%.2f", compile.duration)) s", .success))

        let output: SimulationOutput
        do { output = try SimulationOutput(plan) }
        catch { return fail("Cannot isolate simulation output: \(error.localizedDescription)", diags: diags) }
        defer { output.finish(onLog: onLog) }

        // 2. Run
        onLog(LogLine("$ " + displayCommand(plan.vvp, plan.runArguments) + "   (cwd: \(output.workingDirectory.path))", .command))
        let rh = ProcessHandle()
        if setCurrent(rh) { return fail("Stopped.", compile: 0, cancelled: true) }
        let lines = Locked(0)
        let run = await ProcessRunner.run(executable: plan.vvp, arguments: plan.runArguments, cwd: output.workingDirectory,
                                          timeout: plan.timeout, handle: rh, captureLimit: 4 * 1024 * 1024) { stream, text in
            for line in text.split(whereSeparator: \.isNewline) {
                let count = lines.with { $0 += 1; return $0 }
                if count > 5000 {
                    if count == 5001 { onLog(LogLine("Live output limited to 5,000 lines. Check Problems for reported failures.", .info)) }
                    break
                }
                let s = String(line)
                onLog(LogLine(s, stream == .stderr ? .error : .output))
            }
        }
        if setCurrent(nil) || run.cancelled { return fail("Stopped.", run: run.exitCode, diags: diags, cancelled: true) }
        if run.timedOut {
            onLog(LogLine("Simulation exceeded the \(Int(plan.timeout)) s timeout and was terminated. Does the testbench call $finish?", .error))
            return fail("Timed out after \(Int(plan.timeout)) s", run: run.exitCode, diags: diags, timedOut: true)
        }
        let runtime = DiagnosticParser.parseRuntime(run.stdout + "\n" + run.stderr, baseDir: plan.projectRoot)
        diags += runtime
        if run.exitCode != 0 {
            onLog(LogLine("vvp exited with status \(run.exitCode).", .error))
            return fail("Simulation failed (exit \(run.exitCode))", run: run.exitCode, diags: diags)
        }

        if !runtime.isEmpty {
            let message = "Testbench reported a failure (vvp exit \(run.exitCode))"
            onLog(LogLine(message, .error))
            var outcome = fail(message, run: run.exitCode, diags: diags)
            outcome.failureMarkers = runtime.count
            return outcome
        }
        let truncated = run.stdout.hasSuffix("[Output truncated by VerilogIDE]\n")
            || run.stderr.hasSuffix("[Output truncated by VerilogIDE]\n")
        if truncated { onLog(LogLine("Output capture reached its limit. Later assertions are unverified.", .info)) }
        // 3. Waveform validation
        var info: VCDInfo?, problem: String?
        if let v = plan.expectedVCD {
            do {
                let key = v.standardizedFileURL.path
                let (publishedInfo, receipt) = try output.publish(previous: published[key]) {
                    self.lock.withLock { self.stopRequested }
                }
                published[key] = receipt
                register(receipt.file)
                info = publishedInfo
                if publishedInfo.url.path != v.path {
                    onLog(LogLine("Preserved existing \(v.path). Using a separate output file.", .info))
                }
                onLog(LogLine("Waveform: \(publishedInfo.url.path) (\(publishedInfo.variables.count) signals, \(publishedInfo.bytes) bytes)", .success))
            } catch is CancellationError {
                return fail("Stopped.", run: run.exitCode, diags: diags, cancelled: true)
            } catch {
                problem = error.localizedDescription
                onLog(LogLine(error.localizedDescription, .error))
            }
        }
        // The UI applies opted-in retention after this lease ends, using the
        // current open-document list. Never prune the runtime directory.
        let dur = Date().timeIntervalSince(start)
        onLog(LogLine("Simulation finished in \(String(format: "%.2f", dur)) s", .success))
        return SimulationOutcome(success: true, compileExitCode: 0, runExitCode: run.exitCode, timedOut: false, cancelled: false,
                                 duration: dur, diagnostics: diags, vcd: info, vcdProblem: problem, failureMarkers: 0,
                                 summary: problem != nil ? "Simulation finished without a usable waveform" : (truncated ? "Finished with truncated output" : "Simulation finished"))
    }


}
