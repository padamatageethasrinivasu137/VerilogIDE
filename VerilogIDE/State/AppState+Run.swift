import SwiftUI
import AppKit
import CoreGraphics
import UniformTypeIdentifiers
import VerilogIDECore

// MARK: Logging
extension AppState {
    func log(_ ch: LogChannel, _ line: LogLine) {
        activity.log(ch, line)
    }
    func clearLog(_ ch: LogChannel) { logs[ch] = [] }

    func clearCurrentBottomTab() {
        switch bottomTab {
        case .terminal:
            if let id = terminals.activeGroup { terminals.clear(in: id) }
        case .problems: diagnostics.removeAll()
        case .simulation: clearLog(.sim)
        case .output: clearLog(.output)
        case .signals: activity.clearWaveform()
        case .synthesis:
            clearLog(.synthesis)
            resources.removeAll { $0.stage == .synthesis }
        case .implementation:
            clearLog(.implementation)
            resources.removeAll { $0.stage == .implementation }
        case .timing: timing = nil
        case .hardware:
            clearLog(.hardware)
            detected = []
            usbDevices = []
        case .history: clearHistory()
        case .search: invalidateProjectSearch()
        }
    }

    /// Thread-safe sink for process output; keeps partial lines until their newline arrives.
    func makeSink(_ ch: LogChannel) -> @Sendable (VerilogIDECore.OutputStream, String) -> Void {
        let carry = Locked<[String: String]>([:])
        return { [weak self] stream, text in
            var lines: [String] = []
            carry.with { c in
                var parts = ((c[stream.rawValue] ?? "") + text).components(separatedBy: "\n")
                c[stream.rawValue] = parts.removeLast()
                lines = parts.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r")) }
            }
            guard !lines.isEmpty else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated { for l in lines { self?.log(ch, LogLine(l, stream == .stderr ? .error : .output)) } } }
        }
    }

    func recordHistory(_ stage: String, started: Date, success: Bool, summary: String, root explicitRoot: URL? = nil, owner: ProjectActivity? = nil) {
        let owner = owner ?? activity
        guard let root = explicitRoot ?? activeProjectRoot else { return }
        if !BuildHistory.append(BuildRecord(stage: stage, started: started, duration: Date().timeIntervalSince(started), success: success, summary: summary), to: root) {
            owner.log(.sim, LogLine("History was not saved. Check the project permissions and .fpga/history.json. Existing history was preserved.", .error))
        }
        owner.history = BuildHistory.simulationRecords(root)
    }

    func stopProcess() {
        guard isBusy else { return }
        cancelRequested = true
        indexingTask?.cancel()
        simulation.stop()
        fpgaHandle?.terminate()
        (runningActivity ?? activity).statusText = "Stopping…"
    }
}

