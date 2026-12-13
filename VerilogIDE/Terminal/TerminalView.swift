import SwiftUI
import AppKit
import Darwin
import Dispatch
import SwiftTerm
import VerilogIDECore

/// One persistent AppKit terminal emulator and one owned PTY child per session.
/// SwiftTerm handles VT parsing, rendering, keyboard/mouse input, clipboard,
/// selection and scrollback. The host owns process lifecycle and ordered I/O.
@MainActor
final class PTYSession: ObservableObject, Identifiable, TerminalViewDelegate {
    let id = UUID()
    let cwd: URL
    let view: SwiftTerm.TerminalView
    @Published private(set) var exited = false
    @Published private(set) var lastError: String?
    private var started = false
    private var closing = false
    private var child: pid_t = 0
    private var master: Int32 = -1
    private var io: DispatchIO?
    private var processMonitor: DispatchSourceProcess?
    private var pendingBytes = 0
    private let maxPendingBytes = 4 * 1024 * 1024

    init(cwd: URL) {
        self.cwd = cwd
        view = SwiftTerm.TerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 300),
                                     font: .monospacedSystemFont(ofSize: 13, weight: .regular))
        view.terminalDelegate = self
        view.nativeBackgroundColor = NSColor(srgbRed: 0.078, green: 0.098, blue: 0.118, alpha: 1)
        view.nativeForegroundColor = NSColor(srgbRed: 0.84, green: 0.87, blue: 0.90, alpha: 1)
        view.caretColor = NSColor(srgbRed: 0.58, green: 0.87, blue: 0.73, alpha: 1)
        view.getTerminal().changeHistorySize(10_000)
    }

    var plainText: String {
        String(decoding: view.getTerminal().getBufferAsData(), as: UTF8.self)
    }

    func startIfNeeded() {
        guard !started, !closing else { return }
        started = true
        let fm = FileManager.default
        let configuredShell = ProcessInfo.processInfo.environment["SHELL"]
            ?? getpwuid(getuid()).flatMap { $0.pointee.pw_shell }.map { String(cString: $0) }
            ?? "/bin/zsh"
        let shell = fm.isExecutableFile(atPath: configuredShell) ? configuredShell : "/bin/zsh"
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: cwd.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            fail("Terminal working directory no longer exists."); return
        }
        var environment = ProcessInfo.processInfo.environment
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        environment["TERM_PROGRAM"] = "VerilogIDE"
        environment["SHELL"] = shell
        environment["PATH"] = ToolLocator.shared.enrichedPath(base: environment["PATH"])
        environment["LANG"] = environment["LANG"] ?? "en_US.UTF-8"

        // Prepare C storage before fork. The child only calls POSIX
        // async-signal-safe functions before exec; no Swift/Foundation work.
        let executable = strdup(shell)
        let directory = strdup(cwd.path)
        var argv: [UnsafeMutablePointer<CChar>?] = [strdup(shell), strdup("-l"), nil]
        var envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer {
            free(executable); free(directory)
            argv.forEach { free($0) }; envp.forEach { free($0) }
        }
        guard let executable, let directory,
              argv.dropLast().allSatisfy({ $0 != nil }), envp.dropLast().allSatisfy({ $0 != nil }) else {
            fail("Could not allocate shell launch arguments."); return
        }

        let terminal = view.getTerminal()
        var size = winsize(ws_row: UInt16(clamping: max(1, terminal.rows)),
                           ws_col: UInt16(clamping: max(1, terminal.cols)),
                           ws_xpixel: 0, ws_ypixel: 0)
        var descriptor: Int32 = -1
        let pid = argv.withUnsafeMutableBufferPointer { args in
            envp.withUnsafeMutableBufferPointer { env in
                let result = forkpty(&descriptor, nil, nil, &size)
                if result == 0 {
                    if chdir(directory) != 0 { _exit(126) }
                    execve(executable, args.baseAddress!, env.baseAddress!)
                    _exit(127)
                }
                return result
            }
        }
        guard pid > 0, descriptor >= 0 else {
            if descriptor >= 0 { Darwin.close(descriptor) }
            fail("Could not launch shell (errno \(errno))."); return
        }
        child = pid; master = descriptor
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)

        // DispatchIO serializes stream writes and closes the descriptor only
        // after pending operations finish/cancel. No delayed closure of a
        // possibly reused FD and no blocking reads/writes on the UI thread.
        let fd = descriptor
        let channel = DispatchIO(type: .stream, fileDescriptor: fd, queue: .main) { _ in
            Darwin.close(fd)
        }
        channel.setLimit(lowWater: 1)
        channel.setLimit(highWater: 64 * 1024)
        io = channel
        channel.read(offset: 0, length: Int.max, queue: .main) { [weak self] done, data, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let data, !data.isEmpty, !self.closing {
                    let bytes = Array(data)
                    self.view.feed(byteArray: bytes[...])
                }
                if error != 0 && !self.closing && !self.exited && error != EIO {
                    self.lastError = "Terminal read failed (errno \(error))."
                }
                if done { self.finishIO() }
            }
        }
        // Retain the session through child exit even if its SwiftUI tab closes.
        // Reap only our own child, then release the monitor/session cycle.
        let monitor = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        monitor.setEventHandler { [self] in MainActor.assumeIsolated { reapChild() } }
        processMonitor = monitor
        monitor.resume()
    }

    private func fail(_ message: String) {
        lastError = message; exited = true
    }

    private func finishIO() {
        master = -1
        io?.close(flags: .stop)
        io = nil
    }

    private func reapChild() {
        guard child > 0 else { return }
        var status: Int32 = 0
        var result: pid_t
        repeat { result = waitpid(child, &status, WNOHANG) } while result < 0 && errno == EINTR
        if result == 0 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.reapChild() }
            return
        }
        guard result == child || (result < 0 && errno == ECHILD) else {
            lastError = "Shell reap failed (errno \(errno))."; return
        }
        child = 0
        processMonitor?.cancel(); processMonitor = nil
        exited = true
        if !closing, result > 0, status != 0 { lastError = "Shell exited (wait status \(status))." }
        // Keep the read channel alive for final bytes until EOF.
    }

    func write(_ bytes: ArraySlice<UInt8>) {
        guard !closing, !exited, let io, !bytes.isEmpty else { return }
        guard bytes.count <= maxPendingBytes - pendingBytes else {
            lastError = "Terminal input queue is full. Wait before pasting again."
            NSSound.beep(); return
        }
        let data = bytes.withUnsafeBytes { DispatchData(bytes: $0) }
        let count = data.count
        pendingBytes += count
        io.write(offset: 0, data: data, queue: .main) { [weak self] done, _, error in
            MainActor.assumeIsolated {
                guard let self else { return }
                if done {
                    self.pendingBytes = max(0, self.pendingBytes - count)
                    if error != 0 && !self.closing { self.lastError = "Terminal write failed (errno \(error))." }
                }
            }
        }
    }

    func clear() {
        view.feed(text: "\u{1B}[3J\u{1B}[2J\u{1B}[H")
        write([UInt8(0x0C)][...])
    }

    func terminate() {
        guard !closing else { return }
        closing = true
        finishIO()
        guard child > 0 else { return }
        // The PID cannot be reused until our monitor reaps it. Check again
        // before escalation and never signal a reaped or different process.
        let pid = child
        Darwin.kill(pid, SIGHUP)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.closing, self.child == pid else { return }
            Darwin.kill(pid, SIGKILL)
        }
    }

    // MARK: SwiftTerm terminal delegate
    // The pinned SwiftTerm protocol predates actor isolation. Keep its
    // witnesses nonisolated, but never touch PTY or AppKit state outside
    // the main actor. AppKit input and our main-queue feed normally call
    // synchronously; an unexpected background callback queues only values.
    private nonisolated func onDelegateMainActor(_ action: @escaping @MainActor @Sendable (PTYSession) -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { action(self) }
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                action(self)
            }
        }
    }

    nonisolated func sizeChanged(source: SwiftTerm.TerminalView, newCols: Int, newRows: Int) {
        onDelegateMainActor { session in
            session.resizePTY(cols: newCols, rows: newRows)
        }
    }

    private func resizePTY(cols: Int, rows: Int) {
        guard master >= 0, !closing, !exited, cols > 0, rows > 0 else { return }
        var size = winsize(ws_row: UInt16(clamping: rows), ws_col: UInt16(clamping: cols),
                           ws_xpixel: 0, ws_ypixel: 0)
        _ = ioctl(master, 0x80087467 /* Darwin TIOCSWINSZ */, &size)
    }

    nonisolated func send(source: SwiftTerm.TerminalView, data: ArraySlice<UInt8>) {
        onDelegateMainActor { session in session.write(data) }
    }
    nonisolated func setTerminalTitle(source: SwiftTerm.TerminalView, title: String) {}
    nonisolated func hostCurrentDirectoryUpdate(source: SwiftTerm.TerminalView, directory: String?) {}
    nonisolated func scrolled(source: SwiftTerm.TerminalView, position: Double) {}
    nonisolated func rangeChanged(source: SwiftTerm.TerminalView, startY: Int, endY: Int) {}
    nonisolated func bell(source: SwiftTerm.TerminalView) {
        onDelegateMainActor { session in
            guard !session.closing, !session.exited else { return }
            NSSound.beep()
        }
    }
    // Terminal escape sequences are not trusted to modify the host clipboard.
    // User-initiated copy/paste remains the native SwiftTerm implementation.
    nonisolated func clipboardCopy(source: SwiftTerm.TerminalView, content: Data) {}
    nonisolated func iTermContent(source: SwiftTerm.TerminalView, content: ArraySlice<UInt8>) {}
    nonisolated func requestOpenLink(source: SwiftTerm.TerminalView, link: String, params: [String: String]) {}
}

