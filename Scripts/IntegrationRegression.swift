import AppKit
import VerilogIDECore

extension TerminalRegression {
    static func exerciseProjects(scratch: URL) throws {
        let samples = scratch.appendingPathComponent("fixtures/Samples/Exercises")
        let app = AppState(recoveryDirectory: scratch.appendingPathComponent("ExerciseRecovery"))
        for name in ["half_adder", "full_adder", "counter", "sequence_fsm", "alu"] {
            let root = scratch.appendingPathComponent(name)
            try FileManager.default.copyItem(at: samples.appendingPathComponent(name), to: root)
            app.roots = [root]
            app.refreshTrees()
            app.openFile(root.appendingPathComponent("src/\(name).sv"))
            app.runSimulation()
            try wait("\(name) simulation completes") { !app.isBusy }
            guard let info = app.lastVCD else {
                print(app.statusText, app.alert?.message ?? "", app.sheet?.id ?? "")
                for line in app.logs[.sim] ?? [] { print(line.text) }
                throw Failure(check: "\(name) missing trace")
            }
            try check("\(name) design discovers testbench, passes and loads new signals",
                      app.sheet == nil && app.history.count == 1 && app.history.first?.success == true &&
                      app.errorCount == 0 && !app.waveformIsPrevious && !app.selectedSignals.isEmpty &&
                      DocumentSafety.contains(root, info.url) && !info.variables.isEmpty &&
                      info.endTime > 0 && info.trace.truncatedAt == nil &&
                      app.logs[.sim]?.contains(where: { $0.text.contains("PASS \(name)") }) == true)
        }
    }

    static func projectSwitching(scratch: URL) throws {
        let workspace = try DocumentSafety.ensureSubdirectory("multi-root", in: scratch)
        let first = try ProjectTemplates.createSimulationProject(name: "first", in: workspace)
        let second = try ProjectTemplates.createSimulationProject(name: "second", in: workspace, systemVerilog: true)
        let app = AppState(recoveryDirectory: scratch.appendingPathComponent("SwitchRecovery"))
        app.roots = [workspace]
        app.refreshTrees()
        let design = first.appendingPathComponent("src/first.v")
        let alternate = second.appendingPathComponent("src/second.sv")
        app.openFile(design)
        guard let document = app.activeTab else { throw Failure(check: "open first") }
        document.text += "\n// synchronous save before run\n"
        let firstState = app.activity
        app.runSimulation()
        try check("immediate Run captures unsaved editor text",
                  !document.isDirty && (try? Data(contentsOf: design)) == Data(document.text.utf8))
        app.openFile(alternate)
        guard let other = app.activeTab else { throw Failure(check: "open second") }
        let secondState = app.activity
        app.bottomTab = .history
        do {
            try wait("background run finishes") { !app.isBusy }
        } catch {
            print("First project status:", firstState.statusText)
            for line in firstState.logs[.sim] ?? [] { print(line.text) }
            app.stopProcess()
            throw error
        }
        try check("project switch isolates waveform, history, panels and logs",
                  app.activity === secondState && app.lastVCD == nil && app.history.isEmpty &&
                  app.logs[.sim] == nil && app.diagnostics.isEmpty && app.bottomTab == .history &&
                  app.statusText == "Ready" && app.sheet == nil)
        app.activate(document)
        try check("original project owns run and signal selection",
                  app.lastVCD != nil && !app.selectedSignals.isEmpty && app.history.count == 1 &&
                  app.logs[.sim]?.contains(where: { $0.text.contains("PASS: all four") }) == true)
        let wave = app.lastVCD?.url
        let original = document.text
        document.text = original.replacingOccurrences(of: "a & b", with: "a & unknown(")
        app.runSimulation()
        app.activate(other)
        try wait("background diagnostic completes") { !app.isBusy }
        try check("compiler error stays out of second project", app.diagnostics.isEmpty &&
                  app.history.isEmpty && app.lastVCD == nil && app.alert == nil)
        app.activate(document)
        try check("error and prior waveform restored together", app.errorCount > 0 &&
                  app.waveformIsPrevious && app.lastVCD?.url == wave && app.history.count == 2 && app.statusFailed)
        if let diagnostic = app.diagnostics.first(where: { $0.hasLocation }) {
            app.navigate(to: diagnostic)
            try check("Problems opens the reported editor line", app.jump?.line == diagnostic.line &&
                      app.activeTab?.url.path == diagnostic.file && app.bottomTab == .problems)
        } else { throw Failure(check: "located compiler error") }
        document.text = original
        app.runSimulation()
        app.stopProcess()
        try wait("immediate Stop completes") { !app.isBusy }
        try check("Stop before preparation never launches", app.history.count == 2 && app.statusText == "Stopped.")
        app.activate(other)
        let tb = second.appendingPathComponent("testbench/second_tb.sv")
        let source = try String(contentsOf: tb, encoding: .utf8)
            .replacingOccurrences(of: "integer i;", with: "integer i; helper extra();")
        try Data(source.utf8).write(to: tb)
        try Data("module helper; endmodule\n".utf8).write(to: second.appendingPathComponent("src/helper.sv"))
        app.openFile(tb)
        app.runSimulation()
        try wait("multi-module design compiles") { !app.isBusy }
        if app.sheet != nil || app.history.first?.success != true || app.lastVCD == nil || app.errorCount > 0 {
            print("Second project: \(app.statusText) sheet: \(app.sheet?.id ?? "-") error: \(app.alert?.message ?? "-")")
            for line in app.logs[.sim] ?? [] { print(line.text) }
        }
        try check("distinct DUT dependencies need no conflicting-definition prompt",
                  app.sheet == nil && app.history.count == 1 && app.history.first?.success == true &&
                  app.lastVCD?.url.resolvingSymlinksInPath().path == second.appendingPathComponent("simulation/waveform.vcd").resolvingSymlinksInPath().path && app.errorCount == 0)
        app.activate(document)
        try check("switching back preserves first project's run identity", app.lastVCD?.url == wave &&
                  app.history.count == 2 && app.waveformIsPrevious)
    }

