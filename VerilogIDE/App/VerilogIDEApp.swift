import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    private var terminating = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let appState else { return .terminateNow }
        guard !terminating else { return .terminateLater }
        if appState.isBusy {
            let alert = NSAlert()
            alert.messageText = "Stop the simulation and quit?"
            alert.informativeText = "The current run will be stopped before VerilogIDE closes."
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Stop and Quit")
            guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        }
        guard appState.confirmClosing(appState.tabs, title: "Quit VerilogIDE?") else { return .terminateCancel }
        guard appState.finishDocumentRecoveryForQuit() else { return .terminateCancel }
        appState.saveSession()
        terminating = true
        let task = appState.simulationTask
        if appState.isBusy { appState.stopProcess() }
        if task != nil || appState.terminals.needsShutdown {
            Task { @MainActor in
                await task?.value
                appState.terminals.shutdown { sender.reply(toApplicationShouldTerminate: true) }
            }
            return .terminateLater
        }
        appState.terminals.closeAll()
        return .terminateNow
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct VerilogIDEApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var app = AppState()

    var body: some Scene {
        Window("VerilogIDE", id: "workspace") {
            ContentView().environmentObject(app).frame(minWidth: 960, minHeight: 600)
                .background(WorkspaceCloseButton(app: app))
                .onAppear { delegate.appState = app }
                .onOpenURL { url in app.openWorkspaceItem(url) }
        }
        .defaultSize(width: 1280, height: 820)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Verilog File…") { app.promptNewFile(.verilog) }.keyboardShortcut("n")
                Button("New SystemVerilog File…") { app.promptNewFile(.systemVerilog) }
                Button("New Testbench…") { app.promptNewFile(.testbench) }
                Button("New Text File…") { app.promptNewFile(.text) }
                Button("New Header…") { app.promptNewFile(.header) }
                Button("New Folder…") { app.promptNewFolder() }
                Divider()
                Button("New Project…") { app.sheet = .newSimProject }
                Divider()
                Button("Open File…") { app.openFilePanel() }.keyboardShortcut("o")
                Button("Inspect Waveform…") { app.openWaveform(inspectOnly: true, chooseFile: true) }
                    .disabled(app.isOpeningWaveform)
                Button("Open Folder…") { app.openFolderPanel() }.keyboardShortcut("o", modifiers: [.command, .shift])
                Menu("Open Recent") {
                    ForEach(app.recentProjects, id: \.self) { u in Button(recentProjectLabel(u, among: app.recentProjects)) { app.addRoot(u) } }
                }
            }
            CommandMenu("File Operations") {
                Button("Recover Unsaved Documents…") { app.recoverUnsavedDocuments() }
                Divider()
                Button("Import Copies…") { app.importFiles() }
                Button(app.showHiddenWorkspaceFiles ? "Hide Hidden Files" : "Show Hidden Files") {
                    app.setShowHiddenWorkspaceFiles(!app.showHiddenWorkspaceFiles)
                }
                Button("Copy Selected Files") { app.copySidebarItems(app.sidebarTargets()) }
                    .disabled(app.sidebarSelections.isEmpty)
                Button("Cut Selected Files") { app.copySidebarItems(app.sidebarTargets(), cut: true) }
                    .disabled(app.sidebarSelections.isEmpty)
                Button("Paste Files") {
                    if let directory = app.targetDirectory(for: app.fileOperationTarget) { app.pasteSidebarItems(into: directory) }
                }.disabled(app.roots.isEmpty || app.sidebarSelections.count > 1)
                Divider()
                Button("Rename…") {
                    if let url = app.fileOperationTarget { app.promptRename(url) }
                }
                .disabled(app.fileOperationTarget == nil || app.sidebarSelections.count > 1)

                Button("Duplicate") {
                    if let url = app.fileOperationTarget { app.duplicateItems(app.sidebarTargets(for: url)) }
                }
                .disabled(app.fileOperationTarget == nil)

                Divider()

                Button("Move to Trash") {
                    if let url = app.fileOperationTarget {
                        app.confirmDelete(app.sidebarTargets(for: url), permanently: false)
                    }
                }
                .disabled(app.fileOperationTarget == nil)

                Button("Delete Permanently…") {
                    if let url = app.fileOperationTarget {
                        app.confirmDelete(app.sidebarTargets(for: url), permanently: true)
                    }
                }
                .disabled(app.fileOperationTarget == nil)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save") { app.saveActive() }.keyboardShortcut("s").disabled(app.activeTab == nil)
                Button("Save All") { app.saveAll() }.keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Save As…") { app.saveActiveAs() }.keyboardShortcut("s", modifiers: [.option, .command, .shift]).disabled(app.activeTab == nil)
                Button("Reload from Disk…") { app.reloadActiveFromDisk() }.disabled(app.activeTab == nil)
                Button("Close Tab / Terminal Pane") {
                    if let window = NSApp.keyWindow, window !== app.workspaceWindow { window.performClose(nil) }
                    else if app.terminals.hasFocusedSession { app.terminals.closeFocusedSession() }
                    else if app.activeTab != nil { app.closeActive() }
                    else { NSApp.terminate(nil) }
                }.keyboardShortcut("w")
                Button("Close Project") { if let r = app.activeProjectRoot { app.closeProject(r) } }
                    .disabled(!app.roots.contains(where: { $0.path == app.activeProjectRoot?.path }))
            }
            CommandMenu("Build") {
                Button("Run Simulation") { app.runSimulation() }.keyboardShortcut("r")
                    .disabled(app.isBusy)
                Button("Stop Process") { app.stopProcess() }.keyboardShortcut(".")
                    .disabled(!app.isBusy)
                Button("Open Waveform") { app.openWaveform() }.keyboardShortcut("w", modifiers: [.command, .shift])
                    .disabled(app.isOpeningWaveform)
                Divider()
                Button("Clean Simulation Files") { app.cleanProjectArtifacts() }
                    .disabled(!app.canCleanSimulationFiles)
                Divider()
                Button("Review Legacy Simulation Files…") { app.cleanProjectArtifacts(reviewLegacy: true) }
                    .disabled(!app.canCleanSimulationFiles)
                Button("Toolchain Manager…") { app.sheet = .toolchain }
            }
            TerminalCommands(app: app, manager: app.terminals)
            #if DEBUG
            CommandMenu("Diagnostics") {
                Button("Editor Rendering Lab…") { EditorRenderingLab.show() }
            }
            #endif
            CommandMenu("Go") {
                Button("Go to Line…") { app.promptGoToLine() }.keyboardShortcut("l", modifiers: [.command, .option]).disabled(app.activeTab == nil)
                Button("Command Palette…") { app.showPalette = true }.keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Find in Files") { app.showProjectSearch() }.keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Simulation History") { app.bottomTab = .history; app.showBottomPanel = true }
                Button("Tool Output") { app.bottomTab = .output; app.showBottomPanel = true }
                Button("Toggle Explorer") {
                    let defaults = UserDefaults.standard
                    defaults.set(!defaults.flag("workspace.sidebarVisible", true), forKey: "workspace.sidebarVisible")
                }.keyboardShortcut("b")
                Button("Toggle Bottom Panel") { app.showBottomPanel.toggle() }.keyboardShortcut("j")
                Button("New Terminal") { app.showTerminal(new: true) }.keyboardShortcut("`", modifiers: [.control, .shift])
            }
        }
        Settings { SettingsView().environmentObject(app) }
    }
}

