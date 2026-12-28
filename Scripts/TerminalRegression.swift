import AppKit
import SwiftUI
import SwiftTerm

@main
@MainActor
struct TerminalRegression {
    struct Failure: Error { let check: String }

    static func check(_ name: String, _ condition: Bool) throws {
        guard condition else { throw Failure(check: name) }
        print("PASS  \(name)")
    }

    static func wait(_ name: String, timeout: TimeInterval = 8, until condition: () -> Bool) throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            // Drive AppKit activation and key-window events as well as GCD.
            while let event = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) {
                NSApp.sendEvent(event)
            }
            NSApp.updateWindows()
            RunLoop.main.run(until: Date().addingTimeInterval(0.035))
        }
        try check(name, condition())
    }

    static func activateHost(_ window: NSWindow) throws {
        window.makeKeyAndOrderFront(nil)
        if !NSApp.isActive {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            configuration.createsNewApplicationInstance = false
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
                if let error { print("Host activation failed: \(error.localizedDescription)") }
            }
        }
        try wait("foreground verification window") { window.isKeyWindow && NSApp.isActive }
    }

    static func cleanupAvailability(_ app: AppState, root: URL) throws {
        let roots = app.roots
        let busy = app.isBusy
        let opening = app.isOpeningWaveform
        defer {
            app.roots = roots
            app.isBusy = busy
            app.isOpeningWaveform = opening
        }
        for hasProject in [false, true] {
            app.roots = hasProject ? [root] : []
            for running in [false, true] {
                app.isBusy = running
                for launching in [false, true] {
                    app.isOpeningWaveform = launching
                    let expected = hasProject && !running && !launching
                    try check("Clean project=\(hasProject) busy=\(running) opening=\(launching)",
                              app.canCleanSimulationFiles == expected)
                }
            }
        }
    }

    static func main() {
        guard CommandLine.arguments.count > 1 else { exit(2) }
        // The probe is a standalone executable. Bound waits even if AppKit
        // blocks the main thread before a modal action or assertion returns.
        setbuf(stdout, nil)
        // Preserve the main thread's call stack if a hosted editor check
        // blocks before its run-loop timers can report an assertion.
        if ProcessInfo.processInfo.environment["CI"] == "true",
           CommandLine.arguments.contains("--editor-only") {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 90) {
                let sample = Process()
                let output = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("probe.sample")
                sample.executableURL = URL(fileURLWithPath: "/usr/bin/sample")
                sample.arguments = [String(getpid()), "1", "-file", output.path]
                do {
                    try sample.run()
                    sample.waitUntilExit()
                    let stack = try String(contentsOf: output, encoding: .utf8)
                    print(stack.split(separator: "\n").drop(while: { !$0.contains("Call graph:") })
                        .prefix(55).joined(separator: "\n"))
                } catch { print("Host stack unavailable:", error) }
            }
        }
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 180) {
            FileHandle.standardError.write(Data("FAIL  native regression exceeded 180 seconds\n".utf8))
            _exit(124)
        }
        print("Launching native regression host")
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.regular)
        NSApp.finishLaunching()
        UserDefaults.standard.setVolatileDomain(["workspaces": [String](), "recentProjects": [String](),
                                                 "autoLaunchGTKWave": false, "autoSaveBeforeRun": true],
                                                forName: UserDefaults.argumentDomain)
        let app = AppState(recoveryDirectory: URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Recovery"))
        let manager = app.terminals
        do {
            let root = URL(fileURLWithPath: CommandLine.arguments[1])
            if CommandLine.arguments.contains("--workspace-only") {
                try workspace()
                print("VerilogIDE regression complete")
                return
            }
            try cleanupAvailability(app, root: root)
            try editorQuotes()
            try workspaceStatus(app, scratch: root)
            if !CommandLine.arguments.contains("--editor-only") {
                try exercise(manager, root: root)
                try emulator(root)
                try panes(app, root: root)
                try workspace()
            }
            try projectSwitching(scratch: root)
            try settingsBehavior(scratch: root)
            // NSAlert can wait for application activation if the editor has
            // already closed its window on a hosted Mac. Give the dialogs a
            // real foreground window, as they have in the production app.
            let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 120),
                                styleMask: .titled, backing: .buffered, defer: false)
            host.title = "VerilogIDE dialog verification"
            host.isReleasedWhenClosed = false
            host.center()
            print("Activating host for native dialogs")
            try activateHost(host)
            do {
                defer { host.close() }
                try legacySelection(scratch: root)
                try documentLifecycle(scratch: root)
            }
            if CommandLine.arguments.contains("--editor-only") {
                try exerciseProjects(scratch: root)
                if ProcessInfo.processInfo.environment["CAPTURE_SAMPLE"] == "1" {
                    try captureSample(app, scratch: root)
                }
            }
            print("VerilogIDE regression complete")
        } catch {
            print("FAIL  \(error)")
            for group in manager.groups {
                for session in group.sessions {
                    print(session.lastError ?? "No PTY error", session.plainText.suffix(500))
                }
            }
            manager.closeAll()
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            exit(1)
        }
    }

    static func exercise(_ manager: TerminalManager, root: URL) throws {
        manager.newTerminal(cwd: root)
        let a = manager.groups[0].sessions[0]
        a.startIfNeeded()
        func send(_ command: String) { a.view.send(txt: command + "\r") }
        func seen(_ text: String) -> Bool { a.plainText.contains(text) }
        let term = a.view.getTerminal()
        send("PS1='PROBE%# '; [[ -o login && -o interactive ]] && printf 'LOGIN_%s\\n' \"$ZSH_VERSION\"")
        try wait("interactive login zsh") { seen("LOGIN_5.") }
        send("printf 'HERE_%s\\n' \"${PWD##*/}\"")
        try wait("cwd") { seen("HERE_" + root.lastPathComponent) }
        send("git --version | awk '{print \"GIT_\" $3}'")
        try wait("git pipeline") { seen("GIT_2.") }
        send("python3 -q -I")
        try wait("Python REPL") { seen(">>>") }
        send("print(317 * 401)")
        try wait("Python evaluation") { seen("127117") }
        func promptCount() -> Int { a.plainText.components(separatedBy: "PROBE% ").count }
        func returnToShell(_ bytes: [UInt8]) throws {
            let previous = promptCount()
            a.view.send(bytes)
            try wait("prompt restored") { promptCount() > previous }
        }
        try returnToShell([4])
        send("printf 'BACK_%s\\n' yes")
        try wait("Ctrl-D returns to shell") { seen("BACK_yes") }
        send("sleep 30")
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        try returnToShell([3])
        send("printf 'INT_%s\\n' $?")
        try wait("Ctrl-C interrupts foreground job") { seen("INT_130") }

        send("vim -Nu NONE -i NONE -n fixture.v")
        try wait("Vim alternate screen") { term.isCurrentBufferAlternate && seen("fixture.v") }
        a.view.frame.size = NSSize(width: 620, height: 368)
        a.view.send(txt: "iMODULE_TEST\u{1b}")
        try wait("Vim input after resize") { seen("MODULE_TEST") }
        a.view.send(txt: ":q!\r")
        try wait("Vim restores normal screen") { !term.isCurrentBufferAlternate && seen("BACK_yes") }
        send("nano")
        try wait("nano or system pico") { seen("Exit") && (seen("Help") || seen("Help Text")) }
        try returnToShell([24])
        send("printf 'NANO_%s\\n' done")
        try wait("exit nano") { seen("NANO_done") }
        send("top -s 1 -n 3")
        try wait("top interactive") { seen("Processes:") && seen("CPU usage") }
        try returnToShell([113])
        send("printf 'TOP_%s\\n' done")
        try wait("exit top") { seen("TOP_done") }

        send("trap 'stty size' WINCH")
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        a.view.frame.size = NSSize(width: 750, height: 400)
        try wait("SIGWINCH and PTY geometry") { seen("\(term.rows) \(term.cols)") }
        send("trap - WINCH")
        send("printf '\\347'; sleep .1; printf '\\225\\214e\\314\\201\\n'")
        try wait("split UTF-8, wide and combining") { seen("界") && seen("e\u{301}") }
        send("python3 -c 'import os,tty,termios; t=termios.tcgetattr(0); tty.setraw(0); print(\"PACK\"+\"ET\",flush=True); data=open(0,\"rb\",closefd=False).read(131072); termios.tcsetattr(0,0,t); print(\"ORDER\",data==b\"a\"*65536+b\"b\"*65536)'")
        try wait("raw input ready") { seen("PACKET") }
        a.view.send(txt: String(repeating: "a", count: 65536))
        a.view.send(txt: String(repeating: "b", count: 65536))
        try wait("128 KiB ordered writes") { seen("ORDER True") }
        send("python3 -c 'import os,tty,termios; t=termios.tcgetattr(0); tty.setraw(0); print(\"\\033[?2004hPASTE\"+\"READY\",flush=True); data=open(0,\"rb\",closefd=False).read(15); termios.tcsetattr(0,0,t); print(\"PASTED\",data==b\"\\033[200~abc\\033[201~\")'")
        try wait("bracketed paste mode") { term.bracketedPasteMode && seen("PASTEREADY") }
        a.paste("abc")
        try wait("bracketed paste delimiters") { seen("PASTED True") }
        send("awk 'BEGIN {for(i=1;i<=15000;i++) print \"ROW_\" i}'")
        try wait("15k lines", timeout: 20) { seen("ROW_15000") }
        try check("bounded scrollback", !seen("ROW_100\n") && seen("ROW_14500"))
        a.view.scroll(toPosition: 0.25)
        let top = term.getTopVisibleRow()
        a.receive(Array("another line\r\n".utf8))
        try check("preserve scrolled viewport", abs(term.getTopVisibleRow() - top) <= 1)
        a.view.scroll(toPosition: 1)
        send("exit 7")
        try wait("shell reaped and exit decoded") { a.exited && a.lastError == "Shell exited with status 7." }
        manager.closeAll()
    }

    static func emulator(_ root: URL) throws {
        let session = PTYSession(cwd: root)
        let view = session.view
        let term = view.getTerminal()
        view.feed(text: "\u{1b}[31mR\u{1b}[38;5;202mA\u{1b}[38;2;1;2;3mB\u{1b}[0m")
        try check("ANSI 16", term.getCharData(col: 0, row: 0)?.attribute.fg == .ansi256(code: 1))
        try check("ANSI 256", term.getCharData(col: 1, row: 0)?.attribute.fg == .ansi256(code: 202))
        try check("truecolor", term.getCharData(col: 2, row: 0)?.attribute.fg == .trueColor(red: 1, green: 2, blue: 3))
        view.feed(text: "\u{1b}[2;3HX\u{1b}[2;4r\u{1b}[4;1H\r\n")
        try check("cursor and scroll region", term.getCharacter(col: 0, row: 0) == "R" && term.buffer.scrollTop == 1 && term.buffer.scrollBottom == 3 && term.getCharacter(col: 2, row: 1) != "X")
        view.feed(text: "\u{1b}[r\u{1b}[2J\u{1b}[H")
        for byte in "界e\u{301}".utf8 { session.receive([byte]) }
        try check("wide cells and bytewise graphemes", term.getCursorLocation().x == 3 && session.plainText.contains("界e\u{301}"))
        view.selectAll()
        try check("native selection", view.getSelection()?.contains("界e\u{301}") == true)
        session.clear()
        try check("clear", !session.plainText.contains("界"))
        session.applyFont(name: "Menlo", size: 17)
        try check("terminal font", view.font.pointSize == 17 && view.font.fontName.contains("Menlo"))
        let bad = PTYSession(cwd: root, shell: root.appendingPathComponent("missing").path)
        bad.startIfNeeded()
        try check("shell failure", bad.exited && !bad.hasChild && bad.lastError?.contains("missing") == true)
        let gone = PTYSession(cwd: root.appendingPathComponent("gone"))
        gone.startIfNeeded()
        try check("cwd failure", gone.exited && !gone.hasChild && gone.lastError?.contains("gone") == true)
    }

    struct Host: View {
        @ObservedObject var manager: TerminalManager
        var body: some View {
            if let group = manager.current {
                TerminalPanes(manager: manager, group: group)
            }
        }
    }

    static func panes(_ app: AppState, root: URL) throws {
        let manager = app.terminals
        let second = root.appendingPathComponent("second")
        manager.newTerminal(cwd: root)
        let first = manager.groups[0].sessions[0]
        manager.split(cwd: second)
        let other = manager.groups[0].sessions[1]
        let window = NSWindow(contentRect: NSRect(x: 40, y: 60, width: 800, height: 380),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.title = "VerilogIDE terminal verification"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Host(manager: manager))
        // This temporary foreground window has live shells. Keep incidental
        // desktop typing out of the test PTYs. Assertions send input directly
        // through the real views, including the shortcut routing checks below.
        let inputGuard = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            event.window === window && !event.modifierFlags.contains(.command) ? nil : event
        }
        defer { if let inputGuard { NSEvent.removeMonitor(inputGuard) } }
        try activateHost(window)
        defer { window.close() }
        try wait("side-by-side shells") {
            first.hasChild && other.hasChild && first.view.frame.width < 780 && first.view.frame.height > 300
        }
        first.view.send(txt: "printf 'FIRST_%s\\n' \"${PWD##*/}\"\r")
        other.view.send(txt: "printf 'OTHER_%s\\n' \"${PWD##*/}\"\r")
        try wait("independent PTY directories") {
            first.plainText.contains("FIRST_" + root.lastPathComponent) && other.plainText.contains("OTHER_second")
        }
        manager.split(cwd: root, axis: .vertical)
        let third = manager.groups[0].sessions[2]
        try wait("stacked shells preserve existing views") {
            third.hasChild && first.view.frame.width > 700 && first.view.frame.height < 200 && first.view.window === window
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        do {
            try wait("terminal host is the key window") { window.isKeyWindow && NSApp.isActive }
        } catch {
            print("Probe active: \(NSApp.isActive) key: \(window.isKeyWindow) visible: \(window.isVisible) screen count: \(NSScreen.screens.count) frontmost: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none")")
            throw error
        }
        window.makeFirstResponder(first.view)
        window.update()
        try wait("native first responder routing") { manager.focusedSessionID == first.id }
        // A pending AppKit key-window transition may finish on the next turn
        // after the split layout. Establish the real foreground precondition.
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        if !window.isKeyWindow {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
        do {
            try wait("key window terminal routing") { window.isKeyWindow && manager.responder === first }
        } catch {
            print("Key: \(window.isKeyWindow) focused: \(manager.focusedSessionID == first.id) first responder: \(window.firstResponder === first.view) sheet: \(window.attachedSheet != nil)")
            throw error
        }
        let auxiliary = NSWindow(contentRect: NSRect(x: 80, y: 100, width: 260, height: 120),
                                 styleMask: [.titled], backing: .buffered, defer: false)
        auxiliary.isReleasedWhenClosed = false
        auxiliary.makeKeyAndOrderFront(nil)
        try wait("inactive terminal does not receive shortcuts") { auxiliary.isKeyWindow && manager.responder == nil }
        auxiliary.close()
        window.makeKeyAndOrderFront(nil)
        try wait("return to terminal after auxiliary window") { window.isKeyWindow && manager.responder === first }
        let source = second.appendingPathComponent("preview.sv")
        try Data("module preview; endmodule".utf8).write(to: source)
        app.openFile(source)
        try check("open temporary source", app.activeTab?.url == source.standardizedFileURL)
        try check("no editor focus request", app.editorFocusRequest == nil)
        try check("open source preserves terminal",
                  manager.responder === first && manager.groups.count == 1 && manager.current?.sessions.count == 3)
        first.view.send(txt: "printf 'SAME_%s\\n' \"${PWD##*/}\"\r")
        try wait("source selection preserves cwd") { first.plainText.contains("SAME_" + root.lastPathComponent) }
        manager.newTerminal(cwd: second)
        let tab = manager.groups[1].sessions[0]
        try wait("second tab") { tab.hasChild && tab.view.window === window }
        manager.activateRelativeGroup(-1)
        try wait("restore selected pane on tab switch") {
            window.firstResponder === first.view && manager.current?.selected === first
        }
        try check("independent output", !other.plainText.contains("FIRST_" + root.lastPathComponent))
        manager.clear(in: manager.groups[0].id)
        try check("clear only selected pane", other.plainText.contains("OTHER_second") && !first.plainText.contains("FIRST_" + root.lastPathComponent))
        guard let find = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                         timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                         characters: "f", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3)
        else { throw Failure(check: "key event") }
        try check("Find scoped to first responder", !other.view.performKeyEquivalent(with: find) &&
                  first.view.performKeyEquivalent(with: find))
        try check("native context menu", first.view.menu(for: find)?.items.map(\.title).contains("Select All") == true)
        try wait("native search popover") { first.view.searching }
        first.view.dismissSearch()
        other.view.send(txt: "sleep 30\r")
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        manager.closePane(other.id)
        other.terminate()
        try wait("close running pane once and reap") { other.exited && !other.hasChild && first.hasChild }
        first.view.send(txt: "trap '' HUP; printf 'HUP_%s\\n' ready\r")
        try wait("HUP-resistant shell") { first.plainText.contains("HUP_ready") }
        var replies = 0
        manager.shutdown { replies += 1 }
        try wait("shutdown awaits all owned children") {
            replies == 1 && !manager.needsShutdown && [first, other, third, tab].allSatisfy { !$0.hasChild && $0.exited }
        }
    }
}
