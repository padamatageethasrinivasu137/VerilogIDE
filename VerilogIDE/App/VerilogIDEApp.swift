import SwiftUI
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let appState else { return .terminateNow }
        guard appState.confirmClosing(appState.tabs, title: "Quit VerilogIDE?") else { return .terminateCancel }
        guard appState.finishDocumentRecoveryForQuit() else { return .terminateCancel }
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
        WindowGroup {
            ContentView().environmentObject(app).frame(minWidth: 960, minHeight: 600)
                .onAppear { delegate.appState = app }
        }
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
                Button("Open Folder…") { app.openFolderPanel() }.keyboardShortcut("o", modifiers: [.command, .shift])
                Menu("Open Recent") {
                    ForEach(app.recentProjects, id: \.self) { u in Button(u.lastPathComponent) { app.addRoot(u) } }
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
                Button("Save") { app.saveActive() }.keyboardShortcut("s")
                Button("Save All") { app.saveAll() }.keyboardShortcut("s", modifiers: [.command, .shift])
                Button("Save As…") { app.saveActiveAs() }
                Button("Reload from Disk…") { app.reloadActiveFromDisk() }
                Button("Close Tab / Terminal Pane") {
                    if app.terminals.hasFocusedSession { app.terminals.closeFocusedSession() }
                    else { app.closeActive() }
                }.keyboardShortcut("w")
                Button("Close Project") { if let r = app.activeProjectRoot { app.closeProject(r) } }
            }
            CommandMenu("Build") {
                Button("Run Simulation") { app.runSimulation() }.keyboardShortcut("r")
                Button("Stop Process") { app.stopProcess() }.keyboardShortcut(".")
                Button("Open Waveform") { app.openWaveform() }.keyboardShortcut("w", modifiers: [.command, .shift])
                Divider()
                Button("Clean Simulation Files") { app.cleanProjectArtifacts() }
                    .disabled(app.activeSimulationProjectRoot == nil || app.isBusy)
                Divider()
                Button("Toolchain Manager…") { app.sheet = .toolchain }
            }
            CommandMenu("Terminal") {
                Button("New Terminal") {
                    app.showTerminal(new: true)
                }.keyboardShortcut("t")

                Button("Split Terminal") {
                    app.showTerminal()
                    app.terminals.split(cwd: app.activeProjectRoot ?? URL(fileURLWithPath: NSHomeDirectory()))
                }.keyboardShortcut("d").disabled(!app.terminals.hasFocusedSession)

                Button("Close Split Pane") {
                    app.terminals.closeFocusedSession()
                }.keyboardShortcut("d", modifiers: [.command, .shift]).disabled(!app.terminals.hasFocusedSession)

                Button("Previous Terminal Tab") {
                    app.terminals.activateRelativeGroup(-1)
                }.keyboardShortcut("[", modifiers: [.command, .shift]).disabled(app.terminals.groups.count < 2)

                Button("Next Terminal Tab") {
                    app.terminals.activateRelativeGroup(1)
                }.keyboardShortcut("]", modifiers: [.command, .shift]).disabled(app.terminals.groups.count < 2)

                Button("Clear Terminal") {
                    if let groupID = app.terminals.focusedGroupID { app.terminals.clear(in: groupID) }
                }.keyboardShortcut("k").disabled(!app.terminals.hasFocusedSession)

                Button("Copy All Terminal Output") {
                    if let groupID = app.terminals.focusedGroupID { app.terminals.copyAll(in: groupID) }
                }.keyboardShortcut("c", modifiers: [.command, .shift]).disabled(!app.terminals.hasFocusedSession)
            }
            CommandMenu("Diagnostics") {
                Button("Editor Rendering Lab…") { EditorRenderingLab.show() }
            }
            CommandMenu("Go") {
                Button("Go to Line…") { app.promptGoToLine() }.disabled(app.activeTab == nil)
                Button("Command Palette…") { app.showPalette = true }.keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Find in Files") { app.bottomTab = .search; app.showBottomPanel = true }.keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Simulation History") { app.bottomTab = .history; app.showBottomPanel = true }
                Button("Tool Output") { app.bottomTab = .output; app.showBottomPanel = true }
                Button("Toggle Bottom Panel") { app.showBottomPanel.toggle() }.keyboardShortcut("j")
                Button("New Terminal") { app.showTerminal(new: true) }.keyboardShortcut("`", modifiers: [.control, .shift])
            }
        }
        Settings { SettingsView().environmentObject(app) }
    }
}
