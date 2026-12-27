import SwiftUI
import AppKit
import VerilogIDECore

struct SheetRouter: View {
    @EnvironmentObject var app: AppState
    let sheet: AppSheet
    var body: some View {
        switch sheet {
        case .newSimProject: NewProjectSheet()
        case .newFPGAProject, .fpgaSettings, .pinPlanner, .programConfirm:
            SheetFrame(title: "Workflow unavailable", subtitle: "This release supports RTL simulation only.") {
                Button("Done") { app.sheet = nil }.keyboardShortcut(.defaultAction)
            }
        case .toolchain: ToolchainSheet()
        case .noTestbench: NoTestbenchSheet()
        case .testbenchChooser(let c): TestbenchChooserSheet(candidates: c)
        case .designSourceChooser(let c): DesignSourceChooserSheet(candidates: c)
        case .dumpMissing(let n, let file, let design): DumpMissingSheet(testbench: n, testbenchFile: file, designSource: design)
        case .prompt(let p): PromptSheet(request: p)
        }
    }
}

struct SheetFrame<Content: View>: View {
    let title: String; var subtitle: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.weight(.semibold))
            if let subtitle { Text(subtitle).foregroundStyle(.secondary).font(.callout) }
            content
        }.padding(20).frame(minWidth: 460)
    }
}

struct PromptSheet: View {
    @EnvironmentObject var app: AppState
    let request: PromptRequest
    @State private var text = ""
    var body: some View {
        SheetFrame(title: request.title, subtitle: request.message.isEmpty ? nil : request.message) {
            TextField("Name", text: $text).textFieldStyle(.roundedBorder).onSubmit(go)
            HStack { Spacer(); Button("Cancel") { app.sheet = nil }.keyboardShortcut(.cancelAction)
                Button(request.confirmTitle, action: go).keyboardShortcut(.defaultAction).disabled(text.trimmingCharacters(in: .whitespaces).isEmpty) }
        }.onAppear { text = request.initial }
    }
    func go() { let t = text.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }; app.sheet = nil; request.handler(t) }
}

struct NewProjectSheet: View {
    @EnvironmentObject var app: AppState
    @State private var name = "my_project"
    @State private var dir = ProjectLocation.defaultURL
    @AppStorage("project.systemVerilog") private var systemVerilog = false
    @State private var error: String?
    @FocusState private var naming: Bool

    private var projectName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { DocumentSafety.validName(projectName) }
    private var identifier: String { ProjectTemplates.identifier(projectName) }

    var body: some View {
        SheetFrame(title: "New Project", subtitle: "Start with an AND gate and a testbench that checks all four input combinations.") {
            Form {
                TextField("Project name", text: $name).focused($naming)
                    .textFieldStyle(.roundedBorder)
                Picker("Language", selection: $systemVerilog) {
                    Text("Verilog").tag(false)
                    Text("SystemVerilog").tag(true)
                }.pickerStyle(.segmented)
                HStack {
                    Text("Location")
                    Spacer()
                    Text(ProjectLocation.label(dir)).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary).help(dir.path)
                    Button("Choose…") {
                        if let folder = ProjectLocation.choose(startingAt: dir) { dir = folder }
                    }
                }
            }
            let ext = systemVerilog ? "sv" : "v"
            if valid {
                VStack(alignment: .leading, spacing: 5) {
                    Label("src/\(identifier).\(ext)", systemImage: "memorychip")
                    Label("testbench/\(identifier)_tb.\(ext)", systemImage: "checkmark.seal")
                    Label("simulation", systemImage: "waveform")
                }
                .font(.system(.callout, design: .monospaced))
                .lineLimit(1).truncationMode(.middle)
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            } else {
                Text("Choose a single folder name without path separators.").foregroundStyle(.secondary)
            }
            if let error { Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("Cancel") { app.sheet = nil }.keyboardShortcut(.cancelAction)
                Button("Create", action: create).keyboardShortcut(.defaultAction).disabled(!valid)
            }
        }
        .frame(width: 540)
        .onAppear { naming = true }
        .onChange(of: name) { _, _ in error = nil }
        .onChange(of: dir) { _, _ in error = nil }
    }
    private func create() {
        do {
            let root = try ProjectTemplates.createSimulationProject(name: projectName, in: dir, systemVerilog: systemVerilog)
            let source = root.appendingPathComponent("src/\(identifier).\(systemVerilog ? "sv" : "v")")
            app.sheet = nil
            app.addRoot(root)
            app.expandedDirectories.insert(root.appendingPathComponent("testbench", isDirectory: true))
            app.refreshTrees(selecting: source)
            app.openFile(source)
        } catch { self.error = error.localizedDescription }
    }
}

