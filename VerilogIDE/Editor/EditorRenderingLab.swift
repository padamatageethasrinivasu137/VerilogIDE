import SwiftUI
import AppKit
import VerilogIDECore

/// Minimal AppKit control used to distinguish an AppKit/TextKit rendering problem
/// from a problem in the production CodeEditor wrapper used by EditorPane.
private struct PlainAppKitTextViewProbe: NSViewRepresentable {
    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true

        guard let textView = scrollView.documentView as? NSTextView else {
            preconditionFailure("AppKit did not create an NSTextView document view.")
        }

        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textColor = .textColor
        textView.insertionPointColor = .controlAccentColor
        textView.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
        textView.string = """
        // Plain AppKit / TextKit rendering probe
        module mux2 (
            input  wire a,
            input  wire b,
            input  wire sel,
            output wire y
        );
            assign y = sel ? b : a;
        endmodule
        """
        textView.frame = NSRect(origin: .zero, size: scrollView.contentSize)
        textView.minSize = NSSize(width: 0, height: scrollView.contentSize.height)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(
            width: scrollView.contentSize.width,
            height: .greatestFiniteMagnitude
        )
        textView.textContainer?.widthTracksTextView = true
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {}
}

private struct ProductionEditorPreview: View {
    @State private var source = """
    // The editor wrapper currently used by EditorPane
    module mux2 (
        input  wire a,
        input  wire b,
        input  wire sel,
        output wire y
    );
        assign y = sel ? b : a;
    endmodule
    """
    @State private var fontSize = 13.0
    @State private var findPresented = false
    @State private var findQuery = ""
    @State private var replacement = ""
    @State private var nextRevision = 0
    @State private var previousRevision = 0
    @State private var replaceRevision = 0
    @State private var replaceAllRevision = 0

    var body: some View {
        CodeEditor(
            text: $source,
            fontSize: $fontSize,
            findPresented: $findPresented,
            findQuery: $findQuery,
            replacement: $replacement,
            nextRevision: $nextRevision,
            previousRevision: $previousRevision,
            replaceRevision: $replaceRevision,
            replaceAllRevision: $replaceAllRevision,
            jumpRequest: nil,
            font: .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        )
        .frame(minWidth: 600, minHeight: 360)
    }
}

#Preview("AppKit TextKit — Minimal Probe") {
    PlainAppKitTextViewProbe()
        .frame(minWidth: 600, minHeight: 360)
}

#Preview("Production EditorPane Text View") {
    ProductionEditorPreview()
        .frame(minWidth: 600, minHeight: 360)
}


// MARK: - Interactive rendering investigation (sample text only)

/// A separate window avoids modifying the production editor or open documents.
@MainActor
enum EditorRenderingLab {
    private static var window: NSWindow?

    static func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let host = NSHostingView(rootView: RenderingLabView())
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        newWindow.title = "Editor Rendering Lab"
        newWindow.isReleasedWhenClosed = false
        newWindow.minSize = NSSize(width: 850, height: 560)
        newWindow.contentView = host
        newWindow.center()
        window = newWindow
        newWindow.makeKeyAndOrderFront(nil)
    }
}

private enum RenderingExperiment: String, CaseIterable, Identifiable {
    case baseline = "E01 — Default text view"
    case emptyRuler = "E02 — Empty ruler"
    case realRuler = "E03 — Production line numbers"
    case highlightOnly = "E04 — Highlight only (no ruler)"
    case combined = "E05 — Ruler + highlighting"
    case explicitBaseline = "E06 — Explicit TextKit 1, no ruler"
    case explicitRuler = "E07 — Explicit TextKit 1 + ruler"
    case explicitCombined = "E08 — Explicit TextKit 1 + both"
    case siblingGutter = "E09 — Independent gutter, TextKit 1"
    case siblingHighlighted = "E10 — Independent gutter + highlighting"

    var id: String { rawValue }
    var explicitTextKit1: Bool {
        [.explicitBaseline, .explicitRuler, .explicitCombined, .siblingGutter, .siblingHighlighted].contains(self)
    }
    var usesRealRuler: Bool {
        [.realRuler, .combined, .explicitRuler, .explicitCombined].contains(self)
    }
    var usesIndependentGutter: Bool { self == .siblingGutter || self == .siblingHighlighted }
    var usesHighlight: Bool {
        [.highlightOnly, .combined, .explicitCombined, .siblingHighlighted].contains(self)
    }
}

@MainActor
private final class RenderingLabModel: ObservableObject {
    @Published private(set) var runID = UUID()
    @Published private(set) var report = ""
    @Published private(set) var experiment: RenderingExperiment = .baseline
    weak var scroll: NSScrollView?
    weak var gutter: LabIndependentGutter?

    func run(_ mode: RenderingExperiment) {
        experiment = mode
        runID = UUID()
        scroll = nil
        gutter = nil
    }

