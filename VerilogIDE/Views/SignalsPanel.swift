import AppKit
import SwiftUI
import VerilogIDECore

struct SignalsPanel: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        if let info = app.lastVCD {
            SignalBrowser(activity: app.activity, info: info).id(info.id)
        } else {
            VStack(spacing: 0) {
                PanelToolbar {
                    Text("Waveforms").fontWeight(.medium)
                    Spacer()
                    inspectButton
                }
                Divider()
                PanelEmptyState(title: "No Waveform", icon: "waveform",
                    description: "Run a testbench with $dumpvars or open a VCD to inspect signals here.")
            }
        }
    }

    private var inspectButton: some View {
        Button("Open VCD…") { app.openWaveform(inspectOnly: true, chooseFile: true) }
            .controlSize(.small).disabled(app.isOpeningWaveform)
    }
}

private struct SignalBrowser: View {
    @EnvironmentObject var app: AppState
    @ObservedObject var activity: ProjectActivity
    let info: VCDInfo
    @State private var filter = ""
    @State private var selectedOnly = false
    @State private var editing = false
    @State private var cursor: UInt64 = 0
    @State private var zoom: UInt64 = 1
    @State private var start: UInt64 = 0
    @AppStorage("waveform.radix") private var radix = VCDTrace.Radix.hex

    private var span: UInt64 { max(1, info.endTime / zoom) }
    private var end: UInt64 { min(info.endTime, start &+ min(UInt64.max - start, span)) }
    private var displayed: [VCDVariable] {
        activity.signalVariables.filter { signal in
            (!activity.previewSignals && !selectedOnly || activity.selectedSignals.contains(signal.id))
                && (filter.isEmpty || signal.fullName.localizedCaseInsensitiveContains(filter))
        }
    }

