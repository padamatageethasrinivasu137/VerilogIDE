import SwiftUI
import Charts
import AppKit
import VerilogIDECore

struct MainToolbar: ToolbarContent {
    @EnvironmentObject var app: AppState
    @Binding var sidebarVisible: Bool
    var body: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button { sidebarVisible.toggle() } label: {
                Label(sidebarVisible ? "Hide Explorer" : "Show Explorer", systemImage: "sidebar.left")
            }
            .help(sidebarVisible ? "Hide Explorer" : "Show Explorer")
        }
        ToolbarItemGroup(placement: .principal) {
            Button { app.runSimulation() } label: { Label("Run", systemImage: "play.fill").labelStyle(.titleAndIcon) }
                .buttonStyle(.borderedProminent).tint(.green).disabled(app.isBusy).help("Run Simulation (⌘R)")
            Button { app.stopProcess() } label: { Label("Stop", systemImage: "stop.fill").labelStyle(.titleAndIcon) }.disabled(!app.isBusy).help("Stop (⌘.)")
            Button { app.openWaveform() } label: { Label("Waveform", systemImage: "waveform").labelStyle(.titleAndIcon) }
                .disabled(app.isOpeningWaveform).help("Open Waveform (⇧⌘W)")
            Button { app.cleanProjectArtifacts() } label: { Label("Clean", systemImage: "sparkles").labelStyle(.titleAndIcon) }
                .disabled(!app.canCleanSimulationFiles)
                .help("Remove simulation build and waveform files (review project outputs first)")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { app.showBottomPanel.toggle() } label: { Label("Panel", systemImage: "rectangle.bottomthird.inset.filled") }.help("Toggle Panel (⌘J)")
            SettingsLink { Label("Settings", systemImage: "gearshape") }
        }
    }
}

enum WorkspaceStatus: Equatable {
    case busy, error, ready, message

    init(running: Bool, opening: Bool, errors: Int, failed: Bool, message: String) {
        if running || opening { self = .busy }
        else if errors > 0 || failed { self = .error }
        else if message == "Ready" { self = .ready }
        else { self = .message }
    }
}

struct StatusBar: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HStack(spacing: 8) {
            let state = WorkspaceStatus(running: app.isBusy, opening: app.isOpeningWaveform,
                                        errors: app.errorCount, failed: app.statusFailed, message: app.statusText)
            switch state {
            case .busy:
                ProgressView().controlSize(.small)
                if let owner = app.runningActivity, owner !== app.activity {
                    Text("Simulating \(owner.root?.lastPathComponent ?? "another project")…")
                } else {
                    Text(app.isOpeningWaveform ? "Opening waveform…" : app.statusText == "Ready" ? "Working…" : app.statusText)
                }
            case .error:
                Label("Error", systemImage: "xmark.octagon.fill").foregroundStyle(.red)
                if app.statusText != "Ready" { Text(app.statusText).help(app.statusText) }
            case .ready:
                Label { Text("Ready") } icon: {
                    Image(systemName: "circle.fill").foregroundStyle(.green)
                }
            case .message:
                Text(app.statusText).help(app.statusText)
            }
            if app.availableRecoveryCount > 0 {
                Button { app.recoverUnsavedDocuments() } label: {
                    Label("Recover (\(app.availableRecoveryCount))", systemImage: "clock.arrow.circlepath")
                }
                .buttonStyle(.link)
                .help("Review unsaved documents before restoring them")
                .fixedSize()
            }
            if let warning = app.recoveryWarning {
                Image(systemName: "exclamationmark.shield.fill")
                    .foregroundStyle(.orange)
                    .help("Document recovery: " + warning)
                    .accessibilityLabel("Document recovery warning: " + warning)
            }
            Spacer(minLength: 8)
            if let tab = app.activeTab { EditorStatus(tab: tab).fixedSize(horizontal: true, vertical: false) }
            if app.errorCount > 0 {
                Button("\(app.errorCount) errors") { app.bottomTab = .problems; app.showBottomPanel = true }
                    .buttonStyle(.plain).fixedSize().foregroundStyle(.red)
            }
        }
        .lineLimit(1)
        .font(.caption).padding(.horizontal, 12)
        .frame(height: 24)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: WorkspaceInk.chrome))
        .overlay(alignment: .top) { Divider() }
    }
}

private struct EditorStatus: View {
    @ObservedObject var tab: EditorTab
    var body: some View {
        HStack(spacing: 12) {
            Text("Ln \(tab.cursorLine), Col \(tab.cursorColumn)")
            Text(tab.encoding == .utf8 ? "UTF-8" : "Latin-1")
            Text(["sv", "svh"].contains(tab.url.pathExtension.lowercased()) ? "SystemVerilog" :
                 ["v", "vh"].contains(tab.url.pathExtension.lowercased()) ? "Verilog" : "Text")
        }.foregroundStyle(.secondary).monospacedDigit()
    }
}

// MARK: Sidebar
/// A dedicated native hosting subtree gives keyboard routing an exact
/// first-responder boundary, independent of SwiftUI focus proxies and menus.
struct SidebarHost: NSViewRepresentable {
    let app: AppState
    let contentWidth: CGFloat
    let isVisible: Bool

    func makeNSView(context: Context) -> SidebarNativeHost {
        SidebarNativeHost(app: app)
    }

    func updateNSView(_ host: SidebarNativeHost, context: Context) {
        host.configure(width: contentWidth, visible: isVisible)
    }
}

