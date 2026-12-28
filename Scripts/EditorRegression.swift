import AppKit
import SwiftUI
import SwiftTerm
import VerilogIDECore

// CI displays can be smaller than the requested content. Let the test
// window extend offscreen without AppKit fitting it to the visible desktop.
// The production view still performs its own layout at each requested size.
private final class CaptureWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

extension TerminalRegression {
    /// Mount the production wrapper so a regression in makeNSView is visible.
    static func editorQuotes() throws {
        let original = "// Preserve “quoted” text and ’\n"
        var document = original
        let editor = CodeEditor(
            text: Binding(get: { document }, set: { document = $0 }),
            fontSize: .constant(14), findPresented: .constant(false),
            findQuery: .constant(""), replacement: .constant(""),
            nextRevision: .constant(0), previousRevision: .constant(0),
            replaceRevision: .constant(0), replaceAllRevision: .constant(0),
            jumpRequest: nil, font: .monospacedSystemFont(ofSize: 14, weight: .regular)
        )
        let host = NSHostingView(rootView: editor)
        let window = NSWindow(contentRect: NSRect(x: 50, y: 50, width: 780, height: 340),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }

        func sourceView(_ view: NSView) -> NSTextView? {
            if let tv = view as? NSTextView, tv.isEditable { return tv }
            for child in view.subviews {
                if let tv = sourceView(child) { return tv }
            }
            return nil
        }
        try wait("production editor mounted") { sourceView(host) != nil }
        guard let tv = sourceView(host), window.makeFirstResponder(tv) else {
            throw Failure(check: "focus source editor")
        }
        guard let dark = NSAppearance(named: .darkAqua),
              let light = NSAppearance(named: .aqua) else { throw Failure(check: "editor appearances") }
        func rgb(_ color: NSColor, under appearance: NSAppearance) -> [Int] {
            var components: [Int] = []
            appearance.performAsCurrentDrawingAppearance {
                if let c = color.usingColorSpace(.sRGB) {
                    components = [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
                }
            }
            return components
        }
        try check("dark editor canvas", rgb(tv.backgroundColor, under: dark) == [23, 27, 35])
        let nativeLight = rgb(.textBackgroundColor, under: light)
        try check("light editor uses system background", !nativeLight.isEmpty &&
                  rgb(tv.backgroundColor, under: light) == nativeLight)
        func luminance(_ color: NSColor, _ appearance: NSAppearance) -> Double {
            let channels = rgb(color, under: appearance).map { Double($0) / 255 }
            return zip(channels, [0.2126, 0.7152, 0.0722]).reduce(0) { result, component in
                let (v, weight) = component
                return result + weight * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4))
            }
        }
        for appearance in [light, dark] {
            let canvas = luminance(tv.backgroundColor, appearance)
            let colors = [WorkspaceInk.keyword, WorkspaceInk.identifier, WorkspaceInk.typeName,
                          WorkspaceInk.literal, WorkspaceInk.comment, WorkspaceInk.symbol,
                          WorkspaceInk.directive, WorkspaceInk.number]
            try check("syntax contrast at least 4.5:1 in \(appearance.name.rawValue)", colors.allSatisfy {
                let value = luminance($0, appearance)
                return (max(value, canvas) + 0.05) / (min(value, canvas) + 0.05) >= 4.5
            })
        }
        let tokens = VerilogSyntax.tokens(in: "module mux; endmodule")
        try check("dark HDL keyword", tokens.first.map { rgb($0.color, under: dark) } == [210, 155, 230])
        let sv = "MODULE assign data = '1; // comment\rwire [7:0] MASK = 'hFF;"
        let colored = VerilogSyntax.tokens(in: sv).map { (sv as NSString).substring(with: $0.range) }
        try check("HDL syntax is case sensitive and supports unsized values",
                  !colored.contains("MODULE") && ["assign", "'1", "wire", "'hFF"].allSatisfy(colored.contains))
        try check("panel order", BottomTab.workspaceTabs.map { $0.title } ==
                  ["Terminal", "Problems", "Simulation", "Signals"])
        try check("no smart quotes on focus", !tv.isAutomaticQuoteSubstitutionEnabled)
        try check("no substitutions in source", !tv.isAutomaticDashSubstitutionEnabled &&
                  !tv.isAutomaticTextReplacementEnabled && !tv.isAutomaticSpellingCorrectionEnabled &&
                  !tv.smartInsertDeleteEnabled)
        try check("preserve existing Unicode", tv.string == original)
        tv.setSelectedRange(NSRange(location: (original as NSString).length, length: 0))
        let input = #"$display("ok"); a = 8'hFF; b = 1'b0; c = '1;"#
        for ch in input {
            if ch == "'" || ch == "\"" {
                guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
                    modifierFlags: ch == "\"" ? .shift : [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: String(ch),
                    charactersIgnoringModifiers: String(ch), isARepeat: false, keyCode: 39)
                else { throw Failure(check: "construct quote event") }
                tv.keyDown(with: event)
            } else {
                tv.insertText(String(ch), replacementRange: tv.selectedRange())
            }
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        try check("ASCII quotes in editor and document", tv.string == original + input &&
                  document == original + input)
        let replacement = "// “keep” ’"
        tv.insertText(replacement, replacementRange: NSRange(location: 0, length: 2))
        try check("multi-character insertion unchanged", document == replacement + String(original.dropFirst(2)) + input)
        var configured = editor
        configured.showLineNumbers = false
        configured.indentation = .init(width: 2, usesTabs: true, completeBlocks: false)
        configured.wrapsLines = false
        configured.closeBrackets = false
        let newEditor = CodeEditor(text: configured.$text, fontSize: .constant(17), findPresented: .constant(false),
            findQuery: .constant(""), replacement: .constant(""), nextRevision: .constant(0), previousRevision: .constant(0),
            replaceRevision: .constant(0), replaceAllRevision: .constant(0), jumpRequest: nil, wrapsLines: false,
            indentation: configured.indentation, closeBrackets: false, showLineNumbers: false,
            font: NSFont(name: "Menlo", size: 17) ?? .monospacedSystemFont(ofSize: 17, weight: .regular))
        host.rootView = newEditor
        try wait("live editor settings keep native view, document, wrapping and gutter") {
            tv.font == newEditor.font && tv.textContainer?.widthTracksTextView == false
                && sourceView(host) === tv && tv.string.utf8.elementsEqual(document.utf8)
                && tv.enclosingScrollView?.superview?.subviews.compactMap { $0 as? EditorLineGutter }.first?.isHidden == true
        }
        tv.setSelectedRange(NSRange(location: document.utf16.count, length: 0))
        tv.insertText("\ninitial begin", replacementRange: tv.selectedRange())
        tv.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        try check("newlines honor tab indentation with block completion off", document.hasSuffix("initial begin\n\t"))
        host.rootView = editor
        try wait("restoring gutter and font preserves the editor") {
            tv.font == editor.font && tv.textContainer?.widthTracksTextView == true && sourceView(host) === tv
                && tv.enclosingScrollView?.superview?.subviews.compactMap { $0 as? EditorLineGutter }.first?.isHidden == false
        }
    }
}

