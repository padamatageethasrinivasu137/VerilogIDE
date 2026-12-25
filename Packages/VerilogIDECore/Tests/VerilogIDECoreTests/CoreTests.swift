import XCTest
@testable import VerilogIDECore

final class CoreTests: XCTestCase {
    let base = URL(fileURLWithPath: "/proj")

    func testExplorerAutomaticAndSavedWidths() {
        typealias Split = WorkspaceSidebarLayout
        XCTAssertEqual(Split(availableWidth: 1280, preferredWidth: Split.automaticWidth).width, 333)
        XCTAssertEqual(Split(availableWidth: 960, preferredWidth: 0).width, 250)
        XCTAssertEqual(Split(availableWidth: 1280, preferredWidth: 260).width, 260)
        XCTAssertEqual(Split(availableWidth: 1280, preferredWidth: .nan).width, 333)
        XCTAssertEqual(Split(availableWidth: 2000, preferredWidth: 0).width, 420)
        XCTAssertEqual(Split(availableWidth: 960, preferredWidth: 1).width, 210)
    }

    func testExplorerDividerBoundsAndRestore() {
        let narrow = WorkspaceSidebarLayout(availableWidth: 800, preferredWidth: 410)
        XCTAssertEqual(narrow.handleWidth, 7)
        XCTAssertEqual(narrow.width, 353)
        XCTAssertEqual(narrow.adjusted(by: -24), 329)
        XCTAssertEqual(narrow.adjusted(by: 24), 353)
        XCTAssertEqual(narrow.adjusted(by: -1000), 210)
        XCTAssertEqual(narrow.adjusted(by: .nan), 353)
        XCTAssertEqual(WorkspaceSidebarLayout(availableWidth: 1280, preferredWidth: 410).width, 410)
        for total in [0.0, 439, 440, 442, 447, 600, 657, 960, 1280] {
            let split = WorkspaceSidebarLayout(availableWidth: total, preferredWidth: 500)
            XCTAssertGreaterThanOrEqual(split.width, 0)
            XCTAssertGreaterThanOrEqual(total - split.width - split.handleWidth, min(total, 440))
        }
    }

    func testIcarusDiagnostics() {
        let out = """
        src/mux2.v:9: syntax error
        src/mux2.v:8: error: Syntax error in continuous assignment
        testbench/mux2_tb.v:4: error: 'a' has already been declared in this scope.
        src/mux2.v:3:      : It was declared here as a net.
        /tmp/w.v:3: Include file nope.vh not found
        /tmp/u.v:5: warning: something odd
        """
        let d = DiagnosticParser.parseIcarus(out, baseDir: base)
        XCTAssertEqual(d.count, 6)
        XCTAssertEqual(d[0].file, "/proj/src/mux2.v"); XCTAssertEqual(d[0].line, 9); XCTAssertEqual(d[0].severity, .error)
        XCTAssertEqual(d[3].severity, .note)
        XCTAssertEqual(d[5].severity, .warning)
    }

    func testVivadoDiagnostics() {
        let d = DiagnosticParser.parseVivado("ERROR: [Synth 8-439] module 'x' not found [/p/src/a.v:12]\nWARNING: [Synth 8-3331] unused", baseDir: base)
        XCTAssertEqual(d.count, 2); XCTAssertEqual(d[0].line, 12); XCTAssertFalse(d[1].hasLocation)
    }

    func testParserAndTestbenchDetection() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("vide-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("src"), withIntermediateDirectories: true)
        try "module mux2(input wire a, input wire b, input wire sel, output wire y); assign y = sel ? b : a; endmodule"
            .write(to: dir.appendingPathComponent("src/mux2.v"), atomically: true, encoding: .utf8)
        try "module mux2_tb; reg a,b,sel; wire y; mux2 dut(.a(a),.b(b),.sel(sel),.y(y)); initial begin $dumpfile(\"w.vcd\"); $dumpvars(0, mux2_tb); #10 $finish; end endmodule"
            .write(to: dir.appendingPathComponent("src/mux2_tb.v"), atomically: true, encoding: .utf8)
        let idx = SourceIndex.build(root: dir)
        XCTAssertEqual(idx.module(named: "mux2")?.ports.map(\.name), ["a", "b", "sel", "y"])
        let c = TestbenchDetector.candidates(in: idx)
        XCTAssertEqual(c.map { $0.module.name }, ["mux2_tb"])
        XCTAssertEqual(idx.module(named: "mux2_tb")?.dumpfileName, "w.vcd")
        XCTAssertEqual(idx.dependencies(of: "mux2_tb")?.files.count, 2)
    }

    func testPartParsing() {
        XCTAssertEqual(XilinxPart.parse("XC7A35TCPG236-1")?.familyName, "Artix-7")
        XCTAssertEqual(XilinxPart.parse("xczu7ev-ffvc1156-2-e")?.familyName, "Zynq UltraScale+ MPSoC / RFSoC")
        XCTAssertTrue(XilinxPart.parse("xc6slx9-2csg324")?.isLegacyISE ?? false)
        XCTAssertNil(XilinxPart.parse("ti60f225"))
    }

    func testVivadoUtilization() {
        let rpt = """
        | Site Type             | Used | Fixed | Prohibited | Available | Util% |
        | Slice LUTs*           |   43 |     0 |          0 |     20800 |  0.21 |
        |   LUT as Logic        |   43 |     0 |          0 |     20800 |  0.21 |
        | Slice Registers       |   26 |     0 |          0 |     41600 |  0.06 |
        """
        let r = ReportParsers.vivadoUtilization(rpt, stage: .synthesis)
        XCTAssertEqual(r.map(\.name), ["Slice LUTs", "Slice Registers"]); XCTAssertEqual(r[0].used, 43); XCTAssertEqual(r[0].available, 20800)
    }

    func testTimingSummary() {
        let t = """
            WNS(ns)      TNS(ns)  TNS Failing Endpoints  TNS Total Endpoints      WHS(ns)      THS(ns)  THS Failing Endpoints  THS Total Endpoints
            -------      -------  ---------------------  -------------------      -------      -------  ---------------------  -------------------
              7.512        0.000                      0                   26        0.151        0.000                      0                   26
        All user specified timing constraints are met.
        """
        let s = ReportParsers.vivadoTimingSummary(t)
        XCTAssertEqual(s.wns, 7.512); XCTAssertEqual(s.failingSetupEndpoints, 0); XCTAssertEqual(s.constraintsMet, true)
    }

    func testXDCRoundTripAndValidation() {
        let a = [PinAssignment(port: "led[0]", pin: "H17", ioStandard: "LVCMOS33")]
        let text = XDC.render(part: "xc7a35tcpg236-1", assignments: a, clocks: [ClockConstraint(port: "clk", periodNs: 10, name: "sys_clk")])
        XCTAssertEqual(XDC.parseAssignments(text, includeCommented: false), a)
        let ports = [VerilogPort(name: "led", direction: .output, range: "[3:0]", width: 4)]
        var cfg = FPGAProjectConfig(name: "p", part: "xc7a35tcpg236-1", top: "top"); cfg.pinAssignments = a + [PinAssignment(port: "led[1]", pin: "H17", ioStandard: "LVCMOS33")]
        let d = ConstraintCheck.validate(config: cfg, topPorts: ports, db: nil, constraintsURL: URL(fileURLWithPath: "/p.xdc"))
        XCTAssertTrue(d.contains { $0.message.contains("assigned to both") })
    }

