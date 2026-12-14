import SwiftUI
import AppKit
import VerilogIDECore

enum VerilogSyntax {
    static let keywords = """
    module endmodule input output inout wire reg integer real time parameter localparam assign always initial begin end if else case casex casez endcase default
    for while repeat forever posedge negedge or and not nand nor xor xnor buf function endfunction task endtask generate endgenerate genvar fork join
    signed unsigned supply0 supply1 tri wand wor defparam specify endspecify primitive endprimitive table endtable disable wait force release deassign
    logic bit byte int shortint longint string enum struct union typedef packed always_ff always_comb always_latch interface endinterface modport
    package endpackage import export class endclass program endprogram unique priority return break continue void automatic static virtual extends new null
    assert assume cover property sequence endproperty endsequence clocking endclocking rand randc constraint solve before inside dist matches tagged
    """
    .split(whereSeparator: \.isWhitespace)
    .map(String.init)

    static let constructs = [
        "always @(posedge clk) begin",
        "always @(*) begin",
        "initial begin",
        "case (",
        "for (i = 0; i < N; i = i + 1) begin",
        "$display(",
        "$monitor(",
        "$finish;",
        "$dumpfile(\"waveform.vcd\");",
        "$dumpvars(0, tb);",
        "`timescale 1ns/1ps",
        "`include \"",
        "`define "
    ]

    static let tasks = [
        "$display", "$monitor", "$strobe", "$write", "$finish", "$stop",
        "$time", "$random", "$dumpfile", "$dumpvars", "$readmemh",
        "$readmemb", "$fatal", "$error", "$warning", "$signed",
        "$unsigned", "$clog2", "$urandom"
    ]

    struct Token {
        let range: NSRange
        let color: NSColor
    }

    private static let keywordSet = Set(keywords)
    private static let dataTypeSet: Set<String> = [
        "wire", "reg", "logic", "bit", "byte", "int", "shortint",
        "longint", "integer", "real", "time", "string"
    ]

    private static let declarationKeywords: Set<String> = [
        "module", "interface", "package", "function", "task",
        "class", "primitive", "program"
    ]

    private static let tokenRegex = try! NSRegularExpression(
        pattern: #"(?s)//[^\n]*|/\*.*?(?:\*/|$)|"(?:\\.|[^"\\])*"?|`[A-Za-z_]\w*|\$[A-Za-z_]\w*|\d+'[sS]?[bBoOdDhH][0-9a-fA-FxXzZ_?]+|\d[\d_]*(?:\.[\d_]+)?(?:[eE][+-]?\d+)?|[A-Za-z_][A-Za-z0-9_$]*|===|!==|==|!=|<=|>=|&&|\|\||<<|>>>|>>|\*\*|[+\-*/%&|^~!<>=?:]"#
    )

    static func tokens(in source: String) -> [Token] {
        let ns = source as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        var result: [Token] = []
        var expectsDeclarationName = false

        tokenRegex.enumerateMatches(
            in: source,
            range: fullRange
        ) { match, _, _ in
            guard let match else { return }

            let range = match.range
            let value = ns.substring(with: range)
            let lower = value.lowercased()

            let color: NSColor?

            if value.hasPrefix("//") || value.hasPrefix("/*") {
                color = .systemGreen
            } else if value.hasPrefix("\"") {
                color = .systemRed
            } else if value.hasPrefix("`") {
                color = .systemOrange
            } else if value.hasPrefix("$") {
                color = .systemTeal
            } else if value.first?.isNumber == true {
                color = .systemBlue
            } else if dataTypeSet.contains(lower) {
                color = .systemPurple
            } else if keywordSet.contains(lower) {
                color = .systemPink
            } else if value.range(
                of: #"^[A-Za-z_][A-Za-z0-9_$]*$"#,
                options: .regularExpression
            ) != nil {
                color = expectsDeclarationName ? .systemTeal : nil
            } else {
                color = .systemIndigo
            }

            if let color {
                result.append(Token(range: range, color: color))
            }

            if declarationKeywords.contains(lower) {
                expectsDeclarationName = true
            } else if value.range(
                of: #"^[A-Za-z_][A-Za-z0-9_$]*$"#,
                options: .regularExpression
            ) != nil {
                expectsDeclarationName = false
            } else if value == ";" {
                expectsDeclarationName = false
            }
        }

        return result
    }
}

struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var fontSize: Double

    @Binding var findPresented: Bool
    @Binding var findQuery: String
    @Binding var replacement: String
    @Binding var nextRevision: Int
    @Binding var previousRevision: Int
    @Binding var replaceRevision: Int
    @Binding var replaceAllRevision: Int
    var jumpRequest: JumpRequest?
    var isActive = true
    var focusRequest: UUID? = nil
    var isHDL = true
    var wrapsLines = true
    var onCursor: ((Int, Int) -> Void)? = nil

    let font: NSFont

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSView {
        let scroll = NSTextView.scrollableTextView()

        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true

        // E06/E09/E10 verified explicit TextKit 1 on the owner Mac.
        // Our syntax and find engines already use NSLayoutManager.
        let tv = NSTextView(usingTextLayoutManager: false)
        scroll.documentView = tv

        tv.delegate = context.coordinator
        context.coordinator.installFontShortcuts(for: tv)
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.allowsUndo = true

        tv.font = font
        tv.textColor = .textColor
        tv.backgroundColor = .textBackgroundColor
        tv.insertionPointColor = .controlAccentColor
        tv.drawsBackground = true
        tv.textContainerInset = NSSize(width: 12, height: 12)

        tv.string = text

        // Match the proven AppKit rendering configuration.
        tv.frame = NSRect(origin: .zero, size: scroll.contentSize)

        tv.minSize = NSSize(
            width: 0,
            height: scroll.contentSize.height
        )

        tv.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )

        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]

        tv.textContainer?.containerSize = NSSize(
            width: scroll.contentSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )

        tv.textContainer?.widthTracksTextView = true
        configureWrapping(tv, scroll: scroll)
        let gutter = EditorLineGutter(scroll: scroll, editor: tv)
        let host = EditorGutterHost(scroll: scroll, gutter: gutter)
        context.coordinator.scroll = scroll
        context.coordinator.gutter = gutter
        context.coordinator.lastActive = isActive
        context.coordinator.lastFocusRequest = isActive ? focusRequest : nil
        context.coordinator.lineMap = EditorLineMap(text)
        let request = focusRequest

        DispatchQueue.main.async {
            context.coordinator.highlight(in: tv)
            if context.coordinator.parent.isActive {
                if let request, context.coordinator.parent.focusRequest == request,
                   !context.coordinator.parent.findPresented {
                    tv.window?.makeFirstResponder(tv)
                }
                context.coordinator.publishCursor(tv)
            }
        }

        return host
    }

    func updateNSView(_ host: NSView, context: Context) {
        guard let scroll = context.coordinator.scroll,
              let tv = scroll.documentView as? NSTextView else {
            return
        }

        let languageChanged = context.coordinator.parent.isHDL != isHDL
        context.coordinator.parent = self

        if languageChanged {
            context.coordinator.invalidateBrackets()
            context.coordinator.highlight(in: tv)
            context.coordinator.publishCursor(tv)
        }

        if tv.string != text {
            let previous = tv.selectedRange()
            tv.string = text
            let limit = (text as NSString).length
            let start = min(previous.location, limit)
            tv.setSelectedRange(NSRange(location: start, length: min(previous.length, limit - start)))
            context.coordinator.documentUndo.removeAllActions()
            context.coordinator.lineMap = EditorLineMap(text)
            context.coordinator.invalidateBrackets()
            context.coordinator.gutter?.invalidateLines()
            context.coordinator.highlight(in: tv)
            context.coordinator.publishCursor(tv)
        }

        if tv.font != font { tv.font = font }
        if tv.textContainer?.widthTracksTextView != wrapsLines { configureWrapping(tv, scroll: scroll) }

        let becameActive = isActive && !context.coordinator.lastActive
        let requestedFocus = isActive && focusRequest != nil && focusRequest != context.coordinator.lastFocusRequest
        context.coordinator.lastFocusRequest = isActive ? focusRequest : nil
        if becameActive || requestedFocus {
            let request = requestedFocus ? focusRequest : nil
            DispatchQueue.main.async {
                guard context.coordinator.parent.isActive else { return }
                if let request, context.coordinator.parent.focusRequest == request,
                   !context.coordinator.parent.findPresented {
                    tv.window?.makeFirstResponder(tv)
                }
                context.coordinator.publishCursor(tv)
            }
        }
        context.coordinator.lastActive = isActive
        if isActive, let request = jumpRequest, context.coordinator.lastJumpToken != request.token {
            let range = context.coordinator.lineMap.range(forLine: request.line)
            tv.setSelectedRange(range)
            tv.scrollRangeToVisible(range)
            context.coordinator.lastJumpToken = request.token
            context.coordinator.publishCursor(tv)
            DispatchQueue.main.async {
                if context.coordinator.parent.isActive,
                   context.coordinator.parent.focusRequest != nil { tv.window?.makeFirstResponder(tv) }
            }
        }
        context.coordinator.gutter?.needsDisplay = true
        if !isActive { return }

        context.coordinator.scheduleFindUpdate(
            in: tv,
            isPresented: findPresented,
            query: findQuery,
            replacement: replacement,
            next: nextRevision,
            previous: previousRevision,
            replace: replaceRevision,
            replaceAll: replaceAllRevision
        )
    }

    private func configureWrapping(_ tv: NSTextView, scroll: NSScrollView) {
        tv.isHorizontallyResizable = !wrapsLines
        tv.autoresizingMask = wrapsLines ? [.width] : []
        tv.textContainer?.widthTracksTextView = wrapsLines
        tv.textContainer?.containerSize = NSSize(
            width: wrapsLines ? scroll.contentSize.width : CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        if wrapsLines {
            tv.frame.size.width = scroll.contentSize.width
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let documentUndo = UndoManager()
        weak var scroll: NSScrollView?
        weak var gutter: EditorLineGutter?
        var lastActive = false
        var lastFocusRequest: UUID?
        var lineMap = EditorLineMap("")
        func undoManager(for view: NSTextView) -> UndoManager? { documentUndo }
        private var cursorUpdatePending = false
        private var bracketIndex: HDLBracketIndex?
        private var bracketIndexBuilt = false
        private var bracketRanges: [NSRange] = []
        private var bracketClearRequired = false

        func invalidateBrackets() {
            bracketIndex = nil
            bracketIndexBuilt = false
            bracketClearRequired = true
        }

        private func brackets(in view: NSTextView) -> HDLBracketIndex? {
            guard parent.isHDL else { return nil }
            if !bracketIndexBuilt {
                bracketIndex = HDLBracketIndex(view.string)
                bracketIndexBuilt = true
            }
            return bracketIndex
        }

        private func renderBrackets(in view: NSTextView) {
            guard let layout = view.layoutManager else { return }
            let length = (view.string as NSString).length
            let next = brackets(in: view)?.matchingRanges(at: view.selectedRange()) ?? []
            guard bracketClearRequired || next != bracketRanges else { return }
            if bracketRanges.isEmpty && next.isEmpty {
                bracketClearRequired = false
                return
            }
            let clearing = bracketClearRequired
                ? [NSRange(location: 0, length: length)] : bracketRanges
            for range in clearing where range.length > 0 && NSMaxRange(range) <= length {
                layout.removeTemporaryAttribute(.underlineStyle, forCharacterRange: range)
                layout.removeTemporaryAttribute(.underlineColor, forCharacterRange: range)
            }
            bracketClearRequired = false
            bracketRanges = next
            for range in next {
                layout.addTemporaryAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, forCharacterRange: range)
                layout.addTemporaryAttribute(.underlineColor, value: NSColor.controlAccentColor, forCharacterRange: range)
            }
            view.needsDisplay = true
        }

        private func handleBracketKey(_ character: String, in view: NSTextView) -> Bool {
            guard parent.isHDL, !view.hasMarkedText(), view.isEditable,
                  let edit = brackets(in: view)?.edit(for: character, selection: view.selectedRange()) else { return false }
            if let replacement = edit.replacement {
                let original = view.selectedRange()
                let before = (view.string as NSString).length
                view.insertText(replacement, replacementRange: original)
                // Do not reposition the caret if native insertion was rejected.
                guard (view.string as NSString).length == before - original.length + (replacement as NSString).length else { return true }
            }
            guard NSMaxRange(edit.selection) <= (view.string as NSString).length else { return true }
            view.setSelectedRange(edit.selection)
            publishCursor(view)
            return true
        }

        /// Selection changes can be delivered synchronously by AppKit during
        /// updateNSView (diagnostic jumps, reloads, or layout changes).
        /// Coalesce status-only publication and read the latest selection
        /// after SwiftUI finishes its current update. Never defer text edits.
        func publishCursor(_ view: NSTextView) {
            guard !cursorUpdatePending else { return }
            cursorUpdatePending = true
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self else { return }
                self.cursorUpdatePending = false
                guard let view, view.window != nil,
                      self.scroll?.documentView === view,
                      self.parent.isActive else { return }
                self.renderBrackets(in: view)
                let p = self.lineMap.position(at: view.selectedRange().location)
                self.parent.onCursor?(p.line, p.column)
            }
        }
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            publishCursor(view)
        }
        func textView(_ textView: NSTextView, completions words: [String], forPartialWordRange range: NSRange, indexOfSelectedItem index: UnsafeMutablePointer<Int>?) -> [String] {
            guard parent.isHDL else { return words }
            let prefix = (textView.string as NSString).substring(with: range)
            let pool = Set(VerilogSyntax.keywords + VerilogSyntax.tasks + words)
            return pool.filter { $0.hasPrefix(prefix) && $0 != prefix }.sorted()
        }

        var parent: CodeEditor
        private var highlightWork: DispatchWorkItem?
        private var findUpdateWork: DispatchWorkItem?
        var lastJumpToken: UUID?
        private var fontKeyMonitor: Any?
        let findEngine = EditorFindReplaceEngine()

        init(_ parent: CodeEditor) {
            self.parent = parent
        }

        func scheduleFindUpdate(
            in textView: NSTextView,
            isPresented: Bool,
            query: String,
            replacement: String,
            next: Int,
            previous: Int,
            replace: Int,
            replaceAll: Int
        ) {
            findUpdateWork?.cancel()

            let work = DispatchWorkItem { [weak self, weak textView] in
                guard let self, let textView else { return }

                self.findEngine.update(
                    textView: textView,
                    isPresented: isPresented,
                    query: query,
                    replacement: replacement,
                    next: next,
                    previous: previous,
                    replace: replace,
                    replaceAll: replaceAll
                )

                self.findUpdateWork = nil
            }

            findUpdateWork = work
            DispatchQueue.main.async(execute: work)
        }

        func installFontShortcuts(for textView: NSTextView) {
            guard fontKeyMonitor == nil else { return }

            fontKeyMonitor = NSEvent.addLocalMonitorForEvents(
                matching: .keyDown
            ) { [weak self, weak textView] event in

                guard
                    let self,
                    let textView,
                    event.window === textView.window,
                    textView.window?.firstResponder === textView
                else {
                    return event
                }

                let flags = event.modifierFlags
                    .intersection(.deviceIndependentFlagsMask)

                let command = flags.contains(.command)
                let option = flags.contains(.option)
                let shift = flags.contains(.shift)
                let control = flags.contains(.control)

                if control && !command && !option && event.keyCode == 49 {
                    textView.complete(nil)
                    return nil
                }
                guard !control else { return event }

                // Explicit typed delimiters only; preserve paste, IME,
                // command shortcuts, and ordinary text-file editing.
                if !command && !option, let character = event.characters,
                   ["(", ")", "[", "]", "{", "}"].contains(character),
                   self.handleBracketKey(character, in: textView) {
                    return nil
                }

                // Option + Delete: delete backwards on this line only.
                if option && !command && event.keyCode == 51 {
                    self.deletePreviousWordOnCurrentLine(in: textView)
                    return nil
                }

                // Option + Up / Down: move selected line block.
                if option && !command && !shift {
                    if event.keyCode == 126 {
                        self.moveSelectedLines(in: textView, direction: -1)
                        return nil
                    }

                    if event.keyCode == 125 {
                        self.moveSelectedLines(in: textView, direction: 1)
                        return nil
                    }
                }

                // Tab / Shift + Tab.
                if event.keyCode == 48 && !command && !option {
                    self.changeIndentation(in: textView, outdent: shift)
                    return nil
                }

                // Cmd + /: toggle comments.
                if command && !option && event.keyCode == 44 {
                    self.toggleLineComments(in: textView)
                    return nil
                }

                // Cmd + Shift + D: duplicate selected lines.
                if command && shift && !option && event.keyCode == 2 {
                    self.duplicateSelectedLines(in: textView)
                    return nil
                }

                // Cmd + L: select current line.
                if command && !shift && !option && event.keyCode == 37 {
                    self.selectCurrentLine(in: textView)
                    return nil
                }

                // Font size shortcuts.
                if command && !option {
                    let current = self.parent.fontSize

                    switch event.keyCode {
                    case 24: // Cmd + =
                        self.parent.fontSize = min(current + 1, 32.0)
                        return nil
                    case 27: // Cmd + -
                        self.parent.fontSize = max(current - 1, 8.0)
                        return nil
                    case 29: // Cmd + 0
                        self.parent.fontSize = 13.0
                        return nil
                    default:
                        break
                    }
                }

                // Cmd+F opens the integrated Find bar.
                // Cmd+Option+F is deliberately not intercepted.
                if command && !option && !shift && event.keyCode == 3 {
                    DispatchQueue.main.async {
                        self.parent.findPresented = true
                    }
                    return nil
                }

                // Cmd+G / Cmd+Shift+G navigate search results.
                if command && !option && event.keyCode == 5 {
                    if shift {
                        DispatchQueue.main.async {
                            self.parent.previousRevision += 1
                        }
                    } else {
                        DispatchQueue.main.async {
                            self.parent.nextRevision += 1
                        }
                    }
                    return nil
                }

                // Leave Cmd+A, Cmd+Z and Cmd+Shift+Z native.
                return event
            }
        }


        private func deletePreviousWordOnCurrentLine(
            in textView: NSTextView
        ) {
            let source = textView.string as NSString
            let selection = textView.selectedRange()

            // A selected range should be deleted normally.
            if selection.length > 0 {
                textView.insertText("", replacementRange: selection)
                return
            }

            let cursor = min(selection.location, source.length)
            guard cursor > 0 else { return }

            let line = source.lineRange(
                for: NSRange(location: cursor, length: 0)
            )
            let lineStart = line.location

            guard cursor > lineStart else { return }

            func isHorizontalWhitespace(_ c: unichar) -> Bool {
                c == 32 || c == 9
            }

            func isWordCharacter(_ c: unichar) -> Bool {
                (c >= 48 && c <= 57) ||
                (c >= 65 && c <= 90) ||
                (c >= 97 && c <= 122) ||
                c == 95 || c == 36
            }

            var start = cursor

            // Remove spaces/tabs before the cursor.
            while start > lineStart &&
                    isHorizontalWhitespace(source.character(at: start - 1)) {
                start -= 1
            }

            let afterWhitespace = start

            // Remove the preceding identifier or word.
            while start > lineStart &&
                    isWordCharacter(source.character(at: start - 1)) {
                start -= 1
            }

            // If immediately after punctuation, remove the preceding
            // non-whitespace token. Never cross the current line boundary.
            if start == afterWhitespace && start > lineStart {
                while start > lineStart &&
                        !isHorizontalWhitespace(source.character(at: start - 1)) {
                    start -= 1
                }
            }

            guard start < cursor else { return }

            textView.insertText(
                "",
                replacementRange: NSRange(
                    location: start,
                    length: cursor - start
                )
            )
        }

        private func selectCurrentLine(in textView: NSTextView) {
            let source = textView.string as NSString
            let cursor = min(textView.selectedRange().location, source.length)

            let range = source.lineRange(
                for: NSRange(location: cursor, length: 0)
            )

            textView.setSelectedRange(range)
            textView.scrollRangeToVisible(range)
        }

        private func duplicateSelectedLines(in textView: NSTextView) {
            let source = textView.string as NSString
            let block = selectedLineBlock(in: textView)

            guard block.length > 0 else { return }

            let blockText = source.substring(with: block)
            let needsLeadingNewline = !blockText.hasSuffix("\n")
            let insertion = needsLeadingNewline
                ? "\n" + blockText
                : blockText

            let insertionPoint = NSMaxRange(block)

            textView.insertText(
                insertion,
                replacementRange: NSRange(
                    location: insertionPoint,
                    length: 0
                )
            )

            let newBlockStart = insertionPoint + (needsLeadingNewline ? 1 : 0)
            let newLength = (blockText as NSString).length
            let totalLength = (textView.string as NSString).length
            let safeLength = min(newLength, totalLength - newBlockStart)

            textView.setSelectedRange(
                NSRange(location: newBlockStart, length: safeLength)
            )
            textView.scrollRangeToVisible(
                NSRange(location: newBlockStart, length: safeLength)
            )
        }

        private func moveSelectedLines(
            in textView: NSTextView,
            direction: Int
        ) {
            let source = textView.string as NSString
            let block = selectedLineBlock(in: textView)

            guard block.length > 0 else { return }

            let adjacent: NSRange

            if direction < 0 {
                guard block.location > 0 else { return }

                adjacent = source.lineRange(
                    for: NSRange(location: block.location - 1, length: 0)
                )
            } else {
                guard NSMaxRange(block) < source.length else { return }

                adjacent = source.lineRange(
                    for: NSRange(location: NSMaxRange(block), length: 0)
                )
            }

            let blockText = source.substring(with: block)
            let adjacentText = source.substring(with: adjacent)

            let replacement = direction < 0
                ? blockText + adjacentText
                : adjacentText + blockText

            let combined = NSRange(
                location: min(block.location, adjacent.location),
                length: block.length + adjacent.length
            )

            textView.insertText(
                replacement,
                replacementRange: combined
            )

            let newStart = direction < 0
                ? block.location - adjacent.length
                : block.location + adjacent.length

            let updatedLength = (textView.string as NSString).length
            let safeStart = max(0, min(newStart, updatedLength))
            let safeLength = min(block.length, updatedLength - safeStart)

            textView.setSelectedRange(
                NSRange(location: safeStart, length: safeLength)
            )
            textView.scrollRangeToVisible(
                NSRange(location: safeStart, length: safeLength)
            )
        }

        deinit {
            if let fontKeyMonitor {
                NSEvent.removeMonitor(fontKeyMonitor)
            }
        }


        private func selectedLineBlock(in textView: NSTextView) -> NSRange {
            let source = textView.string as NSString
            let selection = textView.selectedRange()
            let start = min(selection.location, source.length)

            let first = source.lineRange(
                for: NSRange(location: start, length: 0)
            )

            let lastPosition = selection.length > 0
                ? min(NSMaxRange(selection) - 1, source.length)
                : start

            let last = source.lineRange(
                for: NSRange(location: lastPosition, length: 0)
            )

            return NSRange(
                location: first.location,
                length: NSMaxRange(last) - first.location
            )
        }

        private func replaceSelectedLines(
            in textView: NSTextView,
            transform: (String) -> String
        ) {
            let source = textView.string as NSString
            let block = selectedLineBlock(in: textView)
            let replacement = transform(source.substring(with: block))

            textView.insertText(
                replacement,
                replacementRange: block
            )

            textView.setSelectedRange(
                NSRange(
                    location: block.location,
                    length: (replacement as NSString).length
                )
            )
        }

        private func toggleLineComments(in textView: NSTextView) {
            replaceSelectedLines(in: textView) { block in
                var lines = block.components(separatedBy: "\n")

                let nonEmpty = lines.filter {
                    !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                }

                let uncomment = !nonEmpty.isEmpty && nonEmpty.allSatisfy { line in
                    let indent = line.prefix {
                        $0 == " " || $0 == "\t"
                    }
                    return line.dropFirst(indent.count).hasPrefix("//")
                }

                for index in lines.indices {
                    let line = lines[index]
                    let indent = String(line.prefix {
                        $0 == " " || $0 == "\t"
                    })
                    let content = String(line.dropFirst(indent.count))

                    guard !content.isEmpty else { continue }

                    if uncomment {
                        if content.hasPrefix("//") {
                            var remainder = String(content.dropFirst(2))
                            if remainder.hasPrefix(" ") {
                                remainder.removeFirst()
                            }
                            lines[index] = indent + remainder
                        }
                    } else {
                        lines[index] = indent + "// " + content
                    }
                }

                return lines.joined(separator: "\n")
            }
        }

        private func changeIndentation(
            in textView: NSTextView,
            outdent: Bool
        ) {
            let selection = textView.selectedRange()

            if selection.length == 0 {
                guard !outdent else { return }
                textView.insertText(
                    "    ",
                    replacementRange: selection
                )
                return
            }

            replaceSelectedLines(in: textView) { block in
                let lines = block.components(separatedBy: "\n")

                return lines.map { line in
                    if !outdent {
                        return "    " + line
                    }

                    if line.hasPrefix("    ") {
                        return String(line.dropFirst(4))
                    }

                    if line.hasPrefix("\t") {
                        return String(line.dropFirst())
                    }

                    let spaces = line.prefix { $0 == " " }.count
                    return String(line.dropFirst(min(4, spaces)))
                }
                .joined(separator: "\n")
            }
        }

        func textView(
            _ textView: NSTextView,
            doCommandBy commandSelector: Selector
        ) -> Bool {
            guard commandSelector == #selector(NSResponder.insertNewline(_:))
            else {
                return false
            }

            let source = textView.string as NSString
            let selection = textView.selectedRange()
            let location = min(selection.location, source.length)

            let lineRange = source.lineRange(
                for: NSRange(location: location, length: 0)
            )
            let currentLine = source.substring(with: lineRange)
            let trimmedLine = currentLine.trimmingCharacters(
                in: .whitespacesAndNewlines
            )

            var leadingWhitespace = ""
            for character in currentLine {
                if character == " " || character == "\t" {
                    leadingWhitespace.append(character)
                } else {
                    break
                }
            }

            // Find the latest module declaration before the cursor.
            let prefix = source.substring(to: location) as NSString
            let moduleRegex = try! NSRegularExpression(
                pattern: #"(?m)^\s*module\b"#
            )
            let moduleMatches = moduleRegex.matches(
                in: prefix as String,
                range: NSRange(location: 0, length: prefix.length)
            )

            var moduleIndent = ""
            var insideModulePorts = false

            if let lastModule = moduleMatches.last {
                let moduleLineRange = prefix.lineRange(
                    for: lastModule.range
                )
                let moduleLine = prefix.substring(
                    with: moduleLineRange
                )

                moduleIndent = String(
                    moduleLine.prefix {
                        $0 == " " || $0 == "\t"
                    }
                )

                let headerStart = moduleLineRange.location
                let header = prefix.substring(
                    from: headerStart
                )

                let openCount = header.filter { $0 == "(" }.count
                let closeCount = header.filter { $0 == ")" }.count

                insideModulePorts = openCount > closeCount
            }

            var nextIndent = leadingWhitespace

            // A closing ");" returns to the module declaration level.
            if trimmedLine.hasSuffix(");") {
                nextIndent = moduleIndent
            } else if insideModulePorts {
                // Port declarations are one level inside the module header.
                nextIndent = moduleIndent + "    "
            } else {
                let closingPattern =
                    #"^(endmodule|endcase|endfunction|endtask|endgenerate|end|join_any|join_none|join)\b"#

                let isClosingLine = trimmedLine.range(
                    of: closingPattern,
                    options: .regularExpression
                ) != nil

                if isClosingLine {
                    if nextIndent.hasSuffix("    ") {
                        nextIndent.removeLast(4)
                    } else if nextIndent.hasSuffix("\t") {
                        nextIndent.removeLast()
                    }
                } else {
                    let opensBlock =
                        trimmedLine.range(
                            of: #"\b(begin|generate|fork)\s*$"#,
                            options: .regularExpression
                        ) != nil
                        || trimmedLine.range(
                            of: #"\b(case|casex|casez)\b.*\)\s*$"#,
                            options: .regularExpression
                        ) != nil
                        || trimmedLine.range(
                            of: #"^(function|task)\b"#,
                            options: .regularExpression
                        ) != nil

                    if opensBlock {
                        nextIndent += "    "
                    }
                }
            }

            textView.insertText(
                "\n" + nextIndent,
                replacementRange: selection
            )

            return true
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else {
                return
            }

            // Text must reach the document synchronously before Save, Run or close.
            if parent.text != tv.string { parent.text = tv.string }
            lineMap = EditorLineMap(tv.string)
            invalidateBrackets()
            // The shared gutter observes NSText.didChangeNotification directly.
            publishCursor(tv)
            scheduleHighlight(in: tv)
        }

        private func scheduleHighlight(in tv: NSTextView) {
            highlightWork?.cancel()

            let work = DispatchWorkItem { [weak self, weak tv] in
                guard let self, let tv else { return }
                self.highlight(in: tv)
            }

            highlightWork = work
            DispatchQueue.main.asyncAfter(
                deadline: .now() + 0.08,
                execute: work
            )
        }

        func highlight(in tv: NSTextView) {
            guard let layoutManager = tv.layoutManager else {
                return
            }

            let source = tv.string
            let ns = source as NSString
            let fullRange = NSRange(location: 0, length: ns.length)

            guard fullRange.length > 0 else {
                return
            }

            layoutManager.removeTemporaryAttribute(
                .foregroundColor,
                forCharacterRange: fullRange
            )

            layoutManager.addTemporaryAttribute(
                .foregroundColor,
                value: NSColor.textColor,
                forCharacterRange: fullRange
            )

            for token in (parent.isHDL ? VerilogSyntax.tokens(in: source) : [])
            where NSIntersectionRange(token.range, fullRange).length > 0 {
                layoutManager.addTemporaryAttribute(
                    .foregroundColor,
                    value: token.color,
                    forCharacterRange: token.range
                )
            }

            findEngine.render(in: tv)
            tv.needsDisplay = true
        }
    }
}