    var body: some View {
        let signals = displayed
        VStack(spacing: 0) {
            PanelToolbar {
                Picker("View", selection: $activity.previewSignals) {
                    Label("Signals", systemImage: "list.bullet").tag(false)
                    Label("Trace", systemImage: "waveform.path").tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize().controlSize(.small)
                if activity.waveformIsPrevious {
                    Label("Previous run", systemImage: "clock.arrow.circlepath").foregroundStyle(.orange)
                } else if activity.waveformIsExternal {
                    Label("Opened VCD", systemImage: "doc")
                }
                Text(info.url.lastPathComponent).font(.callout.weight(.medium))
                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 165).help(info.url.path)
                Text("\(activity.selectedSignals.count) of \(activity.signalVariables.count)")
                    .monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button("GTKWave") { app.openWaveform() }
                    .disabled(app.isOpeningWaveform || activity.selectedSignals.isEmpty || activity.selectedSignals.count > 400)
                    .help("Open up to 400 selected signals in GTKWave")
                Menu {
                    Button("Open VCD…") { app.openWaveform(inspectOnly: true, chooseFile: true) }
                    Button("Read VCD Again") { app.openWaveform(vcdURL: info.url, inspectOnly: true) }
                    Button("Reveal in Finder") { app.reveal(info.url) }
                    Divider()
                    Button("Clear Waveform from Panel") { activity.clearWaveform() }
                } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Waveform actions")
            }.font(.caption).controlSize(.small)
            if let message = activity.viewerNotice {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle.fill").foregroundStyle(.orange)
                    Text(message).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button { activity.viewerNotice = nil } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel("Dismiss viewer notice")
                }.font(.caption).padding(.horizontal, 10).padding(.vertical, 4).background(.orange.opacity(0.09))
            }
            Divider()
            if activity.previewSignals {
                traceControls
            } else {
                selectionControls(signals)
            }
            Divider()
            if signals.isEmpty {
                PanelEmptyState(title: activity.previewSignals ? "No Selected Signals" : "No Matches",
                    icon: "waveform", description: "Check the filter or select signals in the list.")
            } else if activity.previewSignals {
                traceRows(signals)
            } else {
                signalList(signals)
            }
        }
        .background(Color(nsColor: WorkspaceInk.canvas))
        .onChange(of: activity.previewSignals) { _, _ in filter = ""; editing = false }
    }

    private func selectionControls(_ signals: [VCDVariable]) -> some View {
        PanelToolbar {
            TextField("Filter hierarchy", text: $filter).textFieldStyle(.roundedBorder)
                .frame(width: 160).accessibilityLabel("Filter signals by name or path")
            Toggle("Selected", isOn: $selectedOnly).toggleStyle(.button)
            Button("Select All") { activity.selectedSignals.formUnion(signals.map(\.id)) }
            Button("Deselect All") { activity.selectedSignals.subtract(signals.map(\.id)) }
            Button(editing ? "Done" : "Reorder") { editing.toggle() }
            if activity.selectedSignals.count > 400 { Text("GTKWave limit is 400").foregroundStyle(.orange) }
            Spacer()
            Text("Tick \(info.timescale ?? "unspecified")").foregroundStyle(.secondary)
        }.controlSize(.small).font(.caption)
    }

    private func signalList(_ signals: [VCDVariable]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(Array(signals.enumerated()), id: \.element.id) { index, signal in
                    HStack(spacing: 8) {
                        Toggle(isOn: Binding(get: { activity.selectedSignals.contains(signal.id) }, set: { on in
                            if on { activity.selectedSignals.insert(signal.id) }
                            else { activity.selectedSignals.remove(signal.id) }
                        })) {
                            HStack(spacing: 6) {
                                Text(signal.fullName).font(.system(.callout, design: .monospaced))
                                    .lineLimit(1).truncationMode(.middle)
                                if signal.width > 1 {
                                    Text(signal.rangeSuffix.isEmpty ? "\(signal.width) bits" : signal.rangeSuffix)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(signal.type).foregroundStyle(.secondary)
                                Text(signal.kind.rawValue.capitalized).frame(width: 58, alignment: .trailing)
                                    .help("Estimated from signal name and VCD type")
                            }.font(.caption)
                        }.toggleStyle(.checkbox)
                        if editing {
                            Button { app.moveSignal(from: IndexSet(integer: index), to: index - 1, in: signals) }
                                label: { Image(systemName: "arrow.up") }
                                .disabled(index == 0).accessibilityLabel("Move \(signal.name) up")
                            Button { app.moveSignal(from: IndexSet(integer: index), to: index + 2, in: signals) }
                                label: { Image(systemName: "arrow.down") }
                                .disabled(index == signals.count - 1).accessibilityLabel("Move \(signal.name) down")
                        }
                    }.buttonStyle(.borderless).padding(.horizontal, 12).frame(height: 25)
                        .background(index.isMultiple(of: 2) ? Color.primary.opacity(0.024) : Color.clear)
                        .help(signal.fullName)
                }
            }
        }
    }

    private var traceControls: some View {
        PanelToolbar {
            Picker("Radix", selection: $radix) {
                ForEach(VCDTrace.Radix.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.labelsHidden().fixedSize()
            Group {
                Button { zoomTo(max(1, zoom / 2)) } label: { Image(systemName: "minus.magnifyingglass") }
                    .disabled(zoom == 1).help("Zoom out")
                Button { zoomTo(zoom * 2) } label: { Image(systemName: "plus.magnifyingglass") }
                    .disabled(span <= 1 || zoom >= 1 << 40).help("Zoom in at cursor")
                Button("Fit") { zoomTo(1) }
                Button { pan(left: true) } label: { Image(systemName: "chevron.left") }
                    .disabled(start == 0).help("Earlier")
                Button { pan(left: false) } label: { Image(systemName: "chevron.right") }
                    .disabled(end >= info.endTime).help("Later")
            }.buttonStyle(.borderless)
            Text("\(start)–\(end)").foregroundStyle(.secondary)
            Label("\(cursor)", systemImage: "scope").foregroundStyle(Color(nsColor: WorkspaceInk.accent))
                .accessibilityLabel("Cursor at tick \(cursor)")
            Text("× \(info.timescale ?? "1 tick")").foregroundStyle(.secondary)
            if let cutoff = info.trace.truncatedAt {
                Label("Preview ends before \(cutoff)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).help("Use GTKWave for the complete file. No values are inferred after the limit.")
            }
        }.monospacedDigit().font(.caption).controlSize(.small)
    }

    private func zoomTo(_ factor: UInt64) {
        zoom = factor
        let newSpan = max(1, info.endTime / factor)
        start = factor == 1 ? 0 : min(info.endTime - min(info.endTime, newSpan), cursor - min(cursor, newSpan / 2))
    }

    private func pan(left: Bool) {
        let distance = max(1, span / 2)
        start = left ? start - min(start, distance) : start + min(distance, info.endTime - end)
        cursor = min(end, max(start, cursor))
    }

    private func traceRows(_ signals: [VCDVariable]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(signals) { signal in
                    let raw = info.trace.value(of: signal, at: cursor)
                    let value = raw.map { radix.format($0, width: signal.width) } ?? "—"
                    HStack(spacing: 0) {
                        Text(signal.fullName).lineLimit(1).truncationMode(.middle)
                            .frame(width: 155, alignment: .leading).help(signal.fullName)
                        Text(value).foregroundStyle(Color(nsColor: WorkspaceInk.identifier))
                            .lineLimit(1).truncationMode(.middle).frame(width: 82, alignment: .trailing)
                            .padding(.trailing, 10).help(value)
                        TraceStrip(signal: signal, trace: info.trace, start: start, end: end,
                                   radix: radix, cursor: $cursor)
                    }
                    .font(.system(.caption, design: .monospaced)).padding(.leading, 10).frame(height: 30)
                    .overlay(alignment: .bottom) { Divider().opacity(0.5) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(signal.fullName) at tick \(cursor)")
                    .accessibilityValue(value)
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: if cursor < end { cursor += 1 }
                        case .decrement: if cursor > start { cursor -= 1 }
                        @unknown default: break
                        }
                    }
                }
            }
        }
    }
}