enum ProjectLocation {
    static var defaultURL: URL {
        let path = UserDefaults.standard.str("defaultProjectDir").trimmingCharacters(in: .whitespacesAndNewlines)
        if !path.isEmpty { return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true) }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
    }

    static func label(_ folder: URL) -> String { (folder.path as NSString).abbreviatingWithTildeInPath }

    @MainActor static func choose(startingAt folder: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.directoryURL = folder
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }
}

struct TestbenchChooserSheet: View {
    @EnvironmentObject var app: AppState
    let candidates: [TestbenchCandidate]
    var body: some View {
        SheetFrame(title: "Choose a Testbench", subtitle: "Choose the simulation top. If no automatic match was found, select the correct testbench for your design.") {
            List(candidates) { c in
                VStack(alignment: .leading) {
                    HStack { Text(c.module.name).font(.headline); Spacer(); Text("score \(c.score)").font(.caption).foregroundStyle(.secondary) }
                    Text(relativePath(c.module.file, to: app.activeSimulationProjectRoot ?? c.module.file.deletingLastPathComponent()) + " — " + c.reasons.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                }.contentShape(Rectangle()).onTapGesture { app.sheet = nil; app.runSimulation(choice: c.module.name, testbenchFile: c.module.file) }
            }.frame(height: 220)
            HStack { Spacer(); Button("Cancel") { app.sheet = nil } }
        }
    }
}


struct DesignSourceChooserSheet: View {
    @EnvironmentObject var app: AppState
    let candidates: [DesignSourceCandidate]

