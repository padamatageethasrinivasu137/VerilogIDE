import Foundation
import VerilogIDECore

/// Reopen saved documents after an orderly exit. This stores paths and
/// locations only. Unsaved text belongs exclusively to DocumentRecoveryStore.
private struct WorkspaceSession: Codable {
    struct Document: Codable {
        let path: String
        let line: Int
        let column: Int
    }

    let documents: [Document]
    let activePath: String?
    let expanded: [String]
    let panel: String
    let panelVisible: Bool
    static let key = "workspace.session.v1"
}

extension AppState {
    func saveSession(defaults: UserDefaults = .standard) {
        guard defaults.flag("workspace.reopenFolders", true) else {
            defaults.removeObject(forKey: WorkspaceSession.key)
            return
        }
        let reopenFiles = defaults.flag("workspace.reopenFiles", true)
        let files = reopenFiles ? tabs.filter {
            !$0.missingOnDisk && closestWorkspaceRoot(to: $0.url) != nil
        } : []
        // Startup defers reopening saved tabs while recovery is pending. Quitting
        // that empty workspace (or opening only a standalone file) must not
        // replace the deferred session with an empty list of documents.
        if reopenFiles, availableRecoveryCount > 0, files.isEmpty,
           defaults.data(forKey: WorkspaceSession.key) != nil { return }
        // Keep the active file even in a project with many open sources.
        let active = activeTab?.url.standardizedFileURL.path
        var saved = Array(files.prefix(32))
        if let tab = files.first(where: { $0.url.path == active }), !saved.contains(where: { $0 === tab }) {
            saved[saved.count - 1] = tab
        }
        let session = WorkspaceSession(documents: saved.map {
            .init(path: $0.url.path, line: $0.cursorLine, column: $0.cursorColumn)
        }, activePath: active, expanded: Array(expandedDirectories.map(\.path).sorted().prefix(1024)),
           panel: bottomTab.rawValue, panelVisible: showBottomPanel)
        if let data = try? JSONEncoder().encode(session) { defaults.set(data, forKey: WorkspaceSession.key) }
    }

    func restoreSession(defaults: UserDefaults = .standard) {
        guard defaults.flag("workspace.reopenFolders", true),
              let data = defaults.data(forKey: WorkspaceSession.key), data.count <= 2 * 1024 * 1024,
              let session = try? JSONDecoder().decode(WorkspaceSession.self, from: data) else { return }
        let expanded = session.expanded.prefix(1024).map { URL(fileURLWithPath: $0, isDirectory: true) }
        expandedDirectories = Set(expanded.filter { closestWorkspaceRoot(to: $0) != nil })
        refreshTrees()
        if let tab = BottomTab(rawValue: session.panel),
           (BottomTab.workspaceTabs + [.search, .history, .output]).contains(tab) {
            bottomTab = tab
            showBottomPanel = session.panelVisible
        }
        guard defaults.flag("workspace.reopenFiles", true) else { return }
        var budget = 32 * 1024 * 1024
        var chosen: EditorTab?
        for item in session.documents.prefix(32) {
            let file = URL(fileURLWithPath: item.path).standardizedFileURL
            guard closestWorkspaceRoot(to: file) != nil,
                  !tabs.contains(where: { $0.url.path == file.path }),
                  let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= budget,
                  let document = try? DocumentSafety.read(file) else { continue }
            budget -= document.data.count
            let tab = EditorTab(url: file, text: document.text, encoding: document.encoding, data: document.data)
            tab.initialPosition = (max(1, item.line), max(1, item.column))
            tab.cursorLine = tab.initialPosition?.line ?? 1
            tab.cursorColumn = tab.initialPosition?.column ?? 1
            observeRecovery(tab)
            tabs.append(tab)
            if item.path == session.activePath { chosen = tab }
        }
        if let selected = chosen ?? tabs.last {
            activate(selected, focusEditor: false)
            refreshTrees(selecting: selected.url)
        }
    }
}