// MARK: Simulation
extension AppState {
    func runSimulation(
        choice: String? = nil,
        dumpPolicy: DumpPolicy? = nil,
        designSource: DesignSourceCandidate? = nil,
        testbenchFile: URL? = nil
    ) {
        guard !isBusy else { return }
        guard let activeFile = activeTab?.url.standardizedFileURL else {
            showError("No active Verilog file", "Open a design source or testbench file, then run again.")
            return
        }
        let root = simulationProjectRoot(for: activeFile)
        guard ["v", "sv"].contains(activeFile.pathExtension.lowercased()) else {
            showError("Active file is not a Verilog source", "Select a .v or .sv file before running simulation.")
            return
        }

        let preferences = SimulationPreferences.load(for: root)
        let settings: SimulationOptions
        do { settings = try preferences.options() }
        catch { showError("Invalid simulation settings", error.localizedDescription); return }
        let autoSave = UserDefaults.standard.flag("autoSaveBeforeRun", true)
        let autoLaunch = UserDefaults.standard.flag("autoLaunchGTKWave", true)
        if activity.root?.resolvingSymlinksInPath().path != root.resolvingSymlinksInPath().path { refreshProject() }
        let owner = activity
        owner.waveformIsPrevious = owner.lastVCD != nil
        let unsaved = tabs.filter { $0.isDirty && DocumentSafety.contains(root, $0.url) }
        if autoSave {
            guard saveAll() else { owner.reportFailure("Simulation canceled — save failed"); return }
        }
        guard FileManager.default.fileExists(atPath: activeFile.path) else {
            owner.reportFailure("Simulation canceled — file missing")
            showError("Source file missing", "Use Save As to recover the active document before running.")
            return
        }

        simulation.beginPreparation()
        runningActivity = owner
        isBusy = true
        busyLabel = "Simulating"
        cancelRequested = false
        owner.statusText = "Preparing simulation…"
        owner.runSummary = nil
        owner.runSucceeded = nil
        owner.diagnosticHighlight = nil
        owner.diagnostics = []
        owner.logs[.sim] = []
        owner.operationID = UUID()
        if !autoSave && !unsaved.isEmpty {
            owner.log(.sim, LogLine("Running saved files. Unsaved edits in \(unsaved.map(\.title).joined(separator: ", ")) are excluded.", .info))
        }

        simulationTask = Task {
            defer {
                isBusy = false
                indexingTask = nil
                runningActivity = nil
                simulationTask = nil
                refreshTrees()
            }
            guard !cancelRequested else { owner.statusText = "Stopped."; return }
            let worker = Task.detached(priority: .userInitiated) { SourceIndex.build(root: root) }
            indexingTask = worker
            let index = await worker.value
            indexingTask = nil
            guard !cancelRequested else { owner.statusText = "Stopped."; return }

            // A continuation sheet can only resume the exact editor that
            // requested it. Automatic simulations may finish in the background.
            @MainActor func present(_ sheet: AppSheet) {
                guard activity === owner, activeTab?.url.standardizedFileURL == activeFile, self.sheet == nil else {
                    owner.statusText = "Run again to finish choosing a testbench"
                    owner.log(.sim, LogLine("Run needs a choice in \(activeFile.lastPathComponent). Return to that file and run again.", .info))
                    return
                }
                self.sheet = sheet
            }
            @MainActor func fail(_ title: String, _ message: String) {
                owner.reportFailure(title)
                owner.log(.sim, LogLine(message, .error))
                if activity === owner { showError(title, message) }
            }
            guard let parsed = index.files[activeFile] ?? index.files.first(where: {
                $0.key.resolvingSymlinksInPath().path == activeFile.resolvingSymlinksInPath().path
            })?.value else {
                fail("Active source could not be indexed", "The active file could not be read as part of this project.")
                return
            }

            let allTestbenches = TestbenchDetector.candidates(in: index)
            owner.log(.sim, LogLine("Indexed \(index.files.count) HDL files and \(allTestbenches.count) testbench candidate(s) in \(root.path)", .info))
            if allTestbenches.isEmpty && (settings.testbenchModule ?? "").isEmpty {
                owner.statusText = "No testbench detected"
                if activity === owner { bottomTab = .simulation; showBottomPanel = true }
                owner.log(.sim, LogLine("No testbench was detected in the indexed project. Open the enclosing project folder if your testbench lives elsewhere.", .error))
                present(.noTestbench)
                return
            }
            let activeTestbenches = allTestbenches.filter {
                $0.module.file.standardizedFileURL == parsed.url.standardizedFileURL
            }

            var selectedTB: VerilogModule
            var selectedDUT: VerilogModule?

            if let top = settings.testbenchModule, !top.isEmpty, choice == nil || choice == top {
                guard let matches = index.modules[top], matches.count == 1, let explicit = matches.first else {
                    owner.statusText = "Check simulation settings"
                    fail("Configured top is missing or ambiguous", "Choose a unique top module in Settings → Simulation.")
                    return
                }
                selectedTB = explicit
                selectedDUT = nil
            } else if !activeTestbenches.isEmpty {
                // The active file is a testbench: resolve its instantiated design modules.
                if let choice {
                    guard let candidate = activeTestbenches.first(where: {
                        $0.module.name == choice &&
                        (testbenchFile == nil || $0.module.file.standardizedFileURL == testbenchFile!.standardizedFileURL)
                    }) else {
                        owner.statusText = "Ready"
                        fail("Testbench not found in active file", "The selected testbench is not declared in \(activeFile.lastPathComponent).")
                        return
                    }
                    selectedTB = candidate.module
                } else if activeTestbenches.count == 1 {
                    selectedTB = activeTestbenches[0].module
                } else {
                    owner.statusText = "Ready"
                    present(.testbenchChooser(activeTestbenches))
                    return
                }

                let definitions = selectedTB.instantiated.flatMap { name in
                    (index.modules[name] ?? []).map { (name, $0) }
                }.filter { _, module in
                    !allTestbenches.contains(where: {
                        $0.module.name == module.name &&
                        $0.module.file.standardizedFileURL == module.file.standardizedFileURL
                    })
                }

                // A standalone testbench can run without a project DUT. Unknown
                // module references are reported by Icarus, not blocked by heuristics.
                if let designSource {
                    guard designSource.testbench.name == selectedTB.name,
                          designSource.testbench.file.standardizedFileURL == selectedTB.file.standardizedFileURL,
                          let match = definitions.first(where: {
                              $0.0 == designSource.module.name &&
                              $0.1.file.standardizedFileURL == designSource.module.file.standardizedFileURL
                          }) else {
                        owner.statusText = "Ready"
                        fail("Invalid design selection", "The selected source does not belong to the active testbench's instantiated modules.")
                        return
                    }
                    selectedDUT = match.1
                } else if definitions.count == 1 {
                    selectedDUT = definitions[0].1
                } else if let duplicates = Dictionary(grouping: definitions, by: { $0.0 })
                    .filter({ $0.value.count > 1 }).sorted(by: { $0.key < $1.key }).first {
                    let choices = duplicates.value.map {
                        DesignSourceCandidate(testbench: selectedTB, module: $0.1)
                    }
                    owner.statusText = "Ready"
                    present(.designSourceChooser(choices))
                    return
                } else {
                    selectedDUT = nil
                }
            } else {
                // The active file is a design source: find testbenches that instantiate it.
                let candidateIDs = Set(allTestbenches.map {
                    "\($0.module.file.standardizedFileURL.path)#\($0.module.name)"
                })
                let activeDesignModules = parsed.modules.filter {
                    !candidateIDs.contains("\($0.file.standardizedFileURL.path)#\($0.name)")
                }
                let designNames = Set(activeDesignModules.map(\.name))

                guard !designNames.isEmpty else {
                    owner.statusText = "Ready"
                    fail("No design module in active file", "The active file contains no design module suitable for testbench matching.")
                    return
                }

                let matching = allTestbenches.filter { candidate in
                    designNames.contains { index.instantiates($0, from: candidate.module) }
                }
                // If heuristic matching cannot link a DUT, let the user explicitly
                // select a discovered testbench instead of silently choosing one.
                let selectable = matching.isEmpty ? allTestbenches : matching

                let chosenCandidate: TestbenchCandidate
                if let choice {
                    guard let found = selectable.first(where: {
                        $0.module.name == choice &&
                        (testbenchFile == nil || $0.module.file.standardizedFileURL == testbenchFile!.standardizedFileURL)
                    }) else {
                        owner.statusText = "Ready"
                        fail("Testbench selection unavailable", "The selected testbench could not be resolved in the current project. Reopen the chooser.")
                        return
                    }
                    chosenCandidate = found
                } else if matching.count == 1 {
                    chosenCandidate = matching[0]
                } else if matching.count > 1 {
                    owner.statusText = "Ready"
                    present(.testbenchChooser(matching))
                    return
                } else {
                    owner.statusText = "Choose a testbench"
                    if activity === owner { bottomTab = .simulation; showBottomPanel = true }
                    owner.log(.sim, LogLine("No automatic match for \(activeFile.lastPathComponent). Choose a testbench explicitly; it may target another design.", .info))
                    present(.testbenchChooser(selectable))
                    return
                }
                selectedTB = chosenCandidate.module
                // The active design file is the authoritative definition for this run.
                selectedDUT = activeDesignModules.first(where: {
                    index.instantiates($0.name, from: selectedTB)
                })
            }

            var simulationIndex = index
            let exactSelections = [selectedTB] + (selectedDUT.map { [$0] } ?? [])
            for key in Array(simulationIndex.files.keys) {
                guard var file = simulationIndex.files[key] else { continue }
                file.modules.removeAll { module in
                    guard let selected = exactSelections.first(where: { $0.name == module.name }) else { return false }
                    return selected.file.standardizedFileURL != module.file.standardizedFileURL
                }
                simulationIndex.files[key] = file
            }
            simulationIndex.finalize()

            var opts = settings
            opts.testbenchModule = selectedTB.name
            if let dumpPolicy { opts.dumpPolicy = dumpPolicy }

            do {
                let task = Task.detached(priority: .userInitiated) { [simulation, simulationIndex, opts] in
                    try simulation.plan(index: simulationIndex, projectRoot: root, options: opts)
                }
                let plan = try await task.value
                guard !cancelRequested else { owner.statusText = "Stopped."; return }
                let retain = preferences.retainRecentBuilds == true ? preferences.buildLimit : nil
                await executeSimulation(plan, owner: owner, autoLaunch: autoLaunch, retain: retain)
            } catch let e as SimulationError {
                guard !cancelRequested else { owner.statusText = "Stopped."; return }
                owner.statusText = "Ready"
                switch e {
                case .noTestbench: present(.noTestbench)
                case .multipleTestbenches(let c): present(.testbenchChooser(c))
                case .waveformDumpMissing(let n):
                    let selectedDesign = selectedDUT.map { DesignSourceCandidate(testbench: selectedTB, module: $0) }
                    present(.dumpMissing(n, selectedTB.file, selectedDesign))
                default: fail("Cannot run simulation", e.localizedDescription)
                }
            } catch {
                fail("Cannot run simulation", error.localizedDescription)
            }
        }
    }