final class SidebarNativeHost: NSView {
    private weak var app: AppState?
    private let content: NSHostingView<AnyView>
    private var contentWidthConstraint: NSLayoutConstraint!
    private var keyMonitor: Any?
    private var explorerVisible = true

    init(app: AppState) {
        self.app = app
        content = NSHostingView(rootView: AnyView(SidebarView().environmentObject(app)))
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        content.sizingOptions = []
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        contentWidthConstraint = content.widthAnchor.constraint(equalToConstant: 260)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
            contentWidthConstraint
        ])
    }
    required init?(coder: NSCoder) { nil }

    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    func configure(width: CGFloat, visible: Bool) {
        contentWidthConstraint.constant = max(0, width)
        explorerVisible = visible
        if !visible {
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.explorerVisible, let window = self.window,
                      self.ownsResponder(window.firstResponder) else { return }
                window.makeFirstResponder(nil)
            }
        }
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        removeKeyMonitor()
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // AppKit invokes local event monitors synchronously on the main
            // thread. Only return the Sendable routing decision across the
            // actor bridge; NSEvent itself stays in the original callback.
            let handled = MainActor.assumeIsolated {
                guard let self else { return false }
                return self.route(event) == nil
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    deinit {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    private func ownsResponder(_ responder: NSResponder?) -> Bool {
        guard let view = responder as? NSView,
              view === content || view.isDescendant(of: content),
              !(view is NSTextView), !(view is NSTextField),
              !(view is NSButton) else { return false }
        return true
    }

    private func route(_ event: NSEvent) -> NSEvent? {
        guard explorerVisible, bounds.width > 0, let app, let window,
              event.window === window, window.isKeyWindow,
              window.attachedSheet == nil, NSApp.modalWindow == nil,
              app.sheet == nil, app.alert == nil, !app.showPalette,
              ownsResponder(window.firstResponder) else { return event }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if (event.keyCode == 123 || event.keyCode == 124),
           flags.intersection([.command, .control, .option, .shift]).isEmpty,
           app.sidebarSelections.count == 1, let selected = app.sidebarSelections.first {
            let right = event.keyCode == 124
            let expanded = app.isSidebarDirectoryExpanded(selected)
            if right != expanded, (try? selected.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                if !event.isARepeat { app.toggleSidebarDirectory(selected) }
                return nil
            }
            if !right && !expanded {
                let parent = selected.deletingLastPathComponent()
                if app.isSidebarDirectoryExpanded(parent) {
                    app.requestSidebarSelection([parent])
                    return nil
                }
            }
        }
        guard let command = SidebarKeyCommand.resolve(
            keyCode: event.keyCode, characters: event.charactersIgnoringModifiers,
            command: flags.contains(.command), option: flags.contains(.option),
            shift: flags.contains(.shift), control: flags.contains(.control)
        ) else { return event }
        // Consume repeats without creating duplicate dialogs or transfers.
        if event.isARepeat { return nil }
        switch command {
        case .rename:
            guard app.sidebarSelections.count == 1, let selected = app.selection else { return event }
            app.requestSidebarFileAction(.rename, for: selected)
        case .trash, .permanentDelete:
            guard let selected = app.selection, !app.sidebarSelections.isEmpty else { return event }
            app.requestSidebarFileAction(.delete(permanently: command == .permanentDelete), for: selected)
        case .copy, .cut, .duplicate:
            guard !app.sidebarSelections.isEmpty else { return event }
            app.requestSidebarClipboardAction(command == .copy ? "c" : command == .cut ? "x" : "d")
        case .paste:
            app.requestSidebarClipboardAction("v")
        case .selectAll:
            app.requestSidebarSelection(Set(app.rootNodes.flatMap {
                $0.visibleRows(expandedDirectories: app.expandedDirectories).map(\.node.url)
            }))
        }
        return nil
    }
}

struct SidebarView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("EXPLORER").font(.caption.weight(.semibold))
                    .tracking(0.7).foregroundStyle(Color(nsColor: WorkspaceInk.muted)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { app.openFolderPanel() } label: { Image(systemName: "folder.badge.plus") }
                    .help("Open Folder (⇧⌘O)").accessibilityLabel("Open Folder")
                Menu {
                    Button("New Project…") { app.sheet = .newSimProject }
                    Button("New Verilog File…") { app.promptNewFile(.verilog) }
                    Button("New SystemVerilog File…") { app.promptNewFile(.systemVerilog) }
                    Button("New Testbench…") { app.promptNewFile(.testbench) }
                    Button("New Folder…") { app.promptNewFolder() }
                    Button("Import Copies…") { app.importFiles() }
                } label: { Image(systemName: "plus") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .accessibilityLabel("New project or file")
            }.buttonStyle(.borderless).padding(.horizontal, 14).frame(height: 32)
            Divider()
            if app.rootNodes.isEmpty {
                emptySidebar
            } else {
                projectList
            }
        }.background(Color(nsColor: WorkspaceInk.sidebar))
    }

    private var emptySidebar: some View {
        VStack(spacing: 10) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)

            Text("No folder open")
                .font(.headline)

            Button("Open Folder…") {
                app.openFolderPanel()
            }

            Button("New Project…") {
                app.sheet = .newSimProject
            }
            .buttonStyle(.link)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var projectList: some View {
        List(selection: Binding<Set<URL>>(
            get: { app.sidebarSelections },
            set: { app.requestSidebarSelection($0) }
        )) {
            ForEach(app.rootNodes) { root in
                projectSection(root)
            }
        }
        .listStyle(.sidebar).scrollContentBackground(.hidden)
    }

    private func projectSection(_ root: FileNode) -> some View {
        Section {
            projectRows(root)
        } header: {
            projectHeader(root)
        }
    }

    private func projectRows(_ root: FileNode) -> some View {
        ForEach(root.visibleRows(expandedDirectories: app.expandedDirectories)) { entry in
            FileTreeRow(node: entry.node, depth: entry.depth)
                .tag(entry.node.url)
        }
    }

    private func projectHeader(_ root: FileNode) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .foregroundStyle(Color(nsColor: WorkspaceInk.accent))

            Text(root.name)
                .fontWeight(.semibold)
                .foregroundStyle(Color(nsColor: WorkspaceInk.source))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(root.url.path)

            Spacer(minLength: 4)

            Menu {
                Button("New Verilog File…") {
                    app.promptNewFile(.verilog, in: root.url)
                }

                Button("New SystemVerilog File…") { app.promptNewFile(.systemVerilog, in: root.url) }
                Button("New Testbench…") { app.promptNewFile(.testbench, in: root.url) }
                Button("Import Copies…") { app.importFiles(into: root.url) }
                Button("Open Terminal Here") { app.showTerminal(new: true, at: root.url) }
                Button("New Folder…") {
                    app.promptNewFolder(in: root.url)
                }

                Button("Reveal in Finder") {
                    app.reveal(root.url)
                }
                Button(app.showHiddenWorkspaceFiles ? "Hide Hidden Files" : "Show Hidden Files") {
                    app.setShowHiddenWorkspaceFiles(!app.showHiddenWorkspaceFiles)
                }

                Divider()

                Button("Close Project") {
                    app.closeProject(root.url)
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }
}

