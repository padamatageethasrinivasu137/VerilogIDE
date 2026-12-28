import SwiftUI
import AppKit
import Combine
import UniformTypeIdentifiers
import Darwin
import Dispatch
import VerilogIDECore

@MainActor
final class AppState: ObservableObject {
    // Workspace
    weak var workspaceWindow: NSWindow?
    @Published var roots: [URL] = []
    @Published var rootNodes: [FileNode] = []
    @Published var selection: URL? {
        didSet {
            selectionRevision &+= 1
            if !updatingSidebarSelection {
                let next = Set(selection.map { [$0.standardizedFileURL] } ?? [])
                if sidebarSelections != next { sidebarSelections = next }
            }
        }
    }
    @Published private(set) var sidebarSelections: Set<URL> = []
    private var updatingSidebarSelection = false
    private struct CutEntry {
        let url: URL
        let identity: WorkspaceTransfer.Identity
    }
    private var cutEntries: [CutEntry] = []
    private var cutPasteboardChange: Int?
    private var selectionRevision: UInt64 = 0
    private var sidebarSelectionRequest: UInt64 = 0
    @Published var expandedDirectories: Set<URL> = []
    @Published private(set) var showHiddenWorkspaceFiles = UserDefaults.standard.bool(forKey: "workspace.showHiddenFiles")
    @Published var tabs: [EditorTab] = []
    @Published var activeTabID: UUID?
    @Published var recentProjects: [URL] = []
    @Published private(set) var editorFocusRequest: UUID?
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
    @Published private(set) var activity = ProjectActivity(root: nil)
    private var activities: [String: ProjectActivity] = [:]
    private var activitySubscription: AnyCancellable?
    var runningActivity: ProjectActivity?
    @Published var isOpeningWaveform = false
    var indexingTask: Task<SourceIndex, Never>?
    var simulationTask: Task<Void, Never>?
    // FPGA
    @Published var fpgaConfig: FPGAProjectConfig?
    @Published var resources: [ResourceEntry] = []
    @Published var timing: TimingSummary?
    @Published var drcLines: [String] = []
    @Published var detected: [DetectedDevice] = []
    @Published var usbDevices: [USBDevice] = []
    @Published var pinDB: PinDatabase?
    @Published var toolInfos: [ToolInfo] = []
    @Published private(set) var refreshingTools = false
    private var toolRefreshID = UUID()
    @Published var searchResults: [SearchHit] = []
    private var projectSearchGeneration = UUID()
    private var searchTask: Task<ProjectSearch.Result, Never>?
    private var searchRoot: URL?
    @Published var searchFocus = UUID()
    @Published var projectQuery = ""
    @Published var matchCase = false
    @Published var matchIdentifier = false
    @Published private(set) var searchSummary = ""
    @Published private(set) var searching = false