    func executeSimulation(_ plan: SimulationPlan, owner: ProjectActivity, autoLaunch: Bool, retain: Int?) async {
        let started = Date()
        let operationID = owner.operationID
        if activity === owner {
            bottomTab = .simulation
            showBottomPanel = true
        }
        owner.statusText = "Simulating \(plan.testbench.name)…"
        let outcome = await simulation.execute(plan) { [weak owner] line in
            DispatchQueue.main.async {
                guard let owner, owner.operationID == operationID else { return }
                owner.log(.sim, line)
            }
        }
        var seen = Set<String>()
        owner.diagnostics = outcome.diagnostics.filter { seen.insert($0.id).inserted }
        owner.runSummary = outcome.summary
        owner.runSucceeded = outcome.success
        recordHistory("Simulation", started: started, success: outcome.success,
                      summary: "\(plan.testbench.name): \(outcome.summary)", root: plan.projectRoot, owner: owner)
        if !outcome.success {
            if outcome.cancelled { owner.statusText = outcome.summary }
            else { owner.reportFailure(outcome.summary) }
            if activity === owner, UserDefaults.standard.flag("simulation.openProblems", true),
               outcome.diagnostics.contains(where: { $0.severity == .error }) { bottomTab = .problems }
            return
        }
        if let retain {
            do {
                let open = tabs.map(\.url)
                let preview = try SimulationCleanup.verifiedPreview(root: plan.projectRoot, protecting: open, keepingRecentBuilds: retain)
                let result = SimulationCleanup.execute(preview, protecting: open)
                if !result.removed.isEmpty || !result.skipped.isEmpty {
                    owner.log(.sim, LogLine("Build retention removed \(result.removed.count) items and skipped \(result.skipped.count).", .info))
                    for path in result.removed { owner.log(.sim, LogLine("Removed old build item: \(path)", .info)) }
                    for path in result.skipped { owner.log(.sim, LogLine("Preserved changed or inaccessible item: \(path)", .info)) }
                }
            } catch { owner.log(.sim, LogLine("Build retention skipped: \(error.localizedDescription)", .info)) }
        }
        if outcome.failureMarkers > 0 { owner.log(.sim, LogLine("Output contains \(outcome.failureMarkers) possible failure message(s). Review the log.", .info)) }
        if let info = outcome.vcd {
            owner.loadWaveform(info, fromRun: true)
            owner.statusText = "Simulation finished — waveform ready"
            // Record the viewer state on the run's project even if another
            // editor became active. Only the foreground project owns the panel.
            owner.viewerNotice = nil
            if waveform.viewerNeedsRefresh(for: info.url) {
                showViewerNotice(owner, message: Self.viewerRefreshHint)
                return
            }
            if waveform.viewerExitedAbnormally(for: info.url) {
                showViewerNotice(owner, message: "GTKWave quit unexpectedly. Inspect the current trace here or open GTKWave again when ready.")
                return
            }
            guard activity === owner, !cancelRequested else { return }
            if UserDefaults.standard.bool(forKey: "waveform.showAfterRun") {
                owner.previewSignals = true
                bottomTab = .signals
                showBottomPanel = true
            }
            if autoLaunch { openWaveform(vcdURL: info.url, automatic: true) }
        } else { owner.statusText = outcome.vcdProblem ?? "Simulation finished (no waveform requested)" }
    }