// Historical failing ruler retained only for diagnostic experiments E03/E05/E07/E08.
final class LineNumberRuler: NSRulerView {
    weak var textView: NSTextView?
    private var lineStarts: [Int] = [0]
    private var dirty = true

    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView; ruleThickness = 48
    }
    required init(coder: NSCoder) { fatalError("not used") }

    func invalidateLines() { dirty = true; needsDisplay = true }

    private func rebuild() {
        dirty = false
        lineStarts = EditorLineMap(textView?.string ?? "").starts
    }
    private func lineNumber(at loc: Int) -> Int {
        var lo = 0, hi = lineStarts.count - 1
        while lo < hi { let mid = (lo + hi + 1) / 2; if lineStarts[mid] <= loc { lo = mid } else { hi = mid - 1 } }
        return lo + 1
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let tv = textView, let lm = tv.layoutManager, let tc = tv.textContainer, let sv = scrollView else { return }
        if dirty { rebuild() }
        NSColor.controlBackgroundColor.setFill(); rect.fill()
        NSColor.separatorColor.setFill(); NSRect(x: bounds.maxX - 1, y: rect.minY, width: 1, height: rect.height).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: NSColor.secondaryLabelColor]
        let visible = sv.contentView.bounds, origin = tv.textContainerOrigin
        func draw(_ n: Int, _ frag: NSRect) {
            let s = "\(n)" as NSString, size = s.size(withAttributes: attrs)
            s.draw(at: NSPoint(x: ruleThickness - size.width - 8, y: frag.minY + origin.y - visible.minY + (frag.height - size.height) / 2), withAttributes: attrs)
        }
        if (tv.string as NSString).length == 0 { draw(1, NSRect(x: 0, y: 0, width: 0, height: (tv.font?.boundingRectForFont.height ?? 14))); return }
        let glyphRange = lm.glyphRange(forBoundingRect: visible, in: tc)
        var g = glyphRange.location
        while g < NSMaxRange(glyphRange) {
            var lineRange = NSRange()
            let frag = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: &lineRange)
            let ci = lm.characterIndexForGlyph(at: lineRange.location)
            let n = lineNumber(at: ci)
            if lineStarts[n - 1] == ci { draw(n, frag) }
            g = NSMaxRange(lineRange)
        }
        let extra = lm.extraLineFragmentRect
        if extra.height > 0 { draw(lineStarts.count, extra) }
    }
}

