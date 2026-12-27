import XCTest
@testable import VerilogIDECore

final class WorkspaceSafetyTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RTL Lab \(UUID())", isDirectory: true)
    private let fm = FileManager.default

    override func setUpWithError() throws { try fm.createDirectory(at: folder, withIntermediateDirectories: false) }
    override func tearDownWithError() throws { try fm.removeItem(at: folder) }

    func testNewProjectRejectsEscapesCollisionsAndLinkedTestDirectory() throws {
        let parent = try DocumentSafety.ensureSubdirectory("parent", in: folder)
        for name in ["../escape", "sub/project", "", ".", "..", "/absolute", "a\nb"] {
            XCTAssertThrowsError(try ProjectTemplates.createSimulationProject(name: name, in: parent))
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path), ["parent"])
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: parent.path).isEmpty)
        let sentinel = Data("existing work".utf8)
        let item = parent.appendingPathComponent("project")
        try sentinel.write(to: item)
        XCTAssertThrowsError(try ProjectTemplates.createSimulationProject(name: "project", in: parent))
        XCTAssertEqual(try Data(contentsOf: item), sentinel)
        try fm.createSymbolicLink(at: parent.appendingPathComponent("testbench"), withDestinationURL: folder)
        XCTAssertThrowsError(try DocumentSafety.ensureSubdirectory("testbench", in: parent))
    }

    func testNewProjectBothLanguagesRunAndDetectWrongLogic() async throws {
        guard ToolLocator.shared.locate(.iverilog) != nil, ToolLocator.shared.locate(.vvp) != nil else {
            throw XCTSkip("Icarus required")
        }
        for (name, sv) in [("8 bit ALU", false), ("logic", true)] {
            let root = try ProjectTemplates.createSimulationProject(name: name, in: folder, systemVerilog: sv)
            defer { UserDefaults.standard.removeObject(forKey: SimulationCleanup.Manifest.key(root)) }
            let design = root.appendingPathComponent("src/\(ProjectTemplates.identifier(name)).\(sv ? "sv" : "v")")
            var options = SimulationOptions()
            options.languageStandard = sv ? "2012" : "2005"
            let manager = SimulationManager()
            let index = SourceIndex.build(root: root)
            XCTAssertEqual(TestbenchDetector.candidates(in: index).count, 1)
            let plan = try manager.plan(index: index, projectRoot: root, options: options)
            let result = await manager.execute(plan) { _ in }
            XCTAssertTrue(result.success, result.summary)
            XCTAssertNotNil(result.vcd)
            XCTAssertEqual(result.failureMarkers, 0)
            let broken = try String(contentsOf: design, encoding: .utf8).replacingOccurrences(of: "a & b", with: "a | b")
            try Data(broken.utf8).write(to: design)
            let second = try manager.plan(index: SourceIndex.build(root: root), projectRoot: root, options: options)
            let failure = await manager.execute(second) { _ in }
            XCTAssertFalse(failure.success)
            XCTAssertEqual(failure.compileExitCode, 0)
            XCTAssertNotEqual(failure.runExitCode, 0)
        }
    }

    func testHistoryRejectsCorruptionLinksAndConcurrentRun() throws {
        let old = BuildRecord(stage: "Simulation", started: Date(), duration: 0.25, success: true, summary: "ok")
        let root = try DocumentSafety.ensureSubdirectory("project", in: folder)
        let metadata = root.appendingPathComponent(".fpga")
        let history = metadata.appendingPathComponent("history.json")
        try fm.createSymbolicLink(at: metadata, withDestinationURL: folder)
        XCTAssertFalse(BuildHistory.append(old, to: root))
        XCTAssertThrowsError(try BuildHistory.clearSimulations(root))
        XCTAssertFalse(fm.fileExists(atPath: folder.appendingPathComponent("history.json").path))
        try fm.removeItem(at: metadata)
        let lock = try ProjectRunLease(root)
        withExtendedLifetime(lock) { XCTAssertFalse(BuildHistory.append(old, to: root)) }
        let other = try DocumentSafety.ensureSubdirectory("other", in: folder)
        XCTAssertTrue(BuildHistory.append(old, to: other))
        let otherFile = other.appendingPathComponent(".fpga/history.json")
        let bytes = Data("unexpected history".utf8)
        try bytes.write(to: otherFile)
        XCTAssertFalse(BuildHistory.append(old, to: other))
        XCTAssertEqual(try Data(contentsOf: otherFile), bytes)
        try fm.removeItem(at: otherFile)
        try fm.createSymbolicLink(at: otherFile, withDestinationURL: history)
        XCTAssertFalse(BuildHistory.append(old, to: other))
        XCTAssertFalse(fm.fileExists(atPath: history.path))
    }

    func testHistoryPreservesLegacyFieldsWhenRotatingSimulations() throws {
        let old = BuildRecord(stage: "Synthesis", started: Date(), duration: 1, success: true, summary: "legacy")
        let sim = BuildRecord(stage: "Simulation", started: Date(), duration: 1, success: true, summary: "ok")
        XCTAssertTrue(BuildHistory.append(old, to: folder))
        let file = folder.appendingPathComponent(".fpga/history.json")
        var record = try XCTUnwrap((JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]])?.first)
        record["vendor"] = "keep"
        var row = record
        row["stage"] = "Simulation"
        try JSONSerialization.data(withJSONObject: Array(repeating: row, count: 200) + [record]).write(to: file)
        XCTAssertTrue(BuildHistory.append(sim, to: folder))
        XCTAssertEqual(BuildHistory.simulationRecords(folder).count, 200)
        try BuildHistory.clearSimulations(folder)
        XCTAssertEqual(BuildHistory.load(folder).map(\.summary), ["legacy"])
        let retained = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [[String: Any]]
        XCTAssertEqual(retained?.first?["vendor"] as? String, "keep")
    }
}