struct FileTreeRow: View {
    @EnvironmentObject var app: AppState
    let node: FileNode
    let depth: Int

    var body: some View {
        HStack(spacing: 5) {
            if node.isDirectory {
                Button {
                    app.toggleSidebarDirectory(node.url)
                } label: {
                    Image(systemName: app.isSidebarDirectoryExpanded(node.url) ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(app.isSidebarDirectoryExpanded(node.url) ? "Collapse \(node.name)" : "Expand \(node.name)")
            } else {
                Color.clear.frame(width: 14, height: 1)
                    .accessibilityHidden(true)
            }
            FileRow(node: node)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, CGFloat(depth) * 16)
        .background {
            if app.sidebarSelections.contains(node.url) {
                RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: WorkspaceInk.selection))
                    .padding(.horizontal, -6).padding(.vertical, -7)
            }
        }
        .contentShape(Rectangle())
    }
}

struct FileRow: View {
    @EnvironmentObject var app: AppState
    let node: FileNode

    var body: some View {
        let directory = node.isDirectory
            ? node.url
            : node.url.deletingLastPathComponent()

        let row = HStack(spacing: 7) {
            Image(systemName: node.icon).frame(width: 16)
                .foregroundStyle(Color(nsColor: node.isDirectory ? WorkspaceInk.accent : WorkspaceInk.identifier))
            Text(node.name).foregroundStyle(Color(nsColor: WorkspaceInk.source)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
        }.contentShape(Rectangle()).help(node.url.path)
            .contextMenu {
                Button("New Verilog File…") {
                    app.promptNewFile(.verilog, in: directory)
                }

                Button("New SystemVerilog File…") {
                    app.promptNewFile(.systemVerilog, in: directory)
                }

                Button("New Testbench…") {
                    app.promptNewFile(.testbench, in: directory)
                }
                Button("New Text File…") { app.promptNewFile(.text, in: directory) }
                Button("New Header…") { app.promptNewFile(.header, in: directory) }
                Button("Import Copies…") { app.importFiles(into: directory) }

                Button("New Folder…") {
                    app.promptNewFolder(in: directory)
                }

                Divider()

                Button("Copy") { app.copySidebarItems(app.sidebarTargets(for: node.url)) }
                Button("Cut") { app.copySidebarItems(app.sidebarTargets(for: node.url), cut: true) }
                Button("Paste into Folder") { app.pasteSidebarItems(into: directory) }
                Divider()
                Button("Rename…") {
                    app.promptRename(node.url)
                }
                .disabled(app.sidebarTargets(for: node.url).count > 1)

                Button("Duplicate") {
                    app.duplicateItems(app.sidebarTargets(for: node.url))
                }

                Button("Move to Trash", role: .destructive) {
                    app.confirmDelete(app.sidebarTargets(for: node.url), permanently: false)
                }

                Button("Delete Permanently…", role: .destructive) {
                    app.confirmDelete(app.sidebarTargets(for: node.url), permanently: true)
                }

                Divider()

                Button("Reveal in Finder") {
                    app.reveal(node.url)
                }

                Button("Open Terminal Here") {
                    app.showTerminal(new: true, at: directory)
                }
            }
            .draggable(node.url)

        if node.isDirectory {
            row
                .dropDestination(for: URL.self) { urls, _ in
                    let internalItems = urls.filter { url in app.roots.contains { DocumentSafety.contains($0, url) } }
                    let externalItems = urls.filter { !internalItems.contains($0) }
                    if !internalItems.isEmpty { app.move(internalItems, into: node.url) }
                    if !externalItems.isEmpty { app.copyFiles(externalItems, into: node.url) }
                    return true
                }
        } else {
            row.contentShape(Rectangle())
        }
    }
}

// MARK: Editor area
struct EditorArea: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 0) {
            if app.tabs.isEmpty { WelcomeView() }
            else {
                TabBar(); Divider()
                // Keep each AppKit text view mounted so its native undo stack,
                // selection, scroll position and find state survive tab switches.
                ZStack {
                    ForEach(app.tabs) { tab in
                        let active = app.activeTabID == tab.id
                        EditorPane(tab: tab, isActive: active)
                            .opacity(active ? 1 : 0)
                            .allowsHitTesting(active)
                            .accessibilityHidden(!active)
                    }
                }
            }
        }
    }
}

