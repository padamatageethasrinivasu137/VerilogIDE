import SwiftUI
import AppKit
import VerilogIDECore

enum SettingsPage: String, CaseIterable {
    case general, editor, terminal, simulation, tools
}

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @State private var page: SettingsPage

    init(initialPage: SettingsPage = .general) {
        _page = State(initialValue: initialPage)
    }

    var body: some View {
        TabView(selection: $page) {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }.tag(SettingsPage.general)
            EditorSettings()
                .tabItem { Label("Editor", systemImage: "textformat") }.tag(SettingsPage.editor)
            TerminalSettings()
                .tabItem { Label("Terminal", systemImage: "terminal") }.tag(SettingsPage.terminal)
            SimulationSettingsPane(active: app.activeSimulationProjectRoot)
                .tabItem { Label("Simulation", systemImage: "play.rectangle") }.tag(SettingsPage.simulation)
            ToolSettings()
                .tabItem { Label("Tools", systemImage: "wrench.and.screwdriver") }.tag(SettingsPage.tools)
        }
        .frame(width: 650, height: 540)
    }
}

private struct GeneralSettings: View {
    @EnvironmentObject var app: AppState
    @AppStorage("theme") private var theme = "system"
    @AppStorage("defaultProjectDir") private var projectDir = ""
    @AppStorage("project.systemVerilog") private var systemVerilog = false
    @AppStorage("workspace.reopenFolders") private var folders = true
    @AppStorage("workspace.reopenFiles") private var files = true
    @AppStorage("workspace.revealActiveFile") private var reveal = true
    @AppStorage("workspace.sidebarVisible") private var visible = true
    @AppStorage("workspace.sidebarWidth") private var sidebarWidth = WorkspaceSidebarLayout.automaticWidth
    @AppStorage("workspace.bottomPanelHeight") private var panelHeight = WorkspacePanelLayout.defaultPanelHeight

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $theme) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }.pickerStyle(.segmented)
                LabeledContent("Workspace layout") {
                    Button("Reset Panel Sizes") {
                        sidebarWidth = WorkspaceSidebarLayout.automaticWidth
                        panelHeight = WorkspacePanelLayout.defaultPanelHeight
                        visible = true
                        app.showBottomPanel = true
                    }.help("Show both panels and restore automatic sizing")
                }
            }
            Section("New projects") {
                Picker("Default language", selection: $systemVerilog) {
                    Text("Verilog").tag(false)
                    Text("SystemVerilog").tag(true)
                }
                LabeledContent("Location") {
                    Text(ProjectLocation.label(ProjectLocation.defaultURL))
                        .lineLimit(1).truncationMode(.middle).help(ProjectLocation.defaultURL.path)
                    Button("Choose…") {
                        if let folder = ProjectLocation.choose(startingAt: ProjectLocation.defaultURL) { projectDir = folder.path }
                    }
                    Button("Reset") { projectDir = "" }.disabled(projectDir.isEmpty)
                }
            }
            Section("Workspace") {
                Toggle("Reopen folders at launch", isOn: $folders)
                Toggle("Restore saved tabs and cursor positions", isOn: $files).disabled(!folders)
                Toggle("Reveal the active editor file in Explorer", isOn: $reveal)
                Toggle("Show hidden files in Explorer", isOn: Binding(
                    get: { app.showHiddenWorkspaceFiles }, set: { app.setShowHiddenWorkspaceFiles($0) }))
                LabeledContent("Recent folders (\(app.recentProjects.count))") {
                    Button("Clear Recent Folders") { app.clearRecentFolders() }.disabled(app.recentProjects.isEmpty)
                        .help("Remove entries from the recent list. Files and open folders stay in place.")
                }
            }
        }.formStyle(.grouped)
    }
}

private struct FontSettings: View {
    @Binding var name: String
    @Binding var size: Double
    let limits: ClosedRange<Double>
    let sample: String