    /// Defer published-state changes outside NSViewRepresentable construction.
    /// Discard late snapshots belonging to a previously selected experiment.
    func append(_ text: String, run id: UUID) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.runID == id else { return }
            self.report += text + "\n"
        }
    }

    func note(_ message: String) {
        report += "\nOBSERVATION [\(experiment.rawValue)]: \(message)\n"
        snapshot("manual observation", run: runID)
    }

    func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
    }

    func snapshot(_ stage: String, run id: UUID, inspectGlyphs: Bool = false) {
        guard runID == id, let scroll, let tv = scroll.documentView as? NSTextView else { return }
        // Accessing layoutManager on TextKit 2 forces compatibility mode.
        // Normal snapshots deliberately never access that API.
        let engine = tv.textLayoutManager == nil ? "TextKit 1 / legacy" : "TextKit 2"
        let container = tv.textContainer
        let engineAfter = tv.textLayoutManager == nil ? "TextKit 1 / legacy" : "TextKit 2"
        var lines = [
            "\n[\(experiment.rawValue)] \(stage)",
            "engine=\(engine); after reading textContainer=\(engineAfter)",
            "characters=\(tv.string.utf16.count); selection=\(NSStringFromRange(tv.selectedRange()))",
            "scroll.frame=\(NSStringFromRect(scroll.frame)); contentSize=\(NSStringFromSize(scroll.contentSize))",
            "clip.frame=\(NSStringFromRect(scroll.contentView.frame)); clip.bounds=\(NSStringFromRect(scroll.contentView.bounds))",
            "text.frame=\(NSStringFromRect(tv.frame)); text.bounds=\(NSStringFromRect(tv.bounds)); visible=\(NSStringFromRect(tv.visibleRect))",
            "container=\(container.map { NSStringFromSize($0.containerSize) } ?? "nil"); tracksWidth=\(container?.widthTracksTextView ?? false)",
            "rulerVisible=\(scroll.rulersVisible); ruler.frame=\(scroll.verticalRulerView.map { NSStringFromRect($0.frame) } ?? "nil")",
            "hidden=\(tv.isHiddenOrHasHiddenAncestor); alpha=\(tv.alphaValue); window=\(tv.window != nil)",
            "appearance=\(tv.effectiveAppearance.name.rawValue); textColor=\(String(describing: tv.textColor)); background=\(String(describing: tv.backgroundColor))"
        ]
        if let gutter {
            lines.append("independent.gutter.frame=\(NSStringFromRect(gutter.frame)); independent.scroll.frame=\(NSStringFromRect(scroll.frame)); siblingOverlap=\(gutter.frame.intersects(scroll.frame))")
        }
        if inspectGlyphs {
            // Explicitly invasive, user-requested inspection; never use this to
            // measure the untouched TextKit 2 baseline.
            if tv.textLayoutManager == nil, let lm = tv.layoutManager, let container {
                lm.ensureLayout(for: container)
                let visible = tv.visibleRect.offsetBy(dx: -tv.textContainerOrigin.x, dy: -tv.textContainerOrigin.y)
                lines.append("FORCED legacy layout: glyphs=\(lm.numberOfGlyphs); visibleGlyphs=\(NSStringFromRange(lm.glyphRange(forBoundingRect: visible, in: container))); usedRect=\(NSStringFromRect(lm.usedRect(for: container)))")
                if tv.string.utf16.count > 0 {
                    let permanent = tv.textStorage?.attribute(.foregroundColor, at: 0, effectiveRange: nil)
                    let temporary = lm.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil)
                    lines.append("first glyph colors: permanent=\(String(describing: permanent)); temporary=\(String(describing: temporary))")
                }
            } else {
                lines.append("Skipped legacy glyph inspection: TextKit 2 is still active.")
            }
        }
        append(lines.joined(separator: "\n"), run: id)
    }
}