    var body: some View {
        SheetFrame(
            title: "Choose the Design Source",
            subtitle: "This testbench instantiates multiple project modules or source definitions. Select the design module to simulate."
        ) {
            List(candidates) { candidate in
                VStack(alignment: .leading, spacing: 3) {
                    Text(candidate.module.name).font(.headline)
                    Text(relativePath(candidate.module.file, to: app.activeSimulationProjectRoot ?? candidate.module.file.deletingLastPathComponent()))
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Testbench: \(candidate.testbench.name)")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    app.sheet = nil
                    app.runSimulation(choice: candidate.testbench.name, designSource: candidate, testbenchFile: candidate.testbench.file)
                }
            }
            .frame(height: 240)
            HStack {
                Spacer()
                Button("Cancel") { app.sheet = nil }.keyboardShortcut(.cancelAction)
            }
        }
    }
}

struct DumpMissingSheet: View {
    @EnvironmentObject var app: AppState
    let testbench: String
    let testbenchFile: URL
    let designSource: DesignSourceCandidate?
    var body: some View {
        SheetFrame(title: "No waveform dump in “\(testbench)”",
                   subtitle: "The testbench does not call both $dumpfile and $dumpvars, so GTKWave would have nothing to show. Your testbench file will not be modified.") {
            Text("Choose how to proceed:").font(.callout)
            HStack {
                Button("Cancel") { app.sheet = nil }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Run without waveform") { app.sheet = nil; app.runSimulation(choice: testbench, dumpPolicy: .skip, designSource: designSource, testbenchFile: testbenchFile) }
                Button("Generate dump wrapper & run") { app.sheet = nil; app.runSimulation(choice: testbench, dumpPolicy: .generateWrapper, designSource: designSource, testbenchFile: testbenchFile) }.keyboardShortcut(.defaultAction)
            }
            Text("The wrapper is a separate generated module that dumps the whole testbench hierarchy ($dumpvars(0, \(testbench))).").font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct NoTestbenchSheet: View {
    @EnvironmentObject var app: AppState
    @State private var modules: [VerilogModule] = []
    @State private var chosen = ""
    var body: some View {
        SheetFrame(title: "No testbench found", subtitle: "Create or select a Verilog testbench before running the simulation.") {
            if modules.isEmpty { Text("No design modules were found in this project either.").font(.callout) }
            else {
                Picker("Create a template testbench for", selection: $chosen) { ForEach(modules, id: \.name) { Text($0.name).tag($0.name) } }
            }
            HStack { Spacer(); Button("Close") { app.sheet = nil }.keyboardShortcut(.cancelAction)
                Button("Create Testbench Template") { app.sheet = nil; app.createTestbenchTemplate(for: chosen) }.disabled(chosen.isEmpty).keyboardShortcut(.defaultAction) }
        }.task { modules = await app.designModules(); chosen = modules.first?.name ?? "" }
    }
}

#if VERILOGIDE_LEGACY_FPGA
struct ProgramConfirmSheet: View {
    @EnvironmentObject var app: AppState
    @State private var flash = false
    @State private var confirmFlash = false
    var body: some View {
        let cfg = app.fpgaConfig
        SheetFrame(title: "Program FPGA", subtitle: "This sends the generated bitstream to hardware.") {
            if let cfg {
                Grid(alignment: .leading, verticalSpacing: 4) {
                    GridRow { Text("Part").foregroundStyle(.secondary); Text(cfg.part) }
                    GridRow { Text("Programmer").foregroundStyle(.secondary); Text(cfg.programmerID == "vivado-hw" ? "Vivado Hardware Manager" : "openFPGALoader") }
                    GridRow { Text("Board / cable").foregroundStyle(.secondary); Text(cfg.board.isEmpty ? (cfg.cable.isEmpty ? "auto" : cfg.cable) : cfg.board) }
                    GridRow { Text("Bitstream").foregroundStyle(.secondary); Text("build/\(cfg.part)/bitstream/\(cfg.top).bit") }
                }.font(.callout)
                Text("The device is identified over JTAG first. Programming is refused if no device is detected or if it does not match the part.").font(.caption).foregroundStyle(.secondary)
                if cfg.programmerID == "openfpgaloader" {
                    Toggle("Write to flash (persistent) instead of SRAM", isOn: $flash)
                    if flash { Label("Flash programming overwrites the board's stored configuration.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption) }
                }
            }
            HStack { Spacer(); Button("Cancel") { app.sheet = nil }.keyboardShortcut(.cancelAction)
                Button(flash ? "Program Flash…" : "Program (SRAM)") { if flash { confirmFlash = true } else { app.sheet = nil; app.program(flash: false) } }.keyboardShortcut(.defaultAction) }
        }
        .confirmationDialog("Overwrite flash?", isPresented: $confirmFlash) {
            Button("Overwrite Flash", role: .destructive) { app.sheet = nil; app.program(flash: true) }
        } message: { Text("This replaces the configuration stored in the board's flash memory.") }
    }
}

struct FPGASettingsSheet: View {
    @EnvironmentObject var app: AppState
    @State private var cfg = FPGAProjectConfig(name: "", part: "", top: "")
    @State private var loaded = false
    var body: some View {
        SheetFrame(title: "FPGA Project Settings", subtitle: "Stored in .fpga/project.json") {
            if !loaded { ProgressView() } else {
                ScrollView { Form {
                    Section("Device") {
                        TextField("Part number", text: $cfg.part)
                        TextField("Top-level module", text: $cfg.top)
                        Picker("Backend", selection: $cfg.backendID) { ForEach(BackendRegistry.all, id: \.id) { Text($0.displayName).tag($0.id) } }
                        let rec = BackendRegistry.recommend(config: cfg, locator: ToolLocator.shared)
                        Text(rec.backendID == nil ? "No backend is currently usable:\n" + rec.explanation : "Usable: " + (BackendRegistry.backend(id: rec.backendID!)?.displayName ?? "")).font(.caption).foregroundStyle(.secondary)
                        Picker("Programmer", selection: $cfg.programmerID) { Text("openFPGALoader").tag("openfpgaloader"); Text("Vivado Hardware Manager").tag("vivado-hw") }
                        TextField("openFPGALoader board (-b)", text: $cfg.board); TextField("openFPGALoader cable (-c)", text: $cfg.cable)
                    }
                    Section("Remote build host (SSH key/agent auth; BatchMode)") {
                        TextField("Host", text: $cfg.remote.host); TextField("User", text: $cfg.remote.user)
                        TextField("Port", value: $cfg.remote.port, format: .number)
                        TextField("Identity file (optional)", text: $cfg.remote.identityFile)
                        TextField("Remote directory (no spaces)", text: $cfg.remote.remoteDir)
                        TextField("Tool setup script (e.g. …/settings64.sh)", text: $cfg.remote.toolSetupScript)
                        TextField("Vivado command", text: $cfg.remote.vivadoCommand)
                        Toggle("I approve uploading sources and constraints to this host", isOn: $cfg.remote.approvedSourceSync)
                    }
                    Section("Open-source flow (experimental, 7-series)") {
                        TextField("nextpnr-xilinx chipdb (.bin)", text: $cfg.openSource.chipdbPath)
                        TextField("Project X-Ray database root", text: $cfg.openSource.prjxrayDBRoot)
                        TextField("X-Ray architecture dir (e.g. artix7)", text: $cfg.openSource.xrayArch)
                        TextField("fasm2frames.py path", text: $cfg.openSource.fasm2framesPath)
                        TextField("xc7frames2bit path", text: $cfg.openSource.frames2bitPath)
                    }
                }.formStyle(.grouped) }.frame(height: 440)
            }
            HStack { Spacer(); Button("Cancel") { app.sheet = nil }
                Button("Save") { cfg.part = cfg.part.lowercased(); app.updateConfig(cfg); app.pinDB = app.activeProjectRoot.flatMap { PinDatabase.load(root: $0, part: cfg.part) }; app.sheet = nil }.keyboardShortcut(.defaultAction).disabled(!loaded) }
        }.onAppear { if let c = app.fpgaConfig { cfg = c; loaded = true } else { app.sheet = .newFPGAProject } }
    }
}

struct PinPlannerSheet: View {
    @EnvironmentObject var app: AppState
    @State private var cfg = FPGAProjectConfig(name: "", part: "", top: "")
    @State private var rows: [(target: String, port: VerilogPort)] = []
    @State private var loaded = false
    private let standards = ["LVCMOS33", "LVCMOS25", "LVCMOS18", "LVCMOS15", "LVCMOS12", "LVTTL", "LVDS", "SSTL15", "SSTL135"]

    func idx(_ t: String) -> Int? { cfg.pinAssignments.firstIndex { $0.port == t } }
    func pin(_ t: String) -> Binding<String> {
        Binding(get: { idx(t).map { cfg.pinAssignments[$0].pin } ?? "" },
                set: { v in let u = v.uppercased(); if let i = idx(t) { cfg.pinAssignments[i].pin = u } else { cfg.pinAssignments.append(PinAssignment(port: t, pin: u, ioStandard: "LVCMOS33")) } })
    }
    func std(_ t: String) -> Binding<String> {
        Binding(get: { idx(t).map { cfg.pinAssignments[$0].ioStandard } ?? "LVCMOS33" },
                set: { v in if let i = idx(t) { cfg.pinAssignments[i].ioStandard = v } else { cfg.pinAssignments.append(PinAssignment(port: t, pin: "", ioStandard: v)) } })
    }
    func period(_ port: String) -> Binding<Double> {
        Binding(get: { cfg.clocks.first { $0.port == port }?.periodNs ?? 0 },
                set: { v in cfg.clocks.removeAll { $0.port == port }; if v > 0 { cfg.clocks.append(ClockConstraint(port: port, periodNs: v, name: "\(port)_clk")) } })
    }
    var body: some View {
        SheetFrame(title: "Pin Planner", subtitle: "Pins are validated against verified data only: Vivado's package-pin export for \(app.fpgaConfig?.part ?? "the part") or the board vendor's XDC. Nothing is guessed.") {
            if !loaded { ProgressView() } else {
                HStack {
                    Text(app.pinDB.map { "Verified pins: \($0.pins.count) (\($0.sourceDescription))" } ?? "No verified pin list loaded").font(.caption).foregroundStyle(app.pinDB == nil ? .orange : .secondary)
                    Spacer()
                    Button("Fetch Package Pins from Vivado") { app.updateConfig(cfg); app.sheet = nil; app.fetchPackagePins() }.controlSize(.small)
                    Button("Import Board XDC…") { app.updateConfig(cfg); app.importBoardXDC(); if let c = app.fpgaConfig { cfg = c } }.controlSize(.small)
                }
                List {
                    ForEach(rows, id: \.target) { r in
                        HStack {
                            Image(systemName: r.port.direction == .input ? "arrow.right.circle" : r.port.direction == .output ? "arrow.left.circle" : "arrow.left.arrow.right.circle").foregroundStyle(.secondary)
                            Text(r.target).font(.system(.body, design: .monospaced)).frame(width: 110, alignment: .leading)
                            TextField("Pin", text: pin(r.target)).frame(width: 70).textFieldStyle(.roundedBorder)
                            let p = pin(r.target).wrappedValue
                            if !p.isEmpty { if let db = app.pinDB { Image(systemName: db.pins[p] != nil ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(db.pins[p] != nil ? .green : .red) } else { Image(systemName: "questionmark.circle").foregroundStyle(.secondary) } }
                            Picker("", selection: std(r.target)) { ForEach(standards, id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(width: 110)
                            if r.port.isClockLike && r.port.direction == .input {
                                TextField("ns", value: period(r.target), format: .number).frame(width: 60).textFieldStyle(.roundedBorder).help("Clock period in ns → create_clock")
                            }
                            if r.port.isResetLike { Text("reset").font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                }.frame(height: 300)
                if rows.isEmpty { Text("Top module '\(cfg.top)' has no parsed ports.").font(.caption) }
            }
            HStack { Spacer(); Button("Close") { app.sheet = nil }
                Button("Save") { app.updateConfig(cfg); app.sheet = nil }
                Button("Save & Export XDC") { app.updateConfig(cfg); app.sheet = nil; app.exportXDC() }.keyboardShortcut(.defaultAction) }
        }
        .frame(minWidth: 640)
        .task {
            guard let c = app.fpgaConfig, let root = app.activeProjectRoot else { app.sheet = nil; return }
            cfg = c
            let idxs = await Task.detached { SourceIndex.build(root: root) }.value
            rows = XDC.expandPorts(idxs.module(named: c.top)?.ports ?? []); loaded = true
        }
    }
}

#endif

struct ToolchainSheet: View {
    @EnvironmentObject var app: AppState
    @State private var hashFile: URL?
    @State private var expected = ""
    @State private var hashResult = ""
    var body: some View {
        SheetFrame(title: "Toolchain Manager", subtitle: "Simulation tools are detected from Homebrew paths and your login shell PATH. Nothing is installed without confirmation.") {
            List(app.toolInfos) { t in
                HStack(alignment: .top) {
                    Image(systemName: t.status == .installed ? "checkmark.circle.fill" : "circle.dashed").foregroundStyle(t.status == .installed ? .green : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.tool.displayName).fontWeight(.medium)
                        Text(t.path ?? hint(t.status)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        if let v = t.version { Text(v).font(.caption2).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Text(t.status.label).font(.caption).padding(.horizontal, 6).padding(.vertical, 2).background(.quaternary, in: Capsule())
                    if case .available = t.status { Button("Install…") { app.installTool(t.tool) }.controlSize(.small) }
                    Button("Choose…") { let p = NSOpenPanel(); p.canChooseFiles = true; p.canChooseDirectories = false
                        if p.runModal() == .OK, let u = p.url { UserDefaults.standard.set(u.path, forKey: "path.\(t.tool.rawValue)"); app.refreshTools() } }.controlSize(.small)
                }
            }.frame(height: 340)
            GroupBox("Verify a downloaded toolchain archive (SHA-256)") {
                HStack {
                    Button("Choose File…") { let p = NSOpenPanel(); if p.runModal() == .OK { hashFile = p.url } }
                    Text(hashFile?.lastPathComponent ?? "no file").foregroundStyle(.secondary).lineLimit(1)
                    TextField("expected SHA-256", text: $expected).textFieldStyle(.roundedBorder)
                    Button("Verify") { if let f = hashFile { Task.detached {
                        let r = (try? IntegrityChecker.sha256(of: f)) ?? "read error"
                        await MainActor.run { hashResult = r.lowercased() == expected.trimmingCharacters(in: .whitespaces).lowercased() ? "✓ checksum matches" : "✗ MISMATCH — computed \(r)" } } } }
                }
                if !hashResult.isEmpty { Text(hashResult).font(.caption).foregroundStyle(hashResult.hasPrefix("✓") ? .green : .red) }
            }
            HStack { Button("Detect Tools") { app.detectTools() }; Button("Refresh") { app.refreshTools() }; Spacer(); Button("Done") { app.sheet = nil }.keyboardShortcut(.defaultAction) }
        }.frame(minWidth: 680).onAppear { app.refreshTools() }
    }
    func hint(_ s: ToolStatus) -> String {
        switch s { case .installed: return ""; case .available(let c), .unsupportedLocally(let c), .missing(let c): return c }
    }
}

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @AppStorage("defaultProjectDir") private var projectDir = ""
    @AppStorage("editorFontName") private var fontName = ""
    @AppStorage("editorFontSize") private var fontSize = 13.0
    @AppStorage("terminalFontName") private var terminalFont = ""
    @AppStorage("terminalFontSize") private var terminalSize = 13.0
    @AppStorage("editorWrapLines") private var wrapLines = true
    @AppStorage("theme") private var theme = "system"
    @AppStorage("autoSaveBeforeRun") private var autoSave = true
    @AppStorage("autoLaunchGTKWave") private var autoGTK = true
    @AppStorage("path.iverilog") private var iv = ""
    @AppStorage("path.vvp") private var vvp = ""
    @AppStorage("path.gtkwave") private var gtk = ""

    var body: some View {
        TabView {
            Form {
                Picker("Theme", selection: $theme) { Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark") }
                TextField("Default project directory", text: $projectDir)
                Toggle("Save all files before running a simulation", isOn: $autoSave)
                Toggle("Open GTKWave automatically after a successful simulation", isOn: $autoGTK)
            }.tabItem { Label("General", systemImage: "gearshape") }
            Form {
                TextField("Editor font (blank = SF Mono)", text: $fontName)
                Stepper("Font size: \(Int(fontSize)) pt", value: $fontSize, in: 9...28)
                Toggle("Wrap editor lines", isOn: $wrapLines)
            }.tabItem { Label("Editor", systemImage: "textformat") }
            Form {
                Picker("Monospaced font", selection: $terminalFont) {
                    Text("System").tag("")
                    ForEach(NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask) ?? [], id: \.self) {
                        Text($0).tag($0)
                    }
                }
                Stepper("Font size: \(Int(terminalSize)) pt", value: $terminalSize, in: 9...28)
            }.tabItem { Label("Terminal", systemImage: "terminal") }
            Form {
                TextField("iverilog path", text: $iv); TextField("vvp path", text: $vvp); TextField("GTKWave path", text: $gtk)
                Button("Detect Tools") { app.detectTools() }
                Button("Open Toolchain Manager…") { app.sheet = .toolchain }
            }.tabItem { Label("Tools", systemImage: "wrench.and.screwdriver") }
            SimulationSettingsPane(root: app.activeSimulationProjectRoot)
                .id(app.activeSimulationProjectRoot)
                .tabItem { Label("Simulation", systemImage: "play.rectangle") }
        }
        .padding(20).frame(width: 610, height: 490)
        .onChange(of: iv) { _, _ in app.applyToolSettings() }
        .onChange(of: vvp) { _, _ in app.applyToolSettings() }
        .onChange(of: gtk) { _, _ in app.applyToolSettings() }
    }
}

private struct SimulationSettingsPane: View {
    let root: URL?
    @State private var values: SimulationPreferences
    @State private var saved: SimulationPreferences
    @State private var issue: String?

    init(root: URL?) {
        self.root = root
        let settings = SimulationPreferences.load(for: root)
        _values = State(initialValue: settings)
        _saved = State(initialValue: settings)
    }

    var body: some View {
        Form {
            Text(root?.path ?? "Defaults for new projects")
                .font(.callout).lineLimit(1).truncationMode(.middle).help(root?.path ?? "")
            Picker("Language", selection: $values.language) {
                Text("SystemVerilog 2012").tag("2012")
                Text("SystemVerilog 2009").tag("2009")
                Text("Verilog 2005").tag("2005")
                Text("Verilog 2001").tag("2001")
            }
            TextField("Top module", text: $values.top, prompt: Text("Automatic testbench detection"))
            TextField("Ordered sources", text: $values.sources, prompt: Text("Automatic dependencies"))
            TextField("Include directories", text: $values.includes, prompt: Text("include \u{22}shared headers\u{22}"))
            TextField("Defines", text: $values.defines, prompt: Text("DEBUG WIDTH=8"))
            TextField("Compiler flags", text: $values.flags, prompt: Text("-Wall"))
            Text("Separate entries with spaces. Quote paths containing spaces. Include the testbench in an explicit source list.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            TextField("Waveform directory", text: $values.waveformDirectory)
            Stepper("Timeout \(Int(values.timeout)) s", value: $values.timeout, in: 5...3600, step: 5)
            if root != nil {
                Toggle("Keep only the latest 10 verified compiler builds", isOn: Binding(
                    get: { values.retainRecentBuilds == true },
                    set: { values.retainRecentBuilds = $0 }
                ))
                .help("After a successful run, remove unchanged older IDE binaries and wrappers. Keep waveforms and history.")
            }
            if let issue { Text(issue).font(.caption).foregroundStyle(.red) }
            HStack {
                if let root {
                    Button("Use Defaults") {
                        SimulationPreferences.reset(for: root)
                        values = SimulationPreferences.load(for: root)
                        saved = values
                        issue = nil
                    }
                }
                Spacer()
                Button(root == nil ? "Save Defaults" : "Save for Project") {
                    do {
                        try values.save(for: root)
                        saved = values
                        issue = nil
                    } catch { issue = error.localizedDescription }
                }
                .disabled(values == saved)
            }
        }
    }
}