struct TabBar: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 1) {
                    ForEach(app.tabs) { tab in
                        TabItem(tab: tab).id(tab.id)
                    }
                }
            }
            .frame(height: 30)
            .background(Color(nsColor: WorkspaceInk.strip))
            .onChange(of: app.activeTabID, initial: true) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
    }
}

struct TabItem: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var tab: EditorTab
    @State private var hover = false
    var body: some View {
        let active = app.activeTabID == tab.id
        HStack(spacing: 6) {
            Image(systemName: "doc.text").font(.caption).foregroundStyle(.secondary)
            Text(tab.title).font(.callout).strikethrough(tab.missingOnDisk)
                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 240)
                .foregroundStyle(Color(nsColor: active ? WorkspaceInk.source : WorkspaceInk.muted))
            if tab.externalConflict { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help("Disk version changed; Save As or Reload from Disk") }
            ZStack {
                if tab.isDirty && !hover { Circle().fill(.secondary).frame(width: 7, height: 7) }
                else { Button { app.close(tab) } label: { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }.buttonStyle(.plain).accessibilityLabel("Close \(tab.title)").opacity(hover || active ? 1 : 0) }
            }.frame(width: 14)
        }
        .padding(.horizontal, 10).frame(maxHeight: .infinity)
        .background(active ? Color(nsColor: WorkspaceInk.canvas) : .clear)
        .overlay(alignment: .top) { if active { Rectangle().fill(Color(nsColor: WorkspaceInk.accent)).frame(height: 2) } }
        .onHover { hover = $0 }
        .contentShape(Rectangle())
        .onTapGesture { app.activate(tab) }
        .accessibilityAction(named: "Select tab") { app.activate(tab) }
        .accessibilityAddTraits(active ? .isSelected : [])
        .contextMenu {
            Button("Close Tab") { app.close(tab) }
            Button("Close Other Tabs") {
                let others = app.tabs.filter { $0 !== tab }
                if app.confirmClosing(others, title: "Close Other Tabs?") {
                    for other in others { app.close(other, force: true) }
                }
            }.disabled(app.tabs.count == 1)
            Divider()
            Button("Reveal in Explorer") { app.revealInExplorer(tab) }
            Button("Reveal in Finder") { app.reveal(tab.url) }
            Button("Open Terminal Here") { app.showTerminal(new: true, at: tab.url.deletingLastPathComponent()) }
        }
        .help(tab.url.path)
    }
}


// MARK: Editor area — minimal native NSTextView diagnostic


struct EditorPane: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var tab: EditorTab
    let isActive: Bool

    @AppStorage("editorWrapLines") private var wrapsLines = true
    @AppStorage("editorFontSize") private var fontSize = 13.0
    @AppStorage("editorFontName") private var fontName = ""
    @AppStorage("editor.indentWidth") private var indentWidth = 4
    @AppStorage("editor.useTabs") private var useTabs = false
    @AppStorage("editor.smartIndent") private var smartIndent = true
    @AppStorage("editor.completeBlocks") private var completeBlocks = true
    @AppStorage("editor.closeBrackets") private var closeBrackets = true
    @AppStorage("editor.lineNumbers") private var lineNumbers = true

    private var selectedFont: NSFont {
        let size = min(32, max(8, fontSize))
        return NSFont(name: fontName, size: size).flatMap { $0.isFixedPitch ? $0 : nil }
            ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
    }

    @State private var findPresented = false
    @State private var findMode: EditorFindReplaceMode = .find
    @State private var findQuery = ""
    @State private var replacement = ""
    @State private var findCaseSensitive = false
    @State private var findWholeWord = false
    @State private var matchStatus = ""

    @State private var nextRevision = 0
    @State private var previousRevision = 0
    @State private var replaceRevision = 0
    @State private var replaceAllRevision = 0

    var body: some View {
        VStack(spacing: 0) {
            if tab.externalConflict || tab.missingOnDisk {
                HStack {
                    Label(tab.missingOnDisk ? "File missing on disk" : "File changed on disk", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Spacer()
                    if !tab.missingOnDisk { Button("Reload…") { app.reloadActiveFromDisk() } }
                    Button("Save As…") { app.saveActiveAs() }
                }.font(.callout).controlSize(.small).padding(.horizontal, 12).padding(.vertical, 5).background(.bar)
            }
            if ["v", "sv", "vh", "svh"].contains(tab.url.pathExtension.lowercased()),
               !EditorRenderingBudget.allowsSyntaxHighlighting(utf16Length: tab.text.utf16.count) {
                Text("Large document — syntax coloring and advanced lexical editing limited")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color(nsColor: WorkspaceInk.strip))
            }
            if findPresented {
                EditorFindReplaceBar(
                    isPresented: $findPresented,
                    mode: $findMode,
                    query: $findQuery,
                    replacement: $replacement,
                    nextRevision: $nextRevision,
                    previousRevision: $previousRevision,
                    replaceRevision: $replaceRevision,
                    replaceAllRevision: $replaceAllRevision,
                    caseSensitive: $findCaseSensitive,
                    wholeWord: $findWholeWord,
                    matchStatus: matchStatus
                )
            }

            CodeEditor(
                text: $tab.text,
                fontSize: $fontSize,
                findPresented: $findPresented,
                findQuery: $findQuery,
                replacement: $replacement,
                nextRevision: $nextRevision,
                previousRevision: $previousRevision,
                replaceRevision: $replaceRevision,
                replaceAllRevision: $replaceAllRevision,
                jumpRequest: app.jump?.url.standardizedFileURL == tab.url.standardizedFileURL ? app.jump : nil,
                isActive: isActive,
                focusRequest: app.editorFocusRequest,
                isHDL: ["v", "sv", "vh", "svh"].contains(tab.url.pathExtension.lowercased()),
                wrapsLines: wrapsLines,
                indentation: .init(width: indentWidth, usesTabs: useTabs, smart: smartIndent, completeBlocks: completeBlocks),
                closeBrackets: closeBrackets,
                showLineNumbers: lineNumbers,
                initialPosition: tab.initialPosition,
                onCursor: { line, column in
                    if tab.cursorLine != line { tab.cursorLine = line }
                    if tab.cursorColumn != column { tab.cursorColumn = column }
                },
                projectSymbols: { app.editorModuleDefinitions(for: tab.url) },
                onDefinition: { app.goToEditorModule($0, from: tab) },
                findCaseSensitive: findCaseSensitive,
                findWholeWord: findWholeWord,
                onFindStatus: { if matchStatus != $0 { matchStatus = $0 } },
                font: selectedFont
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .clipped()
    }
}
func recentProjectLabel(_ url: URL, among projects: [URL]) -> String {
    let name = url.lastPathComponent
    guard projects.contains(where: { $0.path != url.path && $0.lastPathComponent == name }) else { return name }
    return name + " — " + (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
}

struct WelcomeView: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "waveform.path.ecg.rectangle").font(.system(size: 54, weight: .thin)).foregroundStyle(.tint)
            Text("VerilogIDE").font(.largeTitle.weight(.semibold))
            Text("Open a design or testbench and press ⌘R to simulate.").foregroundStyle(.secondary)
            HStack {
                Button("Open Folder…") { app.openFolderPanel() }.keyboardShortcut(.defaultAction)
                Button("New Project…") { app.sheet = .newSimProject }
            }.controlSize(.large)
            if !app.recentProjects.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recent").font(.caption).foregroundStyle(.secondary)
                    ForEach(app.recentProjects.prefix(5), id: \.self) { u in
                        Button(recentProjectLabel(u, among: app.recentProjects)) { app.addRoot(u) }
                            .buttonStyle(.link).lineLimit(1).truncationMode(.middle).help(u.path)
                    }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(nsColor: WorkspaceInk.canvas))
    }
}

