import Foundation

public struct BuildRecord: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var stage: String
    public var started: Date
    public var duration: TimeInterval
    public var success: Bool
    public var summary: String
    public init(stage: String, started: Date, duration: TimeInterval, success: Bool, summary: String) {
        self.stage = stage; self.started = started; self.duration = duration; self.success = success; self.summary = summary
    }
}

public enum BuildHistory {
    static func url(_ root: URL) -> URL { root.appendingPathComponent(".fpga/history.json") }
    // Old projects also keep non-simulation data here. Never replace malformed
    // history, follow linked metadata or age out another workflow's records.
    private static func read(_ root: URL) throws -> (records: [BuildRecord], bytes: Data?) {
        let file = url(root)
        let fm = FileManager.default
        do {
            let directory = try fm.attributesOfItem(atPath: file.deletingLastPathComponent().path)
            guard directory[.type] as? FileAttributeType == .typeDirectory else { throw DocumentSafety.Failure.symbolicLink }
            let attrs = try fm.attributesOfItem(atPath: file.path)
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  (attrs[.referenceCount] as? NSNumber)?.intValue == 1 else { throw DocumentSafety.Failure.symbolicLink }
            guard ((attrs[.size] as? NSNumber)?.intValue ?? Int.max) <= 8 * 1024 * 1024 else {
                throw CocoaError(.fileReadTooLarge)
            }
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return ([], nil)
        }
        let data = try Data(contentsOf: file)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try decoder.decode([BuildRecord].self, from: data), data)
    }

    public static func load(_ root: URL) -> [BuildRecord] { (try? read(root).records) ?? [] }

    private static func update(_ root: URL, adding record: BuildRecord?, removing stage: String? = nil) throws {
        let lease = try ProjectRunLease(root)
        defer { withExtendedLifetime(lease) {} }
        let file = url(root)
        let (records, baseline) = try read(root)
        // Preserve fields from older versions even when BuildRecord does not model them.
        var rows = [[String: Any]]()
        if let baseline {
            guard let objects = try JSONSerialization.jsonObject(with: baseline) as? [[String: Any]],
                  objects.count == records.count else { throw CocoaError(.fileReadCorruptFile) }
            var count = 0
            for (item, object) in zip(records, objects) {
                if item.stage == stage { continue }
                if item.stage == record?.stage {
                    count += 1
                    if count >= 200 { continue }
                }
                rows.append(object)
            }
        }
        if let record {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let json = try JSONSerialization.jsonObject(with: encoder.encode(record)) as? [String: Any]
                else { throw CocoaError(.fileWriteUnknown) }
            rows.insert(json, at: 0)
        } else if rows.count == records.count { return }
        let data = try JSONSerialization.data(withJSONObject: rows, options: [.sortedKeys])
        guard data.count <= 8 * 1024 * 1024 else { throw CocoaError(.fileWriteOutOfSpace) }
        if let baseline {
            try DocumentSafety.save(data, to: file, expected: baseline)
        } else {
            try DocumentSafety.ensureSubdirectory(".fpga", in: root)
            try data.write(to: file, options: .withoutOverwriting)
        }
    }

    @discardableResult
    public static func append(_ record: BuildRecord, to root: URL) -> Bool {
        do { try update(root, adding: record); return true }
        catch { return false }
    }

    public static func simulationRecords(_ root: URL) -> [BuildRecord] {
        load(root).filter { $0.stage == "Simulation" }
    }
    public static func clearSimulations(_ root: URL) throws {
        try update(root, adding: nil, removing: "Simulation")
    }
    public static func clear(_ root: URL) {
        // Kept for legacy callers. Require a valid history before changing it.
        guard let existing = try? read(root), let bytes = existing.bytes else { return }
        try? DocumentSafety.save(Data("[]".utf8), to: url(root), expected: bytes)
    }
}

public enum ProjectTemplates {
    public static func identifier(_ s: String) -> String {
        var o = s.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") ? String($0) : "_" }.joined()
        if o.isEmpty || o.first!.isNumber { o = "m_" + o }
        if HDLLanguage.reserved.contains(o) { o = "m_" + o }
        return o
    }

    private static func write(_ s: String, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try s.write(to: url, atomically: true, encoding: .utf8)
    }