struct TerminalGroup: Identifiable { let id = UUID(); var sessions: [PTYSession]; var title: String }

@MainActor
final class TerminalManager: ObservableObject {
    @Published var groups: [TerminalGroup] = []
    @Published var activeGroup: UUID?
    @Published private(set) var focusedGroupID: UUID?
    @Published private(set) var focusedSessionID: UUID?

    var hasFocusedSession: Bool {
        guard let groupID = focusedGroupID, let sessionID = focusedSessionID else { return false }
        return groups.first(where: { $0.id == groupID })?.sessions.contains(where: { $0.id == sessionID }) == true
    }

    func newTerminal(cwd: URL) {
        let session = PTYSession(cwd: cwd)
        let group = TerminalGroup(
            sessions: [session],
            title: cwd.lastPathComponent.isEmpty ? "zsh" : cwd.lastPathComponent
        )
        groups.append(group)
        activeGroup = group.id
        focus(session.id, in: group.id)
    }

    func split(cwd: URL) {
        guard let groupID = activeGroup,
              let index = groups.firstIndex(where: { $0.id == groupID }),
              groups[index].sessions.count < 4 else {
            newTerminal(cwd: cwd)
            return
        }
        let session = PTYSession(cwd: cwd)
        groups[index].sessions.append(session)
        focus(session.id, in: groupID)
    }