// MARK: Bottom panel
/// Shared compact header. Long paths, labels and many terminal groups
/// scroll horizontally rather than expanding the workspace or hiding actions.
struct PanelToolbar<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8, content: content)
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minWidth: max(0, geometry.size.width - 20), alignment: .leading)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
            }
        }
        .frame(height: 32)
        .background(Color(nsColor: WorkspaceInk.strip))
    }
}

struct PanelEmptyState: View {
    let title: String
    let icon: String
    let description: String
    var body: some View {
        ScrollView {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.title2).foregroundStyle(.secondary)
                Text(title).font(.callout.weight(.medium))
                Text(description).font(.caption).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct BottomPanel: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 2) {
                            ForEach(BottomTab.workspaceTabs) { t in
                                Button { app.bottomTab = t } label: {
                                    HStack(spacing: 4) { Image(systemName: t.icon); Text(t == .problems && !app.diagnostics.isEmpty ? "Problems (\(app.diagnostics.count))" : t.title) }
                                        .font(.caption).lineLimit(1).padding(.horizontal, 8)
                                        .frame(height: 30)
                                        .foregroundStyle(app.bottomTab == t ? Color(nsColor: WorkspaceInk.accent) : Color.secondary)
                                        .overlay(alignment: .bottom) {
                                            if app.bottomTab == t { Rectangle().fill(Color(nsColor: WorkspaceInk.accent)).frame(height: 2) }
                                        }
                                }.buttonStyle(.plain)
                                .accessibilityAddTraits(app.bottomTab == t ? .isSelected : [])
                            }
                        }
                    }
                    .onChange(of: app.bottomTab, initial: true) { _, tab in
                        if BottomTab.workspaceTabs.contains(tab) { proxy.scrollTo(tab.id) }
                    }
                }
                Menu {
                    Button("Tool Output") { app.bottomTab = .output }
                    Button("Simulation History") { app.bottomTab = .history }
                    Button("Find in Files") { app.showProjectSearch() }
                } label: {
                    HStack(spacing: 4) {
                        if [.output, .history, .search].contains(app.bottomTab) {
                            Text(app.bottomTab.title).font(.caption).lineLimit(1)
                        }
                        Image(systemName: "ellipsis.circle")
                    }
                }.menuStyle(.borderlessButton).fixedSize()
                .help("More panels")
                Button { app.clearCurrentBottomTab() } label: { Image(systemName: "eraser") }
                    .buttonStyle(.borderless).help("Clear current tab: \(app.bottomTab.title)")
                Button { app.showBottomPanel = false } label: { Image(systemName: "chevron.down") }.buttonStyle(.borderless).help("Collapse panel")
            }.padding(.horizontal, 8).frame(height: 32).background(Color(nsColor: WorkspaceInk.strip))
            Divider()
            Group {
                switch app.bottomTab {
                case .terminal: TerminalPanel(manager: app.terminals)
                case .problems: ProblemsPanel()
                case .simulation: SimulationPanel()
                case .output: ClearableLogPanel(channel: .output, title: "Output")
                case .signals: SignalsPanel()
                // Legacy FPGA states are not exposed in the simulation workspace.
                case .synthesis, .implementation, .timing, .hardware:
                    ContentUnavailableView("Panel unavailable", systemImage: "rectangle.slash")
                case .history: HistoryPanel()
                case .search: SearchPanel()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: WorkspaceInk.canvas))
    }
}