/// Candidate gutter is a sibling of the scroll view, never an NSRulerView.
/// Keep the proven TextKit 1 engine and use its actual visual line fragments.
/// Drawing is explicitly clipped even if the system does not clip NSViews.
private final class LabIndependentGutter: NSView {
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
    @objc private func invalidateText(_ note: Notification) {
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
/// No change is made to the original eight experiments.
private final class LabGutterHost: NSView {
    init(scroll: NSScrollView, gutter: LabIndependentGutter) {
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

private struct RenderingExperimentView: NSViewRepresentable {
    let experiment: RenderingExperiment
    let runID: UUID
    let model: RenderingLabModel

    func makeNSView(context: Context) -> NSView {
        let scroll = NSTextView.scrollableTextView()
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        let tv: NSTextView
        if experiment.explicitTextKit1 {
            tv = NSTextView(usingTextLayoutManager: false)
            scroll.documentView = tv
        } else {
            guard let original = scroll.documentView as? NSTextView else {
                preconditionFailure("AppKit did not create an NSTextView")
            }
            tv = original
        }

        model.scroll = scroll
        model.append("\n=== \(experiment.rawValue) | \(ProcessInfo.processInfo.operatingSystemVersionString) ===", run: runID)
        model.snapshot("factory / before configuration", run: runID)

        // Mirror the actual production editor's initial geometry and order.
        // Only the selected experiment changes the ruler and highlighting.
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.allowsUndo = true
        tv.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.textColor = .textColor
        tv.backgroundColor = .textBackgroundColor
        tv.insertionPointColor = .controlAccentColor
        tv.drawsBackground = true
        tv.textContainerInset = NSSize(width: 12, height: 12)
        tv.string = """
        // Rendering lab — scratch text only
        module mux2 (
            input wire [1:0] a,
            input wire sel,
            output wire y
        );
            assign y = a[sel];
        endmodule

        """
        tv.frame = NSRect(origin: .zero, size: scroll.contentSize)
        tv.minSize = NSSize(width: 0, height: scroll.contentSize.height)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        tv.frame.size.width = scroll.contentSize.width
        model.snapshot("configured / before ruler", run: runID)

        if experiment.usesRealRuler {
            scroll.verticalRulerView = LineNumberRuler(scrollView: scroll, textView: tv)
        } else if experiment == .emptyRuler {
            let ruler = NSRulerView(scrollView: scroll, orientation: .verticalRuler)
            ruler.clientView = tv
            ruler.ruleThickness = 48
            scroll.verticalRulerView = ruler
        }
        if experiment.usesRealRuler || experiment == .emptyRuler {
            scroll.hasVerticalRuler = true
            scroll.rulersVisible = true
        }
        let root: NSView
        if experiment.usesIndependentGutter {
            let gutter = LabIndependentGutter(scroll: scroll, editor: tv)
            model.gutter = gutter
            root = LabGutterHost(scroll: scroll, gutter: gutter)
        } else {
            root = scroll
        }
        model.snapshot("after ruler configuration", run: runID)

        DispatchQueue.main.async {
            guard model.runID == runID, model.scroll === scroll else { return }
            model.snapshot("before deferred highlighting", run: runID)
            if experiment.usesHighlight {
                // This is the production syntax color path, intentionally
                // accessing the legacy manager only in the highlight trials.
                if let lm = tv.layoutManager {
                    let range = NSRange(location: 0, length: tv.string.utf16.count)
                    lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
                    lm.addTemporaryAttribute(.foregroundColor, value: NSColor.textColor, forCharacterRange: range)
                    for token in VerilogSyntax.tokens(in: tv.string) {
                        lm.addTemporaryAttribute(.foregroundColor, value: token.color, forCharacterRange: token.range)
                    }
                    tv.needsDisplay = true
                }
            }
            model.snapshot("after deferred highlighting", run: runID)
        }
        for delay in [0.25, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard model.runID == runID, model.scroll === scroll else { return }
                model.snapshot("settled +\(delay)s", run: runID)
            }
        }
        return root
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

private struct RenderingLabView: View {
    @StateObject private var model = RenderingLabModel()
    @State private var selected: RenderingExperiment = .baseline

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Editor rendering investigation").font(.title2.bold())
            Text("Scratch text only. Select one experiment, run it, then record whether the code is visible. Each run creates a fresh text view.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Picker("Experiment", selection: $selected) {
                    ForEach(RenderingExperiment.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }.frame(maxWidth: 420)
                Button("Run experiment") { model.run(selected) }
                Spacer()
                Button("Copy full report") { model.copyReport() }
            }
            HStack {
                Text("Current: \(model.experiment.rawValue)").font(.caption.weight(.semibold))
                Spacer()
                Button("Code visible") { model.note("CODE VISIBLE") }
                Button("Code blank") { model.note("CODE BLANK") }
                Button("Partly visible") { model.note("PARTLY VISIBLE") }
            }
            HSplitView {
                RenderingExperimentView(experiment: model.experiment, runID: model.runID, model: model)
                    .id(model.runID)
                    .frame(minWidth: 350, minHeight: 250)
                ScrollView([.vertical, .horizontal]) {
                    Text(model.report)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(8)
                }.frame(minWidth: 330, minHeight: 250)
            }.border(Color.secondary.opacity(0.25))
            HStack {
                Button("Capture current layout") { model.snapshot("manual layout", run: model.runID) }
                Button("Inspect legacy glyphs") {
                    model.snapshot("manual glyph inspection", run: model.runID, inspectGlyphs: true)
                }.help("Forces legacy layout; use only after recording the original visibility.")
                Spacer()
                Text("No project files are read or written.").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(16)
    }
}
