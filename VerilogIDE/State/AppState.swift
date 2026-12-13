import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Darwin
import Dispatch
import VerilogIDECore

@MainActor
final class AppState: ObservableObject {
    // Workspace
    @Published var roots: [URL] = []
    @Published var rootNodes: [FileNode] = []
    @Published var selection: URL? {
        didSet { selectionRevision &+= 1 }
    }
    private var selectionRevision: UInt64 = 0
    private var sidebarSelectionRequest: UInt64 = 0
    @Published var expandedDirectories: Set<URL> = []
    @Published var tabs: [EditorTab] = []
    @Published var activeTabID: UUID?
    @Published var recentProjects: [URL] = []
    @Published var columnVisibility: NavigationSplitViewVisibility = .automatic
    // UI
    @Published var showBottomPanel = false
    @Published var bottomTab: BottomTab = .terminal
    @Published var sheet: AppSheet?
    @Published var alert: AppAlert?
    @Published var showPalette = false
    @Published var jump: JumpRequest?
    // Run state
    @Published var isBusy = false
    @Published var busyLabel = ""
    @Published var statusText = "Ready"
    @Published var diagnostics: [Diagnostic] = []
    @Published var logs: [LogChannel: [LogLine]] = [:]
    @Published var lastVCD: VCDInfo?
    @Published var isOpeningWaveform = false
    @Published var selectedSignals: Set<String> = []
    @Published var signalOrder: [String] = []
    @Published var diagnosticHighlight: JumpRequest?
    // FPGA
    @Published var fpgaConfig: FPGAProjectConfig?
    @Published var resources: [ResourceEntry] = []
    @Published var timing: TimingSummary?
    @Published var drcLines: [String] = []
    @Published var detected: [DetectedDevice] = []
    @Published var usbDevices: [USBDevice] = []
    @Published var history: [BuildRecord] = []
    @Published var pinDB: PinDatabase?
    @Published var toolInfos: [ToolInfo] = []
    @Published var searchResults: [SearchHit] = []

    let terminals = TerminalManager()
    let simulation = SimulationManager()
    let waveform = WaveformManager()
    let locator = ToolLocator.shared
    var fpgaHandle: ProcessHandle?
    var cancelRequested = false
    private var observers: [NSObjectProtocol] = []
    private var directorySources: [URL: any DispatchSourceProtocol] = [:]
    private var pendingTreeRefresh: DispatchWorkItem?