    private static let faces = (NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask) ?? []).sorted()

    var body: some View {
        Picker("Monospaced font", selection: $name) {
            Text("System Monospaced").tag("")
            if !name.isEmpty && !Self.faces.contains(name) { Text("\(name) (unavailable)").tag(name) }
            ForEach(Self.faces, id: \.self) { face in Text(face).tag(face) }
        }
        LabeledContent("Size") {
            Stepper("\(Int(size)) pt", value: $size, in: limits).monospacedDigit()
            Button("Reset") { name = ""; size = 13 }
        }
        Text(sample)
            .font(Font(NSFont(name: name, size: size).flatMap { $0.isFixedPitch ? $0 : nil }
                 ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)))
            .lineLimit(1).truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 2)
            .accessibilityLabel("Font preview")
    }
}

private struct EditorSettings: View {
    @AppStorage("editorFontName") private var name = ""
    @AppStorage("editorFontSize") private var size = 13.0
    @AppStorage("editorWrapLines") private var wrap = true
    @AppStorage("editor.lineNumbers") private var numbers = true
    @AppStorage("editor.indentWidth") private var width = 4
    @AppStorage("editor.useTabs") private var tabs = false
    @AppStorage("editor.smartIndent") private var smart = true
    @AppStorage("editor.completeBlocks") private var blocks = true
    @AppStorage("editor.closeBrackets") private var brackets = true

    var body: some View {
        Form {
            Section("Source code") {
                FontSettings(name: $name, size: $size, limits: 8...32, sample: "assign sum = a + b + carry_in;")
                Toggle("Show line numbers", isOn: $numbers)
                Toggle("Wrap long lines", isOn: $wrap)
            }
            Section("Indentation and completion") {
                Picker("Indent with", selection: $tabs) {
                    Text("Spaces").tag(false)
                    Text("Tabs").tag(true)
                }.pickerStyle(.segmented)
                Stepper("Indent width  \(width) columns", value: $width, in: 1...8)
                Toggle("Use smart HDL indentation", isOn: $smart)
                Toggle("Complete new begin, case and module blocks", isOn: $blocks).disabled(!smart)
                Toggle("Pair parentheses, brackets and braces", isOn: $brackets)
            }
        }.formStyle(.grouped)
    }
}

private struct TerminalSettings: View {
    @AppStorage("terminalFontName") private var name = ""
    @AppStorage("terminalFontSize") private var size = 13.0
    @AppStorage("terminal.shell") private var shell = ""
    @AppStorage("terminal.scrollback") private var history = 10_000
    @AppStorage("terminal.bell") private var bell = true
    var body: some View {
        Form {
            Section("Terminal") {
                FontSettings(name: $name, size: $size, limits: 9...28, sample: "iverilog -g2012 -Wall -s alu_tb")
                Toggle("Play the terminal bell", isOn: $bell)
            }
            Section {
                Picker("Login shell", selection: $shell) {
                    Text("Account default").tag("")
                    Text("zsh").tag("/bin/zsh")
                    Text("bash").tag("/bin/bash")
                }
                Stepper("Scrollback  \(history) lines", value: $history, in: 1_000...50_000, step: 1_000)
            } header: { Text("New sessions") } footer: {
                Text("Shell and scrollback changes apply to new panes. Existing shells keep running.")
            }
        }.formStyle(.grouped)
    }
}

private struct SimulationSettingsPane: View {
    let active: URL?
    @State private var section = 0
    @State private var target: URL?
    @State private var values: SimulationPreferences
    @State private var saved: SimulationPreferences
    @State private var issue: String?
    @State private var confirmingReset = false
    @State private var hasOverride = false
    @AppStorage("autoSaveBeforeRun") private var autoSave = true
    @AppStorage("autoLaunchGTKWave") private var launchGTK = true
    @AppStorage("simulation.openProblems") private var openProblems = true
    @AppStorage("simulation.followLog") private var followLog = true
    @AppStorage("waveform.showAfterRun") private var openTrace = false
    @AppStorage("waveform.radix") private var radix = VCDTrace.Radix.hex

    init(active: URL?) {
        self.active = active
        let initial = SimulationPreferences.load(for: active)
        _target = State(initialValue: active)
        _values = State(initialValue: initial)
        _saved = State(initialValue: initial)
        _hasOverride = State(initialValue: active.map { SimulationPreferences.overrides($0) } ?? false)
    }