    func focus(_ sessionID: UUID, in groupID: UUID) {
        guard groups.first(where: { $0.id == groupID })?.sessions.contains(where: { $0.id == sessionID }) == true else { return }
        activeGroup = groupID
        focusedGroupID = groupID
        focusedSessionID = sessionID
    }

    func blur(_ sessionID: UUID) {
        guard focusedSessionID == sessionID else { return }
        focusedGroupID = nil
        focusedSessionID = nil
    }

    func activateGroup(_ id: UUID) {
        guard let group = groups.first(where: { $0.id == id }) else { return }
        activeGroup = id
        if let last = group.sessions.last { focus(last.id, in: id) }
    }

    func activateRelativeGroup(_ offset: Int) {
        guard !groups.isEmpty else { return }
        let current = groups.firstIndex(where: { $0.id == activeGroup }) ?? 0
        let next = (current + offset % groups.count + groups.count) % groups.count
        activateGroup(groups[next].id)
    }

    func activateGroup(at index: Int) {
        guard groups.indices.contains(index) else { return }
        activateGroup(groups[index].id)
    }

    func closeAll() {
        for group in groups { group.sessions.forEach { $0.terminate() } }
        groups.removeAll(); activeGroup = nil; focusedGroupID = nil; focusedSessionID = nil
    }

    func close(_ id: UUID) {
        groups.first { $0.id == id }?.sessions.forEach { $0.terminate() }
        groups.removeAll { $0.id == id }
        if focusedGroupID == id {
            focusedGroupID = nil
            focusedSessionID = nil
        }
        if activeGroup == id {
            activeGroup = groups.last?.id
            if let group = groups.last, let session = group.sessions.last { focus(session.id, in: group.id) }
        }
    }

    func closeFocusedSession() {
        guard let groupID = focusedGroupID, let sessionID = focusedSessionID,
              let index = groups.firstIndex(where: { $0.id == groupID }) else { return }
        groups[index].sessions.first(where: { $0.id == sessionID })?.terminate()
        groups[index].sessions.removeAll { $0.id == sessionID }
        if groups[index].sessions.isEmpty {
            close(groupID)
        } else if let next = groups[index].sessions.last {
            focus(next.id, in: groupID)
        }
    }

    func clear(in groupID: UUID) {
        guard let group = groups.first(where: { $0.id == groupID }) else { return }
        let targets: [PTYSession]
        if focusedGroupID == groupID, let focusedSessionID,
           let focused = group.sessions.first(where: { $0.id == focusedSessionID }) {
            targets = [focused]
        } else {
            targets = group.sessions
        }
        for session in targets {
            session.clear()
        }
    }

