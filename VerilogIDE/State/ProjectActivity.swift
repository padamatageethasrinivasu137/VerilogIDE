import Combine
import Foundation
import VerilogIDECore

/// A run captures this object before any async work. Switching editors changes
/// the observed object, never the owner of an in-flight log or result.
@MainActor
final class ProjectActivity: ObservableObject {
    let root: URL?
    @Published var statusText = "Ready" { didSet { statusFailed = false } }
    @Published private(set) var statusFailed = false
    @Published var diagnostics: [Diagnostic] = []
    @Published var logs: [LogChannel: [LogLine]] = [:]
    @Published var lastVCD: VCDInfo?
    @Published var waveformIsPrevious = false
    @Published var waveformIsExternal = false
    @Published var viewerNotice: String?
    @Published var signalVariables: [VCDVariable] = []
    @Published var previewSignals = false
    @Published var selectedSignals: Set<String> = []
    @Published var signalOrder: [String] = []
    @Published var history: [BuildRecord] = []
    @Published var diagnosticHighlight: JumpRequest?
    @Published var runSummary: String?
    @Published var runSucceeded: Bool?
    var operationID = UUID()

    init(root: URL?) {
        self.root = root
        if let root { history = BuildHistory.simulationRecords(root) }
    }

    func reportFailure(_ message: String) {
        statusText = message
        statusFailed = true
    }

    func log(_ channel: LogChannel, _ line: LogLine) {
        logs[channel, default: []].append(line)
        if (logs[channel]?.count ?? 0) > 6000 { logs[channel]?.removeFirst(1000) }
    }

    func clearWaveform() {
        lastVCD = nil
        waveformIsPrevious = false
        waveformIsExternal = false
        viewerNotice = nil
        signalVariables = []
        selectedSignals = []
        signalOrder = []
    }

    private var orderKey: String {
        "verilogIDE.signalOrder.v2." + (root?.resolvingSymlinksInPath().path ?? "external")
    }

    func persistSignalOrder() {
        UserDefaults.standard.set(Array(signalOrder.prefix(4000)), forKey: orderKey)
    }

    func loadWaveform(_ info: VCDInfo, fromRun: Bool) {
        let same = lastVCD?.url == info.url
        let previous = waveformIsPrevious
        let previouslySelected = selectedSignals
        let oldIDs = Set(signalOrder)
        // Default to the testbench ports, but keep aliases and internal
        // signals addressable by their full hierarchical path.
        let primary = info.orderedVariables.map(\.id)
        let defaults = UserDefaults.standard
        let order = defaults.stringArray(forKey: orderKey) ?? defaults.stringArray(forKey: "verilogIDE.signalOrder") ?? []
        let byID = Dictionary(info.variables.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        let ids = (order + primary + info.variables.map(\.id)).filter { byID[$0] != nil && seen.insert($0).inserted }
        signalOrder = ids
        signalVariables = ids.compactMap { byID[$0] }
        let initial = Set((primary.isEmpty ? ids : primary).prefix(400))
        selectedSignals = same ? previouslySelected.intersection(seen).union(initial.subtracting(oldIDs)) : initial
        lastVCD = info
        waveformIsPrevious = same && !fromRun && previous
        waveformIsExternal = !fromRun && (!same || waveformIsExternal)
        if !same { viewerNotice = nil }
    }
}

extension AppState {
    var statusText: String {
        get { activity.statusText }
        set { activity.statusText = newValue }
    }
    var statusFailed: Bool { activity.statusFailed }
    func reportFailure(_ message: String) { activity.reportFailure(message) }
    var diagnostics: [Diagnostic] {
        get { activity.diagnostics }
        set { activity.diagnostics = newValue }
    }
    var logs: [LogChannel: [LogLine]] {
        get { activity.logs }
        set { activity.logs = newValue }
    }
    var lastVCD: VCDInfo? {
        get { activity.lastVCD }
        set { activity.lastVCD = newValue }
    }
    var waveformIsPrevious: Bool {
        get { activity.waveformIsPrevious }
        set { activity.waveformIsPrevious = newValue }
    }
    var selectedSignals: Set<String> {
        get { activity.selectedSignals }
        set { activity.selectedSignals = newValue }
    }
    var signalOrder: [String] {
        get { activity.signalOrder }
        set { activity.signalOrder = newValue }
    }
    var diagnosticHighlight: JumpRequest? {
        get { activity.diagnosticHighlight }
        set { activity.diagnosticHighlight = newValue }
    }
    var history: [BuildRecord] {
        get { activity.history }
        set { activity.history = newValue }
    }
}
