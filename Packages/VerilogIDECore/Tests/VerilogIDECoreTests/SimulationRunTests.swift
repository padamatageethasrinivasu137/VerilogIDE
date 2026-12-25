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
        UserDefaults.standard.removeObject(forKey: SimulationCleanup.Manifest.key(root))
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

    func testManualCleanupModesSizesAndEmptyContainers() async throws {
        let p = try plan()
        let outcome = try await run(p)
        let wave = try XCTUnwrap(outcome.vcd?.url)
        let fm = FileManager.default
        let build = try SimulationCleanup.preview(mode: .build, root: root, waveformDirectory: p.simulationDir)
        let waves = try SimulationCleanup.preview(mode: .waveforms, root: root, waveformDirectory: p.simulationDir)
        let all = try SimulationCleanup.preview(mode: .all, root: root, waveformDirectory: p.simulationDir)
        XCTAssertFalse(build.candidates.isEmpty)
        XCTAssertTrue(build.candidates.allSatisfy { $0.relativePath.hasPrefix("build") })
        XCTAssertEqual(waves.candidates.count, 1)
        XCTAssertEqual(waves.totalBytes, Int64(try Data(contentsOf: wave).count))
        XCTAssertEqual(all.totalBytes, build.totalBytes + waves.totalBytes)
        XCTAssertTrue(try SimulationCleanup.preview(mode: .waveforms, root: root, waveformDirectory: p.simulationDir, protecting: [wave]).candidates.isEmpty)
        XCTAssertTrue(SimulationCleanup.execute(build).skipped.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("build").path))
        XCTAssertTrue(fm.fileExists(atPath: wave.path))
        XCTAssertTrue(fm.fileExists(atPath: tb.path))
        XCTAssertEqual(SimulationCleanup.execute(waves).removed.count, 1)
        XCTAssertFalse(fm.fileExists(atPath: wave.path))
    }

    func testEmptyBuildParentsPreserveHiddenAndLateFiles() throws {
        let fm = FileManager.default
        let sim = root.appendingPathComponent("build/sim")
        try fm.createDirectory(at: sim, withIntermediateDirectories: true)
        let preview = try SimulationCleanup.preview(mode: .build, root: root, waveformDirectory: root.appendingPathComponent("simulation"))
        XCTAssertEqual(preview.candidates.map(\.relativePath), ["build/sim", "build"])
        let note = sim.appendingPathComponent(".keep")
        try Data("keep".utf8).write(to: note)
        XCTAssertTrue(SimulationCleanup.execute(preview).removed.isEmpty)
        XCTAssertTrue(fm.fileExists(atPath: note.path))
        XCTAssertTrue(try SimulationCleanup.preview(mode: .all, root: root, waveformDirectory: root.appendingPathComponent("simulation")).candidates.isEmpty)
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

    func testCollisionCleanAndSelectiveLegacyReview() async throws {
        let fm = FileManager.default
        let output = root.appendingPathComponent("simulation")
        let personal = output.appendingPathComponent("alu_4.vcd")
        let header = Data("$version Icarus Verilog $end\n".utf8)
        try header.write(to: personal)
        let first = try plan(name: "alu_4.vcd")
        let outcome = try await run(first)
        let actual = try XCTUnwrap(outcome.vcd?.url)
        XCTAssertEqual(actual.lastPathComponent, "wave-\(first.buildDir.lastPathComponent).vcd")
        let verified = try SimulationCleanup.verifiedPreview(root: root)
        XCTAssertTrue(verified.candidates.contains { $0.relativePath == "simulation/" + actual.lastPathComponent })
        XCTAssertFalse(verified.candidates.contains { $0.relativePath == "simulation/alu_4.vcd" })

        // A missing receipt must not grant permission based on a filename.
        UserDefaults.standard.removeObject(forKey: SimulationCleanup.Manifest.key(root))
        XCTAssertTrue(try SimulationCleanup.verifiedPreview(root: root).candidates.isEmpty)
        let old = output.appendingPathComponent("wave-20261225-210024-ee2f.vcd")
        try fm.copyItem(at: actual, to: old)
        let review = try SimulationCleanup.preview(root: root, waveformDirectory: output)
        XCTAssertTrue(review.candidates.contains { $0.relativePath == "simulation/alu_4.vcd" })
        XCTAssertTrue(review.selecting(IndexSet()).candidates.isEmpty)
        let row = try XCTUnwrap(review.candidates.firstIndex { $0.relativePath == "simulation/" + actual.lastPathComponent })
        let selected = review.selecting(IndexSet(integer: row))
        XCTAssertEqual(SimulationCleanup.execute(selected).removed, ["simulation/" + actual.lastPathComponent])
        XCTAssertEqual(try Data(contentsOf: personal), header)
        XCTAssertTrue(fm.fileExists(atPath: old.path))
        let older = try XCTUnwrap(review.candidates.firstIndex { $0.relativePath == "simulation/" + old.lastPathComponent })
        try header.write(to: old, options: .atomic)
        XCTAssertEqual(SimulationCleanup.execute(review.selecting(IndexSet(integer: older))).skipped.count, 1)
        XCTAssertEqual(try Data(contentsOf: old), header)
    }

    func testManifestProtectsEditedCopiedOpenAndUnknownFiles() async throws {
        let first = try plan(name: nil)
        let result = try await run(first)
        let wave = try XCTUnwrap(result.vcd?.url)
        let wrapper = try XCTUnwrap(first.wrapperFile)
        let fm = FileManager.default
        let copy = wave.deletingLastPathComponent().appendingPathComponent("personal.vcd")
        try fm.copyItem(at: wave, to: copy)
        let forged = first.buildDir.appendingPathComponent("manifest.json")
        try Data(#"{"owned":["simulation/personal.vcd"]}"#.utf8).write(to: forged)
        let original = try Data(contentsOf: copy)
        let preview = try SimulationCleanup.verifiedPreview(root: root)
        XCTAssertEqual(preview.candidates.count, 3)
        XCTAssertFalse(preview.candidates.contains { $0.relativePath.contains("personal") || $0.isDirectory })
        // Preserve an in-place change even when size and mtime are restored.
        let stamp = try fm.attributesOfItem(atPath: wave.path)[.modificationDate]
        var changed = original
        changed[changed.count - 1] = 32
        try changed.write(to: wave)
        if let stamp { try fm.setAttributes([.modificationDate: stamp], ofItemAtPath: wave.path) }
        let fresh = try SimulationCleanup.verifiedPreview(root: root, protecting: [wrapper])
        XCTAssertEqual(fresh.candidates.map(\.relativePath), ["build/sim/\(first.buildDir.lastPathComponent)/simulation.vvp"])
        let removed = SimulationCleanup.execute(preview, protecting: [wrapper])
        XCTAssertEqual(removed.removed.count, 1)
        XCTAssertEqual(removed.skipped.count, 2)
        XCTAssertEqual(try Data(contentsOf: wave), changed)
        XCTAssertEqual(try Data(contentsOf: copy), original)
        XCTAssertTrue(fm.fileExists(atPath: wrapper.path))
        XCTAssertTrue(fm.fileExists(atPath: forged.path))
        let key = SimulationCleanup.Manifest.key(root)
        UserDefaults.standard.set(Data("corrupt".utf8), forKey: key)
        XCTAssertTrue(try SimulationCleanup.verifiedPreview(root: root).candidates.isEmpty)
    }

    func testRetentionUsesOnlyVerifiedBuildsAndKeepsWaveforms() async throws {
        let fm = FileManager.default
        var plans: [SimulationPlan] = []
        for i in 0..<12 {
            let p = try plan(name: i == 0 ? nil : "wave\(i).vcd")
            let result = try await run(p)
            XCTAssertNotNil(result.vcd)
            plans.append(p)
        }
        let old = plans[0]
        let unknown = old.buildDir.appendingPathComponent("my.v")
        try Data("module keep; endmodule".utf8).write(to: unknown)
        let preview = try SimulationCleanup.verifiedPreview(root: root, keepingRecentBuilds: 10)
        XCTAssertEqual(preview.candidates.count, 4)
        XCTAssertFalse(preview.candidates.contains { $0.relativePath.hasSuffix(".vcd") })
        let result = SimulationCleanup.execute(preview)
        XCTAssertEqual(result.removed.count, 4)
        XCTAssertTrue(result.skipped.isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: plans[1].buildDir.path))
        XCTAssertTrue(fm.fileExists(atPath: unknown.path))
        XCTAssertTrue(plans.suffix(10).allSatisfy { fm.fileExists(atPath: $0.vvpFile.path) })
        XCTAssertTrue(plans.allSatisfy { fm.fileExists(atPath: $0.expectedVCD!.path) })
        XCTAssertTrue(try SimulationCleanup.verifiedPreview(root: root, keepingRecentBuilds: 10).candidates.isEmpty)
    }

    func testConcurrentRunAndCleanupAreExcludedAcrossManagers() async throws {
        let first = try plan()
        let success = try await run(first)
        XCTAssertTrue(success.success)
        let preview = try SimulationCleanup.verifiedPreview(root: root)
        XCTAssertFalse(preview.candidates.isEmpty)
        let held = try ProjectRunLease(root)
        defer { withExtendedLifetime(held) {} }
        XCTAssertThrowsError(try SimulationCleanup.verifiedPreview(root: root))
        XCTAssertThrowsError(try SimulationCleanup.preview(root: root, waveformDirectory: first.simulationDir))
        let blocked = SimulationCleanup.execute(preview)
        XCTAssertEqual(blocked.skipped.count, preview.candidates.count)
        XCTAssertTrue(blocked.removed.isEmpty)
        let other = SimulationManager()
        let second = try plan()
        let result = await other.execute(second) { _ in }
        XCTAssertFalse(result.success)
        XCTAssertFalse(FileManager.default.fileExists(atPath: second.buildDir.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.vvpFile.path))
    }

    func testVerifiedPreviewRejectsLinkAndReplacementAfterReview() async throws {
        let p = try plan()
        let result = try await run(p)
        let wave = try XCTUnwrap(result.vcd?.url)
        let fm = FileManager.default
        let preview = try SimulationCleanup.verifiedPreview(root: root)
        let elsewhere = root.appendingPathComponent("programs/real")
        try fm.moveItem(at: p.buildDir, to: elsewhere)
        try fm.createSymbolicLink(at: p.buildDir, withDestinationURL: elsewhere)
        let alias = root.appendingPathComponent("programs/link.vcd")
        try fm.linkItem(at: wave, to: alias)
        XCTAssertTrue(try SimulationCleanup.verifiedPreview(root: root).candidates.isEmpty)
        XCTAssertTrue(SimulationCleanup.execute(preview).removed.isEmpty)
        XCTAssertTrue(fm.fileExists(atPath: elsewhere.appendingPathComponent("simulation.vvp").path))
        XCTAssertEqual(try Data(contentsOf: wave), try Data(contentsOf: alias))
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