    private static let viewerRefreshHint = "GTKWave may still show the earlier view. Close that window, then open GTKWave again to see the latest trace or selection."

    private func showViewerNotice(_ owner: ProjectActivity, message: String) {
        owner.viewerNotice = message
        owner.log(.sim, LogLine(message, .info))
        guard owner === activity else { return }
        owner.previewSignals = true
        bottomTab = .signals
        showBottomPanel = true
    }

    /// Native cooperative activation, independent of the viewer's reload support.
    /// Prefer the exact managed process; a detached launcher can be resolved by
    /// the full VCD title if macOS makes window metadata available.
    @discardableResult
    private func activateWaveformViewer(_ url: URL) -> Bool {
        func isGTKWave(_ app: NSRunningApplication) -> Bool {
            let names = [app.localizedName, app.executableURL?.lastPathComponent, app.bundleURL?.deletingPathExtension().lastPathComponent]
                .compactMap { $0?.lowercased() }
            return !app.isTerminated && app.activationPolicy != .prohibited &&
                names.contains { $0 == "gtkwave" || $0 == "gtkwave-bin" }
        }
        let canonical = url.resolvingSymlinksInPath().standardizedFileURL.path
        var target: NSRunningApplication?
        if let pid = waveform.viewerProcessIdentifier(for: url),
           let app = NSRunningApplication(processIdentifier: pid), isGTKWave(app) {
            target = app
        }
        if target == nil {
            let titles = Set(["GTKWave - " + url.path, "GTKWave - " + canonical])
            let windows = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
            let owners = Set(windows.compactMap { window -> Int32? in
                guard let title = window[kCGWindowName as String] as? String,
                      titles.contains(title),
                      let pid = window[kCGWindowOwnerPID as String] as? NSNumber else { return nil }
                return pid.int32Value
            })
            if owners.count == 1, let pid = owners.first,
               let app = NSRunningApplication(processIdentifier: pid), isGTKWave(app) {
                target = app
            }
        }
        guard let app = target else { return false }
        if app.isHidden { _ = app.unhide() }
        // macOS 14+ requires cooperative activation rather than the deprecated
        // activateIgnoringOtherApps flag. This does not start another process.
        NSApp.yieldActivation(to: app)
        return app.activate(from: .current, options: [.activateAllWindows]) ||
            app.activate(options: []) || app.isActive
    }

    func openWaveform(vcdURL: URL? = nil, inspectOnly: Bool = false, chooseFile: Bool = false, automatic: Bool = false) {
        guard !isOpeningWaveform else { return }
        let owner = activity
        let operationID = owner.operationID
        isOpeningWaveform = true
        Task {
            defer { isOpeningWaveform = false }
            var url = chooseFile ? nil : (vcdURL ?? owner.lastVCD?.url)

            if url == nil {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.init(filenameExtension: "vcd")!]
                panel.directoryURL = activeSimulationProjectRoot?.appendingPathComponent("simulation")

                guard panel.runModal() == .OK else {
                    return
                }

                url = panel.url
            }

            guard let url else {
                return
            }

            do {
                let info: VCDInfo
                if automatic, let fresh = owner.lastVCD, fresh.url == url { info = fresh }
                else { info = try await Task.detached { try WaveformManager.inspect(url) }.value }
                guard owner.operationID == operationID, activity === owner else { return }
                if !automatic { owner.loadWaveform(info, fromRun: false) }
                if inspectOnly {
                    if waveform.viewerNeedsRefresh(for: info.url) {
                        showViewerNotice(owner, message: Self.viewerRefreshHint)
                    } else if waveform.viewerProcessIdentifier(for: info.url) == nil {
                        owner.viewerNotice = nil
                    }
                    owner.previewSignals = true
                    bottomTab = .signals
                    showBottomPanel = true
                    return
                }
                let byID = Dictionary(info.variables.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let chosen = owner.signalOrder.filter { owner.selectedSignals.contains($0) }.compactMap { byID[$0] }

                let activationRequested = !automatic && activateWaveformViewer(url)
                let result = try await waveform.launch(vcd: url, saveFile: nil,
                                                       selection: Array(chosen.prefix(400)),
                                                       endTime: info.endTime, timescale: info.timescale)
                guard operationID == owner.operationID else {
                    // A fast rerun can replace this file during GTKWave startup.
                    // Never hand focus back to a superseded launch.
                    if owner.lastVCD?.url == url, !owner.waveformIsPrevious,
                       waveform.viewerNeedsRefresh(for: url), owner.viewerNotice == nil {
                        showViewerNotice(owner, message: Self.viewerRefreshHint)
                    }
                    return
                }
                owner.viewerNotice = nil
                let message: String
                switch result {
                case .running:
                    message = "GTKWave process started for \(url.lastPathComponent)."
                case .handedOff:
                    message = "GTKWave launcher returned successfully for \(url.lastPathComponent)."
                case .alreadyOpen:
                    message = "Reused the current GTKWave window for \(url.lastPathComponent)."
                case .reusedNeedsManualReload:
                    message = "Retained the existing viewer for \(url.lastPathComponent)."
                    showViewerNotice(owner, message: Self.viewerRefreshHint)
                case .launchInProgress:
                    message = "GTKWave launch already in progress for \(url.lastPathComponent)."
                }
                let focusRequested: Bool
                switch result {
                case .running, .handedOff, .alreadyOpen, .reusedNeedsManualReload:
                    // A request may be accepted while GTKWave is unhiding
                    // without actually receiving focus. Retry only if the IDE
                    // still has focus, never after a switch to a third app.
                    if NSApp.isActive && activity === owner {
                        focusRequested = activateWaveformViewer(url) || activationRequested
                    } else {
                        focusRequested = activationRequested
                    }
                case .launchInProgress:
                    focusRequested = activationRequested
                }
                let focusMessage = focusRequested
                    ? "macOS activation requested for the GTKWave process."
                    : "The IDE could not confirm a focus request. GTKWave may already be visible."
                owner.log(.sim, LogLine("\(message) \(focusMessage) Prepared \(min(400, chosen.count)) ordered signals. Check GTKWave for the displayed traces.", .info))
            } catch {
                guard operationID == owner.operationID else { return }
                if inspectOnly {
                    if activity === owner { showError("Cannot read waveform", error.localizedDescription) }
                    return
                }
                if owner.lastVCD != nil {
                    showViewerNotice(owner, message: error.localizedDescription)
                    if automatic { return }
                }
                owner.log(.sim, LogLine(error.localizedDescription, .error))
                guard activity === owner else { return }
                if owner.lastVCD == nil { bottomTab = .simulation }
                showBottomPanel = true
                showError("Could not open GTKWave", error.localizedDescription + "\n\nThe simulation output is preserved. Open the VCD manually in GTKWave or check the configured tool path.")
            }
        }
    }


