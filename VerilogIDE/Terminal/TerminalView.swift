import SwiftUI
import AppKit
import Darwin
import Dispatch
import SwiftTerm
import VerilogIDECore

/// Use a read-only snapshot so live output cannot move a search result.
final class SessionTerminalView: SwiftTerm.TerminalView, NSPopoverDelegate {
    weak var session: PTYSession?
    private var search: NSPopover?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, event.window === window,
           event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
           event.charactersIgnoringModifiers == "f" {
            showSearch()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    var searching: Bool {
        search?.isShown == true && (search?.contentViewController?.view as? NSScrollView)?.isFindBarVisible == true
    }
    func dismissSearch() { search?.close(); search = nil }

    override func paste(_ sender: Any) {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        session?.paste(text)
    }

    @objc func showSearch() {
        guard let session, window != nil else { return }
        search?.close()
        let size = NSSize(width: min(600, max(320, bounds.width)), height: 260)
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(origin: .zero, size: size)
        guard let text = scroll.documentView as? NSTextView else { return }
        text.isEditable = false
        text.isSelectable = true
        text.usesFindBar = true
        text.font = font
        text.string = session.plainText
        text.setAccessibilityLabel("Terminal scrollback snapshot")
        let controller = NSViewController()
        controller.view = scroll
        let popover = NSPopover()
        popover.contentViewController = controller
        popover.contentSize = size
        popover.behavior = .transient
        popover.delegate = self
        search = popover
        popover.show(relativeTo: bounds, of: self, preferredEdge: .maxY)
        text.window?.makeFirstResponder(text)
        let action = NSMenuItem()
        action.tag = NSTextFinder.Action.showFindInterface.rawValue
        text.performTextFinderAction(action)
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover, closed === search { search = nil }
    }

    @objc private func clearPane() { session?.clear() }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled
        }
        add("Copy", #selector(copy(_:)), enabled: selectionActive)
        add("Paste", #selector(paste(_:)), enabled: session?.exited == false)
        add("Select All", #selector(selectAll(_:)))
        menu.addItem(.separator())
        add("Find in Scrollback…", #selector(showSearch))
        add("Clear Terminal", #selector(clearPane), enabled: !getTerminal().isCurrentBufferAlternate)
        return menu
    }
}

/// One persistent AppKit terminal emulator and one owned PTY child per session.
/// SwiftTerm handles VT parsing, rendering, keyboard/mouse input, clipboard,
/// selection and scrollback. The host owns process lifecycle and ordered I/O.
@MainActor
final class PTYSession: ObservableObject, Identifiable, TerminalViewDelegate {
    let id = UUID()
    let cwd: URL
    let view: SessionTerminalView
    let shell: String
    var hasChild: Bool { child > 0 }
    fileprivate var onReap: (() -> Void)?
    private var readBytes = 0
    private let readLimit = 64 * 1024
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

    static var loginShell: String {
        let account = getpwuid(getuid()).flatMap { $0.pointee.pw_shell }.map { String(cString: $0) }
        return [account, ProcessInfo.processInfo.environment["SHELL"]].compactMap { $0 }
            .first(where: { $0.hasPrefix("/") }) ?? "/bin/zsh"
    }

    init(cwd: URL, shell: String? = nil) {
        let choice = UserDefaults.standard.string(forKey: "terminal.shell") ?? ""
        let selected = ["/bin/zsh", "/bin/bash"].contains(choice) ? choice : Self.loginShell
        self.shell = shell ?? selected
        self.cwd = cwd
        view = SessionTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 300),
                                     font: .monospacedSystemFont(ofSize: 13, weight: .regular))
        view.terminalDelegate = self
        view.session = self
        view.nativeBackgroundColor = NSColor(srgbRed: 0.078, green: 0.098, blue: 0.118, alpha: 1)
        view.nativeForegroundColor = NSColor(srgbRed: 0.84, green: 0.87, blue: 0.90, alpha: 1)
        view.caretColor = NSColor(srgbRed: 0.58, green: 0.87, blue: 0.73, alpha: 1)
        let lines = UserDefaults.standard.integer(forKey: "terminal.scrollback")
        view.getTerminal().changeHistorySize(min(50_000, max(1_000, lines == 0 ? 10_000 : lines)))
    }

    var plainText: String {
        // The raw buffer exporter loses extended graphemes and includes
        // the NUL padding of wide cells. Use SwiftTerm's selection decoder.
        let terminal = view.getTerminal()
        return terminal.getText(start: Position(col: 0, row: 0),
                                end: Position(col: terminal.cols, row: Int.max))
    }

    func startIfNeeded() {
        guard !started, !closing else { return }
        started = true
        let fm = FileManager.default
        guard shell.hasPrefix("/"), fm.isExecutableFile(atPath: shell) else {
            fail("Cannot execute login shell \(shell). Check the account shell and permissions.")
            return
        }
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: cwd.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            fail("Terminal working directory unavailable: \(cwd.path)"); return
        }
        var environment = ProcessInfo.processInfo.environment
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        environment["TERM_PROGRAM"] = "VerilogIDE"
        environment["SHELL"] = shell
        // Let the login shell load its own profile. Tool discovery starts a
        // separate login process and can block the UI for several seconds.
        environment["PWD"] = cwd.path
        let inherited = environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let path = Set(inherited.split(separator: ":").map(String.init))
        environment["PATH"] = ([inherited] + ["/opt/homebrew/bin", "/usr/local/bin"].filter {
            !path.contains($0)
        }).joined(separator: ":")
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
        channel.setLimit(highWater: readLimit)
        io = channel
        readNextChunk()
        // Retain the session through child exit even if its SwiftUI tab closes.
        // Reap only our own child, then release the monitor/session cycle.
        let monitor = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        monitor.setEventHandler { [self] in MainActor.assumeIsolated { reapChild() } }
        processMonitor = monitor
        monitor.resume()
    }

    // Re-arm after delivery to limit unread data queued on the main thread.
    // A short completed stream read means EOF. A full one needs another read.
    private func readNextChunk() {
        readBytes = 0
        io?.read(offset: 0, length: readLimit, queue: .main) { [weak self] done, data, error in
            MainActor.assumeIsolated {
                guard let self, !self.closing else { return }
                if let data, !data.isEmpty {
                    self.readBytes += data.count
                    self.receive(Array(data))
                }
                if error != 0 && !self.exited && error != EIO {
                    self.lastError = "Terminal read failed (errno \(error))."
                }
                if done {
                    if error == 0 && self.readBytes == self.readLimit { self.readNextChunk() }
                    else { self.finishIO() }
                }
            }
        }
    }

    func receive(_ bytes: [UInt8]) {
        let terminal = view.getTerminal()
        let anchor = view.canScroll && view.scrollPosition < 1 ? terminal.getTopVisibleRow() : nil
        view.feed(byteArray: bytes[...])
        if let anchor, view.canScroll, terminal.getTopVisibleRow() > anchor {
            view.scrollUp(lines: terminal.getTopVisibleRow() - anchor)
        }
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
        if !closing, result > 0, status != 0 {
            let signal = status & 0x7f
            let code = (status >> 8) & 0xff
            if signal != 0 { lastError = "Shell terminated by signal \(signal)." }
            else if code == 126 { lastError = "Shell exited 126. Check access to \(cwd.path)." }
            else if code == 127 { lastError = "Shell exited 127. Check \(shell) and login startup commands." }
            else { lastError = "Shell exited with status \(code)." }
        }
        onReap?()
        onReap = nil
        // Keep the read channel alive for final bytes until EOF.
    }

    // Reserve space for the entire paste including both delimiters. A
    // queue-limit rejection must never leave the shell in paste mode.
    func paste(_ text: String) {
        guard !text.isEmpty, !closing, !exited else { return }
        let bracketed = view.getTerminal().bracketedPasteMode
        guard text.utf8.count <= maxPendingBytes - pendingBytes - (bracketed ? 12 : 0) else {
            lastError = "Paste exceeds the available terminal input queue (4 MiB maximum)."
            NSSound.beep()
            return
        }
        let payload = bracketed ? "\u{1B}[200~" + text + "\u{1B}[201~" : text
        view.send(txt: payload)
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
        guard !view.getTerminal().isCurrentBufferAlternate else { NSSound.beep(); return }
        view.scroll(toPosition: 1)
        view.feed(text: "\u{1B}[3J\u{1B}[2J\u{1B}[H")
        if !exited { write([UInt8(0x0C)][...]) }
    }

    func applyFont(name: String, size: Double) {
        let points = CGFloat(min(28, max(9, size)))
        let custom = NSFont(name: name, size: points).flatMap { $0.isFixedPitch ? $0 : nil }
        let font = custom ?? NSFont.monospacedSystemFont(ofSize: points, weight: .regular)
        if view.font != font { view.font = font }
    }

    func terminate() {
        guard !closing else { return }
        closing = true
        view.dismissSearch()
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
            guard !session.closing, !session.exited, UserDefaults.standard.flag("terminal.bell", true) else { return }
            NSSound.beep()
        }
    }
    // Terminal escape sequences are not trusted to modify the host clipboard.
    // Only user-initiated AppKit actions access the pasteboard.
    nonisolated func clipboardCopy(source: SwiftTerm.TerminalView, content: Data) {}
    nonisolated func iTermContent(source: SwiftTerm.TerminalView, content: ArraySlice<UInt8>) {}
    nonisolated func requestOpenLink(source: SwiftTerm.TerminalView, link: String, params: [String: String]) {}
}

