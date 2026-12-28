import Foundation

/// Project overrides live in local preferences, never inside an HDL checkout.
public struct SimulationPreferences: Codable, Equatable, Sendable {
    public var top = ""
    public var flags = ""
    public var includes = ""
    public var defines = ""
    public var sources = ""
    public var language = "2012"
    public var waveformDirectory = "simulation"
    public var timeout = 60.0
    public var retainRecentBuilds: Bool?
    // Optional additions preserve settings written by earlier builds.
    public var recentBuildLimit: Int?
    public var compileTimeout: Double?
    public var runtimeArguments: String?
    public var missingDump: DumpPolicy?

    public var buildLimit: Int { min(100, max(1, recentBuildLimit ?? 10)) }

    public static func overrides(_ root: URL, defaults: UserDefaults = .standard) -> Bool {
        defaults.data(forKey: key(root)) != nil
    }

    public init() {}

    private static func key(_ root: URL?) -> String {
        let path = root?.resolvingSymlinksInPath().standardizedFileURL.path ?? "defaults"
        return "verilogIDE.simulation.v1." + path
    }

    public static func load(for root: URL?, defaults: UserDefaults = .standard) -> Self {
        for key in [key(root), key(nil)] {
            if let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode(Self.self, from: data) {
                var scoped = saved
                // Pruning requires a deliberate choice in each project.
                if key == Self.key(nil) { scoped.retainRecentBuilds = nil }
                return scoped
            }
        }
        var legacy = Self()
        legacy.top = defaults.string(forKey: "defaultTestbench") ?? ""
        legacy.flags = defaults.string(forKey: "compilerFlags") ?? ""
        legacy.waveformDirectory = defaults.string(forKey: "waveformDir") ?? "simulation"
        if defaults.double(forKey: "simTimeout") > 0 { legacy.timeout = defaults.double(forKey: "simTimeout") }
        return legacy
    }

    public func save(for root: URL?, defaults: UserDefaults = .standard) throws {
        let settings = try options()
        if let root {
            let folder = settings.waveformDir.hasPrefix("/") ? URL(fileURLWithPath: settings.waveformDir)
                : root.appendingPathComponent(settings.waveformDir)
            guard DocumentSafety.contains(root, folder),
                  root.resolvingSymlinksInPath().path != folder.resolvingSymlinksInPath().path else {
                throw SimulationError.ioError("Choose a waveform folder inside this project.")
            }
        } else if settings.waveformDir.hasPrefix("/") {
            throw SimulationError.ioError("Use a relative waveform folder for project defaults.")
        }
        defaults.set(try JSONEncoder().encode(self), forKey: Self.key(root))
    }

    public static func reset(for root: URL, defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key(root))
    }

    public func options() throws -> SimulationOptions {
        var result = SimulationOptions()
        result.testbenchModule = top.trimmingCharacters(in: .whitespacesAndNewlines)
        result.languageStandard = language
        result.includeDirs = try Self.arguments(in: includes)
        result.defines = try Self.arguments(in: defines)
        result.orderedSources = try Self.arguments(in: sources)
        result.extraFlags = try Self.arguments(in: flags)
        result.waveformDir = waveformDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.waveformDir.isEmpty, timeout.isFinite, timeout > 0, timeout <= 3600 else {
            throw SimulationError.ioError("Check the waveform directory and timeout.")
        }
        result.timeoutSeconds = timeout
        result.compileTimeout = compileTimeout ?? 120
        result.plusargs = try Self.arguments(in: runtimeArguments ?? "")
        result.dumpPolicy = missingDump ?? .ask
        try result.validate()
        return result
    }

    /// Tokenize quotes and escapes only. No expansion, globbing or shell.
    public static func arguments(in input: String) throws -> [String] {
        var words: [String] = []
        var word = ""
        var quote: Character?
        var escaping = false
        var started = false
        for ch in input {
            if escaping { word.append(ch); escaping = false; continue }
            if ch == "\\", quote != "'" { escaping = true; started = true; continue }
            if let open = quote {
                if ch == open { quote = nil } else { word.append(ch) }
            } else if ch == "'" || ch == "\"" {
                quote = ch
                started = true
            } else if ch.isWhitespace {
                if started { words.append(word); word = ""; started = false }
            } else {
                word.append(ch)
                started = true
            }
        }
        guard quote == nil, !escaping, !input.contains("\0") else {
            throw SimulationError.ioError("Check quotes and escapes in Simulation settings.")
        }
        if started { words.append(word) }
        return words
    }
}

extension SimulationOptions {
    func validate() throws {
        guard ["2001", "2005", "2005-sv", "2009", "2012"].contains(languageStandard) else {
            throw SimulationError.ioError("Choose a supported Icarus language standard.")
        }
        if let top = testbenchModule, !top.isEmpty,
           top.range(of: #"^[A-Za-z_][A-Za-z0-9_$]*$"#, options: .regularExpression) == nil {
            throw SimulationError.ioError("Enter the top module name without a path or file extension.")
        }
        guard [compileTimeout, timeoutSeconds].allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 3600 }) else {
            throw SimulationError.ioError("Compile and runtime limits must be positive and at most 3,600 seconds.")
        }
        guard !waveformDir.isEmpty, waveformDir != ".", !waveformDir.contains("\0"),
              !waveformDir.split(separator: "/").contains("..") else {
            throw SimulationError.ioError("Use a project subfolder without parent traversal for waveform output.")
        }
        guard plusargs.allSatisfy({ $0.hasPrefix("+") && $0.count > 1 && !$0.contains("\0") }) else {
            throw SimulationError.ioError("Each runtime argument must start with +, such as +SEED=42.")
        }
        let managed = ["-o", "-f", "-c", "-s", "-M", "-N"]
        guard !extraFlags.contains(where: { flag in managed.contains(where: { flag.hasPrefix($0) }) }),
              !extraFlags.contains("--") else {
            throw SimulationError.ioError("Use the top and ordered sources fields. Remove output paths, file lists and top overrides from flags.")
        }
        guard !(orderedSources + includeDirs + extraFlags).contains(where: { $0.isEmpty || $0.contains("\0") }),
              defines.allSatisfy({ $0.range(of: #"^[A-Za-z_][A-Za-z0-9_$]*(?:=.*)?$"#, options: .regularExpression) != nil }) else {
            throw SimulationError.ioError("Check for empty paths and enter defines as NAME or NAME=value.")
        }
    }
}