    /// Deliver actions only to a native modal containing the expected scratch
    /// project. Abort an unexpected panel without accepting any destructive action.
    @MainActor private final class ModalSteps {
        var index = 0
        var mismatch = false
    }

    static func modalActions(_ steps: [(String, String, ([NSView]) -> Bool)], perform action: () -> Void) throws {
        let status = ModalSteps()
        let timer = Timer(timeInterval: 0.15, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let content = NSApp.modalWindow?.contentView else { return }
                func children(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(children) }
                let views = children(content)
                let labels = views.compactMap { ($0 as? NSTextField)?.stringValue }.joined(separator: "\n")
                guard status.index < steps.count else { status.mismatch = true; NSApp.abortModal(); return }
                let (title, button, inspect) = steps[status.index]
                guard labels.contains(title),
                      let target = views.compactMap({ $0 as? NSButton }).first(where: { $0.title == button }),
                      inspect(views) else {
                    print("Expected \(title) / \(button), found \(labels.prefix(120)) / \(views.compactMap { ($0 as? NSButton)?.title })")
                    status.mismatch = true
                    NSApp.abortModal()
                    return
                }
                status.index += 1
                target.performClick(nil)
            }
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        action()
        try check("native dialog " + steps.map { $0.1 }.joined(separator: " → "),
                  !status.mismatch && status.index == steps.count)
    }

    static func legacySelection(scratch: URL) throws {
        let root = try DocumentSafety.ensureSubdirectory("legacy-modal", in: scratch)
        let output = try DocumentSafety.ensureSubdirectory("simulation", in: root)
        let files = ["alu.vcd", "wave-20261225-212825-d9e7.vcd", "wave-20261225-212926-fbed.vcd"]
        let bytes = Data("$version Icarus Verilog $end\n".utf8)
        for file in files { try bytes.write(to: output.appendingPathComponent(file)) }
        let app = AppState(recoveryDirectory: scratch.appendingPathComponent("ModalRecovery"))
        app.roots = [root]
        app.refreshProject()
        for confirm in [false, true] {
            try modalActions([
                ("Choose simulation files", "Review Selected…", { views in
                    let boxes = views.compactMap { $0 as? NSButton }.filter { $0.title.contains(".vcd") }
                    guard boxes.count == 3, boxes.allSatisfy({ $0.state == .off }),
                          let box = boxes.first(where: { $0.title.contains(files[1]) }) else { return false }
                    box.performClick(nil)
                    return boxes.filter { $0.state == .on }.count == 1
                }),
                (root.resolvingSymlinksInPath().path, confirm ? "Clean 1 Item" : "Cancel", { views in
                    let text = views.compactMap { ($0 as? NSTextView)?.string }.joined()
                    return text.contains(files[1]) && !text.contains(files[0]) && !text.contains(files[2])
                })
            ]) { app.cleanProjectArtifacts(reviewLegacy: true) }
            let kept = files.filter { (try? Data(contentsOf: output.appendingPathComponent($0))) == bytes }
            try check(confirm ? "legacy confirmation removes only selected dump" : "legacy Cancel preserves all three dumps",
                      kept == (confirm ? [files[0], files[2]] : files))
        }
    }
}

