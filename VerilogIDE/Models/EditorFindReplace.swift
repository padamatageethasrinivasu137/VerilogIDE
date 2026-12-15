
import SwiftUI
import AppKit
import Dispatch
import VerilogIDECore

enum EditorFindReplaceMode: String {
    case find = "Find"
    case replace = "Replace"
}

struct EditorFindReplaceBar: View {
    @Binding var isPresented: Bool
    @Binding var mode: EditorFindReplaceMode
    @Binding var query: String
    @Binding var replacement: String
    @Binding var nextRevision: Int
    @Binding var previousRevision: Int
    @Binding var replaceRevision: Int
    @Binding var replaceAllRevision: Int

    @Binding var caseSensitive: Bool
    @Binding var wholeWord: Bool
    let matchStatus: String
    @FocusState private var findFocused: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
            Button {
                mode = mode == .find ? .replace : .find
            } label: {
                HStack(spacing: 5) {
                    Text(mode == .find ? "Find" : "Replace")
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9))
                }
                .frame(width: 75, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(mode == .find ? "Show Replace" : "Show Find")

            TextField("Find", text: $query)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 140, idealWidth: 210, maxWidth: 260)
                .focused($findFocused)
                .onSubmit { nextRevision += 1 }

            Button {
                previousRevision += 1
            } label: {
                Image(systemName: "chevron.up")
            }
            .buttonStyle(.borderless)
            .help("Previous match")
            .disabled(query.isEmpty)

            Button {
                nextRevision += 1
            } label: {
                Image(systemName: "chevron.down")
            }
            .buttonStyle(.borderless)
            .help("Next match")
            .disabled(query.isEmpty)

            Toggle("Aa", isOn: $caseSensitive).toggleStyle(.button).help("Match case")
            Toggle("Word", isOn: $wholeWord).toggleStyle(.button).help("Match whole identifier")
            Text(matchStatus).font(.caption).foregroundStyle(.secondary).lineLimit(1)

            if mode == .replace {
                TextField("Replace with", text: $replacement)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 120, idealWidth: 170, maxWidth: 210)
                    .onSubmit { replaceRevision += 1 }

                Button("Replace") {
                    replaceRevision += 1
                }
                .disabled(query.isEmpty)

                Button("Replace All") {
                    replaceAllRevision += 1
                }
                .disabled(query.isEmpty)
            }

            Button {
                if mode == .replace {
                    mode = .find
                } else {
                    isPresented = false
                }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .help(mode == .replace ? "Close Replace" : "Close Find")

        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        }
        .onAppear { findFocused = true }
        .onExitCommand { isPresented = false }
    }
}

/// Per-editor state confined to the main queue. The AppKit coordinator's
/// delegate/representable isolation annotations vary across SDK versions;
/// enforce the shared synchronous main-queue contract at every entry point.
/// Only update() can edit text, and it is invoked by the deferred find work.
final class EditorFindReplaceEngine {
    private var search = EditorSearch("", query: "")
    private var snapshot: String?
    private var previousQuery: String?
    private var previousCase = false
    private var previousWord = false
    private var nextRevision = 0
    private var previousRevision = 0
    private var replaceRevision = 0
    private var replaceAllRevision = 0
    private var painted = false
    private var paintDirty = true
    private var paintedSelection: NSRange?

    func discardCommands(next: Int, previous: Int, replace: Int, replaceAll: Int) {
        dispatchPrecondition(condition: .onQueue(.main))
        nextRevision = next; previousRevision = previous
        replaceRevision = replace; replaceAllRevision = replaceAll
    }