    func copyAll(in groupID: UUID) {
        guard let group = groups.first(where: { $0.id == groupID }) else { return }
        let text: String
        if group.sessions.count == 1 {
            text = group.sessions[0].plainText
        } else {
            text = group.sessions.enumerated().map { index, session in
                "===== Terminal pane \(index + 1) =====\n\(session.plainText)"
            }.joined(separator: "\n\n")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}


struct TerminalSurface: NSViewRepresentable {
    @ObservedObject var session: PTYSession
    var onFocus: () -> Void = {}
    var onBlur: () -> Void = {}
    var wantsFocus = false

    final class Coordinator {
        var observer: NSObjectProtocol?
        var focused = false
        var lastRequest = false
        var onFocus: () -> Void = {}
        var onBlur: () -> Void = {}

        func check(_ view: SwiftTerm.TerminalView) {
            let actual = view.window?.firstResponder === view
            guard actual != focused else { return }
            focused = actual
            if actual { onFocus() } else { onBlur() }
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let host = NSView()
        let terminal = session.view
        terminal.removeFromSuperview()
        terminal.frame = host.bounds
        terminal.autoresizingMask = [.width, .height]
        host.addSubview(terminal)
        let coordinator = context.coordinator
        coordinator.onFocus = onFocus; coordinator.onBlur = onBlur
        coordinator.lastRequest = wantsFocus
        coordinator.observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didUpdateNotification, object: nil, queue: .main
        ) { [weak coordinator, weak terminal] _ in
            guard let terminal else { return }
            coordinator?.check(terminal)
        }
        DispatchQueue.main.async { [weak host, weak terminal, weak coordinator] in
            guard let host, let terminal, terminal.superview === host else { return }
            session.startIfNeeded()
            if coordinator?.lastRequest == true { terminal.window?.makeFirstResponder(terminal) }
        }
        return host
    }

    func updateNSView(_ host: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onFocus = onFocus; coordinator.onBlur = onBlur
        let shouldFocus = wantsFocus && !coordinator.lastRequest
        coordinator.lastRequest = wantsFocus
        if shouldFocus {
            DispatchQueue.main.async { [weak coordinator, weak host] in
                guard let host, coordinator?.lastRequest == true,
                      session.view.superview === host else { return }
                session.view.window?.makeFirstResponder(session.view)
            }
        }
    }

    static func dismantleNSView(_ host: NSView, coordinator: Coordinator) {
        if coordinator.focused { coordinator.onBlur(); coordinator.focused = false }
        // Only detach this host's own child: another tab may already have
        // reattached the persistent terminal view.
        host.subviews.forEach { $0.removeFromSuperview() }
    }
}

struct TerminalPanel: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var manager: TerminalManager

    var body: some View {
        VStack(spacing: 0) {
            PanelToolbar {
                ForEach(manager.groups) { group in
                    HStack(spacing: 4) {
                        Image(systemName: "terminal").font(.caption)
                        Text(group.title).font(.caption)
                        Button { manager.close(group.id) } label: {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .help("Close terminal group")
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(manager.activeGroup == group.id ? SwiftUI.Color.accentColor.opacity(0.18) : .clear, in: Capsule())
                    .onTapGesture { manager.activateGroup(group.id) }
                }
                Spacer()
                if let group = manager.groups.first(where: { $0.id == manager.activeGroup }) {
                    Button {
                        manager.copyAll(in: group.id)
                    } label: {
                        Label("Copy All", systemImage: "doc.on.doc")
                    }
                    .labelStyle(.iconOnly)
                    .help("Copy the complete terminal scrollback (⌘⇧C)")

                    Button {
                        manager.clear(in: group.id)
                    } label: {
                        Label("Clear", systemImage: "eraser")
                    }
                    .help("Clear terminal screen and redraw prompt (⌘K)")
                }
                Button { app.showTerminal(new: true) } label: { Image(systemName: "plus") }.help("New Terminal (⌘T)")
                Button {
                    manager.split(cwd: app.activeProjectRoot ?? URL(fileURLWithPath: NSHomeDirectory()))
                } label: { Image(systemName: "rectangle.split.2x1") }.help("Split Terminal (⌘D)")
            }
            .buttonStyle(.borderless)
            Divider()
            if let group = manager.groups.first(where: { $0.id == manager.activeGroup }) {
                HStack(spacing: 1) {
                    ForEach(group.sessions) { session in
                        TerminalSurface(
                            session: session,
                            onFocus: { manager.focus(session.id, in: group.id) },
                            onBlur: { manager.blur(session.id) },
                            wantsFocus: manager.focusedSessionID == session.id
                        )
                        .id(session.id)
                        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .overlay(alignment: .bottomLeading) {
                            if session.exited || session.lastError != nil {
                                Text(session.lastError ?? "Shell exited")
                                    .font(.caption2).foregroundStyle(.secondary)
                                    .padding(4).background(.regularMaterial)
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Text("No terminal session").font(.callout).foregroundStyle(.secondary)
                    Button("New Terminal") { app.showTerminal(new: true) }.controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
