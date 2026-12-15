import Foundation

public enum SignalKind: String, Sendable { case clock, reset, control, input, output, other }

public struct VCDVariable: Identifiable, Hashable, Sendable {
    public var id: String { fullName }
    public let name: String
    public let scopePath: [String]
    public let type: String
    public let width: Int
    public let rangeSuffix: String
    /// VCD identifier code. Different hierarchy paths can alias the same underlying signal.
    public let identifierCode: String

    public init(name: String, scopePath: [String], type: String, width: Int, rangeSuffix: String, identifierCode: String = "") {
        self.name = name
        self.scopePath = scopePath
        self.type = type
        self.width = width
        self.rangeSuffix = rangeSuffix
        self.identifierCode = identifierCode
    }

    public var fullName: String { (scopePath + [name]).joined(separator: ".") }
    /// Name as GTKWave expects it in a save file (vectors carry their bit range).
    public var gtkwaveName: String { fullName + (width > 1 ? (rangeSuffix.isEmpty ? "[\(width - 1):0]" : rangeSuffix) : "") }
    public var kind: SignalKind {
        let n = name.lowercased()
        if n.contains("clk") || n.contains("clock") { return .clock }
        if n.contains("rst") || n.contains("reset") { return .reset }
        if ["enable", "en", "load", "write", "read", "valid", "ready", "start", "done", "sel", "select", "clear"].contains(where: { n == $0 || n.hasPrefix($0 + "_") || n.hasSuffix("_" + $0) }) { return .control }
        // In a conventional Verilog testbench, driven reg/logic signals are
        // inputs to the DUT and observed wire/tri signals are DUT outputs.
        if type == "reg" || type == "logic" || type == "integer" { return .input }
        if type == "wire" || type == "tri" { return .output }
        return .other
    }
}

public struct VCDInfo: Sendable {
    public let url: URL
    public let bytes: Int
    public let timescale: String?
    public let variables: [VCDVariable]
    /// Last VCD timestamp, expressed in native VCD ticks.
    public let endTime: UInt64
    public var scopes: [String] { Array(Set(variables.map { $0.scopePath.joined(separator: ".") })).sorted() }

    /// One representative per VCD identifier. Different hierarchy paths can alias
    /// the same net; prefer the shallowest declaration (normally the testbench port).
    public var orderedVariables: [VCDVariable] {
        // The root VCD scope is the selected testbench. Prefer its declarations
        // over internal DUT declarations; port connections are not additional
        // user-facing testbench signals even when Icarus assigns them new VCD IDs.
        let testbenchSignals = variables.filter { $0.scopePath.count == 1 }
        let source = testbenchSignals.isEmpty ? variables : testbenchSignals

        var canonicalByCode: [String: VCDVariable] = [:]
        for variable in source {
            let key = variable.identifierCode.isEmpty ? "name:\(variable.fullName)" : "code:\(variable.identifierCode)"
            if let existing = canonicalByCode[key] {
                if variable.scopePath.count < existing.scopePath.count {
                    canonicalByCode[key] = variable
                }
            } else {
                canonicalByCode[key] = variable
            }
        }

        var emitted = Set<String>()
        let canonical = source.filter { variable in
            let key = variable.identifierCode.isEmpty ? "name:\(variable.fullName)" : "code:\(variable.identifierCode)"
            guard canonicalByCode[key]?.fullName == variable.fullName else { return false }
            return emitted.insert(key).inserted
        }

        let rank: [SignalKind: Int] = [.clock: 0, .reset: 1, .control: 2, .input: 3, .output: 4, .other: 5]
        return canonical.enumerated().filter { $0.element.kind != .other }.sorted {
            let a = rank[$0.element.kind, default: 5], b = rank[$1.element.kind, default: 5]
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
    }
}

public enum WaveformError: LocalizedError {
    case missing(URL), empty(URL), notVCD(URL), noVariables(URL), noData(URL)
    case gtkwaveMissing, launchFailed(String)
    public var errorDescription: String? {
        switch self {
        case .missing(let u): return "Waveform file was not created: \(u.path)"
        case .empty(let u): return "Waveform file is empty: \(u.lastPathComponent)"
        case .notVCD(let u): return "\(u.lastPathComponent) is not a valid VCD file (no $enddefinitions section)."
        case .noVariables(let u): return "\(u.lastPathComponent) declares no signals. Check that $dumpvars names the testbench module."
        case .noData(let u): return "\(u.lastPathComponent) has a header but no valid timestamp records."
        case .gtkwaveMissing: return "GTKWave is not installed or its path is not configured. The simulation itself succeeded; open the VCD later with Open Waveform."
        case .launchFailed(let m): return "GTKWave failed to launch: \(m)"
        }
    }
}

public enum WaveformLaunchResult: Sendable {
    case running
    case handedOff
    case reloaded
    case reusedNeedsManualReload
    case launchInProgress
}

public final class WaveformManager: @unchecked Sendable {
    private let locator: ToolLocator
    private let lock = NSLock()
    private struct Viewer {
        let process: Process
        let control: URL
        let handedOff: Bool
    }
    private var viewers: [URL: Viewer] = [:]
    private var inFlight: Set<URL> = []
    public init(locator: ToolLocator = .shared) { self.locator = locator }