    private func load(_ url: URL?) {
        target = url
        values = SimulationPreferences.load(for: url)
        saved = values
        hasOverride = url.map { SimulationPreferences.overrides($0) } ?? false
        issue = nil
    }

    private var scope: some View {
        VStack(spacing: 6) {
            HStack {
                Picker("Settings for", selection: Binding(get: { target }, set: { load($0) })) {
                    Text("Defaults for all projects").tag(nil as URL?)
                    if let active { Text(active.lastPathComponent).tag(Optional(active)) }
                    if let target, target != active { Text(target.lastPathComponent).tag(Optional(target)) }
                }.disabled(values != saved)
                if target != nil { Text(hasOverride ? "Project override" : "Using defaults").foregroundStyle(.secondary) }
            }
            if let target {
                Text(ProjectLocation.label(target)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(target.path).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(.horizontal, 20).padding(.vertical, 10)
    }

    private var project: some View {
        Section("Compilation") {
            Picker("Language", selection: $values.language) {
                Text("SystemVerilog 2012").tag("2012")
                Text("SystemVerilog 2009").tag("2009")
                Text("SystemVerilog 2005").tag("2005-sv")
                Text("Verilog 2005").tag("2005")
                Text("Verilog 2001").tag("2001")
            }
            TextField("Top module", text: $values.top, prompt: Text("Detect testbench"))
            TextField("Ordered sources", text: $values.sources, prompt: Text("Resolve dependencies"))
            TextField("Include directories", text: $values.includes, prompt: Text("include \"shared headers\""))
            TextField("Defines", text: $values.defines, prompt: Text("DEBUG WIDTH=8"))
            TextField("Compiler flags", text: $values.flags, prompt: Text("-Wall"))
            Stepper("Compile timeout  \(Int(values.compileTimeout ?? 120)) s", value: Binding(
                get: { values.compileTimeout ?? 120 }, set: { values.compileTimeout = $0 }), in: 5...3600, step: 5)
            Text("Separate entries with spaces. Quote paths containing spaces. Include the testbench in an explicit source list.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var runtime: some View {
        Section("Runtime and waveform") {
            TextField("VVP plusargs", text: Binding(get: { values.runtimeArguments ?? "" },
                set: { values.runtimeArguments = $0 }), prompt: Text("+SEED=42 +TRACE"))
            Stepper("Runtime timeout  \(Int(values.timeout)) s", value: $values.timeout, in: 5...3600, step: 5)
            TextField("Waveform directory", text: $values.waveformDirectory)
            Picker("Missing dump commands", selection: Binding(
                get: { values.missingDump ?? .ask }, set: { values.missingDump = $0 })) {
                Text("Ask each time").tag(DumpPolicy.ask)
                Text("Generate a temporary wrapper").tag(DumpPolicy.generateWrapper)
                Text("Run without adding a dump").tag(DumpPolicy.skip)
            }
            if target != nil {
                Toggle("Prune older verified compiler builds after success", isOn: Binding(
                    get: { values.retainRecentBuilds == true }, set: { values.retainRecentBuilds = $0 }))
                if values.retainRecentBuilds == true {
                    Stepper("Keep \(values.buildLimit) recent builds", value: Binding(
                        get: { values.buildLimit }, set: { values.recentBuildLimit = $0 }), in: 1...100)
                    Text("Only unchanged IDE binaries and wrappers are eligible. Waveforms and run history stay in place.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var behavior: some View {
        Section("Run and display") {
            Toggle("Save all open files before running", isOn: $autoSave)
            Toggle("Open Problems when the compiler reports errors", isOn: $openProblems)
            Toggle("Follow new log output", isOn: $followLog)
            Toggle("Show the native trace after simulation", isOn: $openTrace)
            Toggle("Open GTKWave automatically for new waveforms", isOn: $launchGTK)
            Picker("Trace display", selection: $radix) {
                ForEach(VCDTrace.Radix.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Simulation settings", selection: $section) {
                Text("Compilation").tag(0)
                Text("Runtime").tag(1)
                Text("Behavior").tag(2)
            }.labelsHidden().pickerStyle(.segmented).padding(.horizontal, 20).padding(.top, 10)
            if section != 2 { scope } else { Text("Applies immediately to all projects").font(.caption).padding(10) }
            Divider()
            Form {
                switch section {
                case 0: project
                case 1: runtime
                default: behavior
                }
            }.formStyle(.grouped).id(section)
            Divider()
            if section != 2 || values != saved {
            if let issue { Text(issue).font(.caption).foregroundStyle(.red).padding(.top, 5) }
            HStack {
                if target != nil {
                    Button("Use Defaults…") { confirmingReset = true }.disabled(!hasOverride)
                }
                Spacer()
                if values != saved { Text("Unsaved changes").foregroundStyle(.secondary).font(.caption) }
                Button("Revert") { load(target) }.disabled(values == saved)
                Button(target == nil ? "Save Defaults" : "Save for Project") {
                    do {
                        try values.save(for: target)
                        load(target)
                    } catch { issue = error.localizedDescription }
                }.disabled(values == saved).buttonStyle(.borderedProminent)
            }.padding(.horizontal, 20).padding(.vertical, 10)
            }
        }.background(Color(nsColor: .windowBackgroundColor)).onChange(of: active) { old, new in
            if values == saved && (target == old || target != nil) { load(new) }
        }.alert("Remove this project’s override?", isPresented: $confirmingReset) {
            Button("Use Defaults") {
                if let target { SimulationPreferences.reset(for: target); load(target) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This project will follow the app defaults. Unsaved simulation settings for it will be discarded.") }
    }
}

private struct ToolSettings: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        Form {
            Section {
                ForEach(Tool.simulationTools) { tool in ToolPathRow(tool: tool) }
            } header: {
                HStack {
                    Text("Local tools")
                    Spacer()
                    if app.refreshingTools { ProgressView().controlSize(.small) }
                    Button("Detect Tools") { app.refreshTools() }.disabled(app.refreshingTools)
                }
            } footer: {
                Text("Choose an executable or the GTKWave app. Automatic detection keeps manual choices. Build → Toolchain Manager also offers archive verification and installation with confirmation.")
            }
        }.formStyle(.grouped).onAppear { app.refreshTools() }
    }
}

struct ToolPathRow: View {
    @EnvironmentObject var app: AppState
    let tool: Tool
    @State private var error: String?
    @State private var custom = ""
    private var key: String { "path." + tool.rawValue }
    private var info: ToolInfo? { app.toolInfos.first { $0.tool == tool } }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: info?.status == .installed ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(info?.status == .installed ? Color.green : .secondary)
                Text(tool.displayName).fontWeight(.medium)
                if !custom.isEmpty { Text("Manual").font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("Choose…") {
                    let panel = NSOpenPanel()
                    panel.prompt = "Choose"
                    panel.canChooseDirectories = false
                    panel.treatsFilePackagesAsDirectories = false
                    if panel.runModal() == .OK, let path = panel.url { update(path.path) }
                }.accessibilityLabel("Choose \(tool.displayName)")
                Button("Reset") { update("") }.disabled(custom.isEmpty)
                    .accessibilityLabel("Reset \(tool.displayName) path")
            }
            HStack {
                TextField("Path", text: $custom, prompt: Text(info?.path ?? "Automatic detection"))
                    .textFieldStyle(.roundedBorder).labelsHidden().onSubmit { update(custom) }
                    .accessibilityLabel("\(tool.displayName) path")
                Button("Apply") { update(custom) }.disabled(custom == UserDefaults.standard.str(key))
            }
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            else if let info {
                Text(info.version ?? (info.path == nil ? tool.installHint : info.status.label))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
            }
        }.padding(.vertical, 3).onAppear { custom = UserDefaults.standard.str(key) }
    }

    private func update(_ value: String) {
        let path = (value.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        if !path.isEmpty {
            let check = ToolLocator()
            check.setOverride(path, for: tool)
            guard check.locate(tool) != nil else {
                error = "Choose a valid local executable for \(tool.displayName)."
                return
            }
        }
        custom = path
        if path.isEmpty { UserDefaults.standard.removeObject(forKey: key) }
        else { UserDefaults.standard.set(path, forKey: key) }
        error = nil
        app.refreshTools()
    }
}