    func testHardwareDetectNeedsIDCode() {
        let out = "index 0:\n\tidcode 0x362d093\n\tmanufacturer xilinx\n\tmodel  xc7a35\n"
        let devs = HardwareManager.parseDetect(out)
        XCTAssertEqual(devs.count, 1)
        XCTAssertEqual(HardwareManager.verify(part: XilinxPart.parse("xc7a35tcpg236-1")!, devices: devs), .match("xc7a35 (idcode 0x362d093)"))
        XCTAssertTrue(HardwareManager.parseDetect("Jtag frequency : requested 6.00MHz").isEmpty)
    }

    func testSimulationPlanConstrainsGeneratedFilesToProject() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vide-sim-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("testbench"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("simulation"), withIntermediateDirectories: true)
        let source = "module mux2(input wire a, output wire y); assign y = a; endmodule"
        let testbench = "module mux2_tb; reg a; wire y; mux2 dut(.a(a), .y(y)); initial begin $dumpfile(\"waveform.vcd\"); $dumpvars(0, mux2_tb); #10 $finish; end endmodule"
        try source.write(to: root.appendingPathComponent("src/mux2.v"), atomically: true, encoding: .utf8)
        try testbench.write(to: root.appendingPathComponent("testbench/mux2_tb.v"), atomically: true, encoding: .utf8)

        let locator = ToolLocator()
        locator.setOverride("/usr/bin/true", for: .iverilog)
        locator.setOverride("/usr/bin/true", for: .vvp)
        let index = SourceIndex.build(root: root)
        var options = SimulationOptions()
        options.testbenchModule = "mux2_tb"
        let plan = try SimulationManager(locator: locator).plan(index: index, projectRoot: root, options: options)