struct ClearableLogPanel: View {
    @EnvironmentObject var app: AppState
    let channel: LogChannel
    let title: String
    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar {
                Text(title).font(.callout.weight(.semibold))
                Spacer()
                Button("Clear") { app.clearLog(channel) }.controlSize(.small).disabled((app.logs[channel] ?? []).isEmpty)
            }
            Divider()
            LogView(lines: app.logs[channel] ?? [])
        }
    }
}

struct LogView: View {
    @AppStorage("simulation.followLog") private var followLog = true
    let lines: [LogLine]
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(lines) { l in
                        Text(l.text).font(.system(.caption, design: .monospaced)).foregroundStyle(color(l.kind)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).id(l.id)
                    }
                    Color.clear.frame(height: 1).id("log-bottom")
                }.padding(8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { if followLog { proxy.scrollTo("log-bottom", anchor: .bottom) } }
            .onChange(of: lines.last?.id) { _, _ in if followLog { proxy.scrollTo("log-bottom", anchor: .bottom) } }
        }
    }
    func color(_ k: LogLine.Kind) -> Color {
        switch k { case .command: return .accentColor; case .error: return .red; case .info: return .orange; case .success: return .green; case .output: return .primary }
    }
}

struct ProblemsPanel: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar {
                Text(app.diagnostics.count == 1 ? "1 issue" : "\(app.diagnostics.count) issues").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { app.diagnostics.removeAll() }.disabled(app.diagnostics.isEmpty).controlSize(.small)
            }
            Divider()
            if app.diagnostics.isEmpty {
                PanelEmptyState(title: "No Problems", icon: "checkmark.circle", description: "Build and simulation diagnostics will appear here.")
            } else {
                List(app.diagnostics) { d in
                    HStack(alignment: .top) {
                        Image(systemName: d.severity == .error ? "xmark.octagon.fill" : d.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill")
                            .foregroundStyle(d.severity == .error ? .red : d.severity == .warning ? .yellow : .secondary)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(d.message).font(.callout)
                            Text(d.hasLocation ? "\(URL(fileURLWithPath: d.file).lastPathComponent):\(d.line)  ·  \(d.source)" : d.source).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if d.hasLocation { Image(systemName: "arrow.up.left").font(.caption).foregroundStyle(.tertiary) }
                    }.contentShape(Rectangle()).onTapGesture { app.navigate(to: d) }
                }.listStyle(.plain)
            }
        }
    }
}

struct SimulationPanel: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar {
                if app.isBusy && app.runningActivity === app.activity {
                    ProgressView().controlSize(.small)
                    Text(app.statusText).font(.callout)
                } else if let summary = app.activity.runSummary {
                    let ok = app.activity.runSucceeded == true
                    Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(ok ? Color.green : Color.orange)
                    Text(summary).font(.callout).lineLimit(1).help(summary)
                } else {
                    Label("Simulation", systemImage: "play.rectangle").font(.callout)
                }
                Spacer()
                if let v = app.lastVCD { Text((app.waveformIsPrevious ? "Previous · " : "") + "\(v.url.lastPathComponent) · \(v.variables.count) signals · \(ByteCountFormatter.string(fromByteCount: Int64(v.bytes), countStyle: .file))").font(.caption).foregroundStyle(.secondary)
                    Button("Trace") { app.activity.previewSignals = true; app.bottomTab = .signals }.controlSize(.small)
                    Button("GTKWave") { app.openWaveform() }.controlSize(.small).disabled(app.isOpeningWaveform) }
                Button("Copy All") {
                    let content = (app.logs[.sim] ?? [])
                        .map(\.text)
                        .joined(separator: "\n")

                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(content, forType: .string)
                }
                .controlSize(.small)
                .disabled((app.logs[.sim] ?? []).isEmpty)
                .help("Copy all simulation output")

                Button("Clear") {
                    app.clearLog(.sim)
                }
                .controlSize(.small)
                .disabled((app.logs[.sim] ?? []).isEmpty)
            }
            Divider()
            if (app.logs[.sim] ?? []).isEmpty {
                PanelEmptyState(title: "No Simulation Output", icon: "play.rectangle", description: "Select a Verilog or SystemVerilog file and press ⌘R.")
            } else { LogView(lines: app.logs[.sim] ?? []) }
        }
    }
}