    func createTestbenchTemplate(for module: String) {
        guard let root = activeSimulationProjectRoot, !module.isEmpty else { return }
        let file = activeTab?.url
        Task {
            let index = await Task.detached { SourceIndex.build(root: root) }.value
            guard activeSimulationProjectRoot == root, activeTab?.url == file,
                  index.modules[module]?.count == 1, let m = index.module(named: module) else {
                showError("Cannot create testbench", "The active project changed or the module is missing or ambiguous.")
                return
            }
            do {
                let dir = try DocumentSafety.ensureSubdirectory("testbench", in: root)
                let ext = m.file.pathExtension.lowercased() == "sv" ? "sv" : "v"
                let url = dir.appendingPathComponent("\(module)_tb.\(ext)")
                let contents = TestbenchTemplate.generate(for: m)
                try Data(contents.utf8).write(to: url, options: .withoutOverwriting)
                refreshTrees(selecting: url)
                openFile(url)
            } catch { showError("Cannot create testbench", error.localizedDescription) }
        }
    }

    func designModules() async -> [VerilogModule] {
        guard let root = activeSimulationProjectRoot else { return [] }
        let index = await Task.detached { SourceIndex.build(root: root) }.value
        guard activeSimulationProjectRoot == root else { return [] }
        let tbs = Set(TestbenchDetector.candidates(in: index).map { $0.module.name })
        return index.allModuleNames.compactMap { index.module(named: $0) }.filter { !tbs.contains($0.name) }
    }
}

// Inactive legacy implementation, excluded from the RTL application.
#if VERILOGIDE_LEGACY_FPGA
extension AppState {
    func updateConfig(_ c: FPGAProjectConfig) {
        fpgaConfig = c
        if let r = activeProjectRoot { try? c.save(to: r) }
    }

    func reloadReports(root: URL, cfg: FPGAProjectConfig) {
        guard let backend = BackendRegistry.backend(id: cfg.backendID) else { return }
        let b = backend.collectReports(layout: BuildLayout(root: root, part: cfg.part))
        resources = b.resources; timing = b.timing; drcLines = b.drcLines
    }