        XCTAssertEqual(plan.sourceFiles.count, 2)
        XCTAssertEqual(plan.simulationDir.standardizedFileURL, root.appendingPathComponent("simulation").standardizedFileURL)
        XCTAssertEqual(plan.expectedVCD?.standardizedFileURL, root.appendingPathComponent("simulation/waveform.vcd").standardizedFileURL)
        XCTAssertTrue(plan.buildDir.path.hasPrefix(root.path + "/build/sim/"))
    }

    func testSimulationPlanRejectsWaveformOutsideCleanDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("vide-sim-unsafe-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("testbench"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("simulation"), withIntermediateDirectories: true)
        try "module mux2(input wire a, output wire y); assign y = a; endmodule"
            .write(to: root.appendingPathComponent("src/mux2.v"), atomically: true, encoding: .utf8)
        let testbench = "module mux2_tb; reg a; wire y; mux2 dut(.a(a), .y(y)); initial begin $dumpfile(\"../unsafe.vcd\"); $dumpvars(0, mux2_tb); #10 $finish; end endmodule"
        try testbench.write(to: root.appendingPathComponent("testbench/mux2_tb.v"), atomically: true, encoding: .utf8)

        let locator = ToolLocator()
        locator.setOverride("/usr/bin/true", for: .iverilog)
        locator.setOverride("/usr/bin/true", for: .vvp)
        var options = SimulationOptions()
        options.testbenchModule = "mux2_tb"
        XCTAssertThrowsError(try SimulationManager(locator: locator).plan(
            index: SourceIndex.build(root: root), projectRoot: root, options: options
        ))
    }

    func testTestbenchTemplate() {
        let m = VerilogParser.parse(text: "module c(input clk, input rst_n, input [3:0] d, output reg [3:0] q); endmodule", url: base).modules[0]
        let t = TestbenchTemplate.generate(for: m)
        XCTAssertTrue(t.contains("$dumpvars(0, c_tb)")); XCTAssertTrue(t.contains("always #5 clk"))
    }
    func testSimulationHistoryClearPreservesLegacyRecords() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date()
        BuildHistory.append(BuildRecord(stage: "Synthesis", started: now, duration: 1, success: true, summary: "legacy"), to: root)
        BuildHistory.append(BuildRecord(stage: "Simulation", started: now, duration: 1, success: true, summary: "rtl"), to: root)
        XCTAssertEqual(BuildHistory.simulationRecords(root).map(\.summary), ["rtl"])
        try BuildHistory.clearSimulations(root)
        XCTAssertEqual(BuildHistory.load(root).map(\.summary), ["legacy"])
        let file = root.appendingPathComponent(".fpga/history.json")
        let invalid = Data("invalid history".utf8)
        try invalid.write(to: file)
        XCTAssertThrowsError(try BuildHistory.clearSimulations(root))
        XCTAssertEqual(try Data(contentsOf: file), invalid)
    }
    func testProjectRootAndTestbenchDetectionAcrossSiblingFolders() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let project = root.appendingPathComponent("Project", isDirectory: true)
        let src = project.appendingPathComponent("RTL/nested", isDirectory: true)
        let tb = project.appendingPathComponent("Test Bench", isDirectory: true)
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        try fm.createDirectory(at: tb, withIntermediateDirectories: true)
        let file = src.appendingPathComponent("leaf.v")
        try "module leaf(input a, output y); assign y = a; endmodule".write(to: file, atomically: true, encoding: .utf8)
        try "module wrapper(input a, output y); leaf dut(a,y); endmodule".write(to: src.appendingPathComponent("wrapper.v"), atomically: true, encoding: .utf8)
        let tbFile = tb.appendingPathComponent("simulation.sv")
        try "module simulation; reg a; wire y; wrapper uut(a,y); initial begin a=0; #10 $finish; end endmodule".write(to: tbFile, atomically: true, encoding: .utf8)
        try "module standalone; initial begin #10 $finish; end endmodule".write(to: tb.appendingPathComponent("standalone.v"), atomically: true, encoding: .utf8)
        try "module test_design(input clk); initial begin end endmodule".write(to: src.appendingPathComponent("test_design.v"), atomically: true, encoding: .utf8)
        XCTAssertEqual(SourceIndex.projectRoot(for: file, workspaceRoots: []).path, project.path)
        XCTAssertEqual(SourceIndex.projectRoot(for: tbFile, workspaceRoots: [root]).path, project.path)
        XCTAssertEqual(SourceIndex.projectRoot(for: file, workspaceRoots: [root, src]).path, src.path)
        let alias = root.appendingPathComponent("project-alias")
        try fm.createSymbolicLink(at: alias, withDestinationURL: project)
        let aliasFile = alias.appendingPathComponent("RTL/nested/leaf.v")
        XCTAssertEqual(
            SourceIndex.projectRoot(for: aliasFile, workspaceRoots: [project]).resolvingSymlinksInPath().path,
            project.resolvingSymlinksInPath().path
        )
        let index = SourceIndex.build(root: project)
        let candidates = TestbenchDetector.candidates(in: index)
        XCTAssertEqual(Set(candidates.map { $0.module.name }), Set(["simulation", "standalone"]))
        let simulation = try XCTUnwrap(index.module(named: "simulation"))
        XCTAssertTrue(index.instantiates("leaf", from: simulation))
        XCTAssertFalse(index.instantiates("standalone", from: simulation))
        XCTAssertEqual(index.dependencies(of: "simulation")?.files.count, 3)
    }
    func testWaveformLaunchReportsEarlyFailureAndUsesDocumentedFlags() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("wave launch \(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let vcd = root.appendingPathComponent("test.vcd")
        let save = root.appendingPathComponent("test.gtkw")
        try Data().write(to: vcd)
        try Data().write(to: save)
        let launcher = root.appendingPathComponent("fake-gtkwave")
        let script = """
        #!/bin/sh
        if [ "$1" != "-f" ] || [ ! "$2" -ef "$PWD/test.vcd" ] || [ "$3" != "-a" ] || [ ! "$4" -ef "$PWD/test.gtkw" ] || [ "$5" != "-r" ] || [ ! -f "$6" ]; then
            echo 'unexpected launch arguments' >&2
            exit 9
        fi
        echo 'mock GTK initialization failed' >&2
        exit 7
        """
        try script.write(to: launcher, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        let locator = ToolLocator()
        locator.setOverride(launcher.path, for: .gtkwave)
        do {
            _ = try await WaveformManager(locator: locator).launch(vcd: vcd, saveFile: save)
            XCTFail("A failed launcher must not report success")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("status 7"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("mock GTK initialization failed"), error.localizedDescription)
        }
        try "#!/bin/sh\nexit 0\n".write(to: launcher, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        let result = try await WaveformManager(locator: locator).launch(vcd: vcd, saveFile: save)
        if case .handedOff = result {} else { XCTFail("An early successful exit is only a handoff") }
    }
    func testWaveformViewerReuseByCanonicalVCDPath() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let vcd = root.appendingPathComponent("waveform.vcd")
        let alias = root.appendingPathComponent("alias.vcd")
        try Data().write(to: vcd)
        try fm.createSymbolicLink(at: alias, withDestinationURL: vcd)
        let launcher = root.appendingPathComponent("fake-gtkwave")
        // A zero-exit launcher simulates a detached viewer; it must never be
        // mistaken for a confirmed GUI or cause another launch for this path.
        try "#!/bin/sh\nprintf 'launch\\n' >> launches.txt\nexit 0\n".write(to: launcher, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launcher.path)
        let locator = ToolLocator()
        locator.setOverride(launcher.path, for: .gtkwave)
        let manager = WaveformManager(locator: locator)
        XCTAssertNil(manager.viewerProcessIdentifier(for: vcd))
        let first = try await manager.launch(vcd: vcd, saveFile: nil)
        if case .handedOff = first {} else { XCTFail("Expected handoff") }
        XCTAssertNil(manager.viewerProcessIdentifier(for: vcd), "Exited launchers must not be activated by stale PID")
        // Replace the same VCD path, just as a new simulation does.
        try Data("new waveform".utf8).write(to: vcd, options: .atomic)
        let second = try await manager.launch(vcd: alias, saveFile: nil)
        if case .reusedNeedsManualReload = second {} else { XCTFail("Expected reuse without an acknowledged reload") }
        let launches = try String(contentsOf: root.appendingPathComponent("launches.txt"), encoding: .utf8)
        XCTAssertEqual(launches, "launch\n")
        let other = root.appendingPathComponent("other.vcd")
        try Data().write(to: other)
        _ = try await manager.launch(vcd: other, saveFile: nil)
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("launches.txt"), encoding: .utf8), "launch\nlaunch\n")
    }
    func testWaveformSaveFileInitialZoomFallback() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let vcd = root.appendingPathComponent("test.vcd")
        let save = root.appendingPathComponent("test.gtkw")
        let z = WaveformManager.initialZoom(endTime: 165_000, timescale: "1ps", paneWidth: 900)
        XCTAssertEqual(pow(2, -z) * 900 / 200, 165_000, accuracy: 0.01)
        XCTAssertEqual(WaveformManager.initialZoom(endTime: 100, timescale: "10ns", paneWidth: 200), -log2(1000), accuracy: 0.0001)
        try WaveformManager.writeSaveFile(vcd: vcd, signals: [], endTime: 165_000, timescale: "1ps", to: save)
        let text = try String(contentsOf: save, encoding: .utf8)
        XCTAssertTrue(text.contains("[timestart] 0"))
        XCTAssertTrue(text.contains("[timeend] 165000"))
        XCTAssertTrue(text.contains("*-15."), text)
    }
    func testDocumentSafetyRejectsExternalChangeAndBinary() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("rtl.v")
        let original = Data("module rtl; endmodule\n".utf8)
        try original.write(to: file)
        let document = try DocumentSafety.read(file)
        XCTAssertEqual(document.data, original)
        try DocumentSafety.save(Data("new\n".utf8), to: file, expected: original)
        XCTAssertThrowsError(try DocumentSafety.save(original, to: file, expected: original))
        XCTAssertEqual(try Data(contentsOf: file), Data("new\n".utf8))
        let alias = root.appendingPathComponent("alias.v")
        try fm.createSymbolicLink(at: alias, withDestinationURL: file)
        XCTAssertThrowsError(try DocumentSafety.save(original, to: alias, expected: Data("new\n".utf8)))
        let binary = root.appendingPathComponent("binary")
        try Data([0, 1, 2]).write(to: binary)
        XCTAssertThrowsError(try DocumentSafety.read(binary))
        XCTAssertFalse(DocumentSafety.validName("../bad"))
        XCTAssertFalse(DocumentSafety.validName("bad\nname"))
        XCTAssertTrue(DocumentSafety.validName("notes.txt"))
        XCTAssertTrue(DocumentSafety.contains(root, file))
        XCTAssertFalse(DocumentSafety.contains(root, URL(fileURLWithPath: root.path + "-other/x")))
    }
    func testEditorLineMapUnicodeCRLFAndTrailingLine() {
        let map = EditorLineMap("a😀\r\nb\n")
        XCTAssertEqual(map.starts, [0, 5, 7])
        XCTAssertEqual(map.range(forLine: 2), NSRange(location: 5, length: 2))
        XCTAssertEqual(map.range(forLine: 3), NSRange(location: 7, length: 0))
        XCTAssertEqual(map.position(at: 6).line, 2)
        XCTAssertEqual(map.position(at: 6).column, 2)
        XCTAssertEqual(EditorLineMap("x\ry").starts, [0, 2])
        XCTAssertEqual(EditorLineMap("").range(forLine: 100), NSRange(location: 0, length: 0))
    }
    func testAutomaticPanelTracksWorkspaceAndKeepsCustomHeight() {
        for height in [576.0, 796, 1040, 1400] {
            let split = WorkspacePanelLayout(availableHeight: height, preferredPanelHeight: 0, isVisible: true)
            XCTAssertEqual(split.panelHeight / (height - 39), 0.36, accuracy: 0.001)
            XCTAssertEqual(split, WorkspacePanelLayout(availableHeight: height, preferredPanelHeight: .nan, isVisible: true))
            XCTAssertEqual(WorkspacePanelLayout(availableHeight: height, preferredPanelHeight: 280, isVisible: true).panelHeight, 280)
        }
    }

    func testPanelDragPastBoundsAndHiddenPanel() {
        let split = WorkspacePanelLayout(availableHeight: 800, preferredPanelHeight: 0, isVisible: true)
        XCTAssertEqual(split.adjusted(by: -1000).panelHeight, 176)
        XCTAssertEqual(split.adjusted(by: 1000).editorHeight, 220)
        XCTAssertEqual(split.adjusted(by: 24).panelHeight, split.panelHeight + 24)
        XCTAssertEqual(split.adjusted(by: .nan), split)
        let hidden = WorkspacePanelLayout(availableHeight: 800, preferredPanelHeight: 300, isVisible: false)
        XCTAssertEqual(hidden.adjusted(by: 24), hidden)
    }

    func testWorkspacePanelLayoutSharesHeightAndRespectsBounds() {
        let initial = WorkspacePanelLayout(availableHeight: 700, preferredPanelHeight: 280, isVisible: true)
        XCTAssertEqual(initial.panelHeight, 280)
        XCTAssertEqual(initial.editorHeight, 412)
        XCTAssertEqual(initial.handleHeight, 8)
        let resized = WorkspacePanelLayout(availableHeight: 440, preferredPanelHeight: 280, isVisible: true)
        XCTAssertEqual(resized.editorHeight, 220)
        XCTAssertEqual(resized.panelHeight, 212)
        XCTAssertEqual(WorkspacePanelLayout(availableHeight: 700, preferredPanelHeight: 280, isVisible: true), initial)
        let collapsed = WorkspacePanelLayout(availableHeight: 700, preferredPanelHeight: 280, isVisible: false)
        XCTAssertEqual(collapsed.editorHeight, 700)
        XCTAssertEqual(collapsed.panelHeight, 0)
        XCTAssertEqual(collapsed.handleHeight, 0)
        for height in [0.0, 4, 80, 250, 400, 600, 1400] {
            for preference in [-100.0, 0, 280, 9000, .infinity, .nan] {
                let layout = WorkspacePanelLayout(availableHeight: height, preferredPanelHeight: preference, isVisible: true)
                XCTAssertGreaterThanOrEqual(layout.editorHeight, 0)
                XCTAssertGreaterThanOrEqual(layout.panelHeight, 0)
                XCTAssertEqual(layout.editorHeight + layout.panelHeight + layout.handleHeight, height, accuracy: 0.001)
            }
        }
    }
    func testWorkspaceSnapshotRenameAndVisibleRows() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let src = root.appendingPathComponent("src", isDirectory: true)
        let mux = src.appendingPathComponent("mux", isDirectory: true)
        try fm.createDirectory(at: mux, withIntermediateDirectories: true)
        let old = mux.appendingPathComponent("mux2.v")
        let new = mux.appendingPathComponent("mux3.v")
        try Data("module mux2; endmodule".utf8).write(to: old)
        let expanded: Set<URL> = [src, mux]
        let before = WorkspaceFileNode.load(root)
        XCTAssertEqual(before.visibleRows(expandedDirectories: expanded).map(\.node.name), ["src", "mux", "mux2.v"])
        XCTAssertEqual(before.visibleRows(expandedDirectories: expanded).map(\.depth), [0, 1, 2])
        try fm.moveItem(at: old, to: new)
        let after = WorkspaceFileNode.load(root)
        XCTAssertEqual(before.id, after.id)
        XCTAssertNotEqual(before, after, "A changed descendant must invalidate its ancestor snapshot")
        XCTAssertEqual(after.visibleRows(expandedDirectories: expanded).map(\.node.name), ["src", "mux", "mux3.v"])
        XCTAssertEqual(after.visibleRows(expandedDirectories: [src]).map(\.node.name), ["src", "mux"])
        XCTAssertEqual(after, WorkspaceFileNode.load(root), "An unchanged watcher refresh must compare equal")
        XCTAssertEqual(try String(contentsOf: new, encoding: .utf8), "module mux2; endmodule")
        let renamedFolder = src.appendingPathComponent("renamed", isDirectory: true)
        try fm.moveItem(at: mux, to: renamedFolder)
        let folderSnapshot = WorkspaceFileNode.load(root)
        XCTAssertEqual(folderSnapshot.visibleRows(expandedDirectories: [src, renamedFolder]).map(\.node.name), ["src", "renamed", "mux3.v"])
        try fm.removeItem(at: renamedFolder.appendingPathComponent("mux3.v"))
        XCTAssertEqual(WorkspaceFileNode.load(root).visibleRows(expandedDirectories: [src, renamedFolder]).map(\.node.name), ["src", "renamed"])
    }
    func testWorkspaceTransferCollisionAndCaseRename() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let src = root.appendingPathComponent("src", isDirectory: true)
        let dst = root.appendingPathComponent("dst", isDirectory: true)
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        try fm.createDirectory(at: dst, withIntermediateDirectories: true)
        let original = src.appendingPathComponent("mux.v")
        let collision = dst.appendingPathComponent("mux.v")
        try Data("original".utf8).write(to: original)
        try Data("keep me".utf8).write(to: collision)
        XCTAssertEqual(WorkspaceTransfer.topLevel([original, src, original]).map(\.path), [src.path])
        XCTAssertEqual(try WorkspaceTransfer.copy(original, into: dst).lastPathComponent, "mux copy.v")
        XCTAssertEqual(try WorkspaceTransfer.copy(original, into: dst).lastPathComponent, "mux copy 2.v")
        XCTAssertEqual(try String(contentsOf: collision, encoding: .utf8), "keep me")
        XCTAssertThrowsError(try WorkspaceTransfer.move(original, to: collision))
        XCTAssertEqual(try String(contentsOf: original, encoding: .utf8), "original")
        XCTAssertThrowsError(try WorkspaceTransfer.copy(src, into: src))
        let renamed = src.appendingPathComponent("MUX.v")
        try WorkspaceTransfer.move(original, to: renamed)
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: src.path).contains("MUX.v"))
        XCTAssertFalse(try fm.contentsOfDirectory(atPath: src.path).contains("mux.v"))
        XCTAssertEqual(try String(contentsOf: renamed, encoding: .utf8), "original")
        let link = src.appendingPathComponent("link.v")
        try fm.createSymbolicLink(at: link, withDestinationURL: collision)
        XCTAssertThrowsError(try WorkspaceTransfer.identity(link))
        XCTAssertThrowsError(try WorkspaceTransfer.copy(link, into: dst))
    }
    func testLazyWorkspaceTreeHiddenAndDeepDirectories() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        var parent = root
        var expanded = Set<URL>()
        for index in 1...12 {
            parent = parent.appendingPathComponent("level\(index)", isDirectory: true)
            try fm.createDirectory(at: parent, withIntermediateDirectories: false)
            expanded.insert(parent)
        }
        try Data("module deep; endmodule".utf8).write(to: parent.appendingPathComponent("deep.v"))
        try Data("hidden".utf8).write(to: root.appendingPathComponent(".notes"))
        try fm.createDirectory(at: root.appendingPathComponent("build"), withIntermediateDirectories: false)
        let link = root.appendingPathComponent("cycle")
        try fm.createSymbolicLink(at: link, withDestinationURL: root)
        let collapsed = WorkspaceFileNode.loadVisible(root, expandedDirectories: [], showHidden: false)
        let first = try XCTUnwrap(collapsed.children?.first { $0.name == "level1" })
        XCTAssertTrue(first.isDirectory)
        XCTAssertNil(first.children)
        XCTAssertFalse(collapsed.children?.contains { $0.name == ".notes" } ?? true)
        let full = WorkspaceFileNode.loadVisible(root, expandedDirectories: expanded, showHidden: true)
        XCTAssertTrue(full.visibleRows(expandedDirectories: expanded).contains { $0.node.name == "deep.v" && $0.depth == 12 })
        XCTAssertTrue(full.children?.contains { $0.name == ".notes" } ?? false)
        XCTAssertFalse(full.children?.contains { $0.name == "build" } ?? true)
        let symbolicLink = try XCTUnwrap(full.children?.first { $0.name == "cycle" })
        XCTAssertFalse(symbolicLink.isDirectory)
        XCTAssertNil(symbolicLink.children)
    }
    func testSidebarShortcutDecoding() {
        func key(_ code: UInt16, _ text: String? = nil, cmd: Bool = true,
                 opt: Bool = false, shift: Bool = false, ctrl: Bool = false) -> SidebarKeyCommand? {
            SidebarKeyCommand.resolve(keyCode: code, characters: text, command: cmd, option: opt, shift: shift, control: ctrl)
        }
        XCTAssertEqual(key(51), .trash)
        XCTAssertEqual(key(117), .trash)
        XCTAssertEqual(key(51, opt: true), .permanentDelete)
        XCTAssertEqual(key(117, opt: true), .permanentDelete)
        XCTAssertEqual(key(36, cmd: false), .rename)
        XCTAssertEqual(key(76, cmd: false), .rename)
        XCTAssertEqual(key(8, "C"), .copy)
        XCTAssertEqual(key(7, "x"), .cut)
        XCTAssertEqual(key(9, "v"), .paste)
        XCTAssertEqual(key(2, "d"), .duplicate)
        XCTAssertEqual(key(0, "a"), .selectAll)
        XCTAssertNil(key(51, cmd: false))
        XCTAssertNil(key(51, cmd: false, opt: true))
        XCTAssertNil(key(51, shift: true))
        XCTAssertNil(key(51, ctrl: true))
        XCTAssertNil(key(9, "v", opt: true))
        XCTAssertNil(key(8, "c", shift: true))
        XCTAssertNil(key(8, "c", cmd: false))
        XCTAssertNil(key(36))
    }
    func testRecoverySnapshotPreservesOriginalAndConflictBaseline() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("mux.v")
        let baseline = Data("module mux;\r\nendmodule\r\n".utf8)
        try baseline.write(to: source)
        let store = DocumentRecoveryStore(directory: root.appendingPathComponent("recovery"))
        let id = UUID()
        XCTAssertTrue(try store.identifiers().isEmpty)
        let snapshot = DocumentRecovery(id: id, url: source, text: "module mux;\r\n// edit 😀\r\nendmodule\r\n",
                                        baseline: baseline, encoding: .utf8)
        try store.write(snapshot)
        XCTAssertEqual(try store.identifiers(), [id])
        XCTAssertEqual(try store.read(id), snapshot)
        XCTAssertEqual(try Data(contentsOf: source), baseline)
        try Data("external".utf8).write(to: source)
        XCTAssertThrowsError(try DocumentSafety.save(Data(snapshot.text.utf8), to: source, expected: try store.read(id).baseline))
        try fm.removeItem(at: source)
        XCTAssertEqual(try store.read(id).text, snapshot.text)
        let renamed = root.appendingPathComponent("MUX.v")
        let updated = DocumentRecovery(id: id, url: renamed, text: "new buffer", baseline: baseline, encoding: .utf8)
        try store.write(updated)
        XCTAssertEqual(try store.read(id), updated)
        try store.remove(id)
        try store.remove(id)
        XCTAssertTrue(try store.identifiers().isEmpty)
        XCTAssertFalse(fm.fileExists(atPath: renamed.path))
    }

    func testRecoveryRejectsCorruptAndLinkedRecords() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let store = DocumentRecoveryStore(directory: root)
        let id = UUID()
        let snapshot = DocumentRecovery(id: id, url: root.appendingPathComponent("src.v"), text: "draft",
                                        baseline: Data(), encoding: .utf8)
        try store.write(snapshot)
        let record = root.appendingPathComponent(id.uuidString + ".plist")
        try Data("corrupt".utf8).write(to: record)
        XCTAssertThrowsError(try store.read(id))
        XCTAssertTrue(fm.fileExists(atPath: record.path))
        try fm.removeItem(at: record)
        let outside = root.appendingPathComponent("other.txt")
        try Data("preserve".utf8).write(to: outside)
        try fm.createSymbolicLink(at: record, withDestinationURL: outside)
        XCTAssertThrowsError(try store.read(id))
        XCTAssertThrowsError(try store.write(snapshot))
        XCTAssertThrowsError(try store.remove(id))
        XCTAssertEqual(try String(contentsOf: outside, encoding: .utf8), "preserve")
    }
    func testHDLBracketIndexLexicalMatching() throws {
        let source = "😀 module m; // )\r\nwire [3:0] a; assign a = {f(a[0]), 1'b0}; /* [ */ $display(\"(\\\")\"); \\foo[bar ; endmodule"
        let index = try XCTUnwrap(HDLBracketIndex(source))
        let ns = source as NSString
        let open = ns.range(of: "{").location
        let close = ns.range(of: "}").location
        XCTAssertEqual(index.matchingRanges(at: NSRange(location: open, length: 0)),
                       [NSRange(location: open, length: 1), NSRange(location: close, length: 1)])
        let comment = ns.range(of: "// )").location + 3
        XCTAssertTrue(index.matchingRanges(at: NSRange(location: comment, length: 0)).isEmpty)
        XCTAssertNil(index.edit(for: "(", selection: NSRange(location: comment, length: 0)))
        let escaped = ns.range(of: "\\foo[bar").location + 4
        XCTAssertTrue(index.matchingRanges(at: NSRange(location: escaped, length: 0)).isEmpty)
        let stringBracket = ns.range(of: "\"(").location + 1
        XCTAssertNil(index.edit(for: "[", selection: NSRange(location: stringBracket, length: 0)))
        let malformed = try XCTUnwrap(HDLBracketIndex("([)]"))
        XCTAssertTrue(malformed.matchingRanges(at: NSRange(location: 0, length: 0)).isEmpty)
        XCTAssertNil(HDLBracketIndex(String(repeating: "x", count: HDLBracketIndex.maximumLength + 1)))
    }

    func testHDLBracketPairEditing() throws {
        let empty = try XCTUnwrap(HDLBracketIndex(""))
        let insertion = try XCTUnwrap(empty.edit(for: "[", selection: NSRange(location: 0, length: 0)))
        XCTAssertEqual(insertion.replacement, "[]")
        XCTAssertEqual(insertion.selection, NSRange(location: 1, length: 0))
        let text = try XCTUnwrap(HDLBracketIndex("a + b"))
        let wrapped = try XCTUnwrap(text.edit(for: "(", selection: NSRange(location: 0, length: 5)))
        XCTAssertEqual(wrapped.replacement, "(a + b)")
        XCTAssertEqual(wrapped.selection, NSRange(location: 1, length: 5))
        XCTAssertNil(text.edit(for: "(", selection: NSRange(location: 0, length: 0)))
        let pair = try XCTUnwrap(HDLBracketIndex("()"))
        let skip = try XCTUnwrap(pair.edit(for: ")", selection: NSRange(location: 1, length: 0)))
        XCTAssertNil(skip.replacement)
        XCTAssertEqual(skip.selection.location, 2)
        for source in ["// comment", "/* comment", "\"string", "\\identifier"] {
            let index = try XCTUnwrap(HDLBracketIndex(source))
            XCTAssertNil(index.edit(for: "(", selection: NSRange(location: source.utf16.count, length: 0)))
        }
    }
    func testHDLNewlineAndBlockCompletion() throws {
        func edit(_ source: String, at offset: Int? = nil, hdl: Bool = true) throws -> (String, Int) {
            let plan = try XCTUnwrap(HDLEditing.newline(source: source,
                selection: NSRange(location: offset ?? source.utf16.count, length: 0), isHDL: hdl))
            let updated = (source as NSString).replacingCharacters(in: plan.range, with: plan.replacement)
            return (updated, plan.selection.location)
        }
        let block = try edit("initial begin")
        XCTAssertEqual(block.0, "initial begin\n    \nend")
        XCTAssertEqual(block.1, "initial begin\n    ".utf16.count)
        XCTAssertEqual(try edit("module m;").0, "module m;\n    \nendmodule")
        XCTAssertEqual(try edit("case (sel)").0, "case (sel)\n    \nendcase")
        let nested = "module m;\n    initial begin\nendmodule"
        XCTAssertEqual(try edit(nested, at: "module m;\n    initial begin".utf16.count).0,
                       "module m;\n    initial begin\n        \n    end\nendmodule")
        XCTAssertEqual(try edit("    if (sel)").0, "    if (sel)\n        ")
        XCTAssertEqual(try edit("case (sel)\n    1:").0, "case (sel)\n    1:\n        ")
        XCTAssertEqual(try edit("module m(\n    input a\n);").0, "module m(\n    input a\n);\n    ")
        XCTAssertEqual(try edit("initial begin\n    end").0, "initial begin\nend\n")
        XCTAssertEqual(try edit("initial begin\nend", at: "initial begin".utf16.count).0, "initial begin\n    \nend")
        XCTAssertEqual(try edit("f()", at: 2).0, "f(\n    \n)")
        XCTAssertEqual(try edit("// begin").0, "// begin\n")
        XCTAssertEqual(try edit("/* begin").0, "/* begin\n")
        XCTAssertEqual(try edit("initial begin /*").0, "initial begin /*\n")
        XCTAssertEqual(try edit("    begin", hdl: false).0, "    begin\n    ")
        XCTAssertEqual(try edit("module m;\r\n    initial begin").0, "module m;\r\n    initial begin\r\n        \r\n    end")
        let closer = "initial begin\n    end"
        let space = try XCTUnwrap(HDLEditing.closingSpace(source: closer, selection: NSRange(location: closer.utf16.count, length: 0)))
        XCTAssertEqual((closer as NSString).replacingCharacters(in: space.range, with: space.replacement), "initial begin\nend ")
    }

    func testExpandedHDLIndentation() throws {
        func enter(_ source: String) throws -> String {
            let edit = try XCTUnwrap(HDLEditing.newline(source: source,
                selection: NSRange(location: source.utf16.count, length: 0), isHDL: true))
            return (source as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        }
        XCTAssertEqual(try enter("module m;\n    initial begin\n        for (i=0; i<4; i=i+1)"),
                       "module m;\n    initial begin\n        for (i=0; i<4; i=i+1)\n            ")
        XCTAssertEqual(try enter("module m;\n    initial begin\n        foreach (a[i])"),
                       "module m;\n    initial begin\n        foreach (a[i])\n            ")
        XCTAssertEqual(try enter("module m;\n    always @*"),
                       "module m;\n    always @*\n        ")
        XCTAssertEqual(try enter("module m;\n    if (a)\n        begin"),
                       "module m;\n    if (a)\n    begin\n        \n    end")
        XCTAssertEqual(try enter("module m;\n    property p;\n        a |=> b;\n        endproperty"),
                       "module m;\n    property p;\n        a |=> b;\n    endproperty\n    ")
        XCTAssertEqual(try enter("module m;\n    assert property (p);"),
                       "module m;\n    assert property (p);\n    ")
        XCTAssertEqual(try enter("package p;\n    typedef class C;"),
                       "package p;\n    typedef class C;\n    ")
        XCTAssertEqual(try enter("class c;\n    extern function void f();"),
                       "class c;\n    extern function void f();\n    ")
        XCTAssertEqual(try enter("primitive p(o, a);\n    table\n        0 : 0;\n        endtable"),
                       "primitive p(o, a);\n    table\n        0 : 0;\n    endtable\n    ")
    }

    func testAdvancedCleanupExternalBinaryAndProtectedFiles() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        func write(_ path: String, _ data: Data) throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        // Synthetic thin Mach-O executable header. Recognition alone is not
        // ownership; only a chosen candidate may be removed.
        var header = [UInt8](repeating: 0, count: 32)
        header.replaceSubrange(0..<4, with: [0xcf, 0xfa, 0xed, 0xfe])
        header[12] = 2
        try write("scripts/output/hello", Data(header))
        try write("scripts/output/keep.py", Data(header))
        try write("scripts/output/hello.dSYM/Contents/Resources/DWARF/hello", Data(header))
        try write("simulation/old.vcd", Data("$version Icarus Verilog $end\n".utf8))
        try write("simulation/custom.ide.gtkwaverc", Data("do_initial_zoom_fit 1\nzoom_base 2.0\n".utf8))
        try write("simulation/custom.tcl", Data("# Generated by Verilog IDE\ngtkwave::test\n".utf8))
        try write("src/design.v", Data("module design; endmodule".utf8))
        try write(".recovery/unsaved", Data(header))
        let wave = root.appendingPathComponent("simulation")
        let advanced = try SimulationCleanup.preview(mode: .advanced, root: root, waveformDirectory: wave)
        XCTAssertEqual(Set(advanced.candidates.map(\.relativePath)), ["scripts/output/hello", "simulation/old.vcd"])
        let row = try XCTUnwrap(advanced.candidates.firstIndex { $0.relativePath == "scripts/output/hello" })
        XCTAssertEqual(advanced.candidates[row].bytes, 32)
        XCTAssertEqual(SimulationCleanup.execute(advanced.selecting(IndexSet(integer: row))).removed, ["scripts/output/hello"])
        for path in ["scripts/output/keep.py", "scripts/output/hello.dSYM/Contents/Resources/DWARF/hello",
                     "simulation/old.vcd", "simulation/custom.ide.gtkwaverc", "simulation/custom.tcl", "src/design.v", ".recovery/unsaved"] {
            XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent(path).path), path)
        }
    }

    func testHDLLineEditsPreserveTerminators() throws {
        func edit(_ action: HDLEditing.LineAction, _ source: String, _ selection: NSRange) throws -> String {
            let plan = try XCTUnwrap(HDLEditing.lineEdit(action, source: source, selection: selection))
            let result = (source as NSString).replacingCharacters(in: plan.range, with: plan.replacement)
            XCTAssertLessThanOrEqual(NSMaxRange(plan.selection), result.utf16.count)
            return result
        }
        let source = "one\r\ntwo"
        XCTAssertEqual(try edit(.down, source, NSRange(location: 0, length: 0)), "two\r\none")
        XCTAssertEqual(try edit(.up, source, NSRange(location: 5, length: 0)), "two\r\none")
        XCTAssertEqual(try edit(.duplicate, source, NSRange(location: 5, length: 0)), "one\r\ntwo\r\ntwo")
        let mixed = "    a\r\n\tb\n"
        let selected = NSRange(location: 0, length: mixed.utf16.count)
        let commented = try edit(.comment, mixed, selected)
        XCTAssertEqual(commented, "    // a\r\n\t// b\n")
        XCTAssertEqual(try edit(.comment, commented, NSRange(location: 0, length: commented.utf16.count)), mixed)
        XCTAssertEqual(try edit(.outdent, mixed, selected), "a\r\nb\n")
        XCTAssertEqual(try edit(.outdent, mixed, NSRange(location: 5, length: 0)), "a\r\n\tb\n")
        XCTAssertEqual(try edit(.indent, "😀", NSRange(location: 2, length: 0)), "😀    ")
    }

    func testHDLEditorProjectSymbolsUseOpenBuffers() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let a = root.appendingPathComponent("a.v")
        let b = root.appendingPathComponent("b.sv")
        try Data("module old_name; endmodule".utf8).write(to: a)
        try Data("// module fake;\r\nmodule b; endmodule".utf8).write(to: b)
        let build = root.appendingPathComponent("build", isDirectory: true)
        try fm.createDirectory(at: build, withIntermediateDirectories: true)
        try Data("module generated; endmodule".utf8).write(to: build.appendingPathComponent("g.v"))
        let buffer = "/* module hidden; */\nmodule new_name;\ninitial $display(\"module imaginary;\");"
        let definitions = HDLEditorSymbols.projectDefinitions(root: root, buffers: [a: buffer])
        XCTAssertEqual(definitions.map(\.name), ["b", "new_name"])
        XCTAssertEqual(definitions.map(\.line), [2,2])
        XCTAssertTrue(HDLEditing.identifiers(in: "wire ready; // unseen\n$display(\"not_signal\");").contains("ready"))
        XCTAssertFalse(HDLEditing.identifiers(in: buffer).contains("imaginary"))
        XCTAssertEqual(HDLEditing.identifier(at: NSRange(location: 3, length: 0), in: "mux2 dut"), "mux2")
        XCTAssertNil(HDLEditing.identifier(at: NSRange(location: 4, length: 0), in: "// mux2"))
    }
    func testHDLNamedPortCompletion() throws {
        let file = URL(fileURLWithPath: "/project/mux2.sv")
        let defs = HDLEditorSymbols.definitions(in: "module mux2 #(parameter N=8) (input logic [N-1:0] a,b, input sel=0, output logic [N-1:0] y); endmodule", file: file)
        XCTAssertEqual(defs.first?.ports, ["a","b","sel","y"])
        let simple = "mux2 dut (.a(a), .se"
        XCTAssertEqual(HDLEditorSymbols.instancePorts(in: simple, prefixStart: simple.utf16.count - 2, definitions: defs), ["a","b","sel","y"])
        let parameterized = "mux2 #(.N(16)) dut (.se"
        XCTAssertEqual(HDLEditorSymbols.instancePorts(in: parameterized, prefixStart: parameterized.utf16.count - 2, definitions: defs), ["a","b","sel","y"])
        XCTAssertNil(HDLEditorSymbols.instancePorts(in: simple, prefixStart: simple.utf16.count - 2, definitions: defs + defs))
        let legacy = HDLEditorSymbols.definitions(in: "module m(a,b,y); input a,b; output y; endmodule", file: file)
        XCTAssertEqual(legacy.first?.ports, ["a","b","y"])
    }
    func testEditorSearchLiteralBoundariesAndReplacement() {
        let search = EditorSearch("😀 mux MUX mux2 $mux mux", query: "mux", wholeWord: true)
        XCTAssertEqual(search.ranges.map(\.location), [3, 7, 21])
        XCTAssertEqual(search.next(from: search.ranges[0]), 1)
        XCTAssertEqual(search.next(from: search.ranges[0], backwards: true), 2)
        XCTAssertEqual(EditorSearch("mux MUX", query: "mux", caseSensitive: true).ranges.count, 1)
        XCTAssertTrue(EditorSearch("aaa", query: "a", limit: 2).truncated)
        XCTAssertFalse(EditorSearch("aa", query: "a", limit: 2).truncated)
        XCTAssertEqual(EditorSearch.replacingAll("a a", query: "a", replacement: "aa"), "aa aa")
        XCTAssertEqual(EditorSearch.replacingAll("a a", query: "a", replacement: ""), " ")
        XCTAssertNil(EditorSearch.replacingAll("a a", query: "a", replacement: "zz", maximumUTF16: 4))
        XCTAssertNil(EditorSearch.replacingAll(String(repeating: "a", count: 10001), query: "a", replacement: "b"))
    }
    func testHDLTypedCloserImmediateAlignment() throws {
        func check(_ source: String, _ letter: String, _ expected: String, caret: Int? = nil) throws {
            let selection = NSRange(location: caret ?? source.utf16.count, length: 0)
            let edit = try XCTUnwrap(HDLEditing.typedCloser(letter, source: source, selection: selection))
            XCTAssertEqual((source as NSString).replacingCharacters(in: edit.range, with: edit.replacement), expected)
            XCTAssertEqual(edit.selection, NSRange(location: edit.range.location + edit.replacement.utf16.count, length: 0))
        }
        // Owner's incomplete module is still lexically alignable.
        try check("module test(\n    input a,\n    input b,\n    output c\n)\n\n    assign c = a & b\n\n    endmodul", "e",
                  "module test(\n    input a,\n    input b,\n    output c\n)\n\n    assign c = a & b\n\nendmodule")
        try check("module m;\n    initial begin\n        en", "d", "module m;\n    initial begin\n    end")
        try check("    module m;\r\n        endmodul", "e", "    module m;\r\n    endmodule")
        try check("module m;\n    case (x)\n        endcas", "e", "module m;\n    case (x)\n    endcase")
        try check("module m;\n    endmodul // comment", "e", "module m;\nendmodule // comment",
                  caret: "module m;\n    endmodul".utf16.count)
        let negatives = [
            ("module m;\n    endmodu", "l"),
            ("module m;\nendmodule", "x"),
            ("module m;\n    // endmodul", "e"),
            ("module m;\n    /* comment\n    endmodul", "e"),
            ("module m;\n    initial $display(\"text\n    endmodul", "e"),
            ("module m;\n    \\endmodul", "e"),
            ("module m;\nendmodul", "e"),
            ("    endmodul", "e")
        ]
        for (source, letter) in negatives {
            XCTAssertNil(HDLEditing.typedCloser(letter, source: source, selection: NSRange(location: source.utf16.count, length: 0)), source)
        }
        let suffix = "module m;\n    endmodul_extra"
        XCTAssertNil(HDLEditing.typedCloser("e", source: suffix, selection: NSRange(location: "module m;\n    endmodul".utf16.count, length: 0)))
        let selected = "module m;\n    endmodul"
        XCTAssertNil(HDLEditing.typedCloser("e", source: selected, selection: NSRange(location: selected.utf16.count - 1, length: 1)))
        XCTAssertNil(HDLEditing.typedCloser("end", source: selected, selection: NSRange(location: selected.utf16.count, length: 0)))
    }
    func testStreamingEditorLineMapAndRenderingBudget() {
        let samples = ["", "\r", "\n", "\r\n", "\r\r\n", "a\r\nb\rc\n", "😀\r\nx\n", String(repeating: "wire [31:0] a;\r\n", count: 40_000)]
        for text in samples {
            let map = EditorLineMap(text)
            let units = Array(text.utf16)
            var expected = [0]
            var i = 0
            while i < units.count {
                if units[i] == 13 {
                    i += 1
                    if i < units.count && units[i] == 10 { i += 1 }
                    expected.append(i)
                } else if units[i] == 10 { i += 1; expected.append(i) }
                else { i += 1 }
            }
            XCTAssertEqual(map.starts, expected)
            XCTAssertEqual(map.length, units.count)
        }
        XCTAssertTrue(EditorRenderingBudget.allowsSyntaxHighlighting(utf16Length: 262_144))
        XCTAssertFalse(EditorRenderingBudget.allowsSyntaxHighlighting(utf16Length: 262_145))
        XCTAssertFalse(EditorRenderingBudget.allowsSyntaxHighlighting(utf16Length: -1))
    }
    func testCleanupWithRealIcarusAndMixed8085Tree() throws {
        let locator = ToolLocator()
        guard let compiler = locator.locate(.iverilog), let runtime = locator.locate(.vvp) else {
            throw XCTSkip("Icarus and vvp are required for this integration fixture")
        }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Cleanup \(UUID())")
        let output = root.appendingPathComponent("simulation")
        try fm.createDirectory(at: output.appendingPathComponent("8085"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let preserved = [
            "src/cpu.v": "module cpu; endmodule",
            "tb/cpu_tb.v": #"module cpu_tb; cpu dut(); initial begin $dumpfile("simulation/8085/cpu.vcd"); $dumpvars(0,cpu_tb); #1 $finish; end endmodule"#,
            "programs/boot": "boot image",
            "scripts/run": "vvp simulation/alu8_flags_sim",
            "verilog-runner/config": "custom",
            "simulation/custom.ide.gtkwaverc": "do_initial_zoom_fit 0\n",
            "simulation/register_bank_gtkwave.tcl": "gtkwave::presentWindow",
            "simulation/a.out": "#!/bin/vvp-helper\n:ivl_version \"custom\";",
            "simulation/notes.vcd": "$comment Icarus Verilog $end\n$version custom $end",
            "simulation/unknown": "untouched",
            "simulation/tb/keep.vvp": "#!/bin/vvp\n:ivl_version \"12\";\n"
        ]
        for (path, text) in preserved {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        for (tool, args) in [(compiler, ["-o", "simulation/alu8_flags_sim", "src/cpu.v", "tb/cpu_tb.v"]),
                             (runtime, ["-n", "simulation/alu8_flags_sim"])] {
            let task = Process()
            task.currentDirectoryURL = root
            task.executableURL = URL(fileURLWithPath: tool)
            task.arguments = args
            try task.run()
            task.waitUntilExit()
            XCTAssertEqual(task.terminationStatus, 0)
        }
        let binary = output.appendingPathComponent("alu8_flags_sim")
        let linked = output.appendingPathComponent("linked.vvp")
        try fm.copyItem(at: binary, to: linked)
        try fm.linkItem(at: linked, to: root.appendingPathComponent("programs/linked"))
        let preview = try SimulationCleanup.preview(root: root, waveformDirectory: output)
        XCTAssertEqual(Set(preview.candidates.map(\.relativePath)),
                       ["simulation/alu8_flags_sim", "simulation/8085/cpu.vcd", "simulation/8085"])
        let result = SimulationCleanup.execute(preview, protecting: [binary])
        XCTAssertEqual(result.skipped, ["simulation/alu8_flags_sim"])
        XCTAssertEqual(result.removed, ["simulation/8085/cpu.vcd", "simulation/8085"])
        XCTAssertEqual(try Data(contentsOf: linked), try Data(contentsOf: binary))
        let remaining = try SimulationCleanup.preview(root: root, waveformDirectory: output)
        XCTAssertEqual(SimulationCleanup.execute(remaining).removed, ["simulation/alu8_flags_sim"])
        XCTAssertTrue(try SimulationCleanup.preview(root: root, waveformDirectory: output).candidates.isEmpty)
        for (path, text) in preserved {
            XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(path)), Data(text.utf8), path)
        }
    }

    func testReviewedSimulationCleanupLegacyArtifactsAndSafety() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let outside = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root); try? fm.removeItem(at: outside) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        func write(_ path: String, _ content: String, base: URL? = nil) throws {
            let url = (base ?? root).appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: url, atomically: true, encoding: .utf8)
        }
        let vvp = "#! /opt/homebrew/bin/vvp\n:ivl_version \"12.0\";\n"
        let rc = "do_initial_zoom_fit 1\nzoom_base 2.0\n"
        let vcd = "$date\n today\n$end\n$version\n Icarus Verilog\n$end\n"
        try write("simulation/alu8_flags_sim", vvp)
        try write("simulation/flag_register_sim", vvp)
        for name in ["alu8_flags", "pc", "reg_mux8"] { try write("simulation/\(name).ide.gtkwaverc", rc) }
        try write("simulation/8085/test.vcd", vcd)
        try write("simulation/register_bank_gtkwave.tcl", "gtkwave::presentWindow\n")
        try write("simulation/custom.ide.gtkwaverc", rc + "custom\n")
        try write("simulation/user.vcd", "$version custom $end")
        try write("simulation/user.gtkw", "custom save")
        try write("simulation/unknown", "arbitrary")
        try write("simulation/open.vvp", vvp)
        try write("simulation/changed.vvp", vvp)
        try write("src/8085/alu/alu8.v", "module alu8; endmodule")
        try write("scripts/output/hello", vvp)
        try write("build/sim/20261215-120000-ab12/simulation.vvp", vvp)
        try write("build/sim/20261215-120000-ab12/__ide_wave_dump.v", "// Generated by Verilog IDE. Not part of your project; your testbench is unchanged.\n")
        try write("build/sim/20261215-120000-ab12/note.txt", "keep")
        try write("build/sim/not-owned/simulation.vvp", vvp)
        try write("outside.vvp", vvp, base: outside)
        try fm.createSymbolicLink(at: root.appendingPathComponent("simulation/link"), withDestinationURL: outside)
        let output = root.appendingPathComponent("simulation")
        let preview = try SimulationCleanup.preview(root: root, waveformDirectory: output, protecting: [output.appendingPathComponent("open.vvp")])
        let planned = Set(preview.candidates.map(\.relativePath))
        XCTAssertEqual(planned, Set(["simulation/alu8_flags_sim", "simulation/flag_register_sim",
            "simulation/alu8_flags.ide.gtkwaverc", "simulation/pc.ide.gtkwaverc", "simulation/reg_mux8.ide.gtkwaverc",
            "simulation/8085/test.vcd", "simulation/8085", "simulation/changed.vvp",
            "build/sim/20261215-120000-ab12/simulation.vvp", "build/sim/20261215-120000-ab12/__ide_wave_dump.v"]))
        try write("simulation/changed.vvp", "changed")
        try write("simulation/8085/late.txt", "keep")
        let result = SimulationCleanup.execute(preview)
        XCTAssertEqual(Set(result.skipped), Set(["simulation/changed.vvp", "simulation/8085"]))
        for path in planned.subtracting(result.skipped) { XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent(path).path), path) }
        for path in ["simulation/register_bank_gtkwave.tcl", "simulation/custom.ide.gtkwaverc", "simulation/user.vcd",
                     "simulation/user.gtkw", "simulation/unknown", "simulation/open.vvp", "simulation/changed.vvp",
                     "simulation/8085/late.txt", "src/8085/alu/alu8.v", "scripts/output/hello",
                     "build/sim/20261215-120000-ab12/note.txt", "build/sim/not-owned/simulation.vvp"] {
            XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent(path).path), path)
        }
        XCTAssertTrue(fm.fileExists(atPath: outside.appendingPathComponent("outside.vvp").path))
        for bad in [outside, root, root.appendingPathComponent("scripts"), output.appendingPathComponent("link")] {
            XCTAssertThrowsError(try SimulationCleanup.preview(root: root, waveformDirectory: bad))
        }
        try write("simulation/race/old.vvp", vvp)
        let race = try SimulationCleanup.preview(root: root, waveformDirectory: output)
        try fm.moveItem(at: output.appendingPathComponent("race"), to: root.appendingPathComponent("saved"))
        try fm.createSymbolicLink(at: output.appendingPathComponent("race"), withDestinationURL: outside)
        try write("old.vvp", vvp, base: outside)
        let raceResult = SimulationCleanup.execute(race, protecting: [output.appendingPathComponent("open.vvp")])
        XCTAssertTrue(raceResult.skipped.contains("simulation/race/old.vvp"))
        XCTAssertTrue(fm.fileExists(atPath: outside.appendingPathComponent("old.vvp").path))
        XCTAssertTrue(fm.fileExists(atPath: root.appendingPathComponent("saved/old.vvp").path))
        XCTAssertTrue(fm.fileExists(atPath: output.appendingPathComponent("open.vvp").path))
    }
}