struct TerminalGroup: Identifiable {
    let id = UUID()
    var sessions: [PTYSession]
    var title: String
    var axis: Axis = .horizontal
    var selectedID: UUID?

    var selected: PTYSession? { sessions.first { $0.id == selectedID } ?? sessions.first }
}

@MainActor
final class TerminalManager: ObservableObject {
    @Published var groups: [TerminalGroup] = []
    @Published var activeGroup: UUID?
    @Published private(set) var requestedSessionID: UUID?
    @Published private(set) var focusedSessionID: UUID?

    private var retiring: [UUID: PTYSession] = [:]
    private var drained: (() -> Void)?

    var current: TerminalGroup? { groups.first { $0.id == activeGroup } }

    // The actual key window responder is authoritative even if SwiftUI has
    // not delivered the most recent focus notification yet.
    var responder: PTYSession? {
        guard let window = NSApp.keyWindow, window.attachedSheet == nil,
              let terminal = window.firstResponder as? SessionTerminalView else { return nil }
        return current?.sessions.first { $0.view === terminal }
    }
    var hasFocusedSession: Bool { responder != nil }

    private func retire(_ session: PTYSession) {
        if session.hasChild {
            let id = session.id
            retiring[id] = session
            session.onReap = { [weak self] in
                guard let self else { return }
                self.retiring[id] = nil
                if self.retiring.isEmpty {
                    let completion = self.drained
                    self.drained = nil
                    completion?()
                }
            }
        }
        session.terminate()
    }