    init() {
        UserDefaults.standard.register(defaults: ["autoSaveBeforeRun": true, "autoLaunchGTKWave": true, "simTimeout": 60.0,
                                                  "waveformDir": "simulation", "editorFontSize": 13.0, "theme": "system"])
        applyToolSettings(); applyTheme()
        recentProjects = (UserDefaults.standard.stringArray(forKey: "recentProjects") ?? []).map { URL(fileURLWithPath: $0) }
        let saved = (UserDefaults.standard.stringArray(forKey: "workspaces") ?? []).map { URL(fileURLWithPath: $0) }
        for u in saved where FileManager.default.fileExists(atPath: u.path) { roots.append(u) }   // restore previous workspace
        refreshTrees(); refreshProject()
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkDiskChanges(); self?.refreshTrees() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyTheme() }
        })
    }

    // MARK: Derived
    var activeTab: EditorTab? { tabs.first { $0.id == activeTabID } }
    var activeProjectRoot: URL? {
        let ref = (activeTab?.url ?? selection)?.standardizedFileURL.path
        if let ref, let r = roots.first(where: { ref == $0.standardizedFileURL.path || ref.hasPrefix($0.standardizedFileURL.path + "/") }) { return r }
        return roots.first ?? activeTab?.url.deletingLastPathComponent()
    }
    /// Resolve the HDL project containing the active source. A workspace may contain
    /// several independent examples (for example Samples/*); simulation must index
    /// only the nearest actual project, not every Verilog file in the workspace.
    var activeSimulationProjectRoot: URL? {
        if let file = activeTab?.url ?? selection { return simulationProjectRoot(for: file) }
        return activeProjectRoot
    }

    func simulationProjectRoot(for fileURL: URL) -> URL {
        SourceIndex.projectRoot(for: fileURL, workspaceRoots: roots)
    }
    var windowTitle: String { activeProjectRoot?.lastPathComponent ?? "Verilog IDE" }
    var dirtyCount: Int { tabs.filter { $0.isDirty }.count }
    var errorCount: Int { diagnostics.filter { $0.severity == .error }.count }
    var fileOperationTarget: URL? { selection ?? activeTab?.url }

    // MARK: Settings
    func applyTheme() {
        switch UserDefaults.standard.str("theme", "system") {
        case "dark": NSApp?.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp?.appearance = NSAppearance(named: .aqua)
        default: NSApp?.appearance = nil
        }
    }
    func applyToolSettings() {
        for t in Tool.simulationTools { locator.setOverride(UserDefaults.standard.string(forKey: "path.\(t.rawValue)"), for: t) }
    }
    func refreshTools() { Task { applyToolSettings(); locator.resetCache(); toolInfos = await locator.allInfo(tools: Tool.simulationTools) } }
    func detectTools() {
        Task {
            locator.resetCache()
            for t in Tool.simulationTools {
                UserDefaults.standard.removeObject(forKey: "path.\(t.rawValue)"); locator.setOverride(nil, for: t)
                if let p = locator.locate(t) { UserDefaults.standard.set(p, forKey: "path.\(t.rawValue)") }
            }
            applyToolSettings()
            toolInfos = await locator.allInfo(tools: Tool.simulationTools)
        }
    }

    // MARK: Workspace
    func showError(_ title: String, _ message: String) { alert = AppAlert(title: title, message: message) }

    /// Rebuilds the workspace snapshot and keeps a watcher on each visible directory.
    /// This catches filesystem changes made by the IDE, Finder, and drag-and-drop.
    func refreshTrees(selecting preferredSelection: URL? = nil) {
        let snapshot = roots.compactMap { root in
            FileManager.default.fileExists(atPath: root.path) ? FileNode.load(root) : nil
        }
        // Structural equality includes descendant names. Watcher echoes
        // with an identical snapshot must not churn the outline or selection.
        if rootNodes != snapshot {
            sidebarSelectionRequest &+= 1
            rootNodes = snapshot
        }
        var validDirectories = Set<URL>()
        func collectDirectories(_ node: FileNode) {
            guard node.isDirectory else { return }
            validDirectories.insert(node.url.standardizedFileURL)
            for child in node.children ?? [] { collectDirectories(child) }
        }
        rootNodes.forEach(collectDirectories)
        let validPaths = Set(validDirectories.map(\.path))
        let expansion = Set(expandedDirectories.filter { validPaths.contains($0.standardizedFileURL.path) })
        if expandedDirectories != expansion { expandedDirectories = expansion }

        if let preferredSelection,
           FileManager.default.fileExists(atPath: preferredSelection.path) {
            let next = preferredSelection.standardizedFileURL
            if selection != next { selection = next }
        } else if let selection,
                  !FileManager.default.fileExists(atPath: selection.path) {
            self.selection = nil
        }

        synchronizeDirectoryWatchers()
    }

    private func synchronizeDirectoryWatchers() {
        var directories = Set<URL>()
        func collect(_ node: FileNode) {
            guard node.isDirectory else { return }
            let url = node.url.standardizedFileURL
            directories.insert(url)
            for child in node.children ?? [] { collect(child) }
        }
        for root in rootNodes { collect(root) }

        let obsoleteURLs = directorySources.keys.filter { !directories.contains($0) }
        for url in obsoleteURLs {
            directorySources.removeValue(forKey: url)?.cancel()
        }

        for url in directories where directorySources[url] == nil {
            let descriptor = open(url.path, O_EVTONLY)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor,
                eventMask: [.write, .delete, .rename, .attrib, .extend, .link],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.scheduleTreeRefresh() }
            }
            source.setCancelHandler { Darwin.close(descriptor) }
            directorySources[url] = source
            source.resume()
        }
    }

    private func scheduleTreeRefresh() {
        pendingTreeRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.checkDiskChanges()
            self.refreshTrees()
        }
        pendingTreeRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    func refreshProject() {
        // Legacy FPGA data stays on disk, but is not loaded or activated in v1.
        fpgaConfig = nil
        pinDB = nil
        resources = []
        timing = nil
        drcLines = []
        history = activeSimulationProjectRoot.map { BuildHistory.simulationRecords($0) } ?? []
    }

    private func persistRoots() { UserDefaults.standard.set(roots.map { $0.path }, forKey: "workspaces") }

    func addRoot(_ url: URL) {
        let u = url.standardizedFileURL
        if !roots.contains(u) { roots.append(u) }
        recentProjects.removeAll { $0 == u }; recentProjects.insert(u, at: 0); recentProjects = Array(recentProjects.prefix(10))
        UserDefaults.standard.set(recentProjects.map { $0.path }, forKey: "recentProjects")
        persistRoots(); refreshTrees(); refreshProject()
    }

    func closeProject(_ root: URL) {
        let rootPath = root.standardizedFileURL.path
        let tabsToClose = tabs.filter { $0.url.standardizedFileURL.path.hasPrefix(rootPath + "/") }
        guard confirmClosing(tabsToClose, title: "Close project?") else { return }
        for tab in tabsToClose { close(tab, force: true) }
        if let selectedPath = selection?.standardizedFileURL.path,
           selectedPath == rootPath || selectedPath.hasPrefix(rootPath + "/") {
            selection = nil
        }
        roots.removeAll { $0.standardizedFileURL == root.standardizedFileURL }
        expandedDirectories = Set(expandedDirectories.filter { url in
            let path = url.standardizedFileURL.path
            return path != rootPath && !path.hasPrefix(rootPath + "/")
        })
        persistRoots()
        refreshTrees()
        refreshProject()
    }

    func openFolderPanel() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = true
        p.prompt = "Open Folder"; p.message = "Choose a project folder (existing structures are kept as they are)."
        if p.runModal() == .OK { p.urls.forEach(addRoot) }
    }
    func openFilePanel() {
        let p = NSOpenPanel(); p.canChooseFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = true
        p.allowedContentTypes = []
        if p.runModal() == .OK { p.urls.forEach { openFile($0) } }
    }

    // MARK: Tabs
    func openFile(_ url: URL, line: Int? = nil) {
        let u = url.standardizedFileURL
        if let t = tabs.first(where: { $0.url.standardizedFileURL == u }) { activate(t) }
        else {
            do {
                let document = try DocumentSafety.read(u)
                let t = EditorTab(url: u, text: document.text, encoding: document.encoding, data: document.data)
                tabs.append(t); activate(t)
            } catch { showError("Cannot open file", error.localizedDescription); return }
        }
        if let line { jump = JumpRequest(url: u, line: line) }
    }

    func activate(_ t: EditorTab) {
        let before = activeProjectRoot
        activeTabID = t.id
        if activeProjectRoot != before { refreshProject() }
    }

    @discardableResult
    func save(_ t: EditorTab) -> Bool {
        guard t.isDirty else { return true }
        guard let data = t.text.data(using: t.encoding) else {
            showError("Save failed", "Text cannot be encoded. Use Save As to preserve a UTF-8 copy.")
            return false
        }
        do {
            try DocumentSafety.save(data, to: t.url, expected: t.savedData)
            markSaved(t, data: data)
            return true
        } catch {
            t.externalConflict = true
            showError("Save failed", error.localizedDescription)
            return false
        }
    }

    private func markSaved(_ t: EditorTab, data: Data) {
        t.savedText = t.text; t.savedData = data; t.updateDirty()
        t.missingOnDisk = false; t.externalConflict = false
        t.diskDate = (try? FileManager.default.attributesOfItem(atPath: t.url.path))?[.modificationDate] as? Date
    }

    func saveActive() { if let t = activeTab { _ = save(t) } }
    @discardableResult
    func saveAll() -> Bool {
        for t in tabs where t.isDirty { if !save(t) { return false } }
        return true
    }

    func saveActiveAs() {
        guard let t = activeTab else { return }
        let panel = NSSavePanel()
        panel.directoryURL = t.url.deletingLastPathComponent()
        panel.nameFieldStringValue = t.url.deletingPathExtension().lastPathComponent + " copy" +
            (t.url.pathExtension.isEmpty ? "" : "." + t.url.pathExtension)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // Save As is a recovery operation: never overwrite an existing item.
            let data = Data(t.text.utf8)
            try data.write(to: url, options: .withoutOverwriting)
            t.url = url.standardizedFileURL; t.encoding = .utf8
            markSaved(t, data: data)
            refreshTrees(selecting: t.url); refreshProject()
        } catch { showError("Save As failed", error.localizedDescription) }
    }

    func reloadActiveFromDisk() {
        guard let t = activeTab else { return }
        if t.isDirty {
            let prompt = NSAlert()
            prompt.messageText = "Discard edits and reload?"
            prompt.informativeText = t.title
            prompt.addButton(withTitle: "Cancel")
            prompt.addButton(withTitle: "Reload")
            guard prompt.runModal() == .alertSecondButtonReturn else { return }
        }
        do {
            let document = try DocumentSafety.read(t.url)
            t.encoding = document.encoding; t.savedText = document.text
            t.text = document.text; markSaved(t, data: document.data)
        } catch { showError("Reload failed", error.localizedDescription) }
    }

    /// Synchronous confirmation also works during application termination.
    /// A failed save cancels the entire close operation.
    func confirmClosing(_ documents: [EditorTab], title: String) -> Bool {
        let dirty = documents.filter(\.isDirty)
        guard !dirty.isEmpty else { return true }
        let prompt = NSAlert()
        prompt.messageText = title
        prompt.informativeText = "Unsaved changes: " + dirty.map(\.title).joined(separator: ", ")
        prompt.addButton(withTitle: "Save")
        prompt.addButton(withTitle: "Cancel")
        prompt.addButton(withTitle: "Discard")
        prompt.alertStyle = .warning
        switch prompt.runModal() {
        case .alertFirstButtonReturn:
            for t in dirty { if !save(t) { return false } }
            return true
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func close(_ t: EditorTab, force: Bool = false) {
        guard force || confirmClosing([t], title: "Close \(t.title)?") else { return }
        guard let i = tabs.firstIndex(where: { $0.id == t.id }) else { return }
        tabs.remove(at: i)
        if activeTabID == t.id { activeTabID = tabs.isEmpty ? nil : tabs[min(i, tabs.count - 1)].id }
        refreshProject()
    }
    func closeActive() { if let t = activeTab { close(t) } }

    func checkDiskChanges() {
        for t in tabs {
            guard FileManager.default.fileExists(atPath: t.url.path) else {
                t.missingOnDisk = true; t.externalConflict = t.isDirty
                continue
            }
            t.missingOnDisk = false
            guard let document = try? DocumentSafety.read(t.url) else { t.externalConflict = true; continue }
            if document.data != t.savedData {
                if t.isDirty { t.externalConflict = true }
                else {
                    t.encoding = document.encoding; t.savedText = document.text
                    t.text = document.text; markSaved(t, data: document.data)
                }
            } else { t.externalConflict = false }
        }
    }

    /// SwiftUI's outline coordinator can write its selection binding while
    /// processing a view update. Do not publish from that callback. Only the
    /// latest request survives, and a newer programmatic selection invalidates
    /// pending outline writes (e.g. rename, delete or workspace close).
    func requestSidebarSelection(_ proposed: URL?) {
        sidebarSelectionRequest &+= 1
        let request = sidebarSelectionRequest
        let revision = selectionRevision
        let next = proposed?.standardizedFileURL
        DispatchQueue.main.async { [weak self] in
            guard let self, self.sidebarSelectionRequest == request,
                  self.selectionRevision == revision,
                  self.selection != next else { return }
            if let next {
                guard FileManager.default.fileExists(atPath: next.path),
                      self.roots.contains(where: { DocumentSafety.contains($0, next) }) else { return }
            }
            self.selection = next
        }
    }

    func isSidebarDirectoryExpanded(_ url: URL) -> Bool {
        expandedDirectories.contains { $0.standardizedFileURL.path == url.standardizedFileURL.path }
    }

    /// The disclosure button only requests a model change. No nested
    /// DisclosureGroup owns or caches a separate subtree.
    func toggleSidebarDirectory(_ url: URL) {
        let target = url.standardizedFileURL
        DispatchQueue.main.async { [weak self] in
            guard let self, self.roots.contains(where: { DocumentSafety.contains($0, target) }) else { return }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { return }
            if self.isSidebarDirectoryExpanded(target) {
                self.expandedDirectories = Set(self.expandedDirectories.filter { $0.standardizedFileURL.path != target.path })
            } else {
                self.expandedDirectories.insert(target)
            }
        }
    }

    enum SidebarFileAction {
        case rename
        case delete(permanently: Bool)
    }

    /// A SwiftUI keyboard callback can run during a view update. Queue the
    /// dialog request, not the filesystem mutation. Reject stale selections
    /// and avoid replacing an already presented sheet or alert.
    func requestSidebarFileAction(_ action: SidebarFileAction, for url: URL) {
        let target = url.standardizedFileURL
        let revision = selectionRevision
        let selectionRequest = sidebarSelectionRequest
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  self.selectionRevision == revision,
                  self.sidebarSelectionRequest == selectionRequest,
                  self.selection?.standardizedFileURL == target,
                  self.sheet == nil, self.alert == nil, !self.showPalette,
                  FileManager.default.fileExists(atPath: target.path),
                  self.roots.contains(where: { DocumentSafety.contains($0, target) }),
                  !self.roots.contains(where: { DocumentSafety.contains(target, $0) }) else { return }

            switch action {
            case .rename:
                self.promptRename(target)
            case .delete(let permanently):
                self.confirmDelete(target, permanently: permanently)
            }
        }
    }

    func selectionChanged(_ url: URL) {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue { openFile(url) }
    }

    func navigate(to d: Diagnostic) {
        guard d.hasLocation else { return }
        let url = URL(fileURLWithPath: d.file).standardizedFileURL
        bottomTab = .problems
        showBottomPanel = true
        openFile(url, line: d.line)
        diagnosticHighlight = JumpRequest(url: url, line: d.line)
    }

    /// Cleans generated simulation outputs only. FPGA outputs and user files outside
    /// the configured waveform directory are not included in this operation.
    func cleanProjectArtifacts() {
        guard !isBusy else { showError("Clean unavailable", "Stop the current simulation before cleaning."); return }
        guard let root = activeSimulationProjectRoot?.standardizedFileURL else {
            statusText = "No project is open"
            return
        }

        let fm = FileManager.default
        let options = simulationOptions()
        let outputDirectory = options.waveformDir.hasPrefix("/")
            ? URL(fileURLWithPath: options.waveformDir).standardizedFileURL
            : root.appendingPathComponent(options.waveformDir).standardizedFileURL
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        let outputPath = outputDirectory.resolvingSymlinksInPath().standardizedFileURL.path
        guard outputPath.hasPrefix(rootPath + "/") else {
            showError("Clean unavailable", "The configured waveform directory must be a subfolder of the HDL project. No files were removed.")
            return
        }

        var removed = 0
        let simulationBuild = root.appendingPathComponent("build/sim", isDirectory: true)
        let buildPath = simulationBuild.resolvingSymlinksInPath().standardizedFileURL.path
        guard buildPath.hasPrefix(rootPath + "/") else {
            showError("Clean unavailable", "The simulation build directory resolves outside the project. No files were removed.")
            return
        }

        if fm.fileExists(atPath: simulationBuild.path) {
            do {
                try fm.removeItem(at: simulationBuild)
                removed += 1
            } catch {
                showError("Clean failed", "Could not remove generated simulation build files: \(error.localizedDescription)")
                return
            }
        }

        if fm.fileExists(atPath: outputDirectory.path),
           let enumerator = fm.enumerator(
                at: outputDirectory,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
           ) {
            do {
                for case let file as URL in enumerator {
                    let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                    if values?.isSymbolicLink == true {
                        enumerator.skipDescendants()
                        continue
                    }
                    if values?.isDirectory == true { continue }
                    let ext = file.pathExtension.lowercased()
                    if ext == "vcd" || ext == "gtkw" {
                        try fm.removeItem(at: file)
                        removed += 1
                    }
                }
            } catch {
                showError("Clean failed", "Could not remove generated waveform files: \(error.localizedDescription)")
                refreshTrees()
                return
            }
        }

        if let lastVCDURL = lastVCD?.url.standardizedFileURL {
            let lastPath = lastVCDURL.path
            let inWaveformDirectory = lastPath == outputPath || lastPath.hasPrefix(outputPath + "/")
            let inSimulationBuild = lastPath == buildPath || lastPath.hasPrefix(buildPath + "/")
            if inWaveformDirectory || inSimulationBuild {
                lastVCD = nil
                selectedSignals.removeAll()
                signalOrder.removeAll()
            }
        }
        clearLog(.sim)
        diagnostics.removeAll { $0.source == "iverilog" }
        statusText = "Cleaned \(removed) generated simulation item(s)"
        refreshTrees()
    }

    func moveSignal(from source: IndexSet, to destination: Int, in ordered: [VCDVariable]) {
        var ids = ordered.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        signalOrder = ids
        UserDefaults.standard.set(ids, forKey: "verilogIDE.signalOrder")
    }

    func clearHistory() {
        guard !isBusy, let root = activeSimulationProjectRoot else { return }
        alert = AppAlert(title: "Clear simulation history?", message: "Only simulation records for this project will be removed.", actions: [
            AlertAction(title: "Clear History", role: .destructive) {
                guard !self.isBusy else { return }
                do {
                    try BuildHistory.clearSimulations(root)
                    self.history = self.activeSimulationProjectRoot.map { BuildHistory.simulationRecords($0) } ?? []
                } catch { self.showError("Could not clear simulation history", error.localizedDescription) }
            },
            AlertAction(title: "Cancel", role: .cancel)
        ])
    }

    // MARK: File operations
    func targetDirectory(for url: URL?) -> URL? {
        guard let url else { return activeProjectRoot }
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        return isDir.boolValue ? url : url.deletingLastPathComponent()
    }

    private func isSafeItemName(_ name: String) -> Bool {
        DocumentSafety.validName(name)
    }

    enum NewFileKind { case verilog, systemVerilog, testbench, text, header }
    func promptNewFile(_ kind: NewFileKind, in dir: URL? = nil) {
        guard let d = dir ?? targetDirectory(for: selection) else { showError("No folder", "Open a folder first."); return }
        let initial: String
        switch kind { case .verilog: initial = "module_name.v"; case .systemVerilog: initial = "module_name.sv"; case .testbench: initial = "module_name_tb.v"; case .text: initial = "notes.txt"; case .header: initial = "definitions.vh" }
        sheet = .prompt(PromptRequest(title: "New \(kind == .testbench ? "Testbench" : kind == .systemVerilog ? "SystemVerilog File" : kind == .text ? "Text File" : kind == .header ? "Header" : "Verilog File")",
                                      message: "Created in \(d.lastPathComponent)", initial: initial, confirmTitle: "Create") { name in
            guard self.isSafeItemName(name) else { self.showError("Invalid file name", "Use a single file name without path separators."); return }
            let url = d.appendingPathComponent(name)
            guard self.roots.contains(where: { DocumentSafety.contains($0, d) }) else { self.showError("Create blocked", "The folder is outside the workspace."); return }
            guard !FileManager.default.fileExists(atPath: url.path) else { self.showError("Already exists", "\(name) already exists."); return }
            let base = ProjectTemplates.identifier((name as NSString).deletingPathExtension)
            let sv = url.pathExtension.lowercased() == "sv"
            var body: String
            switch kind {
            case .testbench:
                body = "`timescale 1ns/1ps\n\nmodule \(base);\n    initial begin\n        $dumpfile(\"waveform.vcd\");\n        $dumpvars(0, \(base));\n        // stimulus here\n        #100 $finish;\n    end\nendmodule\n"
            case .text, .header: body = ""
            default: body = ProjectTemplates.moduleSkeleton(base, systemVerilog: sv)
            }
            do {
                try Data(body.utf8).write(to: url, options: .withoutOverwriting)
                self.refreshTrees(selecting: url)
                self.openFile(url)
            }
            catch { self.showError("Could not create file", error.localizedDescription) }
        })
    }

    func promptNewFolder(in dir: URL? = nil) {
        guard let d = dir ?? targetDirectory(for: selection) else { return }
        sheet = .prompt(PromptRequest(title: "New Folder", message: "Created in \(d.lastPathComponent)", initial: "folder", confirmTitle: "Create") { name in
            guard self.isSafeItemName(name) else { self.showError("Invalid folder name", "Use a single folder name without path separators."); return }
            guard self.roots.contains(where: { DocumentSafety.contains($0, d) }) else { self.showError("Create blocked", "The folder is outside the workspace."); return }
            let folder = d.appendingPathComponent(name).standardizedFileURL
            guard !FileManager.default.fileExists(atPath: folder.path) else { self.showError("Already exists", "\(name) already exists."); return }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                self.refreshTrees(selecting: folder)
                self.statusText = "Created folder \(folder.lastPathComponent)"
            }
            catch { self.showError("Could not create folder", error.localizedDescription) }
        })
    }

    func promptRename(_ url: URL) {
        let source = url.standardizedFileURL
        sheet = .prompt(PromptRequest(title: "Rename", initial: source.lastPathComponent, confirmTitle: "Rename") { rawName in
            let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard self.isSafeItemName(name) else {
                self.showError("Invalid name", "Use a single file or folder name without path separators.")
                return
            }
            guard name != source.lastPathComponent else { return }
            let destination = source.deletingLastPathComponent().appendingPathComponent(name).standardizedFileURL
            self.relocate(source, to: destination)
        })
    }

    private func remapPath(_ url: URL, from source: URL, to destination: URL) -> URL {
        let path = url.standardizedFileURL.path
        let sourcePath = source.standardizedFileURL.path
        let destinationPath = destination.standardizedFileURL.path
        if path == sourcePath { return destination.standardizedFileURL }
        if path.hasPrefix(sourcePath + "/") {
            return URL(fileURLWithPath: destinationPath + path.dropFirst(sourcePath.count)).standardizedFileURL
        }
        return url.standardizedFileURL
    }

    private func applyPathRemap(from source: URL, to destination: URL) {
        for tab in tabs {
            let next = remapPath(tab.url, from: source, to: destination)
            guard next.path != tab.url.standardizedFileURL.path else { continue }
            tab.url = next
            tab.diskDate = (try? FileManager.default.attributesOfItem(atPath: tab.url.path))?[.modificationDate] as? Date
            tab.missingOnDisk = false
        }
        if let selection {
            let next = remapPath(selection, from: source, to: destination)
            if next.path != selection.standardizedFileURL.path { self.selection = next }
        }
        expandedDirectories = Set(expandedDirectories.map { remapPath($0, from: source, to: destination) })
        diagnostics = diagnostics.map { diagnostic in
            guard !diagnostic.file.isEmpty else { return diagnostic }
            var updated = diagnostic
            updated.file = remapPath(URL(fileURLWithPath: diagnostic.file), from: source, to: destination).path
            return updated
        }
        searchResults = searchResults.map { hit in
            SearchHit(url: remapPath(hit.url, from: source, to: destination), line: hit.line, text: hit.text)
        }
        if let jump { self.jump = JumpRequest(url: remapPath(jump.url, from: source, to: destination), line: jump.line) }
        if let diagnosticHighlight {
            self.diagnosticHighlight = JumpRequest(
                url: remapPath(diagnosticHighlight.url, from: source, to: destination),
                line: diagnosticHighlight.line
            )
        }
    }

    func relocate(_ src: URL, to dest: URL) {
        move([src], into: dest.deletingLastPathComponent(), preservingDestinationName: dest.lastPathComponent)
    }

    /// Performs a multi-item move as one workspace update instead of rebuilding
    /// the entire tree after every individual item.
    func move(_ urls: [URL], into dir: URL) {
        move(urls, into: dir, preservingDestinationName: nil)
    }

    private func move(_ urls: [URL], into dir: URL, preservingDestinationName: String?) {
        let fm = FileManager.default
        let destinationDirectory = dir.standardizedFileURL
        guard roots.contains(where: { DocumentSafety.contains($0, destinationDirectory) }) else {
            showError("Move blocked", "The destination is outside the open workspace.")
            return
        }
        var destinationIsDirectory: ObjCBool = false
        guard fm.fileExists(atPath: destinationDirectory.path, isDirectory: &destinationIsDirectory),
              destinationIsDirectory.boolValue else {
            showError("Move failed", "The destination folder no longer exists.")
            refreshTrees()
            return
        }

        var moved: [(URL, URL)] = []
        var failures: [String] = []
        let candidates = urls.map(\.standardizedFileURL)
        let filtered = candidates.filter { candidate in
            !candidates.contains { other in
                other != candidate && candidate.path.hasPrefix(other.path + "/")
            }
        }

        for source in filtered {
            let sourcePath = source.path
            let destinationPath = destinationDirectory.path
            guard fm.fileExists(atPath: sourcePath) else {
                failures.append("\(source.lastPathComponent): source no longer exists")
                continue
            }
            guard roots.contains(where: { DocumentSafety.contains($0, source) }),
                  !roots.contains(where: { DocumentSafety.contains(source, $0) }) else {
                failures.append("\(source.lastPathComponent): use Import to copy external items; workspace roots cannot be moved")
                continue
            }
            guard sourcePath != destinationPath else { continue }
            if DocumentSafety.contains(source, destinationDirectory) {
                failures.append("\(source.lastPathComponent): cannot move a folder into itself")
                continue
            }

            let destinationName = preservingDestinationName ?? source.lastPathComponent
            let destination = destinationDirectory.appendingPathComponent(destinationName).standardizedFileURL
            guard destination != source else { continue }
            guard !fm.fileExists(atPath: destination.path) else {
                failures.append("\(source.lastPathComponent): an item named \(destination.lastPathComponent) already exists")
                continue
            }

            do {
                try fm.moveItem(at: source, to: destination)
                moved.append((source, destination))
                applyPathRemap(from: source, to: destination)
            } catch {
                failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
            }
        }

        guard !moved.isEmpty else {
            if !failures.isEmpty { showError("Move failed", failures.joined(separator: "\n")) }
            return
        }

        let preferredSelection = preservingDestinationName != nil && moved.count == 1
            ? moved[0].1 : selection
        refreshTrees(selecting: preferredSelection)
        refreshProject()
        if preservingDestinationName != nil && moved.count == 1 {
            statusText = "Renamed to \(moved[0].1.lastPathComponent)"
        } else {
            statusText = moved.count == 1 ? "Moved \(moved[0].1.lastPathComponent)" : "Moved \(moved.count) items"
        }
        if !failures.isEmpty { showError("Some items could not be moved", failures.joined(separator: "\n")) }
    }

    func duplicate(_ url: URL) {
        guard roots.contains(where: { DocumentSafety.contains($0, url) }),
              !roots.contains(where: { DocumentSafety.contains(url, $0) }) else { showError("Duplicate blocked", "Select an item inside the workspace."); return }
        let ext = url.pathExtension, base = url.deletingPathExtension().lastPathComponent
        var n = 1; var dest: URL
        repeat { dest = url.deletingLastPathComponent().appendingPathComponent("\(base) copy\(n > 1 ? " \(n)" : "")" + (ext.isEmpty ? "" : ".\(ext)")); n += 1 }
        while FileManager.default.fileExists(atPath: dest.path)
        do {
            try FileManager.default.copyItem(at: url, to: dest)
            refreshTrees(selecting: dest)
            statusText = "Duplicated \(dest.lastPathComponent)"
        } catch { showError("Duplicate failed", error.localizedDescription) }
    }

    func confirmDelete(_ url: URL, permanently: Bool = false) {
        let target = url.standardizedFileURL
        guard roots.contains(where: { DocumentSafety.contains($0, target) }),
              !roots.contains(where: { DocumentSafety.contains(target, $0) }) else {
            showError("Delete blocked", "Workspace roots and items outside the workspace cannot be deleted here.")
            return
        }
        let title = target.lastPathComponent
        let affectedTabs = tabs.filter { tab in
            let path = tab.url.standardizedFileURL.path
            let targetPath = target.path
            return path == targetPath || path.hasPrefix(targetPath + "/")
        }
        let dirtyCount = affectedTabs.filter(\.isDirty).count

        let alertTitle = permanently
            ? "Permanently delete “\(title)”?"
            : "Move “\(title)” to the Trash?"
        let alertMessage: String

        if permanently {
            alertMessage = dirtyCount > 0
                ? "This cannot be undone. \(dirtyCount) open tab(s) contain unsaved changes that will be discarded."
                : "This action cannot be undone."
        } else {
            alertMessage = dirtyCount > 0
                ? "The item can be restored from the Trash. \(dirtyCount) open tab(s) contain unsaved changes that will be discarded."
                : "You can restore it from the Trash."
        }

        alert = AppAlert(
            title: alertTitle,
            message: alertMessage,
            actions: [
                AlertAction(
                    title: permanently ? "Delete Permanently" : "Move to Trash",
                    role: .destructive
                ) {
                    self.performDelete(target, permanently: permanently)
                },
                AlertAction(title: "Cancel", role: .cancel)
            ]
        )
    }

    private func performDelete(_ target: URL, permanently: Bool) {
        let fm = FileManager.default
        let targetPath = target.standardizedFileURL.path

        guard roots.contains(where: { DocumentSafety.contains($0, target) }),
              !roots.contains(where: { DocumentSafety.contains(target, $0) }) else {
            showError("Delete blocked", "The item is no longer safely inside the workspace.")
            return
        }
        guard fm.fileExists(atPath: targetPath) else {
            showError("Delete failed", "The selected item no longer exists.")
            refreshTrees()
            return
        }

        do {
            if permanently {
                try fm.removeItem(at: target)
            } else {
                var resultingURL: NSURL?
                try fm.trashItem(at: target, resultingItemURL: &resultingURL)
            }

            let tabsToClose = tabs.filter { tab in
                let tabPath = tab.url.standardizedFileURL.path
                return tabPath == targetPath || tabPath.hasPrefix(targetPath + "/")
            }
            for tab in tabsToClose { close(tab, force: true) }

            if let selectedPath = selection?.standardizedFileURL.path,
               selectedPath == targetPath || selectedPath.hasPrefix(targetPath + "/") {
                selection = nil
            }

            if let highlightedPath = diagnosticHighlight?.url.standardizedFileURL.path,
               highlightedPath == targetPath || highlightedPath.hasPrefix(targetPath + "/") {
                diagnosticHighlight = nil
            }

            refreshTrees()
            refreshProject()
            statusText = permanently
                ? "Permanently deleted \(target.lastPathComponent)"
                : "Moved \(target.lastPathComponent) to Trash"
        } catch {
            showError(
                permanently ? "Permanent deletion failed" : "Move to Trash failed",
                error.localizedDescription
            )
            refreshTrees()
        }
    }

    func importFiles(into dir: URL? = nil) {
        guard let destination = dir ?? targetDirectory(for: fileOperationTarget),
              roots.contains(where: { DocumentSafety.contains($0, destination) }) else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = true; panel.allowsMultipleSelection = true
        panel.prompt = "Import Copies"
        guard panel.runModal() == .OK else { return }
        copyFiles(panel.urls, into: destination)
    }

    func copyFiles(_ urls: [URL], into dir: URL) {
        guard roots.contains(where: { DocumentSafety.contains($0, dir) }) else {
            showError("Copy blocked", "Destination must be inside the workspace."); return
        }
        var errors: [String] = []
        for source in urls {
            guard !DocumentSafety.contains(source, dir) else { errors.append("Cannot copy a folder into itself."); continue }
            let destination = dir.appendingPathComponent(source.lastPathComponent)
            do { try FileManager.default.copyItem(at: source, to: destination) }
            catch { errors.append("\(source.lastPathComponent): \(error.localizedDescription)") }
        }
        refreshTrees()
        if !errors.isEmpty { showError("Some copies failed", errors.joined(separator: "\n")) }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    // MARK: Search
    func searchProject(_ q: String) {
        guard !q.isEmpty, let root = activeProjectRoot else { searchResults = []; return }
        Task {
            let hits: [SearchHit] = await Task.detached {
                var out: [SearchHit] = []
                guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey], options: [.skipsHiddenFiles]) else { return out }
                while let u = en.nextObject() as? URL {
                    let v = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
                    if v?.isDirectory == true { if ["build", "node_modules", ".build"].contains(u.lastPathComponent) { en.skipDescendants() }; continue }
                    guard (v?.fileSize ?? 0) < 2_000_000, let text = readTextFile(u) else { continue }
                    for (i, l) in text.components(separatedBy: "\n").enumerated() where l.localizedCaseInsensitiveContains(q) {
                        out.append(SearchHit(url: u, line: i + 1, text: l.trimmingCharacters(in: .whitespaces)))
                        if out.count >= 500 { return out }
                    }
                }
                return out
            }.value
            searchResults = hits
        }
    }

    // MARK: Command palette
    var paletteCommands: [PaletteCommand] {
        [PaletteCommand(title: "Run Simulation", shortcut: "⌘R") { self.runSimulation() },
         PaletteCommand(title: "Stop Process", shortcut: "⌘.") { self.stopProcess() },
         PaletteCommand(title: "Open Waveform", shortcut: "⇧⌘W") { self.openWaveform() },
         PaletteCommand(title: "Clean Simulation Files", shortcut: "") { self.cleanProjectArtifacts() },
         PaletteCommand(title: "Simulation History", shortcut: "") { self.bottomTab = .history; self.showBottomPanel = true },
         PaletteCommand(title: "Find in Files", shortcut: "⇧⌘F") { self.bottomTab = .search; self.showBottomPanel = true },
         PaletteCommand(title: "New Verilog File…", shortcut: "⌘N") { self.promptNewFile(.verilog) },
         PaletteCommand(title: "New Testbench…", shortcut: "") { self.promptNewFile(.testbench) },
         PaletteCommand(title: "Open Folder…", shortcut: "⇧⌘O") { self.openFolderPanel() },
         PaletteCommand(title: "New Project…", shortcut: "") { self.sheet = .newSimProject },
         PaletteCommand(title: "Toolchain Manager…", shortcut: "") { self.sheet = .toolchain },
         PaletteCommand(title: "New Terminal", shortcut: "⌃⇧`") { self.showTerminal(new: true) },
         PaletteCommand(title: "Toggle Bottom Panel", shortcut: "⌘J") { self.showBottomPanel.toggle() }]
    }

    func showTerminal(new: Bool = false, at dir: URL? = nil) {
        bottomTab = .terminal; showBottomPanel = true
        if new || terminals.groups.isEmpty { terminals.newTerminal(cwd: dir ?? activeProjectRoot ?? URL(fileURLWithPath: NSHomeDirectory())) }
    }
}