    /// Validates a VCD (exists, non-empty, has definitions and value changes) and reads its signal hierarchy.
    public static func inspect(_ url: URL) throws -> VCDInfo {
        guard FileManager.default.fileExists(atPath: url.path) else { throw WaveformError.missing(url) }
        let size = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size]) as? Int) ?? 0
        guard size > 0 else { throw WaveformError.empty(url) }
        let fh = try FileHandle(forReadingFrom: url); defer { try? fh.close() }
        let chunk = try fh.read(upToCount: 8 * 1024 * 1024) ?? Data()
        let text = String(decoding: chunk, as: UTF8.self)
        guard let endDefs = text.range(of: "$enddefinitions") else { throw WaveformError.notVCD(url) }
        let tokens = text[..<endDefs.lowerBound].split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var scope: [String] = [], vars: [VCDVariable] = [], timescale: String?
        var i = 0
        func upToEnd(_ from: Int) -> ([String], Int) {
            var j = from, out: [String] = []
            while j < tokens.count, tokens[j] != "$end" { out.append(tokens[j]); j += 1 }
            return (out, j + 1)
        }
        while i < tokens.count {
            switch tokens[i] {
            case "$timescale": let (t, n) = upToEnd(i + 1); timescale = t.joined(); i = n
            case "$scope": let (t, n) = upToEnd(i + 1); if t.count >= 2 { scope.append(t[1]) }; i = n
            case "$upscope": let (_, n) = upToEnd(i + 1); if !scope.isEmpty { scope.removeLast() }; i = n
            case "$var":
                let (t, n) = upToEnd(i + 1)
                if t.count >= 4 {
                    vars.append(VCDVariable(name: t[3], scopePath: scope, type: t[0], width: Int(t[1]) ?? 1,
                                            rangeSuffix: t.count > 4 ? t[4] : "", identifierCode: t[2]))
                }
                i = n
            default: i += 1
            }
        }
        guard !vars.isEmpty else { throw WaveformError.noVariables(url) }
        let after = text[endDefs.upperBound...]
        guard after.contains("#") else { throw WaveformError.noData(url) }
        let endTime = try lastTimestamp(in: url)
        return VCDInfo(url: url, bytes: size, timescale: timescale, variables: vars, endTime: endTime)
    }

    /// Scans timestamp records without loading the complete value-change section into memory.
    private static func lastTimestamp(in url: URL) throws -> UInt64 {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var carry = ""
        var last: UInt64?
        while true {
            let data = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if data.isEmpty { break }
            let text = carry + String(decoding: data, as: UTF8.self)
            var lines = text.components(separatedBy: "\n")
            carry = lines.popLast() ?? ""
            for rawLine in lines {
                let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if line.first == "#", let tick = UInt64(line.dropFirst()) {
                    last = max(last ?? 0, tick)
                }
            }
        }
        let finalLine = carry.trimmingCharacters(in: .whitespacesAndNewlines)
        if finalLine.first == "#", let tick = UInt64(finalLine.dropFirst()) {
            last = max(last ?? 0, tick)
        }
        guard let last else { throw WaveformError.noData(url) }
        return last
    }

    /// GTKWave's base-2 zoom is expressed as a negative exponent of time
    /// ticks per 200 pixels. Provide a conservative fallback for builds where
    /// initial zoom-fit is skipped before the drawing area is sized.
    public static func initialZoom(endTime: UInt64, timescale: String?, paneWidth: Double = 900) -> Double {
        let digits = (timescale ?? "").prefix { $0.isNumber }
        let multiplier = max(1, Double(digits) ?? 1)
        let width = paneWidth.isFinite ? max(200, paneWidth) : 900
        let ticksPerFrame = max(1, Double(endTime) * multiplier * 200 / width)
        return -log2(ticksPerFrame)
    }

    /// Writes selected canonical signals and a full-range startup zoom fallback.
    public static func writeSaveFile(vcd: URL, signals: [VCDVariable], endTime: UInt64, timescale: String? = nil, paneWidth: Double = 900, to url: URL) throws {
        let escapedPath = vcd.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let zoom = String(format: "%.6f", locale: Locale(identifier: "en_US_POSIX"), initialZoom(endTime: endTime, timescale: timescale, paneWidth: paneWidth))
        var s = "[*]\n[*] Generated by Verilog IDE\n[*]\n[dumpfile] \"\(escapedPath)\"\n[timestart] 0\n[timeend] \(endTime)\n*\(zoom) -1\n@28\n"
        for variable in signals {
            s += variable.gtkwaveName + "\n"
        }
        try s.write(to: url, atomically: true, encoding: .utf8)
    }

    /// A private, per-viewer control directory contains only our own script and
    /// request/acknowledgment files. The script never evaluates request contents.
    private static func makeControlDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("verilogide-wave-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        do {
            // Encode the directory as hex to avoid Tcl quoting/injection issues
            // even if TMPDIR contains whitespace or special characters.
            let hex = dir.path.utf8.map { String(format: "%02x", $0) }.joined()
            let script = """
            set ideDir [encoding convertfrom utf-8 [binary format H* \(hex)]]
            set ideRequest [file join $ideDir request]
            set ideAck [file join $ideDir ack]
            set ideHeartbeat [file join $ideDir heartbeat]
            if {[file isdirectory $ideDir]} {
                catch {
                    set ideHandle [open $ideHeartbeat w]
                    puts -nonewline $ideHandle [pid]
                    close $ideHandle
                }
                if {[file exists $ideRequest]} {
                    set ideHandle [open $ideRequest r]
                    set ideToken [read $ideHandle]
                    close $ideHandle
                    file delete -- $ideRequest
                    # Presentation must not depend on the reload succeeding.
                    catch {gtkwave::presentWindow}
                    if {![catch {gtkwave::reLoadFile} ideError]} {
                        catch {gtkwave::setZoomRangeTimes [gtkwave::getMinTime] [gtkwave::getMaxTime]}
                        set ideHandle [open $ideAck w]
                        puts -nonewline $ideHandle $ideToken
                        close $ideHandle
                    } else {
                        catch {
                            set ideHandle [open [file join $ideDir reload-error] w]
                            puts -nonewline $ideHandle $ideError
                            close $ideHandle
                        }
                    }
                }
            }
            """
            try script.write(to: dir.appendingPathComponent("reload.tcl"), atomically: true, encoding: .utf8)
            return dir
        } catch {
            try? FileManager.default.removeItem(at: dir)
            throw error
        }
    }

    private static func heartbeatAge(_ viewer: Viewer) -> TimeInterval? {
        let url = viewer.control.appendingPathComponent("heartbeat")
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let date = attrs[.modificationDate] as? Date else { return nil }
        return Date().timeIntervalSince(date)
    }

    /// A live PID belonging to this VCD's tracked viewer, never a stale launcher PID.
    /// The UI can activate it independently of optional Tcl reload support.
    public func viewerProcessIdentifier(for vcd: URL) -> Int32? {
        let key = vcd.resolvingSymlinksInPath().standardizedFileURL
        guard let viewer = lock.withLock({ viewers[key] }) else { return nil }
        if let age = Self.heartbeatAge(viewer), age < 5,
           let text = try? String(contentsOf: viewer.control.appendingPathComponent("heartbeat"), encoding: .utf8),
           let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0 {
            return pid
        }
        return viewer.process.isRunning ? viewer.process.processIdentifier : nil
    }

    public func reloadDiagnostic(for vcd: URL) -> String? {
        let key = vcd.resolvingSymlinksInPath().standardizedFileURL
        guard let viewer = lock.withLock({ viewers[key] }) else { return nil }
        let url = viewer.control.appendingPathComponent("reload-error")
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return String(decoding: data.prefix(2048), as: UTF8.self)
    }

    private static func reload(_ viewer: Viewer) async throws -> WaveformLaunchResult {
        let token = UUID().uuidString
        try? FileManager.default.removeItem(at: viewer.control.appendingPathComponent("reload-error"))
        try token.write(to: viewer.control.appendingPathComponent("request"),
                        atomically: true, encoding: .utf8)
        for _ in 0..<15 {
            try await Task.sleep(nanoseconds: 200_000_000)
            if (try? String(contentsOf: viewer.control.appendingPathComponent("ack"), encoding: .utf8)) == token {
                return .reloaded
            }
            if !viewer.handedOff && !viewer.process.isRunning { break }
        }
        return .reusedNeedsManualReload
    }

    /// Request a viewer launch, retaining bounded startup diagnostics. Neither
    /// a running process nor a successful launcher handoff proves a GUI is visible.
    @discardableResult
    public func launch(vcd: URL, saveFile: URL?, selection: [VCDVariable]? = nil,
                       endTime: UInt64 = 0, timescale: String? = nil) async throws -> WaveformLaunchResult {
        guard let exe = locator.locate(.gtkwave) else { throw WaveformError.gtkwaveMissing }
        let fm = FileManager.default
        guard fm.fileExists(atPath: vcd.path) else { throw WaveformError.missing(vcd) }
        if let saveFile, !fm.fileExists(atPath: saveFile.path) { throw WaveformError.missing(saveFile) }

        // Key by canonical file path, not source tab or inode: simulation replaces
        // the VCD on disk, and both design/testbench tabs target the same path.
        let key = vcd.resolvingSymlinksInPath().standardizedFileURL
        let reserved = lock.withLock { inFlight.insert(key).inserted }
        guard reserved else { return .launchInProgress }
        defer { lock.withLock { _ = inFlight.remove(key) } }

        if let existing = lock.withLock({ viewers[key] }) {
            let age = Self.heartbeatAge(existing)
            // A live directly launched process or a fresh Tcl heartbeat proves
            // that the existing viewer is still available. A handoff without
            // any heartbeat is ambiguous: do not create a second window.
            if existing.process.isRunning || (age.map { $0 < 5 } ?? false) ||
                (existing.handedOff && age == nil) {
                return try await Self.reload(existing)
            }
            lock.withLock { _ = viewers.removeValue(forKey: key) }
            try? fm.removeItem(at: existing.control)
        }

        let control = try Self.makeControlDirectory()
        var keepControl = false
        defer { if !keepControl { try? fm.removeItem(at: control) } }
        let process = Process()
        // Use documented short options, not the invalid single-dash long "-rcfile".
        var arguments = ["-f", vcd.path]
        // Keep generated configuration in the viewer's private directory.
        // Never overwrite a user's adjacent .ide.gtkw or .gtkwaverc file.
        var configuration = saveFile
        if let selection {
            let generated = control.appendingPathComponent("signals.gtkw")
            try Self.writeSaveFile(vcd: vcd, signals: selection, endTime: endTime,
                                   timescale: timescale, to: generated)
            configuration = generated
        }
        if let saveFile = configuration {
            arguments += ["-a", saveFile.path]
            let rcFile = control.appendingPathComponent("zoom.gtkwaverc")
            do {
                try "do_initial_zoom_fit 1\nzoom_base 2.0\n".write(to: rcFile, atomically: true, encoding: .utf8)
            } catch {
                throw WaveformError.launchFailed("Could not write GTKWave zoom configuration: \(error.localizedDescription)")
            }
            arguments += ["-r", rcFile.path]
        }

        arguments += ["-R", control.appendingPathComponent("reload.tcl").path, "-P", "500"]
        if exe.hasSuffix(".app") {
            // Prefer the bundle executable so we can track its actual lifetime.
            // Some distribution launchers hand off; the Tcl heartbeat covers that.
            if let executable = Bundle(url: URL(fileURLWithPath: exe))?.executableURL,
               fm.isExecutableFile(atPath: executable.path) {
                process.executableURL = executable
                process.arguments = arguments
            } else {
                process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                process.arguments = ["-n", "-a", exe, "--args"] + arguments
            }
        } else {
            process.executableURL = URL(fileURLWithPath: exe)
            process.arguments = arguments
        }
        process.currentDirectoryURL = vcd.deletingLastPathComponent()
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = locator.enrichedPath(base: environment["PATH"])
        process.environment = environment
        process.standardInput = FileHandle.nullDevice

        // Drain both streams continuously so verbose launchers cannot block on a
        // full pipe. Keep only the most recent 16 KiB for startup error reporting.
        let output = Pipe()
        let tail = Locked<Data>(Data())
        process.standardOutput = output
        process.standardError = output
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            tail.with { buffer in
                buffer.append(data)
                if buffer.count > 16_384 { buffer.removeFirst(buffer.count - 16_384) }
            }
        }
        do {
            try process.run()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            throw WaveformError.launchFailed("\(exe): \(error.localizedDescription)")
        }
        // Close the parent's writer; the launched process owns its duplicate.
        try? output.fileHandleForWriting.close()
        try await Task.sleep(nanoseconds: 1_000_000_000)
        if !process.isRunning {
            if process.terminationStatus != 0 || process.terminationReason != .exit {
                // Give the reader a bounded opportunity to consume the final bytes.
                try await Task.sleep(nanoseconds: 100_000_000)
                let diagnostic = String(decoding: tail.get, as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let detail = diagnostic.isEmpty ? "No startup diagnostic was emitted." : diagnostic
                throw WaveformError.launchFailed("\(exe) exited with status \(process.terminationStatus). \(detail)")
            }
            lock.withLock { viewers[key] = Viewer(process: process, control: control, handedOff: true) }
            keepControl = true
            return .handedOff
        }
        // Retain each live viewer independently; different VCDs can coexist.
        lock.withLock { viewers[key] = Viewer(process: process, control: control, handedOff: false) }
        keepControl = true
        return .running
    }

}