    func runSteps(_ plan: BuildPlan, channel: LogChannel) async -> (ok: Bool, output: String) {
        let fm = FileManager.default
        for g in plan.generated {
            try? fm.createDirectory(at: g.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? g.contents.write(to: g.url, atomically: true, encoding: .utf8)
        }
        for n in plan.notes { log(channel, LogLine("ℹ︎ \(n)", .info)) }
        let collected = Locked("")
        for step in plan.steps {
            if cancelRequested { log(channel, LogLine("Cancelled.", .error)); return (false, collected.get) }
            log(channel, LogLine("▸ \(step.title)", .info)); log(channel, LogLine("$ " + step.display, .command))
            let h = ProcessHandle(); fpgaHandle = h
            let sink = makeSink(channel)
            let r = await ProcessRunner.run(executable: step.executable, arguments: step.arguments, cwd: step.cwd, timeout: step.timeout, handle: h) { s, t in
                collected.with { $0 += t }; sink(s, t)
            }
            if !r.succeeded {
                log(channel, LogLine(r.cancelled ? "Cancelled." : r.timedOut ? "\(step.title) timed out." : "\(step.title) failed (exit \(r.exitCode)).", .error))
                return (false, collected.get)
            }
            log(channel, LogLine("✓ \(step.title) (\(String(format: "%.1f", r.duration)) s)", .success))
        }
        return (true, collected.get)
    }

    func channel(for s: FPGAStage) -> LogChannel {
        switch s { case .synthesis: return .synthesis; case .implementation: return .implementation; case .bitstream: return .bitstream; case .program: return .hardware }
    }

    func runFPGA(_ stage: FPGAStage) {
        guard !isBusy else { return }
        guard let cfg = fpgaConfig, activeProjectRoot != nil else {
            alert = AppAlert(title: "No FPGA project", message: "Create an FPGA project (or open a folder containing .fpga/project.json) first.",
                             actions: [AlertAction(title: "New FPGA Project…") { self.sheet = .newFPGAProject }, AlertAction(title: "Cancel", role: .cancel)]); return
        }
        if stage == .program { sheet = .programConfirm; return }
        if cfg.backendID == "vivado-remote", !cfg.remote.approvedSourceSync {
            guard cfg.remote.isComplete else { sheet = .fpgaSettings; showError("Remote build host not configured", "Enter the host and remote directory first."); return }
            alert = AppAlert(title: "Upload project sources to \(cfg.remote.target)?",
                             message: "Your HDL sources and constraints will be copied (rsync over SSH) to \(cfg.remote.remoteDir) on that machine. Nothing is sent without your approval.",
                             actions: [AlertAction(title: "Approve & Continue") { var c = cfg; c.remote.approvedSourceSync = true; self.updateConfig(c); self.runFPGA(stage) },
                                       AlertAction(title: "Cancel", role: .cancel)]); return
        }
        isBusy = true; busyLabel = stage.title; cancelRequested = false
        Task { defer { isBusy = false }; await performFPGA(stage, cfg) }
    }

    private func performFPGA(_ stage: FPGAStage, _ cfg: FPGAProjectConfig) async {
        guard let root = activeProjectRoot else { return }
        let started = Date(); let ch = channel(for: stage)
        func finish(_ ok: Bool, _ msg: String) {
            statusText = msg; recordHistory(stage.title, started: started, success: ok, summary: msg)
            if !ok { ArtifactTracker.invalidate(from: stage, layout: BuildLayout(root: root, part: cfg.part)) }
        }
        bottomTab = stage == .synthesis ? .synthesis : stage == .implementation ? .implementation : .output; showBottomPanel = true
        clearLog(ch); statusText = "\(stage.title)…"
        diagnostics.removeAll { ["vivado", "constraints", "fpga-check", "verilator"].contains($0.source) }
        if UserDefaults.standard.flag("autoSaveBeforeRun", true) { saveAll() }

        guard let part = XilinxPart.parse(cfg.part) else { showError("Invalid part", "'\(cfg.part)' is not a Xilinx part number (example: xc7a35tcpg236-1)."); finish(false, "Invalid part"); return }
        guard let backend = BackendRegistry.backend(id: cfg.backendID) else { showError("Unknown backend", cfg.backendID); finish(false, "Unknown backend"); return }
        guard backend.supports(part: part) else { showError("Unsupported device", "\(backend.displayName) does not support \(part.raw)."); finish(false, "Unsupported device"); return }
        guard backend.capabilities(config: cfg).supports(stage) else { showError("Not supported", "\(backend.displayName) cannot run \(stage.title.lowercased())."); finish(false, "Unsupported stage"); return }

        let index = await Task.detached { SourceIndex.build(root: root) }.value
        guard let top = index.module(named: cfg.top), let deps = index.dependencies(of: cfg.top) else {
            showError("Top module not found", "Module '\(cfg.top)' is not defined in any source file."); finish(false, "Top module missing"); return
        }
        let layout = BuildLayout(root: root, part: cfg.part)
        try? layout.ensureDirectories()
        let constraintURLs = cfg.constraintFiles.map { root.appendingPathComponent($0) }.filter { FileManager.default.fileExists(atPath: $0.path) }
        for w in deps.warnings { log(ch, LogLine("⚠︎ \(w)", .info)) }

        if let reason = ArtifactTracker.blockingReason(for: stage, layout: layout, inputs: deps.files + constraintURLs) {
            log(ch, LogLine(reason, .error)); showError("Cannot run \(stage.title.lowercased())", reason); finish(false, reason); return
        }

        // Pre-flight checks
        if stage == .synthesis {
            guard let iv = locator.locate(.iverilog) else { showError("iverilog missing", "A syntax/hierarchy check needs Icarus Verilog."); finish(false, "iverilog missing"); return }
            let rels = deps.files.map { relativePath($0, to: root) }
            let args = ["-g2012", "-t", "null", "-s", cfg.top] + deps.includeDirs.flatMap { ["-I", relativePath($0, to: root)] } + rels
            log(ch, LogLine("$ " + displayCommand(iv, args), .command))
            let r = await ProcessRunner.run(executable: iv, arguments: args, cwd: root, timeout: 60)
            let d = DiagnosticParser.parseIcarus(r.stderr + "\n" + r.stdout, baseDir: root).map { var x = $0; x.source = "fpga-check"; return x }
            diagnostics += d
            if !r.succeeded { bottomTab = .problems; log(ch, LogLine("HDL hierarchy/syntax check failed — synthesis not started.", .error)); finish(false, "HDL check failed"); return }
            log(ch, LogLine("✓ HDL syntax and hierarchy check passed", .success))
            if let vl = locator.locate(.verilator) {
                let vr = await ProcessRunner.run(executable: vl, arguments: ["--lint-only", "-Wall", "--top-module", cfg.top] + rels, cwd: root, timeout: 60)
                let vd = DiagnosticParser.parseVerilator(vr.stderr, baseDir: root); diagnostics += vd
                if !vd.isEmpty { log(ch, LogLine("Verilator reported \(vd.count) lint message(s); see Problems.", .info)) }
            }
        } else {
            let xdcPath = constraintURLs.first ?? root.appendingPathComponent(cfg.constraintFiles.first ?? "constraints/pins.xdc")
            let d = ConstraintCheck.validate(config: cfg, topPorts: top.ports, db: pinDB, constraintsURL: xdcPath)
            diagnostics += d
            if backend.id == "yosys-nextpnr-xilinx" {
                for c in constraintURLs { for u in XDC.unsupportedLines(readTextFile(c) ?? "", allowed: ["set_property"]) {
                    diagnostics.append(Diagnostic(file: c.path, line: u.line, severity: .warning, message: "Not applied by nextpnr-xilinx: \(u.text)", source: "constraints")) } }
            }
            if d.contains(where: { $0.severity == .error }) {
                bottomTab = .problems; log(ch, LogLine("Constraint validation failed — \(stage.title.lowercased()) not started.", .error)); finish(false, "Invalid constraints"); return
            }
            if constraintURLs.isEmpty { log(ch, LogLine("⚠︎ No constraint file found; timing and pins are unconstrained.", .info)) }
        }

        let plan: BuildPlan
        do { plan = try backend.plan(stage, config: cfg, layout: layout, sources: deps.files, includeDirs: deps.includeDirs, locator: locator) }
        catch { showError("Cannot plan \(stage.title.lowercased())", error.localizedDescription); log(ch, LogLine(error.localizedDescription, .error)); finish(false, error.localizedDescription); return }

        ArtifactTracker.invalidate(from: stage, layout: layout)   // never leave stale outputs behind
        let (ok, output) = await runSteps(plan, channel: ch)
        diagnostics += DiagnosticParser.parseVivado(output, baseDir: root)
        reloadReports(root: root, cfg: cfg)
        if ok {
            if stage == .bitstream {
                let bit = layout.bitstreamURL(top: cfg.top)
                let problems = BitstreamValidator.validate(bit, notOlderThan: started.addingTimeInterval(-1))
                if !problems.isEmpty { problems.forEach { log(ch, LogLine($0, .error)) }; finish(false, "Bitstream validation failed"); return }
                log(ch, LogLine("Bitstream: \(bit.path)", .success))
            }
            ArtifactTracker.markSuccess(stage, layout: layout)
            if stage == .implementation { bottomTab = .timing }
            finish(true, "\(stage.title) finished")
        } else {
            if diagnostics.contains(where: { $0.severity == .error && $0.source == "vivado" }) { bottomTab = .problems }
            finish(false, cancelRequested ? "Cancelled" : "\(stage.title) failed")
        }
    }

    func cleanBuild() {
        guard let root = activeProjectRoot, let cfg = fpgaConfig else { return }
        let l = BuildLayout(root: root, part: cfg.part)
        ArtifactTracker.invalidate(from: .synthesis, layout: l)
        try? FileManager.default.removeItem(at: l.tclDir)
        resources = []; timing = nil; drcLines = []; statusText = "Build directory for \(cfg.part) cleaned"
    }
    func rebuild() {
        cleanBuild()
        Task {
            for s in [FPGAStage.synthesis, .implementation, .bitstream] {
                while isBusy { try? await Task.sleep(nanoseconds: 200_000_000) }
                runFPGA(s)
                try? await Task.sleep(nanoseconds: 300_000_000)
                while isBusy { try? await Task.sleep(nanoseconds: 200_000_000) }
                guard let root = activeProjectRoot, let cfg = fpgaConfig,
                      FileManager.default.fileExists(atPath: BuildLayout(root: root, part: cfg.part).stateDir.appendingPathComponent("\(s.rawValue).ok").path) else { return }
            }
        }
    }

    // MARK: Hardware / programming
    func detectHardware() {
        guard !isBusy else { return }
        bottomTab = .hardware; showBottomPanel = true
        Task {
            clearLog(.hardware); detected = []
            usbDevices = await HardwareManager.scanUSB()
            log(.hardware, LogLine("USB scan: \(usbDevices.count) device(s). A USB device alone does not prove an FPGA is reachable.", .info))
            guard let exe = locator.locate(.openFPGALoader) else {
                log(.hardware, LogLine("openFPGALoader is not installed (brew install openfpgaloader); JTAG detection is unavailable.", .error)); return
            }
            let cfg = fpgaConfig
            let args = HardwareManager.detectArguments(board: cfg?.board ?? "", cable: cfg?.cable ?? "")
            log(.hardware, LogLine("$ " + displayCommand(exe, args), .command))
            let r = await ProcessRunner.run(executable: exe, arguments: args, timeout: 30, onOutput: nil)
            (r.stdout + "\n" + r.stderr).split(whereSeparator: \.isNewline).forEach { log(.hardware, LogLine(String($0), .output)) }
            detected = HardwareManager.parseDetect(r.stdout + "\n" + r.stderr)
            log(.hardware, detected.isEmpty ? LogLine("No JTAG device was identified (no idcode reported).", .error)
                                            : LogLine("Identified \(detected.count) JTAG device(s).", .success))
        }
    }

    func program(flash: Bool) {
        guard !isBusy, let root = activeProjectRoot, let cfg = fpgaConfig, let part = XilinxPart.parse(cfg.part) else { return }
        isBusy = true; busyLabel = "Programming"; cancelRequested = false
        bottomTab = .hardware; showBottomPanel = true
        Task {
            defer { isBusy = false }
            let started = Date(); clearLog(.hardware)
            let layout = BuildLayout(root: root, part: cfg.part)
            @MainActor
            func fail(_ m: String) {
                log(.hardware, LogLine(m, .error))
                statusText = m
                recordHistory(
                    "Program",
                    started: started,
                    success: false,
                    summary: m
                )
            }
            if let reason = ArtifactTracker.blockingReason(for: .program, layout: layout, inputs: []) { fail(reason); return }
            let bit = layout.bitstreamURL(top: cfg.top)
            let problems = BitstreamValidator.validate(bit, notOlderThan: nil)
            if !problems.isEmpty { fail(problems.joined(separator: " ")); return }
            if cfg.programmerID == "vivado-hw" {
                guard let b = BackendRegistry.backend(id: cfg.backendID) else { fail("No backend"); return }
                if flash { fail("Flash programming is not offered through Vivado Hardware Manager here."); return }
                do {
                    let plan = try b.plan(.program, config: cfg, layout: layout, sources: [], includeDirs: [], locator: locator)
                    let (ok, _) = await runSteps(plan, channel: .hardware)
                    statusText = ok ? "Programmed \(part.raw)" : "Programming failed"; recordHistory("Program", started: started, success: ok, summary: statusText)
                } catch { fail(error.localizedDescription) }
                return
            }
            guard let exe = locator.locate(.openFPGALoader) else { fail("openFPGALoader is not installed."); return }
            let detectArgs = HardwareManager.detectArguments(board: cfg.board, cable: cfg.cable)
            log(.hardware, LogLine("$ " + displayCommand(exe, detectArgs), .command))
            let d = await ProcessRunner.run(executable: exe, arguments: detectArgs, timeout: 30)
            let devs = HardwareManager.parseDetect(d.stdout + "\n" + d.stderr)
            switch HardwareManager.verify(part: part, devices: devs) {
            case .mismatch(let m): fail("Target mismatch: \(m)"); return
            case .unknown(let m): if devs.isEmpty { fail(m + " Connect the board and check the cable/board selection."); return }; log(.hardware, LogLine("⚠︎ \(m)", .info))
            case .match(let m): log(.hardware, LogLine("✓ Device verified: \(m)", .success))
            }
            let args = HardwareManager.programArguments(board: cfg.board, cable: cfg.cable, bitstream: bit, flash: flash)
            log(.hardware, LogLine("$ " + displayCommand(exe, args), .command))
            let h = ProcessHandle(); fpgaHandle = h
            let r = await ProcessRunner.run(executable: exe, arguments: args, cwd: root, timeout: 300, handle: h, onOutput: makeSink(.hardware))
            let msg = r.succeeded ? "Programmed \(part.raw) (\(flash ? "flash" : "SRAM"))" : "Programming failed (exit \(r.exitCode))"
            log(.hardware, LogLine(msg, r.succeeded ? .success : .error)); statusText = msg
            recordHistory("Program", started: started, success: r.succeeded, summary: msg)
        }
    }

    // MARK: Pins & constraints
    func fetchPackagePins() {
        guard let root = activeProjectRoot, let cfg = fpgaConfig, let b = BackendRegistry.backend(id: cfg.backendID) as? VivadoBackend, !isBusy else {
            showError("Needs a Vivado backend", "Package pins are exported through Vivado (local or remote). Select a Vivado backend in FPGA settings."); return
        }
        if b.mode == .remote && !cfg.remote.approvedSourceSync { showError("Remote not approved", "Approve the remote host by running Synthesize once, or enable it in FPGA settings."); return }
        isBusy = true; busyLabel = "Exporting pins"; bottomTab = .output; showBottomPanel = true; cancelRequested = false
        Task {
            defer { isBusy = false }
            let layout = BuildLayout(root: root, part: cfg.part); try? layout.ensureDirectories()
            do {
                let (plan, _) = try b.planPinExport(config: cfg, layout: layout, locator: locator)
                let (ok, _) = await runSteps(plan, channel: .output)
                pinDB = PinDatabase.load(root: root, part: cfg.part)
                statusText = ok && pinDB != nil ? "Loaded \(pinDB!.pins.count) package pins" : "Pin export failed"
            } catch { showError("Pin export failed", error.localizedDescription) }
        }
    }

    func importBoardXDC() {
        guard let cfg = fpgaConfig else { return }
        let p = NSOpenPanel(); p.message = "Choose the board vendor's official XDC file"
        guard p.runModal() == .OK, let url = p.url, let text = readTextFile(url) else { return }
        let a = XDC.parseAssignments(text, includeCommented: true)
        guard !a.isEmpty else { showError("No pin assignments found", "That file contains no PACKAGE_PIN assignments."); return }
        var db = PinDatabase.fromBoardAssignments(a, part: cfg.part, fileName: url.lastPathComponent)
        if let existing = pinDB, case .vivadoExport = existing.source { db = existing }
        pinDB = db
        var c = cfg
        for x in a where !c.pinAssignments.contains(where: { $0.port == x.port }) { c.pinAssignments.append(x) }
        updateConfig(c)
        statusText = "Imported \(a.count) board pin definitions — review before use"
    }

    func exportXDC() {
        guard let root = activeProjectRoot, let cfg = fpgaConfig else { return }
        let rel = cfg.constraintFiles.first ?? "constraints/pins.xdc"
        let url = root.appendingPathComponent(rel)
        func write() {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try XDC.render(part: cfg.part, assignments: cfg.pinAssignments, clocks: cfg.clocks).write(to: url, atomically: true, encoding: .utf8)
                refreshTrees(); statusText = "Wrote \(rel)"
            } catch { showError("Could not write constraints", error.localizedDescription) }
        }
        if let existing = readTextFile(url), !existing.hasPrefix(XDC.generatedHeader), !existing.hasPrefix("## Pin assignments are generated"), !existing.isEmpty {
            alert = AppAlert(title: "Overwrite \(url.lastPathComponent)?", message: "This file was not generated by Verilog IDE and may contain hand-written constraints.",
                             actions: [AlertAction(title: "Overwrite", role: .destructive) { write() }, AlertAction(title: "Cancel", role: .cancel)])
        } else { write() }
    }

}
#endif

extension AppState {
    func installTool(_ tool: Tool) {
        guard let f = tool.brewFormula, let brew = locator.locate(.brew) else { return }
        alert = AppAlert(title: "Install \(tool.displayName) with Homebrew?", message: "This runs `brew install \(f)`. Homebrew verifies package checksums.",
                         actions: [AlertAction(title: "Install") {
                            self.bottomTab = .output; self.showBottomPanel = true
                            Task { let r = await ProcessRunner.run(executable: brew, arguments: ["install", f], timeout: 1800, onOutput: self.makeSink(.output)); self.log(.output, LogLine(r.succeeded ? "Installed \(f)" : "brew install failed", r.succeeded ? .success : .error)); self.refreshTools() }
                         }, AlertAction(title: "Cancel", role: .cancel)])
    }
}