/// The production gutter is a sibling of the scroll view, never an NSRulerView.
/// Keep the proven TextKit 1 engine and use its actual visual line fragments.
/// Drawing is explicitly clipped even if the system does not clip NSViews.
final class EditorLineGutter: NSView {
    private weak var editor: NSTextView?
    private weak var scroller: NSScrollView?
    private var lineMap: EditorLineMap

    override var isFlipped: Bool { true }

    init(scroll: NSScrollView, editor: NSTextView) {
        self.editor = editor
        self.scroller = scroll
        self.lineMap = EditorLineMap(editor.string)
        super.init(frame: .zero)
        scroll.contentView.postsBoundsChangedNotifications = true
        scroll.contentView.postsFrameChangedNotifications = true
        editor.postsFrameChangedNotifications = true
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(invalidateGeometry(_:)), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        nc.addObserver(self, selector: #selector(invalidateGeometry(_:)), name: NSView.frameDidChangeNotification, object: scroll.contentView)
        nc.addObserver(self, selector: #selector(invalidateGeometry(_:)), name: NSView.frameDidChangeNotification, object: editor)
        nc.addObserver(self, selector: #selector(invalidateText(_:)), name: NSText.didChangeNotification, object: editor)
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { nil }

    @objc private func invalidateGeometry(_ note: Notification) { needsDisplay = true }
    @objc private func invalidateText(_ note: Notification) { invalidateLines() }

    /// Also called for programmatic disk reloads, which may not emit didChange.
    func invalidateLines() {
        lineMap = EditorLineMap(editor?.string ?? "")
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSBezierPath(rect: bounds).addClip()
        NSColor.controlBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
        NSColor.separatorColor.setFill()
        NSRect(x: bounds.maxX - 1, y: bounds.minY, width: 1, height: bounds.height).fill()
        guard let tv = editor, let scroll = scroller,
              tv.window != nil, tv.window === window,
              tv.textLayoutManager == nil,
              let lm = tv.layoutManager, let tc = tv.textContainer,
              scroll.contentSize.width > 0, bounds.height > 0 else { return }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        let origin = tv.textContainerOrigin
        let visible = tv.visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
        func drawNumber(_ number: Int, fragment: NSRect) {
            let label = "\(number)" as NSString
            let size = label.size(withAttributes: attrs)
            let center = tv.convert(NSPoint(x: 0, y: fragment.midY + origin.y), to: self).y
            let y = center - size.height / 2
            guard y + size.height >= bounds.minY, y <= bounds.maxY else { return }
            label.draw(at: NSPoint(x: bounds.maxX - size.width - 8, y: y), withAttributes: attrs)
        }
        if tv.string.isEmpty {
            drawNumber(1, fragment: NSRect(x: 0, y: 0, width: 0, height: lm.defaultLineHeight(for: tv.font ?? .monospacedSystemFont(ofSize: 13, weight: .regular))))
            return
        }
        let glyphs = lm.glyphRange(forBoundingRect: visible, in: tc)
        lm.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, glyphRange, _ in
            guard glyphRange.length > 0 else { return }
            let character = lm.characterIndexForGlyph(at: glyphRange.location)
            let position = self.lineMap.position(at: character)
            if position.column == 1 { drawNumber(position.line, fragment: rect) }
        }
        if lm.extraLineFragmentTextContainer === tc,
           lm.extraLineFragmentRect.height > 0,
           lineMap.starts.last == lineMap.length {
            drawNumber(lineMap.starts.count, fragment: lm.extraLineFragmentRect)
        }
    }
}

/// Non-overlapping constraints reserve the gutter's own 48 points.
/// Shared by the production editor and diagnostic experiments E09/E10.
final class EditorGutterHost: NSView {
    init(scroll: NSScrollView, gutter: EditorLineGutter) {
        super.init(frame: .zero)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        gutter.translatesAutoresizingMaskIntoConstraints = false
        addSubview(gutter)
        addSubview(scroll)
        NSLayoutConstraint.activate([
            gutter.leadingAnchor.constraint(equalTo: leadingAnchor),
            gutter.topAnchor.constraint(equalTo: topAnchor),
            gutter.bottomAnchor.constraint(equalTo: bottomAnchor),
            gutter.widthAnchor.constraint(equalToConstant: 48),
            scroll.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
    required init?(coder: NSCoder) { nil }
}