#if VERILOGIDE_LEGACY_FPGA
struct StagePanel: View {
    @EnvironmentObject var app: AppState
    let stage: FPGAStage
    var body: some View {
        let rs: ReportStage = stage == .synthesis ? .synthesis : .implementation
        let entries = app.resources.filter { $0.stage == rs }
        HSplitView {
            VStack(alignment: .leading, spacing: 6) {
                HStack { Text("Resource utilization").font(.headline)
                    Text(rs == .synthesis ? "ESTIMATED (post-synthesis)" : "FINAL (post-route)").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(rs == .synthesis ? Color.orange.opacity(0.25) : Color.green.opacity(0.25), in: Capsule()) }
                if entries.isEmpty { Text("No \(stage.title.lowercased()) report yet. Values appear only when the tool reports them.").font(.callout).foregroundStyle(.secondary) }
                else {
                    let withCap = entries.filter { $0.percent != nil }
                    if !withCap.isEmpty {
                        Chart(withCap.prefix(10)) { e in BarMark(x: .value("Used %", e.percent ?? 0), y: .value("Resource", e.name)).foregroundStyle(by: .value("r", e.name)) }
                            .chartXScale(domain: 0...100).chartLegend(.hidden).frame(height: min(220, CGFloat(withCap.prefix(10).count) * 24 + 30))
                    }
                    List(entries) { e in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack { Text(e.name).font(.callout); Spacer()
                                Text(e.available.map { "\(e.used) / \($0)" } ?? "\(e.used)").font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary) }
                            if let p = e.percent { ProgressView(value: min(100, p), total: 100).tint(p > 85 ? .red : p > 60 ? .orange : .accentColor) }
                        }
                    }.listStyle(.plain)
                }
            }.padding(10).frame(minWidth: 320)
            VStack(spacing: 0) {
                HStack {
                    Text("Tool output").font(.callout.weight(.semibold))
                    Spacer()
                    Button("Clear") { app.clearLog(stage == .synthesis ? .synthesis : .implementation) }.controlSize(.small)
                }.padding(.horizontal, 10).padding(.vertical, 5)
                Divider()
                LogView(lines: app.logs[stage == .synthesis ? .synthesis : .implementation] ?? [])
            }
        }
    }
}

struct TimingPanel: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        if let t = app.timing {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Label(t.constraintsMet == true ? "Timing constraints met" : t.constraintsMet == false ? "Timing constraints NOT met" : "Timing status not reported",
                          systemImage: t.constraintsMet == true ? "checkmark.seal.fill" : t.constraintsMet == false ? "xmark.seal.fill" : "questionmark.circle")
                        .foregroundStyle(t.constraintsMet == true ? .green : t.constraintsMet == false ? .red : .secondary).font(.headline)
                    Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 4) {
                        row("Worst setup slack (WNS)", t.wns, "ns"); row("Total setup slack (TNS)", t.tns, "ns")
                        row("Worst hold slack (WHS)", t.whs, "ns"); row("Total hold slack (THS)", t.ths, "ns")
                        GridRow { Text("Failing setup / hold endpoints"); Text("\(t.failingSetupEndpoints.map(String.init) ?? "—") / \(t.failingHoldEndpoints.map(String.init) ?? "—")") }
                        if let f = t.derivedFmaxMHz { GridRow { Text("Fmax (derived from period − WNS)"); Text(String(format: "%.1f MHz", f)) } }
                    }.font(.callout)
                    if !t.clocks.isEmpty {
                        Text("Clocks").font(.headline)
                        Grid(alignment: .leading, horizontalSpacing: 20) {
                            GridRow { Text("Name").bold(); Text("Period").bold(); Text("Frequency").bold() }
                            ForEach(t.clocks) { c in GridRow { Text(c.name); Text(String(format: "%.3f ns", c.periodNs)); Text(String(format: "%.2f MHz", c.frequencyMHz)) } }
                        }.font(.callout)
                    }
                    if let p = t.criticalPath {
                        Text("Critical path").font(.headline)
                        if let s = p.slackNs { Text("Slack: \(String(format: "%.3f", s)) ns (\(p.met == true ? "MET" : "VIOLATED"))").font(.callout) }
                        if let s = p.source { Text("From: \(s)").font(.caption).textSelection(.enabled) }
                        if let d = p.destination { Text("To: \(d)").font(.caption).textSelection(.enabled) }
                        Text("Vivado reports cell names, not source lines, so jumping to source is not available.").font(.caption2).foregroundStyle(.secondary)
                        DisclosureGroup("Full path report") { Text(p.rawText).font(.system(size: 10, design: .monospaced)).textSelection(.enabled) }
                    }
                    if !app.drcLines.isEmpty { DisclosureGroup("DRC messages (\(app.drcLines.count))") { ForEach(app.drcLines, id: \.self) { Text($0).font(.system(size: 10, design: .monospaced)) } } }
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else { Text("No timing report yet. Run Implement.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity) }
    }
    @ViewBuilder func row(_ n: String, _ v: Double?, _ u: String) -> some View {
        GridRow { Text(n); Text(v.map { String(format: "%.3f %@", $0, u) } ?? "—").foregroundStyle((v ?? 0) < 0 ? .red : .primary) }
    }
}

struct HardwarePanel: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        HSplitView {
            VStack(alignment: .leading, spacing: 8) {
                HStack { Button("Detect Hardware") { app.detectHardware() }.buttonStyle(.borderedProminent).disabled(app.isBusy)
                    Button("Program FPGA…") { app.runFPGA(.program) }.disabled(app.isBusy) }
                Text("JTAG devices").font(.headline)
                if app.detected.isEmpty { Text("None identified. A USB device alone is not proof of a reachable FPGA.").font(.caption).foregroundStyle(.secondary) }
                ForEach(app.detected) { d in Label("\(d.model ?? "unknown model") — idcode \(d.idcode) \(d.family.map { "(\($0))" } ?? "")", systemImage: "checkmark.circle.fill").foregroundStyle(.green).font(.callout) }
                Text("USB devices").font(.headline)
                List(app.usbDevices) { u in HStack { Text(u.name).font(.callout); Spacer(); if u.maybeJTAG { Text("FTDI · possible JTAG").font(.caption2).foregroundStyle(.orange) }
                    Text("\(u.vendorID) \(u.productID)").font(.caption2).foregroundStyle(.secondary) } }.listStyle(.plain)
            }.padding(10).frame(minWidth: 340)
            VStack(spacing: 0) {
                HStack {
                    Text("Hardware output").font(.callout.weight(.semibold))
                    Spacer()
                    Button("Clear") { app.clearLog(.hardware) }.controlSize(.small)
                }.padding(.horizontal, 10).padding(.vertical, 5)
                Divider()
                LogView(lines: app.logs[.hardware] ?? [])
            }
        }
    }
}