    public static func moduleSkeleton(_ name: String, systemVerilog: Bool = false) -> String {
        let t = systemVerilog ? "logic" : "wire"
        return "module \(name) (\n    input  \(t) a,\n    input  \(t) b,\n    output \(t) y\n);\n    assign y = a & b;\nendmodule\n"
    }

    public static func testbench(forSource text: String, url: URL) -> String? {
        VerilogParser.parse(text: text, url: url).modules.first.map { TestbenchTemplate.generate(for: $0) }
    }

    /// Creates `name/{src,testbench,simulation}` plus README. Existing folders are never forced into this layout.
    @discardableResult
    public static func createSimulationProject(name: String, in parent: URL, systemVerilog: Bool = false) throws -> URL {
        guard DocumentSafety.validName(name), parent.isFileURL else { throw DocumentSafety.Failure.invalidName }
        let id = identifier(name)
        let root = parent.appendingPathComponent(name, isDirectory: true)
        let fm = FileManager.default
        // mkdir with no intermediate creation is exclusive, including dangling links.
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        let ext = systemVerilog ? "sv" : "v"
        let source = moduleSkeleton(id, systemVerilog: systemVerilog)
        let src = try DocumentSafety.ensureSubdirectory("src", in: root)
        let tests = try DocumentSafety.ensureSubdirectory("testbench", in: root)
        try DocumentSafety.ensureSubdirectory("simulation", in: root)
        let design = src.appendingPathComponent("\(id).\(ext)")
        try Data(source.utf8).write(to: design, options: .withoutOverwriting)
        let testbench = """
        `timescale 1ns/1ps

        module \(id)_tb;
            reg a, b;
            wire y;
            integer i;
            \(id) dut (.a(a), .b(b), .y(y));

            initial begin
                $dumpfile("waveform.vcd");
                $dumpvars(0, \(id)_tb);
                for (i = 0; i < 4; i = i + 1) begin
                    {a, b} = i[1:0];
                    #10;
                    if (y !== (a & b))
                        $fatal(1, "AND mismatch for a=%b b=%b y=%b", a, b, y);
                end
                $display("PASS: all four input combinations");
                $finish;
            end
        endmodule

        """
        try Data(testbench.utf8).write(to: tests.appendingPathComponent("\(id)_tb.\(ext)"), options: .withoutOverwriting)
        let guide = "# \(name)\n\nOpen src/\(id).\(ext) and press ⌘R. The starter testbench checks all four AND gate inputs. Update its expected result when you change the design.\n"
        try Data(guide.utf8).write(to: root.appendingPathComponent("README.md"), options: .withoutOverwriting)
        return root
    }

    @discardableResult
    public static func createFPGAProject(config: FPGAProjectConfig, in parent: URL) throws -> URL {
        let root = parent.appendingPathComponent(config.name)
        guard !FileManager.default.fileExists(atPath: root.path) else {
            throw CocoaError(.fileWriteFileExists, userInfo: [NSLocalizedDescriptionKey: "A folder named '\(config.name)' already exists."])
        }
        let ext = config.language == "SystemVerilog" ? "sv" : "v"
        let top = """
        // Top-level module. Port names are placeholders; assign real pins in the Pin Planner.
        module \(config.top) (
            input  wire clk,
            input  wire rst_n,
            output wire [3:0] led
        );
            reg [25:0] counter;
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) counter <= 26'd0;
                else        counter <= counter + 26'd1;
            end
            assign led = counter[25:22];
        endmodule

        """
        let topURL = root.appendingPathComponent("src/\(config.top).\(ext)")
        try write(top, topURL)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("src/modules"), withIntermediateDirectories: true)
        try write(testbench(forSource: top, url: topURL) ?? "", root.appendingPathComponent("testbench/\(config.top)_tb.\(ext)"))
        for d in ["simulation", "build", "reports", "constraints"] { try FileManager.default.createDirectory(at: root.appendingPathComponent(d), withIntermediateDirectories: true) }
        try write("## Pin assignments are generated by the Pin Planner (⌘⇧K). Nothing here is a guess.\n", root.appendingPathComponent("constraints/pins.xdc"))
        try write("# \(config.name)\n\nTarget part: `\(config.part)`  \nTop module: `\(config.top)`\n", root.appendingPathComponent("README.md"))
        try config.save(to: root)
        return root
    }
}
