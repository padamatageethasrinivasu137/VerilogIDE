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

    public init() {}

    private static func key(_ root: URL?) -> String {
        let path = root?.resolvingSymlinksInPath().standardizedFileURL.path ?? "defaults"
        return "verilogIDE.simulation.v1." + path
    }

    public static func load(for root: URL?, defaults: UserDefaults = .standard) -> Self {
        for key in [key(root), key(nil)] {
            if let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode(Self.self, from: data) {
                return saved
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
        _ = try options()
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