private struct TraceStrip: View {
    let signal: VCDVariable
    let trace: VCDTrace
    let start: UInt64
    let end: UInt64
    let radix: VCDTrace.Radix
    @Binding var cursor: UInt64

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            Canvas { context, size in
                for division in 0..<10 {
                    let x = size.width * CGFloat(division) / 10
                    let grid = Path(CGRect(x: x, y: 0, width: 0.5, height: size.height))
                    context.fill(grid, with: .color(.secondary.opacity(0.30)))
                }
                draw(&context, width: size.width)
            }
            Rectangle().fill(Color(nsColor: WorkspaceInk.accent)).frame(width: 1.5)
                .offset(x: max(0, min(width - 1.5, x(cursor, width))))
        }
        .overlay {
            GeometryReader { proxy in
                Color.clear.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        let ratio = max(0, min(1, drag.location.x / max(1, proxy.size.width)))
                        let offset = Double(end - start) * Double(ratio)
                        cursor = offset >= Double(end - start) ? end : start + UInt64(offset.rounded())
                    })
            }
        }.clipped()
    }

    private func x(_ tick: UInt64, _ width: CGFloat) -> CGFloat {
        guard tick > start else { return 0 }
        return width * CGFloat(min(tick, end) - start) / CGFloat(max(1, end - start))
    }

    private func draw(_ context: inout GraphicsContext, width: CGFloat) {
        guard let changes = trace.changes[signal.identifierCode], width > 0 else { return }
        let last = min(end, trace.truncatedAt ?? end)
        if let limit = trace.truncatedAt, limit <= end {
            let left = x(limit, width)
            context.fill(Path(CGRect(x: left, y: 0, width: width - left, height: 30)), with: .color(.secondary.opacity(0.16)))
            if start >= limit { return }
        }
        let wire = Color(nsColor: WorkspaceInk.identifier)
        var previousY: CGFloat?
        var lastDensePixel: Int?
        for i in changes.indices {
            let change = changes[i]
            if change.tick > last { break }
            let next = i + 1 < changes.count ? min(last, changes[i + 1].tick) : last
            if next < start { continue }
            let left = x(change.tick, width)
            let right = start == end ? width : x(next, width)
            let value = change.value
            let color: Color = value.contains("x") ? .orange : value.contains("z") ? .secondary : wire
            if right - left < 0.6, change.tick < last {
                if lastDensePixel != Int(left) {
                    context.fill(Path(CGRect(x: left, y: 5, width: 1, height: 20)), with: .color(color.opacity(0.65)))
                    lastDensePixel = Int(left)
                }
                previousY = nil
                continue
            }
            var path = Path()
            if signal.width == 1 && ["1", "0", "z", "x"].contains(value) {
                let y: CGFloat = value == "1" ? 5 : value == "0" ? 25 : 15
                path.move(to: CGPoint(x: left, y: previousY ?? y))
                path.addLine(to: CGPoint(x: left, y: y))
                path.addLine(to: CGPoint(x: right, y: y))
                if value == "x" || value == "z", right - left > 18 {
                    context.draw(Text(value.uppercased()).font(.caption2).foregroundColor(color),
                                 at: CGPoint(x: left + 8, y: 7))
                }
                previousY = y
            } else {
                let inset = min(3, (right - left) / 2)
                let points = [CGPoint(x: left, y: 15), CGPoint(x: left + inset, y: 5),
                    CGPoint(x: right - inset, y: 5), CGPoint(x: right, y: 15),
                    CGPoint(x: right - inset, y: 25), CGPoint(x: left + inset, y: 25)]
                path.addLines(points)
                path.closeSubpath()
                if right - left > 25 {
                    let label = radix.format(value, width: signal.width)
                    if CGFloat(label.count * 7 + 8) < right - left {
                        context.draw(Text(label).font(.system(.caption2, design: .monospaced)).foregroundColor(color),
                                     at: CGPoint(x: (right + left) / 2, y: 15))
                    }
                }
            }
            context.stroke(path, with: .color(color), lineWidth: 1.35)
        }
    }
}