    var needsShutdown: Bool { !retiring.isEmpty || groups.contains { $0.sessions.contains { $0.hasChild } } }

    func shutdown(completion: @escaping () -> Void) {
        closeAll()
        if retiring.isEmpty { completion() }
        else { drained = completion }
    }

    func newTerminal(cwd: URL) {
        let session = PTYSession(cwd: cwd)
        let group = TerminalGroup(
            sessions: [session],
            title: cwd.lastPathComponent.isEmpty ? "/" : cwd.lastPathComponent
        )
        groups.append(group)
        activeGroup = group.id
        requestFocus(session.id, in: group.id)
    }

    func split(cwd: URL, axis: Axis = .horizontal) {
        guard let groupID = activeGroup,
              let index = groups.firstIndex(where: { $0.id == groupID }) else {
            newTerminal(cwd: cwd)
            return
        }
        guard groups[index].sessions.count < 4 else { NSSound.beep(); return }
        let session = PTYSession(cwd: cwd)
        groups[index].axis = axis
        groups[index].sessions.append(session)
        requestFocus(session.id, in: groupID)
    }

    private func requestFocus(_ sessionID: UUID, in groupID: UUID) {
        guard activeGroup == groupID, let index = groups.firstIndex(where: { $0.id == groupID }),
              groups[index].sessions.contains(where: { $0.id == sessionID }) else { return }
        if groups[index].selectedID != sessionID { groups[index].selectedID = sessionID }
        requestedSessionID = responder?.id == sessionID ? nil : sessionID
    }