extension TerminalRegression {
    static func workspaceStatus(_ app: AppState, scratch: URL) throws {
        func state(running: Bool = false, opening: Bool = false, errors: Int = 0) -> WorkspaceStatus {
            WorkspaceStatus(running: running, opening: opening, errors: errors,
                            failed: app.statusFailed, message: app.statusText)
        }
        let original = app.statusText
        defer { app.statusText = original }
        app.statusText = "Ready"
        try check("idle status", state() == .ready)
        try check("diagnostics override Ready", state(errors: 1) == .error)
        try check("run and viewer progress", state(running: true, errors: 1) == .busy && state(opening: true) == .busy)
        app.reportFailure("Tool unavailable")
        try check("failure without diagnostics", state() == .error)
        app.statusText = "Saved"
        try check("new message clears failure", state() == .message)
        let a = scratch.appendingPathComponent("one/demo")
        let b = scratch.appendingPathComponent("two/demo")
        try check("recent project ambiguity", recentProjectLabel(a, among: [a]) == "demo" &&
                  recentProjectLabel(a, among: [a, b]) != recentProjectLabel(b, among: [a, b]))
        let project = scratch.appendingPathComponent("legacy-review", isDirectory: true)
        let output = project.appendingPathComponent("simulation", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for file in ["alu_4.vcd", "wave-20261225-212825-d9e7.vcd"] {
            try Data("$version Icarus Verilog $end\n".utf8).write(to: output.appendingPathComponent(file))
        }
        let preview = try SimulationCleanup.preview(root: project, waveformDirectory: output)
        let choices = AppState.cleanupChoices(preview)
        try check("legacy files start unchecked", choices.count == 2 && choices.allSatisfy { $0.state == .off })
        choices[0].performClick(nil)
        try check("independent legacy choices", choices[0].state == .on && choices[1].state == .off)
        let session = PTYSession(cwd: scratch)
        let native: NSColor? = session.view.nativeBackgroundColor
        let background = native?.usingColorSpace(.sRGB)
        try check("terminal near-black canvas", background.map {
            abs($0.redComponent - 0.078) < 0.005 && abs($0.greenComponent - 0.098) < 0.005 &&
            abs($0.blueComponent - 0.118) < 0.005
        } == true)
    }

    /// Render only the sample workspace view. No desktop capture or screen permission.
    static func captureSample(_ app: AppState, scratch: URL) throws {
        let fm = FileManager.default
        let repo = scratch.appendingPathComponent("fixtures", isDirectory: true)
        let sample = repo.appendingPathComponent("Samples/mux2_demo")
        let root = scratch.appendingPathComponent("mux2_demo", isDirectory: true)
        let paths = ["src/mux/mux2.v", "testbench/mux2_tb.v"]
        for path in paths {
            let file = root.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: sample.appendingPathComponent(path), to: file)
        }
        app.roots = [root]
        app.expandedDirectories = Set(["", "src", "src/mux", "testbench"].map {
            root.appendingPathComponent($0, isDirectory: true).standardizedFileURL
        })
        app.refreshTrees()
        for path in paths { app.openFile(root.appendingPathComponent(path)) }
        guard app.tabs.count == 2, app.alert == nil else { throw Failure(check: "sample tabs") }
        app.selection = app.activeTab?.url
        let view = NSHostingView(rootView: ContentView().environmentObject(app))
        view.sizingOptions = []
        let window = CaptureWindow(contentRect: NSRect(x: 0, y: 0, width: 1140, height: 680),
                                   styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        let directory = repo.appendingPathComponent("build", isDirectory: true)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        func verifyBitmap(_ image: NSBitmapImageRep, size: NSSize) throws {
            let pixels = window.convertToBacking(NSRect(origin: .zero, size: size)).size
            guard image.pixelsWide == Int(pixels.width), image.pixelsHigh == Int(pixels.height) else {
                throw Failure(check: "expected \(pixels) pixels, got \(image.pixelsWide) × \(image.pixelsHigh)")
            }
        }
        func capture(_ name: String, width: Int, height: Int, appearance: NSAppearance.Name) throws {
            window.appearance = NSAppearance(named: appearance)
            let size = NSSize(width: CGFloat(width), height: CGFloat(height))
            window.setContentSize(size)
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            print("Requested \(size), got \(view.bounds.size) at \(window.backingScaleFactor)x")
            try check("workspace \(name) content size", view.bounds.size == size)
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
                throw Failure(check: "allocate workspace snapshot")
            }
            try verifyBitmap(rep, size: size)
            view.cacheDisplay(in: view.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else {
                throw Failure(check: "encode workspace snapshot")
            }
            print("Captured \(name) at \(rep.pixelsWide)×\(rep.pixelsHigh) pixels")
            try png.write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
        }
        try capture("sample-workspace", width: 1140, height: 680, appearance: .darkAqua)
        app.bottomTab = .problems
        app.showBottomPanel = true
        for (mode, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", NSAppearance.Name.aqua)] {
            for (width, height) in [(1280, 820), (960, 600)] {
                try capture("sample-workspace-\(mode)-\(width)x\(height)", width: width,
                            height: height, appearance: appearance)
            }
        }
        app.runSimulation()
        try wait("sample waveform produced for inspection") { !app.isBusy && app.lastVCD != nil }
        try check("sample has 4 testbench selections plus DUT hierarchy", app.selectedSignals.count == 4 &&
                  app.activity.signalVariables.count > 4)
        app.bottomTab = .signals
        app.activity.previewSignals = true
        try capture("sample-trace", width: 1280, height: 820, appearance: .darkAqua)
        app.activity.previewSignals = false
        try capture("sample-signals", width: 960, height: 600, appearance: .aqua)
        app.bottomTab = .simulation
        try capture("sample-simulation", width: 960, height: 600, appearance: .darkAqua)
        for page in SettingsPage.allCases {
            let settings = NSHostingView(rootView: SettingsView(initialPage: page).environmentObject(app))
            settings.sizingOptions = []
            window.contentView = settings
            window.appearance = NSAppearance(named: page == .general || page == .simulation ? .aqua : .darkAqua)
            window.setContentSize(NSSize(width: 650, height: 540))
            RunLoop.main.run(until: Date().addingTimeInterval(0.45))
            if page == .tools { try wait("tool inventory completes", timeout: 40) { !app.refreshingTools && app.toolInfos.count == 4 } }
            settings.layoutSubtreeIfNeeded()
            settings.displayIfNeeded()
            guard let rep = settings.bitmapImageRepForCachingDisplay(in: settings.bounds) else { throw Failure(check: "settings snapshot") }
            try verifyBitmap(rep, size: NSSize(width: 650, height: 540))
            settings.cacheDisplay(in: settings.bounds, to: rep)
            guard let result = rep.representation(using: .png, properties: [:]) else { throw Failure(check: "settings PNG") }
            try result.write(to: directory.appendingPathComponent("settings-\(page.rawValue).png"), options: .atomic)
            try check("\(page.rawValue) settings at 650 × 540", settings.bounds.size == NSSize(width: 650, height: 540))
        }
    }
}