extension TerminalRegression {
    static func documentLifecycle(scratch: URL) throws {
        let workspace = try DocumentSafety.ensureSubdirectory("docs", in: scratch).standardizedFileURL
        let root = try ProjectTemplates.createSimulationProject(name: "inner", in: workspace)
        let recovery = scratch.appendingPathComponent("DocRecovery", isDirectory: true)
        let store = DocumentRecoveryStore(directory: recovery)
        let app = AppState(recoveryDirectory: recovery)
        app.roots = [workspace, root]
        app.refreshTrees()
        let file = root.appendingPathComponent("src/inner.v")
        let notes = workspace.appendingPathComponent("notes.txt")
        let old = Data("first\r\nsecond\r\n".utf8)
        try old.write(to: notes)
        app.openFile(notes)
        app.openFile(file)
        guard app.tabs.count == 2, let design = app.activeTab, let text = app.tabs.first else {
            throw Failure(check: "open documents")
        }
        try check("most specific workspace root wins", app.activeProjectRoot?.path == root.path)
        app.openFile(file.resolvingSymlinksInPath())
        try check("physical alias does not duplicate an editor", app.tabs.count == 2 && design === app.activeTab)
        text.text += "third\r\n"
        design.text += "\n// before save"
        try modalActions([("Close project?", "Cancel", { _ in true })]) { app.closeProject(root.resolvingSymlinksInPath()) }
        try check("project close cancel preserves both edits", app.tabs.count == 2 && app.dirtyCount == 2)
        try modalActions([("Quit VerilogIDE?", "Save", { _ in true })]) {
            _ = app.confirmClosing(app.tabs, title: "Quit VerilogIDE?")
        }
        try check("save all preserves exact CRLF and clears recovery", app.dirtyCount == 0 &&
                  (try? Data(contentsOf: notes)) == Data("first\r\nsecond\r\nthird\r\n".utf8) &&
                  (try? store.identifiers().isEmpty) == true)

        let outside = Data("changed externally\r\n".utf8)
        try outside.write(to: notes)
        try wait("foreground watcher catches in-place edit", timeout: 4) { text.savedData == outside && !text.isDirty }
        let replaced = Data("replaced atomically\n".utf8)
        try replaced.write(to: notes, options: .atomic)
        try wait("watcher reloads replaced file", timeout: 4) { text.savedData == replaced }
        let final = Data("new inode\n".utf8)
        try final.write(to: notes)
        try wait("watcher follows replacement inode", timeout: 4) { text.savedData == final }
        text.text += "mine"
        try old.write(to: notes)
        try wait("dirty editor marks external conflict", timeout: 4) { text.externalConflict }
        try modalActions([("Close notes.txt?", "Save", { _ in true })]) { app.close(text) }
        try check("failed save cancels close without replacing external edits",
                  app.tabs.count == 2 && text.isDirty && text.text.hasSuffix("mine") &&
                  app.alert?.title == "Save failed" && (try? Data(contentsOf: notes)) == old)
        app.alert = nil
        app.flushDocumentRecovery()
        let ids = try store.identifiers()
        try check("private recovery contains dirty document", ids == [text.id])
        let afterInterruption = AppState(recoveryDirectory: recovery)
        try check("fresh workspace sees recovery count", afterInterruption.availableRecoveryCount == 1)
        try modalActions([("Restore 1 unsaved", "Cancel", { _ in true })]) { afterInterruption.recoverUnsavedDocuments() }
        try check("cancel recovery keeps snapshot and disk", (try? store.identifiers()) == ids &&
                  afterInterruption.tabs.isEmpty && (try? Data(contentsOf: notes)) == old)
        try modalActions([("Restore 1 unsaved", "Restore", { _ in true })]) { afterInterruption.recoverUnsavedDocuments() }
        try check("restore uses original baseline and detects conflict",
                  afterInterruption.activeTab?.text == text.text && afterInterruption.activeTab?.externalConflict == true &&
                  afterInterruption.activeTab?.savedData == final && afterInterruption.availableRecoveryCount == 0)
        try modalActions([("Close notes.txt?", "Discard", { _ in true })]) { afterInterruption.closeActive() }
        try check("explicit discard clears recovery without writing disk", (try? store.identifiers().isEmpty) == true &&
                  (try? Data(contentsOf: notes)) == old)
        app.activate(text)
        try modalActions([("Discard edits and reload?", "Reload", { _ in true })]) { app.reloadActiveFromDisk() }
        try check("explicit reload resolves conflict", !text.externalConflict && !text.isDirty && text.savedData == old)
        let suite = "dev.local.VerilogIDE.tests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { throw Failure(check: "ephemeral settings") }
        defer { defaults.removePersistentDomain(forName: suite) }
        app.activate(design)
        design.cursorLine = 3
        design.cursorColumn = 8
        app.showBottomPanel = true
        app.bottomTab = .problems
        app.saveSession(defaults: defaults)
        let restored = AppState(recoveryDirectory: recovery)
        restored.roots = app.roots
        restored.restoreSession(defaults: defaults)
        try check("restore tabs, position, expansion and panel without starting a shell",
                  restored.tabs.count == 2 && restored.activeTab?.url.path == file.path &&
                  restored.activeTab?.cursorLine == 3 && restored.activeTab?.cursorColumn == 8 &&
                  restored.showBottomPanel && restored.bottomTab == .problems && restored.terminals.groups.isEmpty &&
                  restored.isSidebarDirectoryExpanded(file.deletingLastPathComponent()))
        defaults.set(false, forKey: "workspace.reopenFiles")
        let noTabs = AppState(recoveryDirectory: recovery)
        noTabs.roots = app.roots
        noTabs.restoreSession(defaults: defaults)
        try check("reopen file preference honored", noTabs.tabs.isEmpty)

        app.closeProject(workspace)
        try check("closing parent preserves separately opened nested project", app.tabs.count == 1 &&
                  app.activeTab === design && app.roots.map(\.path) == [root.path])
        let renamed = file.deletingLastPathComponent().appendingPathComponent("Inner.v")
        design.text += "\n// keep in editor"
        app.relocate(file, to: renamed)
        try check("case rename remaps dirty editor and recovery", design.url.path == renamed.path && design.isDirty &&
                  (try? store.read(design.id).path) == renamed.path && app.activeTab === design)
        let nested = try DocumentSafety.ensureSubdirectory("moved", in: root)
        let moved = nested.appendingPathComponent("Inner.v")
        app.move([renamed], into: nested)
        try check("moving a dirty document remaps its recovery and keeps disk bytes",
                  design.url.path == moved.path && design.isDirty && app.activeTab === design &&
                  (try? store.read(design.id).path) == moved.path &&
                  (try? Data(contentsOf: moved)) == design.savedData)
        app.move([moved], into: renamed.deletingLastPathComponent())
        app.duplicate(renamed)
        guard let copy = app.sidebarSelections.first, app.sidebarSelections.count == 1,
              copy.path != renamed.path, DocumentSafety.contains(root, copy),
              (try? Data(contentsOf: copy)) == design.savedData else {
            throw Failure(check: "duplicate uses a new file with saved contents")
        }
        app.confirmDelete(copy, permanently: true)
        guard let action = app.alert?.actions.first, action.title == "Delete Permanently" else {
            throw Failure(check: "explicit confirmation for temporary duplicate")
        }
        app.alert = nil
        action.handler()
        try check("confirmed deletion of duplicate leaves dirty original intact",
                  !FileManager.default.fileExists(atPath: copy.path) &&
                  FileManager.default.fileExists(atPath: renamed.path) && design.isDirty &&
                  app.activeTab === design && design.url.path == renamed.path)
        app.confirmDelete(renamed, permanently: true)
        let pending = app.alert?.actions.first?.handler
        design.text += "!"
        pending?()
        try check("stale delete confirmation refuses changed unsaved text",
                  app.alert?.title == "Documents changed" && FileManager.default.fileExists(atPath: renamed.path))
        app.alert = nil
        try FileManager.default.removeItem(at: renamed)
        try wait("missing file keeps editable text", timeout: 4) { design.missingOnDisk && design.isDirty }
        try check("missing file cannot be silently recreated", !app.save(design) && design.text.hasSuffix("!") &&
                  !FileManager.default.fileExists(atPath: renamed.path))
        app.alert = nil
        try modalActions([("Close Inner.v?", "Discard", { _ in true })]) { app.closeActive() }
        try check("last document closes safely", app.tabs.isEmpty && app.activeTab == nil)
    }
}