    func didFocus(_ sessionID: UUID, in groupID: UUID) {
        guard activeGroup == groupID,
              let index = groups.firstIndex(where: { $0.id == groupID }),
              groups[index].sessions.contains(where: { $0.id == sessionID }) else { return }
        if groups[index].selectedID != sessionID { groups[index].selectedID = sessionID }
        if requestedSessionID != nil { requestedSessionID = nil }
        focusedSessionID = sessionID
    }

    func blur(_ sessionID: UUID) {
        guard focusedSessionID == sessionID else { return }
        focusedSessionID = nil
    }

    func activateGroup(_ id: UUID) {
        guard let group = groups.first(where: { $0.id == id }) else { return }
        activeGroup = id
        if let selected = group.selected { requestFocus(selected.id, in: id) }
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
        for group in groups { group.sessions.forEach(retire) }
        groups.removeAll(); activeGroup = nil; requestedSessionID = nil; focusedSessionID = nil
    }

    func close(_ id: UUID) {
        groups.first { $0.id == id }?.sessions.forEach(retire)
        groups.removeAll { $0.id == id }
        if activeGroup == id {
            requestedSessionID = nil
            focusedSessionID = nil
            activeGroup = groups.last?.id
            if let group = groups.last, let session = group.selected { requestFocus(session.id, in: group.id) }
        }
    }

    func closeFocusedSession() {
        guard let session = responder else { return }
        closePane(session.id)
    }

    func closePane(_ sessionID: UUID) {
        guard let groupID = activeGroup, let index = groups.firstIndex(where: { $0.id == groupID }),
              let session = groups[index].sessions.first(where: { $0.id == sessionID }) else { return }
        retire(session)
        groups[index].sessions.removeAll { $0.id == sessionID }
        if groups[index].sessions.isEmpty {
            close(groupID)
        } else if let next = groups[index].sessions.last {
            requestFocus(next.id, in: groupID)
        }
    }

    func clear(in groupID: UUID) {
        guard let group = groups.first(where: { $0.id == groupID }) else { return }
        group.selected?.clear()
    }

    func copyAll(in groupID: UUID) {
        groups.first(where: { $0.id == groupID })?.selected?.copyAll()
    }
}

extension PTYSession {
    func copyAll() {
        let text = plainText
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}


struct TerminalSurface: NSViewRepresentable {
    @ObservedObject var session: PTYSession
    @AppStorage("terminalFontName") private var fontName = ""
    @AppStorage("terminalFontSize") private var fontSize = 13.0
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
        let host = NSView(frame: session.view.frame)
        let terminal = session.view
        terminal.removeFromSuperview()
        session.applyFont(name: fontName, size: fontSize)
        terminal.autoresizingMask = [.width, .height]
        host.addSubview(terminal)
        let coordinator = context.coordinator
        coordinator.onFocus = onFocus; coordinator.onBlur = onBlur
        coordinator.lastRequest = wantsFocus
        coordinator.observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didUpdateNotification, object: nil, queue: .main
        ) { [weak coordinator, weak terminal, weak host] _ in
            DispatchQueue.main.async { [weak coordinator, weak terminal, weak host] in
                guard let terminal, let host, terminal.superview === host else { return }
                coordinator?.check(terminal)
            }
        }
        DispatchQueue.main.async { [weak host, weak terminal, weak coordinator] in
            guard let host, let terminal, terminal.superview === host else { return }
            session.startIfNeeded()
            if coordinator?.lastRequest == true { terminal.window?.makeFirstResponder(terminal) }
        }
        return host
    }

    func updateNSView(_ host: NSView, context: Context) {
        session.applyFont(name: fontName, size: fontSize)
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
        if let observer = coordinator.observer {
            NotificationCenter.default.removeObserver(observer)
            coordinator.observer = nil
        }
        coordinator.lastRequest = false
        if coordinator.focused, let terminal = host.subviews.first as? SessionTerminalView {
            let blur = coordinator.onBlur
            DispatchQueue.main.async { [weak terminal] in
                if terminal?.superview == nil { blur() }
            }
        }
        // Only detach this host's own child: another tab may already have
        // reattached the persistent terminal view.
        host.subviews.forEach { $0.removeFromSuperview() }
    }
}