@MainActor
private struct TerminalCommands: Commands {
    @ObservedObject var app: AppState
    @ObservedObject var manager: TerminalManager

    private func split(_ axis: Axis) {
        guard manager.hasFocusedSession else { return }
        manager.split(cwd: app.activeProjectRoot ?? URL(fileURLWithPath: NSHomeDirectory()), axis: axis)
    }

    var body: some Commands {
        CommandMenu("Terminal") {
            Button("New Terminal") { app.showTerminal(new: true) }.keyboardShortcut("t")
            Group {
                Button("Split Side by Side") { split(.horizontal) }.keyboardShortcut("d")
                Button("Split Above and Below") { split(.vertical) }
                    .keyboardShortcut("d", modifiers: [.command, .option])
            }.disabled(!manager.hasFocusedSession || (manager.current?.sessions.count ?? 0) >= 4)
            Button("Close Split Pane") { manager.closeFocusedSession() }
                .keyboardShortcut("d", modifiers: [.command, .shift]).disabled(!manager.hasFocusedSession)
            Group {
                Button("Previous Terminal Tab") { manager.activateRelativeGroup(-1) }
                    .keyboardShortcut("[", modifiers: [.command, .shift])
                Button("Next Terminal Tab") { manager.activateRelativeGroup(1) }
                    .keyboardShortcut("]", modifiers: [.command, .shift])
            }.disabled(!manager.hasFocusedSession || manager.groups.count < 2)
            Group {
                Button("Find in Scrollback…") { manager.responder?.view.showSearch() }
                Button("Clear Terminal") { manager.responder?.clear() }.keyboardShortcut("k")
                Button("Copy All Terminal Output") { manager.responder?.copyAll() }
                    .keyboardShortcut("c", modifiers: [.command, .shift])
            }.disabled(!manager.hasFocusedSession)
        }
    }
}

/// Closing the only workspace uses exactly the same confirmation as Quit.
/// Intercept the traffic light before the window disappears, leaving SwiftUI's
/// window delegate (resizing, restoration and toolbar handling) untouched.
private struct WorkspaceCloseButton: NSViewRepresentable {
    let app: AppState
    final class Host: NSView {
        weak var app: AppState?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let close = window?.standardWindowButton(.closeButton) else { return }
            app?.workspaceWindow = window
            close.target = self
            close.action = #selector(requestQuit)
        }

        @objc private func requestQuit() { NSApp.terminate(nil) }
    }

    func makeNSView(context: Context) -> Host { let host = Host(); host.app = app; return host }
    func updateNSView(_ view: Host, context: Context) {}
}