#endif

struct HistoryPanel: View {
    @EnvironmentObject var app: AppState
    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar {
                Text("Simulation history").font(.callout.weight(.semibold))
                Spacer()
                Button("Clear") { app.clearHistory() }.controlSize(.small).disabled(app.history.isEmpty || app.isBusy)
            }
            Divider()
            if app.history.isEmpty {
                PanelEmptyState(title: "No History", icon: "clock.arrow.circlepath", description: "Simulation runs will be recorded here.")
            } else {
                List(app.history) { r in
                    HStack { Image(systemName: r.success ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(r.success ? .green : .red)
                        Text(r.stage).fontWeight(.medium); Text(r.summary).foregroundStyle(.secondary).lineLimit(1); Spacer()
                        Text(String(format: "%.1f s", r.duration)).font(.caption).foregroundStyle(.secondary)
                        Text(r.started.formatted(date: .abbreviated, time: .standard)).font(.caption).foregroundStyle(.secondary) }
                }.listStyle(.plain)
            }
        }
    }
}

struct SearchPanel: View {
    @EnvironmentObject var app: AppState
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("Find in \(app.activeProjectRoot?.lastPathComponent ?? "files")", text: $app.projectQuery)
                    .focused($focused).textFieldStyle(.roundedBorder)
                    .onSubmit { app.searchProject(app.projectQuery) }
                Toggle("Aa", isOn: $app.matchCase).help("Match case").accessibilityLabel("Match case")
                Toggle("Whole identifier", isOn: $app.matchIdentifier)
                if app.searching {
                    ProgressView().controlSize(.small)
                    Button("Cancel") { app.invalidateProjectSearch() }
                } else {
                    Button("Find") { app.searchProject(app.projectQuery) }
                        .disabled(app.projectQuery.isEmpty || app.activeProjectRoot == nil)
                }
            }.toggleStyle(.button).controlSize(.small).padding(.horizontal, 10).frame(height: 36).background(.bar)
            Divider()
            if !app.searchSummary.isEmpty {
                Text(app.searchSummary).font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 4)
            }
            if app.searchResults.isEmpty && !app.searching {
                PanelEmptyState(title: app.searchSummary.isEmpty ? "Find in Files" : "No Matches", icon: "magnifyingglass",
                    description: app.activeProjectRoot == nil ? "Open a project to search its files." : "Search includes unsaved edits in this folder.")
            } else {
                List(app.searchResults) { hit in
                    Button { app.openSearchHit(hit) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(hit.text).font(.system(.callout, design: .monospaced)).lineLimit(1)
                            let path = app.activeProjectRoot.map { relativePath(hit.url, to: $0) } ?? hit.url.path
                            Text("\(path):\(hit.line)").font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(hit.url.path)
                }.listStyle(.plain)
            }
        }
        .onChange(of: app.projectQuery) { _, _ in app.invalidateProjectSearch() }
        .onChange(of: app.matchCase) { _, _ in app.invalidateProjectSearch() }
        .onChange(of: app.matchIdentifier) { _, _ in app.invalidateProjectSearch() }
        .task(id: app.searchFocus) {
            // Wait until the newly presented panel has joined the window's key loop.
            await Task.yield()
            if !Task.isCancelled && !app.showPalette { focused = true }
        }
    }
}

struct CommandPalette: View {
    @EnvironmentObject var app: AppState
    @State private var query = ""
    @State private var index = 0
    @FocusState private var focused: Bool
    private var filtered: [PaletteCommand] {
        app.paletteCommands.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }
    }

    private func run(_ command: PaletteCommand) {
        app.showPalette = false
        DispatchQueue.main.async { command.action() }
    }

    var body: some View {
        let items = filtered
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Type a command", text: $query).textFieldStyle(.plain).font(.title3).focused($focused)
                    .onSubmit { if items.indices.contains(index) { run(items[index]) } }
                    .onExitCommand { app.showPalette = false }
                    .onChange(of: query) { _, _ in index = 0 }
                    .onKeyPress(.upArrow) { index = max(0, index - 1); return .handled }
                    .onKeyPress(.downArrow) { index = max(0, min(index + 1, items.count - 1)); return .handled }
                Button { app.showPalette = false } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).accessibilityLabel("Close palette")
            }.padding(12)
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 1) {
                        if items.isEmpty { Text("No matching commands").foregroundStyle(.secondary).padding() }
                        ForEach(Array(items.enumerated()), id: \.element.title) { i, command in
                            Button { run(command) } label: {
                                HStack {
                                    Text(command.title)
                                    Spacer()
                                    Text(command.shortcut).foregroundStyle(.secondary).font(.caption)
                                }.padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(i == index ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 6))
                                    .contentShape(Rectangle())
                            }.id(i).buttonStyle(.plain).accessibilityAddTraits(i == index ? .isSelected : [])
                        }
                    }.padding(6)
                }.frame(maxHeight: 280).onChange(of: index) { _, next in reader.scrollTo(next) }
            }
        }
        .frame(width: 520).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.separator)).shadow(radius: 24)
        .task {
            await Task.yield()
            if !Task.isCancelled { focused = true }
        }
    }
}