    let terminals = TerminalManager()
    let simulation = SimulationManager()
    let waveform = WaveformManager()
    let locator = ToolLocator.shared
    var fpgaHandle: ProcessHandle?
    var cancelRequested = false
    private var observers: [NSObjectProtocol] = []
    private var directorySources: [URL: any DispatchSourceProtocol] = [:]
    private var pendingTreeRefresh: DispatchWorkItem?
    private var invalidatedWatchers = Set<URL>()
    private let recoveryStore: DocumentRecoveryStore?
    private static var defaultRecovery: DocumentRecoveryStore? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first.map {
            let folder = Bundle.main.bundleIdentifier == "dev.local.VerilogIDE.Acceptance"
                ? "VerilogIDE.Acceptance" : "VerilogIDE"
            return DocumentRecoveryStore(directory: $0.appendingPathComponent(folder + "/DocumentRecovery", isDirectory: true))
        }
    }
    private var pendingRecovery: [UUID: DispatchWorkItem] = [:]
    private var recoveryEnding = false
    @Published private(set) var availableRecoveryCount = 0
    @Published private(set) var recoveryWarning: String?

    init(recoveryDirectory: URL? = nil) {
        recoveryStore = recoveryDirectory.map(DocumentRecoveryStore.init(directory:)) ?? Self.defaultRecovery
        UserDefaults.standard.register(defaults: ["autoSaveBeforeRun": true, "autoLaunchGTKWave": true, "simTimeout": 60.0,
                                                  "waveformDir": "simulation", "editorFontSize": 13.0, "theme": "system"])
        applyToolSettings(); applyTheme()
        recentProjects = (UserDefaults.standard.stringArray(forKey: "recentProjects") ?? []).map { URL(fileURLWithPath: $0) }
        if UserDefaults.standard.flag("workspace.reopenFolders", true) {
            for path in UserDefaults.standard.stringArray(forKey: "workspaces") ?? [] {
                let url = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
                var directory: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &directory), directory.boolValue,
                   !roots.contains(where: { $0.path == url.path }) { roots.append(url) }
            }
        }
        refreshTrees()
        refreshProject()
        do {
            availableRecoveryCount = try recoveryStore?.identifiers().count ?? 0
        } catch { recoveryWarning = error.localizedDescription }
        if availableRecoveryCount == 0, !roots.isEmpty { restoreSession() }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.flushDocumentRecovery() }
        })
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
        guard let ref = activeTab?.url ?? selection else { return roots.first }
        if let root = closestWorkspaceRoot(to: ref) { return root }
        return activeTab?.url.deletingLastPathComponent() ?? roots.first
    }

    func closestWorkspaceRoot(to file: URL) -> URL? {
        roots.filter { DocumentSafety.contains($0, file) }
            .max { $0.pathComponents.count < $1.pathComponents.count }
    }

    /// Resolve the HDL project containing the active source. A workspace may contain
    /// several independent examples (for example Samples/*); simulation must index
    /// only the nearest actual project, not every Verilog file in the workspace.
    var activeSimulationProjectRoot: URL? {
        if let file = activeTab?.url ?? selection { return simulationProjectRoot(for: file) }
        return activeProjectRoot
    }

    // Both cleanup menus and the toolbar share availability. The action
    // still revalidates the project and busy state after confirmation.
    var canCleanSimulationFiles: Bool {
        !isBusy && !isOpeningWaveform && activeSimulationProjectRoot != nil
    }

    func simulationProjectRoot(for fileURL: URL) -> URL {
        SourceIndex.projectRoot(for: fileURL, workspaceRoots: roots)
    }
    /// Use the current project boundary and unsaved buffers; this bounded
    /// editor lookup is independent of the simulation dependency graph.
    func editorModuleDefinitions(for file: URL) -> [HDLModuleDefinition] {
        let root = simulationProjectRoot(for: file)
        let buffers = tabs.reduce(into: [URL: String]()) { $0[$1.url] = $1.text }
        return HDLEditorSymbols.projectDefinitions(root: root, buffers: buffers)
    }

    func goToEditorModule(_ name: String, from tab: EditorTab) {
        guard activeTabID == tab.id else { return }
        let matches = editorModuleDefinitions(for: tab.url).filter { $0.name == name }
        if matches.count == 1, let match = matches.first {
            openFile(match.file, line: match.line)
        } else if matches.isEmpty {
            showError("Module definition not found", "No declaration of \(name) was found in the bounded project index. Local signals and macro-expanded definitions are not resolved yet.")
        } else {
            showError("Multiple module definitions", "More than one declaration of \(name) was found. No definition was selected automatically.\n\n" +
                matches.prefix(12).map { "\($0.file.path):\($0.line)" }.joined(separator: "\n"))
        }
    }

    var windowTitle: String { "VerilogIDE" }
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
    func refreshTools() {
        let request = UUID()
        toolRefreshID = request
        refreshingTools = true
        applyToolSettings()
        locator.resetCache()
        Task {
            let result = await locator.allInfo()
            guard request == toolRefreshID else { return }
            toolInfos = result
            refreshingTools = false
        }
    }

    func detectTools() {
        // Explicit choices always win. A refresh must not erase an override.
        refreshTools()
    }

    // MARK: Workspace
    func showError(_ title: String, _ message: String) { alert = AppAlert(title: title, message: message) }

    /// Rebuilds the workspace snapshot and keeps a watcher on each visible directory.
    /// This catches filesystem changes made by the IDE, Finder, and drag-and-drop.
    func setShowHiddenWorkspaceFiles(_ visible: Bool) {
        guard showHiddenWorkspaceFiles != visible else { return }
        showHiddenWorkspaceFiles = visible
        UserDefaults.standard.set(visible, forKey: "workspace.showHiddenFiles")
        refreshTrees()
    }

    /// Reveal the parent chain of an item created or renamed by the IDE.
    /// This is lexical within the selected workspace, not a symlink walk.
    private func expandAncestors(of url: URL) {
        let path = url.standardizedFileURL.path
        guard let root = roots.filter({ path == $0.path || path.hasPrefix($0.path + "/") })
            .max(by: { $0.path.count < $1.path.count }) else { return }
        var parent = url.standardizedFileURL.deletingLastPathComponent()
        while parent.path != root.standardizedFileURL.path,
              parent.path.hasPrefix(root.standardizedFileURL.path + "/") {
            expandedDirectories.insert(parent)
            let next = parent.deletingLastPathComponent()
            guard next.path != parent.path else { break }
            parent = next
        }
    }

    func refreshTrees(selecting preferredSelection: URL? = nil) {
        // Retain remembered expansion of descendants under collapsed folders.
        // Remove only paths that have genuinely disappeared or left the roots.
        let expansion = Set(expandedDirectories.filter { url in
            var isDir: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue &&
                (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true &&
                roots.contains(where: { DocumentSafety.contains($0, url) })
        })
        if expandedDirectories != expansion { expandedDirectories = expansion }
        if let preferredSelection { expandAncestors(of: preferredSelection) }

        let snapshot = roots.compactMap { root in
            FileManager.default.fileExists(atPath: root.path)
                ? FileNode.loadVisible(root, expandedDirectories: expandedDirectories, showHidden: showHiddenWorkspaceFiles) : nil
        }
        if rootNodes != snapshot {
            sidebarSelectionRequest &+= 1
            rootNodes = snapshot
        }
        let visiblePaths = Set(rootNodes.flatMap { $0.visibleRows(expandedDirectories: expandedDirectories).map(\.node.url.path) })
        if let preferredSelection, visiblePaths.contains(preferredSelection.standardizedFileURL.path) {
            setSidebarSelections([preferredSelection.standardizedFileURL])
        } else {
            setSidebarSelections(Set(sidebarSelections.filter { visiblePaths.contains($0.standardizedFileURL.path) }))
        }
        synchronizeDirectoryWatchers()
    }

    private func synchronizeDirectoryWatchers() {
        var directories = Set<URL>()
        func collect(_ node: FileNode) {
            guard node.isDirectory, node.children != nil else { return }
            let url = node.url.standardizedFileURL
            directories.insert(url)
            for child in node.children ?? [] { collect(child) }
        }
        for root in rootNodes { collect(root) }
        // Collapsing a directory must not stop monitoring an open document's
        // parent. Directory observation is best effort; activation and save
        // still perform independent byte-baseline checks.
        for tab in tabs {
            let directory = tab.url.deletingLastPathComponent().standardizedFileURL
            directories.insert(directory)
            // Directory events alone miss writes to an existing inode.
            if !tab.missingOnDisk { directories.insert(tab.url.standardizedFileURL) }
        }

        let obsoleteURLs = directorySources.keys.filter { !directories.contains($0) || invalidatedWatchers.contains($0) }
        invalidatedWatchers.removeAll()
        for url in obsoleteURLs {
            directorySources.removeValue(forKey: url)?.cancel()
        }

        for url in directories where directorySources[url] == nil {
            let descriptor = open(url.path, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC)
            guard descriptor >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor,
                eventMask: [.write, .delete, .rename, .attrib, .extend, .link, .revoke],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let source = self.directorySources[url] as? DispatchSourceFileSystemObject,
                       !source.data.intersection([.delete, .rename, .revoke]).isEmpty {
                        self.invalidatedWatchers.insert(url)
                    }
                    self.scheduleTreeRefresh()
                }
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
        if activeProjectRoot?.path != searchRoot?.path { invalidateProjectSearch() }
        // Legacy FPGA data stays on disk, but is not loaded or activated in v1.
        fpgaConfig = nil
        pinDB = nil
        resources = []
        timing = nil
        drcLines = []
        let root = activeSimulationProjectRoot
        let key = root?.resolvingSymlinksInPath().standardizedFileURL.path ?? ""
        let next = activities[key] ?? ProjectActivity(root: root)
        activities[key] = next
        if activity !== next {
            activity = next
            activitySubscription = next.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
            if let wave = next.lastVCD, !FileManager.default.fileExists(atPath: wave.url.path) {
                next.clearWaveform()
            }
        }
        // Keep inactive results bounded, including when browsing many samples
        // inside one parent folder. History remains available on disk.
        if activities.count > 12,
           let old = activities.first(where: { $0.value !== next && $0.value !== runningActivity }) {
            activities.removeValue(forKey: old.key)
        }
    }

    private func persistRoots() { UserDefaults.standard.set(roots.map { $0.path }, forKey: "workspaces") }

    func clearRecentFolders() {
        recentProjects = []
        UserDefaults.standard.removeObject(forKey: "recentProjects")
    }

    func addRoot(_ url: URL) {
        let u = url.resolvingSymlinksInPath().standardizedFileURL
        var isDir: ObjCBool = false
        guard u.isFileURL, FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue else {
            showError("Folder unavailable", "Check the folder location and permissions.\n\n" + url.path)
            return
        }
        if !roots.contains(where: { $0.path == u.path }) { roots.append(u) }
        recentProjects.removeAll { $0.resolvingSymlinksInPath().path == u.path }; recentProjects.insert(u, at: 0); recentProjects = Array(recentProjects.prefix(10))
        UserDefaults.standard.set(recentProjects.map { $0.path }, forKey: "recentProjects")
        persistRoots(); refreshTrees(); refreshProject()
    }

    func closeProject(_ root: URL) {
        let rootPath = root.resolvingSymlinksInPath().standardizedFileURL.path
        guard roots.contains(where: { $0.resolvingSymlinksInPath().standardizedFileURL.path == rootPath }) else { return }
        let tabsToClose = tabs.filter { closestWorkspaceRoot(to: $0.url)?.resolvingSymlinksInPath().standardizedFileURL.path == rootPath }
        guard confirmClosing(tabsToClose, title: "Close project?") else { return }
        for tab in tabsToClose { close(tab, force: true) }
        if let selectedPath = selection?.resolvingSymlinksInPath().standardizedFileURL.path,
           selectedPath == rootPath || selectedPath.hasPrefix(rootPath + "/") {
            selection = nil
        }
        roots.removeAll { $0.resolvingSymlinksInPath().standardizedFileURL.path == rootPath }
        expandedDirectories = Set(expandedDirectories.filter { url in
            let path = url.standardizedFileURL.path
            return (path != rootPath && !path.hasPrefix(rootPath + "/")) || closestWorkspaceRoot(to: url) != nil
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
    func openWorkspaceItem(_ url: URL) {
        guard url.isFileURL else { return }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
            addRoot(url)
        } else {
            openFile(url)
        }
    }

    func openFilePanel() {
        let p = NSOpenPanel(); p.canChooseFiles = true; p.canChooseDirectories = false; p.allowsMultipleSelection = true
        p.allowedContentTypes = []
        if p.runModal() == .OK { p.urls.forEach { openFile($0) } }
    }

    // MARK: Document recovery
    func observeRecovery(_ tab: EditorTab) {
        tab.onTextChanged = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.scheduleDocumentRecovery(tab)
        }
    }

    private func scheduleDocumentRecovery(_ tab: EditorTab) {
        // Bound the capture interval even during continuous typing.
        guard !recoveryEnding, pendingRecovery[tab.id] == nil else { return }
        let work = DispatchWorkItem { [weak self, weak tab] in
            guard let self, let tab, self.tabs.contains(where: { $0 === tab }) else { return }
            self.pendingRecovery[tab.id] = nil
            self.persistDocumentRecovery(tab)
        }
        pendingRecovery[tab.id] = work
        // Capture the latest buffer at most once per half-second of editing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func persistDocumentRecovery(_ tab: EditorTab) {
        guard let recoveryStore else {
            if tab.isDirty { recoveryWarning = "Application Support is unavailable; save your edits." }
            return
        }
        do {
            if tab.isDirty {
                try recoveryStore.write(DocumentRecovery(id: tab.id, url: tab.url, text: tab.text,
                    baseline: tab.savedData, encoding: tab.encoding))
            } else {
                try recoveryStore.remove(tab.id)
            }
        } catch {
            recoveryWarning = "\(tab.title): \(error.localizedDescription)"
        }
    }

    func flushDocumentRecovery() {
        guard !recoveryEnding else { return }
        for work in pendingRecovery.values { work.cancel() }
        pendingRecovery.removeAll()
        for tab in tabs { persistDocumentRecovery(tab) }
    }

    @discardableResult
    private func removeDocumentRecovery(_ tab: EditorTab) -> Bool {
        pendingRecovery.removeValue(forKey: tab.id)?.cancel()
        do {
            try recoveryStore?.remove(tab.id)
            return true
        } catch {
            recoveryWarning = "\(tab.title): \(error.localizedDescription)"
            return false
        }
    }

    /// Called only after a successful Save/Discard/Cancel decision.
    func finishDocumentRecoveryForQuit() -> Bool {
        // AppKit may post willResignActive during termination. Do not
        // recreate snapshots for documents the user explicitly discarded.
        recoveryEnding = true
        var ok = true
        for tab in tabs { if !removeDocumentRecovery(tab) { ok = false } }
        if !ok {
            let prompt = NSAlert()
            prompt.messageText = "Some recovery files could not be removed"
            prompt.informativeText = "The recovery files have been retained. You may quit anyway, or cancel and inspect the recovery warning."
            prompt.addButton(withTitle: "Cancel")
            prompt.addButton(withTitle: "Quit Anyway")
            if prompt.runModal() != .alertSecondButtonReturn {
                recoveryEnding = false
                flushDocumentRecovery()
                return false
            }
        }
        return true
    }

    func recoverUnsavedDocuments() {
        guard let recoveryStore else { showError("Recovery unavailable", "Application Support is unavailable."); return }
        do {
            let existingIDs = Set(tabs.map(\.id))
            let ids = try recoveryStore.identifiers().filter { !existingIDs.contains($0) }
            availableRecoveryCount = ids.count
            var records: [DocumentRecovery] = []
            var failures: [String] = []
            for id in ids {
                do { records.append(try recoveryStore.read(id)) }
                catch { failures.append("\(id): \(error.localizedDescription)") }
            }
            guard !records.isEmpty else {
                showError(failures.isEmpty ? "No unsaved recovery" : "Recovery files could not be read",
                          failures.isEmpty ? "There are no additional saved recovery snapshots." : failures.joined(separator: "\n"))
                return
            }
            records.sort { $0.updatedAt > $1.updatedAt }
            let prompt = NSAlert()
            prompt.messageText = "Restore \(records.count) unsaved document(s)?"
            prompt.informativeText = "Recovered text opens as unsaved edits. Original files are never overwritten by restoration. Already-open paths will be skipped.\n\n" +
                records.prefix(10).map(\.path).joined(separator: "\n") +
                (records.count > 10 ? "\n…and \(records.count - 10) more" : "")
            prompt.addButton(withTitle: "Restore")
            prompt.addButton(withTitle: "Cancel")
            guard prompt.runModal() == .alertFirstButtonReturn else { return }

            var restored: [EditorTab] = []
            // Never merge independent recovery buffers or replace open edits.
            for record in records {
                guard !tabs.contains(where: { $0.url.resolvingSymlinksInPath().standardizedFileURL.path == record.url.resolvingSymlinksInPath().standardizedFileURL.path }),
                      let baselineText = record.baselineText else {
                    failures.append("Skipped \(record.path): already open or invalid baseline.")
                    continue
                }
                let tab = EditorTab(url: record.url, text: baselineText, encoding: record.originalEncoding,
                                    data: record.baseline, id: record.id)
                tab.text = record.text
                tab.missingOnDisk = !FileManager.default.fileExists(atPath: record.url.path)
                tab.externalConflict = (try? DocumentSafety.read(record.url).data) != record.baseline
                observeRecovery(tab)
                tabs.append(tab)
                restored.append(tab)
            }
            if let last = restored.last { activate(last); synchronizeDirectoryWatchers() }
            availableRecoveryCount = ids.count - restored.count
            statusText = "Recovered \(restored.count) unsaved document(s)"
            if !failures.isEmpty { showError("Some recovery files were not restored", failures.joined(separator: "\n")) }
        } catch { showError("Recovery failed", error.localizedDescription) }
    }

    // MARK: Tabs
    func openFile(_ url: URL, line: Int? = nil, focusEditor: Bool = true) {
        if url.pathExtension.lowercased() == "vcd", line == nil {
            openWaveform(vcdURL: url, inspectOnly: true)
            return
        }
        // Opening a source while typing in the shell must not request
        // editor focus. Explicit navigation to a location still targets it.
        let focusEditor = focusEditor && (line != nil || !terminals.hasFocusedSession)
        let u = url.standardizedFileURL
        let physical = u.resolvingSymlinksInPath().standardizedFileURL
        if let t = tabs.first(where: { $0.url.standardizedFileURL == u || $0.physicalURL.path == physical.path }) {
            activate(t, focusEditor: focusEditor)
        }
        else {
            do {
                let document = try DocumentSafety.read(u)
                let t = EditorTab(url: u, text: document.text, encoding: document.encoding, data: document.data)
                observeRecovery(t)
                tabs.append(t); activate(t, focusEditor: focusEditor)
            } catch { showError("Cannot open file", error.localizedDescription); return }
        }
        if let line, let current = activeTab { jump = JumpRequest(url: current.url, line: line) }
        synchronizeDirectoryWatchers()
    }

    func activate(_ t: EditorTab, focusEditor: Bool = true) {
        // A single click previews the file but keeps the explorer's responder.
        // Explicit editor tab activation and diagnostic navigation request focus.
        editorFocusRequest = focusEditor ? UUID() : nil
        activeTabID = t.id
        if focusEditor && UserDefaults.standard.flag("workspace.revealActiveFile", true) {
            revealInExplorer(t)
        }
        if activity.root?.resolvingSymlinksInPath().path != activeSimulationProjectRoot?.resolvingSymlinksInPath().path {
            refreshProject()
        }
    }

    func revealInExplorer(_ tab: EditorTab) {
        guard closestWorkspaceRoot(to: tab.url) != nil else { return }
        if !rootNodes.contains(where: { node in
            node.visibleRows(expandedDirectories: expandedDirectories).contains { $0.node.url.path == tab.url.path }
        }) {
            refreshTrees(selecting: tab.url)
        } else {
            setSidebarSelections([tab.url])
        }
    }

    @discardableResult
    func save(_ t: EditorTab) -> Bool {
        guard t.isDirty else { return true }
        guard let data = t.text.data(using: t.encoding) else {
            showError("Save failed", "Text cannot be encoded. Use Save As to preserve a UTF-8 copy.")
            return false
        }
        do {
            guard t.url.resolvingSymlinksInPath().standardizedFileURL.path == t.physicalURL.path else {
                throw DocumentSafety.Failure.changedOnDisk
            }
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
        t.physicalURL = t.url.resolvingSymlinksInPath().standardizedFileURL
        t.missingOnDisk = false; t.externalConflict = false
        t.diskDate = (try? FileManager.default.attributesOfItem(atPath: t.url.path))?[.modificationDate] as? Date
        removeDocumentRecovery(t)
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
            guard !tabs.contains(where: { $0 !== t && $0.physicalURL.path == url.resolvingSymlinksInPath().path })
                else { throw DocumentSafety.Failure.changedOnDisk }
            let data = Data(t.text.utf8)
            guard data.count <= 16 * 1024 * 1024 else { throw DocumentSafety.Failure.tooLarge }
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
        removeDocumentRecovery(t)
        t.onTextChanged = nil
        tabs.remove(at: i)
        if activeTabID == t.id {
            if tabs.isEmpty {
                activeTabID = nil
                if selection?.path == t.url.path { setSidebarSelections([]) }
            } else {
                activate(tabs[min(i, tabs.count - 1)], focusEditor: !terminals.hasFocusedSession)
            }
        }
        synchronizeDirectoryWatchers()
        refreshProject()
    }
    func closeActive() { if let t = activeTab { close(t) } }

    func checkDiskChanges() {
        for t in tabs {
            guard FileManager.default.fileExists(atPath: t.url.path) else {
                t.missingOnDisk = true; t.externalConflict = t.isDirty
                continue
            }
            if t.missingOnDisk { t.missingOnDisk = false }
            guard t.url.resolvingSymlinksInPath().standardizedFileURL.path == t.physicalURL.path,
                  let document = try? DocumentSafety.read(t.url) else { t.externalConflict = true; continue }
            if document.data != t.savedData {
                if t.isDirty { t.externalConflict = true }
                else {
                    t.encoding = document.encoding; t.savedText = document.text
                    t.text = document.text; markSaved(t, data: document.data)
                }
            } else if t.externalConflict { t.externalConflict = false }
        }
    }

    /// SwiftUI's outline coordinator can write its selection binding while
    /// processing a view update. Do not publish from that callback. Only the
    /// latest request survives, and a newer programmatic selection invalidates
    /// pending outline writes (e.g. rename, delete or workspace close).
    private func setSidebarSelections(_ next: Set<URL>) {
        guard sidebarSelections != next else { return }
        updatingSidebarSelection = true
        defer { updatingSidebarSelection = false }
        sidebarSelections = next
        selectionRevision &+= 1
        let primary = selection.flatMap { next.contains($0) ? $0 : nil } ?? next.sorted { $0.path < $1.path }.first
        if selection != primary {
            selection = primary
            if activeTab == nil { refreshProject() }
        }
    }

    func requestSidebarSelection(_ proposed: Set<URL>) {
        sidebarSelectionRequest &+= 1
        let request = sidebarSelectionRequest
        let revision = selectionRevision
        let next = Set(proposed.map(\.standardizedFileURL))
        DispatchQueue.main.async { [weak self] in
            guard let self, self.sidebarSelectionRequest == request,
                  self.selectionRevision == revision else { return }
            guard next.allSatisfy({ url in
                FileManager.default.fileExists(atPath: url.path) &&
                self.roots.contains(where: { DocumentSafety.contains($0, url) })
            }) else { return }
            let visible = Set(self.rootNodes.flatMap { $0.visibleRows(expandedDirectories: self.expandedDirectories).map(\.node.url.path) })
            guard next.allSatisfy({ visible.contains($0.path) }) else { return }
            guard self.sidebarSelections != next else { return }
            self.setSidebarSelections(next)
            if next.count == 1, let url = next.first { self.selectionChanged(url) }
        }
    }

    func sidebarTargets(for row: URL? = nil) -> [URL] {
        if let row, !sidebarSelections.contains(row.standardizedFileURL) { return [row] }
        return WorkspaceTransfer.topLevel(Array(sidebarSelections))
    }

    private func isMutableWorkspaceItem(_ url: URL) -> Bool {
        roots.contains(where: { DocumentSafety.contains($0, url) }) &&
        !roots.contains(where: { DocumentSafety.contains(url, $0) })
    }

    func copySidebarItems(_ urls: [URL], cut: Bool = false) {
        let items = WorkspaceTransfer.topLevel(urls)
        guard !items.isEmpty else { return }
        do {
            let entries = try items.map { url -> CutEntry in
                guard isMutableWorkspaceItem(url) else { throw WorkspaceTransfer.Failure.invalidItem }
                return CutEntry(url: url, identity: try WorkspaceTransfer.identity(url))
            }
            let board = NSPasteboard.general
            board.clearContents()
            guard board.writeObjects(items.map { $0 as NSURL }) else {
                cutEntries = []; cutPasteboardChange = nil
                showError("Clipboard unavailable", "Could not write file URLs to the clipboard.")
                return
            }
            cutEntries = cut ? entries : []
            cutPasteboardChange = cut ? board.changeCount : nil
            statusText = cut ? "Cut \(items.count) item(s) — Paste to move" : "Copied \(items.count) item(s)"
        } catch { showError("Clipboard action blocked", error.localizedDescription) }
    }

    /// External clipboard URLs are always copied. Cut is session-local,
    /// requires an unchanged pasteboard, and verifies the original identities.
    func pasteSidebarItems(into directory: URL) {
        guard roots.contains(where: { DocumentSafety.contains($0, directory) }) else {
            showError("Paste blocked", "Choose a folder inside the workspace."); return
        }
        let board = NSPasteboard.general
        if cutPasteboardChange == board.changeCount, !cutEntries.isEmpty {
            let entries = cutEntries
            let clipboardRevision = board.changeCount
            do {
                for entry in entries {
                    guard isMutableWorkspaceItem(entry.url),
                          try WorkspaceTransfer.identity(entry.url) == entry.identity else {
                        throw WorkspaceTransfer.Failure.invalidItem
                    }
                }
            } catch {
                showError("Cut items changed", "The original selection is no longer valid. Cut the items again."); return
            }
            let candidates = entries.map(\.url).filter {
                $0.deletingLastPathComponent().standardizedFileURL.path != directory.standardizedFileURL.path
            }
            if candidates.isEmpty {
                statusText = "Items are already in this folder"
                cutEntries = []; cutPasteboardChange = nil
                if board.changeCount == clipboardRevision { board.clearContents() }
                return
            }
            let moved = move(candidates, into: directory, preservingDestinationName: nil)
            if !moved.isEmpty {
                // Keep only failed cut entries for retry. Never overwrite
                // clipboard data another application supplied during a move.
                let done = Set(moved.map(\.path))
                cutEntries = entries.filter { candidates.contains($0.url) && !done.contains($0.url.path) }
                if board.changeCount == clipboardRevision {
                    board.clearContents()
                    if !cutEntries.isEmpty && board.writeObjects(cutEntries.map { $0.url as NSURL }) {
                        cutPasteboardChange = board.changeCount
                    } else { cutEntries = []; cutPasteboardChange = nil }
                } else { cutEntries = []; cutPasteboardChange = nil }
            }
            return
        }
        cutEntries = []; cutPasteboardChange = nil
        let objects = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ?? []
        let urls = objects.compactMap { ($0 as? NSURL).map { $0 as URL } }.filter(\.isFileURL)
        guard !urls.isEmpty else {
            showError("No files to paste", "Copy files in Finder or the explorer first."); return
        }
        copyFiles(urls, into: directory)
    }

    /// Route only focused explorer shortcuts here, and defer publication.
    func requestSidebarClipboardAction(_ key: String) {
        let items = sidebarTargets()
        let directory = sidebarSelections.count == 1 ? targetDirectory(for: selection) : (sidebarSelections.isEmpty ? activeProjectRoot : nil)
        let revision = selectionRevision
        let request = sidebarSelectionRequest
        DispatchQueue.main.async { [weak self] in
            guard let self, self.selectionRevision == revision, self.sidebarSelectionRequest == request,
                  self.sheet == nil, self.alert == nil, !self.showPalette else { return }
            switch key {
            case "c": self.copySidebarItems(items)
            case "x": self.copySidebarItems(items, cut: true)
            case "d": self.duplicateItems(items)
            case "v":
                guard let directory else {
                    self.showError("Choose a destination", "Select one folder or file before pasting."); return
                }
                self.pasteSidebarItems(into: directory)
            default: break
            }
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
                let surviving = Set(self.sidebarSelections.filter { !$0.path.hasPrefix(target.path + "/") })
                if surviving != self.sidebarSelections {
                    self.setSidebarSelections(surviving.isEmpty ? [target] : surviving)
                }
            } else {
                self.expandedDirectories.insert(target)
            }
            self.refreshTrees()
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
                guard self.sidebarSelections.count == 1 else { return }
                self.promptRename(target)
            case .delete(let permanently):
                self.confirmDelete(self.sidebarTargets(), permanently: permanently)
            }
        }
    }

    func selectionChanged(_ url: URL) {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue { openFile(url, focusEditor: false) }
    }

    func navigate(to d: Diagnostic) {
        guard d.hasLocation else { return }
        let url = URL(fileURLWithPath: d.file).standardizedFileURL
        bottomTab = .problems
        showBottomPanel = true
        openFile(url, line: d.line)
        diagnosticHighlight = JumpRequest(url: url, line: d.line)
    }

    /// Legacy recognition alone must never preselect a deletion.
    static func cleanupChoices(_ preview: SimulationCleanup.Preview) -> [NSButton] {
        preview.candidates.map { candidate in
            let box = NSButton(checkboxWithTitle: candidate.relativePath.debugDescription + " — " + candidate.reason,
                               target: nil, action: nil)
            box.state = .off
            return box
        }
    }

    func cleanProjectArtifacts(reviewLegacy: Bool = false) {
        guard !isBusy, !isOpeningWaveform else {
            showError("Clean unavailable", "Stop the current simulation and finish opening the waveform before cleaning.")
            return
        }
        guard let root = activeSimulationProjectRoot?.standardizedFileURL else {
            statusText = "No project is open"
            return
        }
        let configured = SimulationPreferences.load(for: root).waveformDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        let output = configured.hasPrefix("/") ? URL(fileURLWithPath: configured) : root.appendingPathComponent(configured)
        do {
            var preview = try reviewLegacy
                ? SimulationCleanup.preview(root: root, waveformDirectory: output, protecting: tabs.map(\.url))
                : SimulationCleanup.verifiedPreview(root: root, protecting: tabs.map(\.url))
            guard !preview.candidates.isEmpty else {
                if reviewLegacy {
                    statusText = "No eligible legacy files found"
                    showError("Nothing to clean", "No eligible files in the configured waveform and build folders. Unknown files and open documents are preserved.")
                } else {
                    statusText = "No verified outputs • Build → Review Legacy Simulation Files…"
                    alert = AppAlert(title: "Nothing to clean", message:
                        "No available files match this project's local run records. Older, changed or untracked waveforms may still exist. Review files individually before removing them.", actions: [
                        AlertAction(title: "Review Legacy Files…", role: nil) { [weak self] in
                            DispatchQueue.main.async {
                                guard let self, self.activeSimulationProjectRoot?.standardizedFileURL.path == root.path else { return }
                                self.cleanProjectArtifacts(reviewLegacy: true)
                            }
                        },
                        AlertAction(title: "Cancel", role: .cancel)
                    ])
                }
                return
            }

            if reviewLegacy {
                let picker = NSAlert()
                picker.messageText = "Choose simulation files to review"
                picker.informativeText = "\(preview.root.path)\n\nThese files may belong to you or another tool. Select only outputs you no longer need. Nothing is deleted in this step."
                picker.addButton(withTitle: "Cancel")
                picker.addButton(withTitle: "Review Selected…")
                let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 220))
                scroll.hasVerticalScroller = true
                scroll.hasHorizontalScroller = true
                let boxes = Self.cleanupChoices(preview)
                let list = NSView()
                let height = max(scroll.contentSize.height, CGFloat(boxes.count) * 28)
                var width = scroll.contentSize.width
                for (row, box) in boxes.enumerated() {
                    box.sizeToFit()
                    box.setFrameOrigin(NSPoint(x: 6, y: height - CGFloat(row + 1) * 28 + 4))
                    width = max(width, box.frame.maxX + 8)
                    list.addSubview(box)
                }
                list.setFrameSize(NSSize(width: width, height: height))
                scroll.documentView = list
                list.scrollToVisible(boxes[0].frame)
                picker.accessoryView = scroll
                guard picker.runModal() == .alertSecondButtonReturn else { return }
                preview = preview.selecting(IndexSet(boxes.indices.filter { boxes[$0].state == .on }))
                guard !preview.candidates.isEmpty else {
                    statusText = "No files selected"
                    return
                }
            }

            // A scrollable, selectable list includes every proposed path.
            // Cancel is the default action; deletion requires explicit approval.
            let prompt = NSAlert()
            prompt.alertStyle = .warning
            prompt.messageText = reviewLegacy ? "Review legacy simulation files?" : "Clean verified simulation files?"
            let scope = reviewLegacy
                ? "Legacy artifacts are recognized by content. Cancel if any listed item belongs to you or another tool."
                : "These files match local run records for this project."
            prompt.informativeText = "\(preview.root.path)\n\nReview all \(preview.candidates.count) items below. \(scope) Cleaning permanently removes only these items. Custom scripts, unrecognized files, open documents and source folders are preserved. Close any external process using these files first."
            prompt.addButton(withTitle: "Cancel")
            prompt.addButton(withTitle: preview.candidates.count == 1 ? "Clean 1 Item" : "Clean \(preview.candidates.count) Items")
            let list = NSTextView.scrollableTextView()
            list.frame = NSRect(x: 0, y: 0, width: 560, height: 200)
            list.hasVerticalScroller = true
            if let view = list.documentView as? NSTextView {
                view.isEditable = false
                view.isSelectable = true
                view.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
                view.string = preview.candidates.map { "\($0.relativePath.debugDescription)\n    \($0.reason)" }.joined(separator: "\n")
            }
            prompt.accessoryView = list
            guard prompt.runModal() == .alertSecondButtonReturn else { return }

            // Modal event loops may allow workspace state to change. Never
            // execute the preview against a different active project/run.
            guard !isBusy, !isOpeningWaveform,
                  activeSimulationProjectRoot?.resolvingSymlinksInPath().standardizedFileURL.path == preview.root.path,
                  SimulationPreferences.load(for: root).waveformDirectory.trimmingCharacters(in: .whitespacesAndNewlines) == configured else {
                showError("Clean cancelled", "The project or simulation settings changed. Open Clean again.")
                return
            }
            let result = SimulationCleanup.execute(preview, protecting: tabs.map(\.url))
            if let last = lastVCD?.url.resolvingSymlinksInPath().standardizedFileURL.path,
               result.removed.contains(where: { preview.root.appendingPathComponent($0).path == last }) {
                activity.clearWaveform()
            }
            statusText = "Cleaned \(result.removed.count) item(s); skipped \(result.skipped.count)"
            if !reviewLegacy { statusText += " • Other files: Build → Review Legacy Simulation Files…" }
            log(.sim, LogLine(statusText, .info))
            for path in result.skipped {
                log(.sim, LogLine("Clean preserved changed, open, inaccessible or nonempty item: \(path)", .info))
            }
            refreshTrees()
            if !result.skipped.isEmpty {
                showError("Clean partially completed", "\(result.removed.count) removed; \(result.skipped.count) preserved because they changed or could not be removed. See Simulation for the paths.")
            }
        } catch {
            showError("Clean unavailable", error.localizedDescription)
        }
    }

    func moveSignal(from source: IndexSet, to destination: Int, in ordered: [VCDVariable]) {
        var ids = ordered.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        let reordered = Set(ids)
        let byID = Dictionary(uniqueKeysWithValues: activity.signalVariables.map { ($0.id, $0) })
        var next = ids.makeIterator()
        // A filtered list can be reordered without dropping hidden signals.
        signalOrder = signalOrder.map { reordered.contains($0) ? (next.next() ?? $0) : $0 }
        activity.signalVariables = signalOrder.compactMap { byID[$0] }
        activity.persistSignalOrder()
    }

    func clearHistory() {
        guard !isBusy, let root = activeSimulationProjectRoot else { return }
        alert = AppAlert(title: "Clear simulation history?", message: "Only simulation records for this project will be removed.", actions: [
            AlertAction(title: "Clear History", role: .destructive) {
                guard !self.isBusy, self.activeSimulationProjectRoot == root else { return }
                do {
                    try BuildHistory.clearSimulations(root)
                    self.history = BuildHistory.simulationRecords(root)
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
            tab.physicalURL = next.resolvingSymlinksInPath().standardizedFileURL
            tab.diskDate = (try? FileManager.default.attributesOfItem(atPath: tab.url.path))?[.modificationDate] as? Date
            tab.missingOnDisk = false
            if tab.isDirty { persistDocumentRecovery(tab) }
        }
        setSidebarSelections(Set(sidebarSelections.map { remapPath($0, from: source, to: destination) }))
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

    @discardableResult
    private func move(_ urls: [URL], into dir: URL, preservingDestinationName: String?) -> [URL] {
        let fm = FileManager.default
        let destinationDirectory = dir.standardizedFileURL
        guard roots.contains(where: { DocumentSafety.contains($0, destinationDirectory) }) else {
            showError("Move blocked", "The destination is outside the open workspace.")
            return []
        }
        var destinationIsDirectory: ObjCBool = false
        guard fm.fileExists(atPath: destinationDirectory.path, isDirectory: &destinationIsDirectory),
              destinationIsDirectory.boolValue else {
            showError("Move failed", "The destination folder no longer exists.")
            refreshTrees()
            return []
        }

        var moved: [(URL, URL)] = []
        var failures: [String] = []
        let filtered = WorkspaceTransfer.topLevel(urls)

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
            guard destination.path != source.path else { continue }

            do {
                try WorkspaceTransfer.move(source, to: destination)
                moved.append((source, destination))
                applyPathRemap(from: source, to: destination)
            } catch {
                failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
            }
        }

        guard !moved.isEmpty else {
            if !failures.isEmpty { showError("Move failed", failures.joined(separator: "\n")) }
            refreshTrees(); checkDiskChanges()
            return []
        }

        let preferredSelection = preservingDestinationName != nil && moved.count == 1
            ? moved[0].1 : nil
        for (_, destination) in moved { expandAncestors(of: destination) }
        refreshTrees(selecting: preferredSelection)
        refreshProject()
        if preservingDestinationName != nil && moved.count == 1 {
            statusText = "Renamed to \(moved[0].1.lastPathComponent)"
        } else {
            statusText = moved.count == 1 ? "Moved \(moved[0].1.lastPathComponent)" : "Moved \(moved.count) items"
        }
        if !failures.isEmpty { showError("Some items could not be moved", failures.joined(separator: "\n")) }
        return moved.map { $0.0 }
    }

    func duplicate(_ url: URL) { duplicateItems([url]) }

    func duplicateItems(_ urls: [URL]) {
        var copies: [URL] = []
        var failures: [String] = []
        for item in WorkspaceTransfer.topLevel(urls) {
            do {
                guard isMutableWorkspaceItem(item) else { throw WorkspaceTransfer.Failure.invalidItem }
                copies.append(try WorkspaceTransfer.copy(item, into: item.deletingLastPathComponent(), alwaysDuplicate: true))
            } catch { failures.append("\(item.lastPathComponent): \(error.localizedDescription)") }
        }
        refreshTrees()
        if !copies.isEmpty {
            setSidebarSelections(Set(copies))
            statusText = "Duplicated \(copies.count) item(s) from disk"
        }
        if !failures.isEmpty { showError("Duplicate failed", failures.joined(separator: "\n")) }
    }

    func confirmDelete(_ url: URL, permanently: Bool = false) { confirmDelete([url], permanently: permanently) }

    func confirmDelete(_ urls: [URL], permanently: Bool = false) {
        let targets = WorkspaceTransfer.topLevel(urls)
        guard !targets.isEmpty else { return }
        do {
            let identities = try targets.map { url -> WorkspaceTransfer.Identity in
                guard isMutableWorkspaceItem(url) else { throw WorkspaceTransfer.Failure.invalidItem }
                return try WorkspaceTransfer.identity(url)
            }
            let affected = tabs.filter { tab in targets.contains { DocumentSafety.contains($0, tab.url) } }
            let dirty = affected.filter(\.isDirty)
            let dirtyBuffers = Dictionary(uniqueKeysWithValues: dirty.map { ($0.id, $0.text) })
            let title = targets.count == 1 ? targets[0].lastPathComponent : "\(targets.count) items"
            let names = targets.map(\.path).joined(separator: "\n")
            let warning = dirty.isEmpty ? "" : "\n\n\(dirty.count) unsaved document(s) will be discarded only if deletion succeeds."
            alert = AppAlert(
                title: permanently ? "Permanently delete “\(title)”?" : "Move “\(title)” to the Trash?",
                message: (permanently ? "This cannot be undone." : "You can restore the items from the Trash.") + "\n\n" + names + warning,
                actions: [
                    AlertAction(title: permanently ? "Delete Permanently" : "Move to Trash", role: .destructive) {
                        self.performConfirmedDelete(targets, identities: identities, dirtyBuffers: dirtyBuffers, permanently: permanently)
                    },
                    AlertAction(title: "Cancel", role: .cancel)
                ]
            )
        } catch { showError("Delete blocked", error.localizedDescription) }
    }

    private func performConfirmedDelete(_ targets: [URL], identities: [WorkspaceTransfer.Identity], dirtyBuffers: [UUID: String], permanently: Bool) {
        let fm = FileManager.default
        // Validate the whole confirmation before any deletion.
        do {
            for (target, expected) in zip(targets, identities) {
                guard isMutableWorkspaceItem(target), try WorkspaceTransfer.identity(target) == expected else {
                    throw WorkspaceTransfer.Failure.invalidItem
                }
            }
            let dirtyNow = tabs.filter { tab in tab.isDirty && targets.contains { DocumentSafety.contains($0, tab.url) } }
            guard dirtyNow.allSatisfy({ dirtyBuffers[$0.id]?.utf8.elementsEqual($0.text.utf8) == true }) else {
                showError("Documents changed", "Unsaved edits changed after confirmation. Review the files and confirm again."); return
            }
        } catch { showError("Delete canceled", "A selected item changed. Select it again. " + error.localizedDescription); return }

        var removed: [URL] = []
        var failures: [String] = []
        for target in targets {
            do {
                if permanently { try fm.removeItem(at: target) }
                else {
                    var resultingURL: NSURL?
                    try fm.trashItem(at: target, resultingItemURL: &resultingURL)
                }
                removed.append(target)
                let path = target.path
                let affected = tabs.filter { $0.url.path == path || $0.url.path.hasPrefix(path + "/") }
                for tab in affected { close(tab, force: true) }
                if let jump = diagnosticHighlight, jump.url.path == path || jump.url.path.hasPrefix(path + "/") { diagnosticHighlight = nil }
            } catch { failures.append("\(target.lastPathComponent): \(error.localizedDescription)") }
        }
        refreshTrees(); refreshProject()
        statusText = permanently ? "Permanently deleted \(removed.count) item(s)" : "Moved \(removed.count) item(s) to Trash"
        if !failures.isEmpty { showError("Some items could not be deleted", failures.joined(separator: "\n")) }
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
        var copies: [URL] = []
        var errors: [String] = []
        for source in WorkspaceTransfer.topLevel(urls) {
            do { copies.append(try WorkspaceTransfer.copy(source, into: dir)) }
            catch { errors.append("\(source.lastPathComponent): \(error.localizedDescription)") }
        }
        if !copies.isEmpty {
            expandedDirectories.insert(dir.standardizedFileURL)
            expandAncestors(of: dir)
        }
        refreshTrees()
        if !copies.isEmpty { statusText = "Copied \(copies.count) item(s) from disk" }
        if !errors.isEmpty { showError("Some copies failed", errors.joined(separator: "\n")) }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    // MARK: Search
    func invalidateProjectSearch() {
        searchTask?.cancel()
        searchTask = nil
        searchRoot = nil
        projectSearchGeneration = UUID()
        searchResults = []
        searching = false
        searchSummary = ""
    }

    func promptGoToLine() {
        guard let tab = activeTab else { return }
        sheet = .prompt(PromptRequest(title: "Go to Line", message: "Enter a line number in the current document.", initial: String(tab.cursorLine), confirmTitle: "Go") { [weak self, weak tab] value in
            guard let self, let tab, self.activeTabID == tab.id else { return }
            guard let line = Int(value.trimmingCharacters(in: .whitespacesAndNewlines)), line > 0,
                  line <= EditorLineMap(tab.text).starts.count else {
                self.statusText = "Invalid line number"; return
            }
            self.openFile(tab.url, line: line)
        })
    }

    func showProjectSearch() {
        bottomTab = .search
        showBottomPanel = true
        searchFocus = UUID()
    }

    func openSearchHit(_ hit: SearchHit) {
        guard let root = activeProjectRoot, DocumentSafety.contains(root, hit.url) else { return }
        openFile(hit.url, line: hit.line)
        guard let tab = activeTab, tab.physicalURL.path == hit.url.resolvingSymlinksInPath().path else { return }
        let line = EditorLineMap(tab.text).range(forLine: hit.line)
        let row = (tab.text as NSString).substring(with: line)
        let first = EditorSearch(row, query: projectQuery, caseSensitive: matchCase,
                                 wholeWord: matchIdentifier, limit: 1).ranges.first
        if let first, first == hit.match {
            jump = JumpRequest(url: tab.url, line: hit.line, match: first)
        } else {
            statusText = "The match changed. Search again for current results."
        }
    }

    func searchProject(_ q: String) {
        invalidateProjectSearch()
        guard !q.isEmpty, let root = activeProjectRoot else { return }
        searchRoot = root
        let generation = projectSearchGeneration
        let buffers = tabs.reduce(into: [URL: String]()) { $0[$1.url] = $1.text }
        let sensitive = matchCase, whole = matchIdentifier
        searching = true
        let task = Task.detached(priority: .userInitiated) {
            ProjectSearch.find(q, in: root, buffers: buffers, caseSensitive: sensitive, wholeWord: whole)
        }
        searchTask = task
        Task {
            let result = await task.value
            guard projectSearchGeneration == generation, activeProjectRoot == root else { return }
            searching = false
            searchTask = nil
            searchResults = result.hits
            searchSummary = (result.hits.count == 1 ? "1 matching line" : "\(result.hits.count) matching lines") + (result.truncated ? " · limited results" : "")
                + (result.skipped > 0 ? " · skipped \(result.skipped) unreadable or large files" : "")
        }
    }

    // MARK: Command palette
    var paletteCommands: [PaletteCommand] {
        var items: [PaletteCommand] = []
        func add(_ title: String, _ shortcut: String = "", _ action: @escaping () -> Void) {
            items.append(PaletteCommand(title: title, shortcut: shortcut, action: action))
        }
        if isBusy { add("Stop Process", "⌘.") { self.stopProcess() } }
        else if activeTab != nil { add("Run Simulation", "⌘R") { self.runSimulation() } }
        if activeTab != nil {
            add("Go to Line…", "⌥⌘L") { self.promptGoToLine() }
            add("Save", "⌘S") { self.saveActive() }
            add("Save As…", "⌥⇧⌘S") { self.saveActiveAs() }
        }
        if !isOpeningWaveform {
            add("Open Waveform in GTKWave", "⇧⌘W") { self.openWaveform() }
            add("Inspect VCD in Signals…") { self.openWaveform(inspectOnly: true, chooseFile: true) }
        }
        if canCleanSimulationFiles { add("Clean Simulation Files") { self.cleanProjectArtifacts() } }
        if activeProjectRoot != nil { add("Find in Files", "⇧⌘F") { self.showProjectSearch() } }
        for tab in [BottomTab.problems, .simulation, .signals, .history, .output] {
            let name = tab == .history ? "Simulation History" : tab == .output ? "Tool Output" : tab.title
            add("Show " + name) { self.bottomTab = tab; self.showBottomPanel = true }
        }
        add("New Verilog File…", "⌘N") { self.promptNewFile(.verilog) }
        add("New SystemVerilog File…") { self.promptNewFile(.systemVerilog) }
        add("New Testbench…") { self.promptNewFile(.testbench) }
        add("Open File…", "⌘O") { self.openFilePanel() }
        add("Open Folder…", "⇧⌘O") { self.openFolderPanel() }
        add("New Project…") { self.sheet = .newSimProject }
        add("Toolchain Manager…") { self.sheet = .toolchain }
        add("New Terminal", "⌘T") { self.showTerminal(new: true) }
        add("Toggle Bottom Panel", "⌘J") { self.showBottomPanel.toggle() }
        return items
    }

    func showTerminal(new: Bool = false, at dir: URL? = nil) {
        bottomTab = .terminal; showBottomPanel = true
        if new || terminals.groups.isEmpty { terminals.newTerminal(cwd: dir ?? activeProjectRoot ?? URL(fileURLWithPath: NSHomeDirectory())) }
    }
}