    func update(textView: NSTextView, isPresented: Bool, query: String, replacement: String,
                next: Int, previous: Int, replace: Int, replaceAll: Int,
                caseSensitive: Bool, wholeWord: Bool) -> String {
        dispatchPrecondition(condition: .onQueue(.main))
        let goNext = next != nextRevision, goPrevious = previous != previousRevision
        let replaceOne = replace != replaceRevision, replaceEvery = replaceAll != replaceAllRevision
        discardCommands(next: next, previous: previous, replace: replace, replaceAll: replaceAll)
        guard isPresented else {
            clear(in: textView)
            return ""
        }

        let changedQuery = previousQuery != query || previousCase != caseSensitive || previousWord != wholeWord
        let text = textView.string
        if changedQuery || snapshot != text {
            rebuild(text, query: query, caseSensitive: caseSensitive, wholeWord: wholeWord)
        }
        var status: String?
        // Do not execute a queued destructive request against a new query.
        if changedQuery {
            if !query.isEmpty, let i = search.next(from: NSRange(location: textView.selectedRange().location, length: 0)) {
                navigate(i, in: textView)
            }
        } else if replaceEvery {
            if search.truncated {
                status = "Too many matches; narrow search"
            } else if let result = EditorSearch.replacingAll(text, query: query, replacement: replacement,
                        caseSensitive: caseSensitive, wholeWord: wholeWord) {
                if result != text {
                    textView.insertText(result, replacementRange: NSRange(location: 0, length: text.utf16.count))
                }
                if textView.string == result { status = "Replaced \(search.ranges.count)" }
                rebuild(textView.string, query: query, caseSensitive: caseSensitive, wholeWord: wholeWord)
            } else if !search.ranges.isEmpty {
                status = "Replacement exceeds editor limit"
            }
        } else if replaceOne {
            let selected = textView.selectedRange()
            if search.ranges.contains(selected) {
                if replacement.utf16.count <= 16 * 1024 * 1024 - (text.utf16.count - selected.length) {
                    let expected = (text as NSString).replacingCharacters(in: selected, with: replacement)
                    textView.insertText(replacement, replacementRange: selected)
                    rebuild(textView.string, query: query, caseSensitive: caseSensitive, wholeWord: wholeWord)
                    if textView.string == expected {
                        let offset = selected.location + replacement.utf16.count
                        if let index = search.ranges.firstIndex(where: { $0.location >= offset }) {
                            navigate(index, in: textView)
                        }
                    }
                } else { status = "Replacement exceeds editor limit" }
            } else if let index = search.next(from: selected) {
                navigate(index, in: textView)
            }
        } else if goNext || goPrevious {
            if let i = search.next(from: textView.selectedRange(), backwards: goPrevious) { navigate(i, in: textView) }
        }
        render(in: textView)
        if let status { return status }
        if query.isEmpty { return "" }
        if search.truncated { return "10,000+ matches" }
        if let index = search.ranges.firstIndex(of: textView.selectedRange()) { return "\(index + 1) of \(search.ranges.count)" }
        return "\(search.ranges.count) matches"
    }

    private func rebuild(_ text: String, query: String, caseSensitive: Bool, wholeWord: Bool) {
        snapshot = text; previousQuery = query; previousCase = caseSensitive; previousWord = wholeWord
        search = EditorSearch(text, query: query, caseSensitive: caseSensitive, wholeWord: wholeWord)
        paintDirty = true
    }

    private func navigate(_ index: Int, in textView: NSTextView) {
        guard search.ranges.indices.contains(index) else { return }
        let range = search.ranges[index]
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
    }

    func render(in textView: NSTextView) {
        dispatchPrecondition(condition: .onQueue(.main))
        let length = (textView.string as NSString).length
        guard let layout = textView.layoutManager else { return }

        // A text edit can move temporary attributes before a queued search
        // rebuild. Clear the old paint once; never reuse stale match ranges.
        guard snapshot == textView.string else {
            if painted, length > 0 {
                layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: length))
                textView.needsDisplay = true
            }
            painted = false; paintDirty = true; paintedSelection = nil
            return
        }

        let selection = textView.selectedRange()
        let active = search.ranges.contains(selection) ? selection : nil
        func paint(_ range: NSRange, active: Bool) {
            guard NSMaxRange(range) <= length else { return }
            layout.addTemporaryAttribute(.backgroundColor,
                value: active ? NSColor.controlAccentColor.withAlphaComponent(0.42) : NSColor.systemYellow.withAlphaComponent(0.28),
                forCharacterRange: range)
        }
        if paintDirty {
            if painted, length > 0 {
                layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: length))
            }
            for match in search.ranges { paint(match, active: match == active) }
            let changed = painted || !search.ranges.isEmpty
            painted = !search.ranges.isEmpty
            paintDirty = false; paintedSelection = active
            if changed { textView.needsDisplay = true }
        } else if active != paintedSelection {
            // Cursor-only updates recolor at most two ranges, not all matches.
            if let old = paintedSelection { paint(old, active: false) }
            if let active { paint(active, active: true) }
            paintedSelection = active
            textView.needsDisplay = true
        }
    }

    private func clear(in textView: NSTextView) {
        search = EditorSearch("", query: "")
        snapshot = nil; previousQuery = nil
        render(in: textView)
    }
}
