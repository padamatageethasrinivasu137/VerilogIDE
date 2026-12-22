import AppKit
import SwiftUI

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
    }
}