struct TerminalPanel: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var manager: TerminalManager

    private func split(_ axis: Axis) {
        manager.split(cwd: app.activeProjectRoot ?? URL(fileURLWithPath: NSHomeDirectory()), axis: axis)
    }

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
                    Button { group.selected?.view.showSearch() } label: {
                        Label("Find in Scrollback", systemImage: "magnifyingglass")
                    }.labelStyle(.iconOnly).help("Find in a snapshot of this pane (⌘F)")
                    Button {
                        manager.copyAll(in: group.id)
                    } label: {
                        Label("Copy All", systemImage: "doc.on.doc")
                    }
                    .labelStyle(.iconOnly)
                    .help("Copy this pane’s scrollback (⌘⇧C)")

                    Button {
                        manager.clear(in: group.id)
                    } label: {
                        Label("Clear", systemImage: "eraser")
                    }
                    .help("Clear terminal screen and redraw prompt (⌘K)")
                }
                Button { app.showTerminal(new: true) } label: { Image(systemName: "plus") }.help("New Terminal (⌘T)")
                if let group = manager.current {
                    Button { split(.horizontal) } label: { Image(systemName: "rectangle.split.2x1") }
                        .help("Split side by side (⌘D)").disabled(group.sessions.count >= 4)
                    Button { split(.vertical) } label: { Image(systemName: "rectangle.split.1x2") }
                        .help("Split above and below (⌘⌥D)").disabled(group.sessions.count >= 4)
                }
            }
            .buttonStyle(.borderless)
            Divider()
            if let group = manager.current {
                TerminalPanes(manager: manager, group: group)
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

struct TerminalPanes: View {
    @ObservedObject var manager: TerminalManager
    let group: TerminalGroup

    var body: some View {
        if group.axis == .horizontal {
            HSplitView { panes }
        } else {
            VSplitView { panes }
        }
    }

    private var panes: some View {
        ForEach(group.sessions) { session in
            TerminalPane(manager: manager, session: session, groupID: group.id)
                .frame(minWidth: 76, maxWidth: .infinity, minHeight: 36, maxHeight: .infinity)
                .clipped()
        }
    }
}

private struct TerminalPane: View {
    @ObservedObject var manager: TerminalManager
    @ObservedObject var session: PTYSession
    let groupID: UUID

    var body: some View {
        TerminalSurface(session: session,
                        onFocus: { manager.didFocus(session.id, in: groupID) },
                        onBlur: { manager.blur(session.id) },
                        wantsFocus: manager.requestedSessionID == session.id)
            .accessibilityLabel("Terminal in \(session.cwd.lastPathComponent)")
            .help("Login shell \(session.shell)\nStarted in \(session.cwd.path)")
            .overlay(alignment: .bottomLeading) {
                if session.exited || session.lastError != nil {
                    Text(session.lastError ?? "Shell exited")
                        .font(.caption).padding(4).background(.regularMaterial)
                        .allowsHitTesting(false)
                }
            }
    }
}
