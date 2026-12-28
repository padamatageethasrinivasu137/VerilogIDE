import AppKit
import VerilogIDECore

extension TerminalRegression {
    /// Exercise the real app coordinator and NSAlert on a new private project.
    static func workspace() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Workspace \(UUID())", isDirectory: true).standardizedFileURL
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let app = AppState(recoveryDirectory: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Recovery"))
        app.roots = [root]
        let file = root.appendingPathComponent("tb/top_tb.sv")
        let original = Data(#"module top_tb; reg a; initial begin $dumpfile("wave.vcd"); $dumpvars(0,top_tb); a=0; #1 a=1; #2 $finish; end endmodule"#.utf8)
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: false)
        try original.write(to: file)
        app.openFile(file)
        guard app.activeSimulationProjectRoot?.standardizedFileURL.path == root.path,
              let tab = app.activeTab else { throw Failure(check: "fixture project identity") }
        app.runSimulation()
        app.cleanProjectArtifacts()
        try check("Clean blocked while busy", app.alert?.title == "Clean unavailable")
        app.alert = nil
        try wait("AppState executes Icarus") { !app.isBusy }
        guard let wave = app.lastVCD?.url, wave.path == root.appendingPathComponent("simulation/wave.vcd").path,
              !app.isOpeningWaveform else { throw Failure(check: app.statusText) }
        try check("native time cursor reads initial and final changes",
            app.lastVCD?.trace.count == 2 && app.lastVCD?.endTime == 3 &&
            app.lastVCD?.variables.first.map { app.lastVCD?.trace.value(of: $0, at: 1) == "1" } == true)
        if ProcessInfo.processInfo.environment["VERIFY_GTKWAVE"] == "1" {
            try verifyViewer(app, wave: wave)
        }
        let builds = root.appendingPathComponent("build/sim")
        func runCount() throws -> Int { try fm.contentsOfDirectory(atPath: builds.path).count }
        let originalRuns = try runCount()
        var settings = SimulationPreferences.load(for: root)
        defer { SimulationPreferences.reset(for: root) }
        try check("automatic retention initially off", settings.retainRecentBuilds != true)
        settings.retainRecentBuilds = true
        try settings.save(for: root)
        for index in 1...11 {
            app.runSimulation()
            try wait("retention run \(index)") { !app.isBusy && app.alert == nil && !app.waveformIsPrevious }
        }
        let remaining = try runCount()
        try check("ten compiler runs retained with history", originalRuns >= 1 && remaining == 10 && app.history.count >= 11)
        let bytes = try Data(contentsOf: wave)
        let personal = wave.deletingLastPathComponent().appendingPathComponent("personal.vcd")
        try bytes.write(to: personal, options: .withoutOverwriting)
        let unknown = wave.deletingLastPathComponent().appendingPathComponent("notes.txt")
        try Data("keep".utf8).write(to: unknown)
        let history = app.history.count
        tab.text += "\n// unsaved"
        try Data("// outside change".utf8).write(to: file)
        app.runSimulation()
        try wait("failed save aborts Run") { !app.isBusy && app.alert?.title == "Save failed" }
        try check("prior waveform labelled and preserved", app.waveformIsPrevious && app.history.count == history &&
                  (try? Data(contentsOf: wave)) == bytes)
        tab.text = tab.savedText
        try original.write(to: file)
        app.alert = nil

        // A modal loop services timers. Only accept a reviewed preview for
        // the exact fresh project and a list that excludes the sentinel.
        func clean(confirm: Bool) throws {
            @MainActor final class Review { var inspected = false }
            let review = Review()
            let timer = Timer(timeInterval: 0.2, repeats: false) { _ in
                MainActor.assumeIsolated {
                    func descendants(_ view: NSView) -> [NSView] {
                        [view] + view.subviews.flatMap(descendants)
                    }
                    guard let content = NSApp.modalWindow?.contentView else { NSApp.abortModal(); return }
                    let views = descendants(content)
                    let paths = views.compactMap { ($0 as? NSTextView)?.string }.joined(separator: "\n")
                    let labels = views.compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: "\n")
                    guard labels.contains(root.resolvingSymlinksInPath().path),
                          paths.contains("simulation/wave.vcd"), !paths.contains("notes.txt"),
                          !paths.contains("personal.vcd"), paths.contains("verified run"),
                          !paths.contains("top_tb.sv"), views.contains(where: { $0 is NSScrollView }),
                          let button = views.compactMap({ $0 as? NSButton }).first(where: {
                              confirm ? $0.title.hasPrefix("Clean ") : $0.title == "Cancel"
                          }) else { NSApp.abortModal(); return }
                    review.inspected = true
                    button.performClick(nil)
                }
            }
            RunLoop.main.add(timer, forMode: .modalPanel)
            app.cleanProjectArtifacts()
            timer.invalidate()
            try check("scrollable Clean preview reviewed", review.inspected)
        }
        try clean(confirm: false)
        try check("native Cancel preserves waveform", (try? Data(contentsOf: wave)) == bytes && app.lastVCD != nil)
        try clean(confirm: true)
        try check("native Clean resets waveform and preserves source and history",
                  !fm.fileExists(atPath: wave.path) && app.lastVCD == nil && app.selectedSignals.isEmpty &&
                  app.history.count == history && (try? Data(contentsOf: file)) == original &&
                  (try? Data(contentsOf: unknown)) == Data("keep".utf8) &&
                  (try? Data(contentsOf: personal)) == bytes)
        app.cleanProjectArtifacts()
        try check("repeated Clean", app.alert?.title == "Nothing to clean")
    }

    private static func verifyViewer(_ app: AppState, wave: URL) throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 100),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "VerilogIDE viewer focus test"
        window.isReleasedWhenClosed = false
        defer { window.close() }
        // Keep a workspace visible before handing off focus, just as the
        // production app does when GTKWave becomes the frontmost app.
        try activateHost(window)
        let files = ["wave.ide.gtkw", "wave.ide.gtkwaverc"].map { wave.deletingLastPathComponent().appendingPathComponent($0) }
        let sentinel = Data("owner configuration".utf8)
        for file in files { try sentinel.write(to: file, options: .withoutOverwriting) }
        app.openWaveform(vcdURL: wave)
        try wait("GTKWave launch completed") { !app.isOpeningWaveform }
        guard let pid = app.waveform.viewerProcessIdentifier(for: wave),
              let viewer = NSRunningApplication(processIdentifier: pid),
              viewer.executableURL?.lastPathComponent.lowercased() == "gtkwave" else {
            throw Failure(check: app.alert?.message ?? "GTKWave did not register a live app")
        }
        // Only close a direct child of this probe. Never signal by process name.
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-p", String(pid), "-o", "ppid="]
        let pipe = Pipe()
        ps.standardOutput = pipe
        try ps.run()
        ps.waitUntilExit()
        let parent = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard Int32(parent.trimmingCharacters(in: .whitespacesAndNewlines)) == getpid() else {
            throw Failure(check: "Viewer ownership not confirmed")
        }
        defer { if !viewer.isTerminated { viewer.terminate() } }
        guard let source = app.activeTab else { throw Failure(check: "viewer fixture source") }
        let originalSource = source.text
        // A project may complete while another project is active. Its viewer
        // is still on the old dump, but the foreground panels belong to B.
        let first = app.activity
        let otherRoot = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("viewer-other")
        try FileManager.default.createDirectory(at: otherRoot, withIntermediateDirectories: false)
        let otherFile = otherRoot.appendingPathComponent("other.sv")
        try Data("module other; endmodule\n".utf8).write(to: otherFile)
        app.roots.append(otherRoot)
        source.text = originalSource.replacingOccurrences(of: "#2 $finish", with: "#7 $finish")
        app.runSimulation()
        app.openFile(otherFile)
        app.bottomTab = .history
        try wait("background rerun with GTKWave open") { !app.isBusy }
        try check("background viewer does not disturb the active project",
                  app.activity !== first && app.activity.viewerNotice == nil &&
                  app.lastVCD == nil && app.bottomTab == .history && !app.isOpeningWaveform)
        app.activate(source)
        try check("returning to the running project identifies the stale viewer",
                  app.activity === first && app.lastVCD?.endTime == 8 && !app.waveformIsPrevious &&
                  app.waveform.viewerProcessIdentifier(for: wave) == pid &&
                  first.viewerNotice?.contains("earlier view") == true)
        first.viewerNotice = nil
        app.openWaveform(vcdURL: wave, inspectOnly: true)
        try wait("reread keeps the external viewer warning without another launch") {
            !app.isOpeningWaveform && first.viewerNotice?.contains("earlier view") == true &&
            app.waveform.viewerProcessIdentifier(for: wave) == pid
        }
        first.viewerNotice = nil
        source.text = originalSource.replacingOccurrences(of: "#2 $finish", with: "#12 $finish")
        let previous = try wave.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        app.runSimulation()
        try wait("Icarus rerun with viewer open") { !app.isBusy }
        let replacement = try wave.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        try check("fresh waveform at same URL", app.lastVCD?.url == wave && !app.waveformIsPrevious &&
                  previous != nil && replacement != nil && previous?.isEqual(replacement) == false)
        try check("new end time in native trace with earlier GTKWave view identified",
                  app.lastVCD?.endTime == 13 && app.activity.previewSignals && app.bottomTab == .signals
                  && app.activity.viewerNotice?.contains("earlier view") == true)
        source.text = originalSource
        try check("restore private testbench", app.saveAll())
        viewer.hide()
        try wait("test viewer hidden") { viewer.isHidden && !viewer.isActive }
        try activateHost(window)
        do {
            try wait("IDE key window before reuse") { window.isKeyWindow && NSApp.isActive && !viewer.isActive }
        } catch {
            print("Viewer hidden: \(viewer.isHidden), probe active: \(NSApp.isActive), key: \(window.isKeyWindow), frontmost: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none")")
            throw error
        }
        app.openWaveform(vcdURL: wave)
        do {
            try wait("GTKWave active after reuse") {
                viewer.isActive && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
            }
        } catch {
            print("Frontmost check: probe active=\(NSApp.isActive), viewer hidden=\(viewer.isHidden), active=\(viewer.isActive), frontmost=\(NSWorkspace.shared.frontmostApplication?.processIdentifier == pid)")
            print(app.logs[.sim]?.last?.text ?? "No viewer message")
            throw error
        }
        try wait("GTKWave reuse completed") { !app.isOpeningWaveform }
        try check("same live viewer", app.waveform.viewerProcessIdentifier(for: wave) == pid && !viewer.isTerminated)
        try check("custom GTKWave files unchanged", files.allSatisfy { (try? Data(contentsOf: $0)) == sentinel })
        print(app.logs[.sim]?.last?.text ?? "No viewer message")
        viewer.terminate()
        try wait("test viewer exited") { viewer.isTerminated }
        try wait("viewer registration expires on close") { app.waveform.viewerProcessIdentifier(for: wave) == nil }
        try check("no abnormal viewer exit on rerun", !app.waveform.viewerExitedAbnormally(for: wave))
        app.openWaveform(vcdURL: wave, inspectOnly: true)
        try wait("reread drops the notice after the tracked viewer closes") {
            !app.isOpeningWaveform && app.activity.viewerNotice == nil && !app.waveform.viewerNeedsRefresh(for: wave)
        }

        func anotherViewer(for path: URL, excluding other: Int32) throws -> NSRunningApplication {
            app.openWaveform(vcdURL: path)
            try wait("open \(path.lastPathComponent) after viewer close") { !app.isOpeningWaveform }
            guard let id = app.waveform.viewerProcessIdentifier(for: path), id != other,
                  let child = NSRunningApplication(processIdentifier: id),
                  child.executableURL?.lastPathComponent.lowercased() == "gtkwave" else {
                throw Failure(check: "new viewer process")
            }
            let parentCheck = Process()
            let stream = Pipe()
            parentCheck.executableURL = URL(fileURLWithPath: "/bin/ps")
            parentCheck.arguments = ["-p", String(id), "-o", "ppid="]
            parentCheck.standardOutput = stream
            try parentCheck.run()
            parentCheck.waitUntilExit()
            let ppid = String(decoding: stream.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            guard Int32(ppid.trimmingCharacters(in: .whitespacesAndNewlines)) == getpid() else {
                throw Failure(check: "new viewer ownership")
            }
            return child
        }
        let fresh = try anotherViewer(for: wave, excluding: pid)
        defer { if !fresh.isTerminated { fresh.terminate() } }
        try check("reopened waveform has latest ticks with no stale warning",
                  app.lastVCD?.endTime == 13 && app.activity.viewerNotice == nil)
        let separate = wave.deletingLastPathComponent().appendingPathComponent("separate.vcd")
        try FileManager.default.copyItem(at: wave, to: separate)
        let second = try anotherViewer(for: separate, excluding: fresh.processIdentifier)
        defer { if !second.isTerminated { second.terminate() } }
        try check("distinct waveform windows coexist", !fresh.isTerminated && !second.isTerminated &&
                  app.waveform.viewerProcessIdentifier(for: wave) == fresh.processIdentifier)
        fresh.terminate()
        second.terminate()
        try wait("owned viewers both closed") { fresh.isTerminated && second.isTerminated }
        app.openFile(wave)
        try wait("Explorer opens native VCD without another external process") {
            !app.isOpeningWaveform && app.lastVCD?.url == wave && app.activeTab === source &&
            app.waveform.viewerProcessIdentifier(for: wave) == nil
        }
    }
}
