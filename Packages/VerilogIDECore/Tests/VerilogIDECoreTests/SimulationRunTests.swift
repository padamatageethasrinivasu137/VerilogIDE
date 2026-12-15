import XCTest
@testable import VerilogIDECore

final class SimulationRunTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent("Run test \(UUID())", isDirectory: true)
    private var tb: URL { root.appendingPathComponent("tb/top_tb.sv") }
    private let manager = SimulationManager()

    override func setUpWithError() throws {
        let locator = ToolLocator()
        guard locator.locate(.iverilog) != nil, locator.locate(.vvp) != nil else { throw XCTSkip("Requires Icarus") }
        for folder in ["tb", "simulation", "programs"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
    }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    private func plan(name: String? = "wave.vcd", body: String = "#1 a=1; #2 $finish;",
                      timeout: Double = 10) throws -> SimulationPlan {
        let dump = name.map { "$dumpfile(\"\($0)\"); $dumpvars(0,top_tb);" } ?? ""
        let text = "module top_tb; reg a; initial begin \(dump) a=0; \(body) end endmodule"
        try Data(text.utf8).write(to: tb)
        var options = SimulationOptions()
        options.dumpPolicy = .generateWrapper
        options.testbenchModule = "top_tb"
        options.timeoutSeconds = timeout
        return try manager.plan(index: SourceIndex.build(root: root), projectRoot: root, options: options)
    }

    private func run(_ plan: SimulationPlan) async throws -> SimulationOutcome {
        let original = try Data(contentsOf: tb)
        let result = await manager.execute(plan) { _ in }
        XCTAssertEqual(try Data(contentsOf: tb), original)
        return result
    }

    func testUnownedFilesAndDirectoriesSurviveReruns() async throws {
        let folder = root.appendingPathComponent("simulation/wave.vcd")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let important = folder.appendingPathComponent("important.v")
        let content = Data("module valuable; endmodule".utf8)
        try content.write(to: important)
        let first = try await run(plan())
        let actual = try XCTUnwrap(first.vcd, first.vcdProblem ?? first.summary)
        XCTAssertNotEqual(actual.url.path, folder.path)
        XCTAssertEqual(try Data(contentsOf: important), content)
        let second = try await run(plan(body: "#4 a=1; #5 $finish;"))
        XCTAssertEqual(second.vcd?.url, actual.url)
        XCTAssertEqual(second.vcd?.endTime, 9)
        try content.write(to: actual.url)
        let third = try await run(plan())
        XCTAssertNotNil(third.vcd)
        XCTAssertNotEqual(third.vcd?.url, actual.url)
        XCTAssertEqual(try Data(contentsOf: actual.url), content)
        XCTAssertEqual(try Data(contentsOf: important), content)
        let unknown = root.appendingPathComponent("simulation/custom.vcd")
        try content.write(to: unknown)
        let fourth = try await run(plan(name: "custom.vcd"))
        XCTAssertNotNil(fourth.vcd)
        XCTAssertNotEqual(fourth.vcd?.url, unknown)
        XCTAssertEqual(try Data(contentsOf: unknown), content)
    }

    func testBadCompileTimeoutAndStopProtectPreviousWaveform() async throws {
        let first = try await run(plan())
        let url = try XCTUnwrap(first.vcd?.url, first.vcdProblem ?? first.summary)
        let bytes = try Data(contentsOf: url)
        let bad = try await run(plan(body: "bogus syntax;"))
        XCTAssertFalse(bad.success)
        XCTAssertFalse(bad.diagnostics.isEmpty)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        let stop = try plan()
        manager.beginPreparation()
        manager.stop()
        let cancelled = try await run(stop)
        XCTAssertTrue(cancelled.cancelled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: stop.buildDir.path))
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        let timeout = try await run(plan(body: "forever #1000 a=0;", timeout: 0.25))
        XCTAssertTrue(timeout.timedOut, timeout.summary)
        XCTAssertNil(timeout.vcd)
        XCTAssertEqual(try Data(contentsOf: url), bytes)
        let again = try await run(plan())
        XCTAssertEqual(again.vcd?.url, url)
    }

    func testWrapperNestedDumpAndTimeZero() async throws {
        let wrapped = try await run(plan(name: nil))
        XCTAssertNotNil(wrapped.vcd, wrapped.vcdProblem ?? wrapped.summary)
        let zero = try await run(plan(name: "8085/result.vcd", body: "#0 $finish;"))
        XCTAssertEqual(zero.vcd?.endTime, 0, zero.vcdProblem ?? zero.summary)
        XCTAssertEqual(zero.vcd?.url.path, root.appendingPathComponent("simulation/8085/result.vcd").standardizedFileURL.path)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: root.path).contains { $0.hasPrefix(".verilogide-run-") })
    }

    func testLinkedParentsAndRunReuseRefused() async throws {
        let fm = FileManager.default
        let programs = root.appendingPathComponent("programs")
        let link = root.appendingPathComponent("build")
        try fm.createSymbolicLink(at: link, withDestinationURL: programs)
        let blocked = try await run(plan())
        XCTAssertFalse(blocked.success)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: programs.path), [])
        try fm.removeItem(at: link)
        let once = try plan()
        let original = try await run(once)
        XCTAssertTrue(original.success)
        let duplicate = try await run(once)
        XCTAssertFalse(duplicate.success)
        XCTAssertThrowsError(try plan(name: "../programs/data"))
        XCTAssertThrowsError(try plan(name: programs.appendingPathComponent("data").path))
    }

    func testCancelledHandleDoesNotLaunch() async throws {
        let handle = VerilogIDECore.ProcessHandle()
        handle.terminate()
        let file = root.appendingPathComponent("should-not-exist")
        let result = await ProcessRunner.run(executable: "/usr/bin/touch", arguments: [file.path], handle: handle)
        XCTAssertTrue(result.cancelled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testProjectPreferencesAndQuotedCompilerArguments() async throws {
        let suite = "VerilogIDE.test.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("-Wall", forKey: "compilerFlags")
        var config = SimulationPreferences.load(for: root, defaults: defaults)
        XCTAssertEqual(config.flags, "-Wall")
        config.top = "top_tb"
        config.flags = "-Wall '-DOTHER=7'"
        config.defines = "WIDTH=8"
        config.includes = #""include files""#
        config.sources = #""tb/top_tb.sv""#
        config.waveformDirectory = "simulation output"
        try config.save(for: root, defaults: defaults)
        let other = root.appendingPathComponent("unrelated")
        XCTAssertEqual(SimulationPreferences.load(for: other, defaults: defaults).flags, "-Wall")
        XCTAssertThrowsError(try SimulationPreferences.arguments(in: #"-DABC "unterminated"#))
        XCTAssertEqual(try SimulationPreferences.arguments(in: #"a\ b '$HOME' "$(echo hi)""#), ["a b", "$HOME", "$(echo hi)"])
        let headers = root.appendingPathComponent("include files")
        try FileManager.default.createDirectory(at: headers, withIntermediateDirectories: false)
        try Data("`define TOTAL 15\n".utf8).write(to: headers.appendingPathComponent("value.svh"))
        let source = """
        `include "value.svh"
        module top_tb;
          logic a;
          initial begin
            $dumpfile("./test.vcd"); $dumpvars(0,top_tb);
            if (`OTHER + `WIDTH != `TOTAL) $fatal;
            a=0; #1 a=1; #2 $finish;
          end
        endmodule
        """
        try Data(source.utf8).write(to: tb)
        let options = try SimulationPreferences.load(for: root, defaults: defaults).options()
        let index = SourceIndex.build(root: root)
        let plan = try manager.plan(index: index, projectRoot: root, options: options)
        XCTAssertTrue(plan.compileArguments.contains("include files"))
        let result = try await run(plan)
        XCTAssertEqual(result.vcd?.endTime, 3, result.summary)
        var invalid = options
        invalid.orderedSources = ["../unsafe.sv"]
        XCTAssertThrowsError(try manager.plan(index: index, projectRoot: root, options: invalid))
        invalid = options
        invalid.extraFlags = ["-o", "tb/top_tb.sv"]
        XCTAssertThrowsError(try manager.plan(index: index, projectRoot: root, options: invalid))
        SimulationPreferences.reset(for: root, defaults: defaults)
        XCTAssertEqual(SimulationPreferences.load(for: root, defaults: defaults).flags, "-Wall")
    }

    func testStopWhileRunningThenRerun() async throws {
        let active = try plan(body: "$display(\"STARTED\"); $fflush(); forever #1 a=0;")
        let owner = manager
        let result = await owner.execute(active) { line in
            if line.text.contains("STARTED") { owner.stop() }
        }
        XCTAssertTrue(result.cancelled, result.summary)
        XCTAssertNil(result.vcd)
        let next = try await run(plan())
        XCTAssertEqual(next.vcd?.endTime, 3)
    }

    func testProcessCaptureIsBoundedPerStream() async throws {
        let result = await ProcessRunner.run(executable: "/usr/bin/awk",
            arguments: ["BEGIN {for(i=1;i<=100000;i++) print i; print 42 > \"/dev/stderr\"}"],
            cwd: root, timeout: 5, captureLimit: 1024)
        XCTAssertTrue(result.succeeded)
        XCTAssertTrue(result.stdout.contains("Output truncated"))
        XCTAssertLessThan(result.stdout.utf8.count, 1100)
        XCTAssertTrue(result.stderr.contains("42"))
    }
}
