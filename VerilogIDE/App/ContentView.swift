import SwiftUI
import Charts
import AppKit
import VerilogIDECore

struct ContentView: View {
    @EnvironmentObject var app: AppState
    @AppStorage("workspace.sidebarVisible") private var sidebarVisible = true
    @AppStorage("workspace.sidebarWidth") private var preferredSidebarWidth = 260.0
    @GestureState private var sidebarDrag: CGFloat = 0

    private func boundedSidebarWidth(_ width: CGFloat, available: CGFloat) -> CGFloat {
        let upper = max(0, min(420, available - 440))
        return min(upper, max(min(210, upper), width))
    }

    var body: some View {
        GeometryReader { geometry in
            let resting = boundedSidebarWidth(CGFloat(preferredSidebarWidth), available: geometry.size.width)
            let width = boundedSidebarWidth(resting + sidebarDrag, available: geometry.size.width)
            HStack(spacing: 0) {
                // Keep the explorer mounted and clip its own viewport. Only
                // the content split changes; the window toolbar is outside it.
                SidebarHost(app: app, contentWidth: width, isVisible: sidebarVisible)
                    .frame(width: sidebarVisible ? width : 0)
                    .frame(maxHeight: .infinity)
                    .clipped()
                    .allowsHitTesting(sidebarVisible)
                    .accessibilityHidden(!sidebarVisible)

                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(width: 1)
                    .frame(width: sidebarVisible ? 7 : 0)
                    .contentShape(Rectangle())
                    .opacity(sidebarVisible ? 1 : 0)
                    .allowsHitTesting(sidebarVisible)
                    .accessibilityHidden(!sidebarVisible)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("workspace-sidebar-resize"))
                        .updating($sidebarDrag) { value, state, _ in state = value.translation.width }
                        .onEnded { value in
                            preferredSidebarWidth = Double(boundedSidebarWidth(resting + value.translation.width, available: geometry.size.width))
                        })
                    .onTapGesture(count: 2) { preferredSidebarWidth = 260 }
                    .help("Drag to resize the explorer. Double-click to reset.")
                    .accessibilityLabel("Explorer width")
                    .accessibilityValue("\(Int(width)) points")
                    .accessibilityAdjustableAction { direction in
                        let delta: CGFloat
                        switch direction {
                        case .increment: delta = 24
                        case .decrement: delta = -24
                        @unknown default: return
                        }
                        preferredSidebarWidth = Double(boundedSidebarWidth(resting + delta, available: geometry.size.width))
                    }

                WorkspaceDetail()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .coordinateSpace(name: "workspace-sidebar-resize")
            .animation(.easeInOut(duration: 0.22), value: sidebarVisible)
        }
        .navigationTitle(app.windowTitle)
        .toolbar { MainToolbar(sidebarVisible: $sidebarVisible) }
        .sheet(item: $app.sheet) { SheetRouter(sheet: $0) }
        .alert(app.alert?.title ?? "", isPresented: Binding(get: { app.alert != nil }, set: { if !$0 { app.alert = nil } }), presenting: app.alert) { a in
            if a.actions.isEmpty { Button("OK") {} }
            ForEach(a.actions) { act in Button(act.title, role: act.role) { act.handler() } }
        } message: { Text($0.message) }
        .overlay(alignment: .top) { if app.showPalette { CommandPalette().padding(.top, 60) } }
    }
}

/// A single size owner for all bottom tabs. Neither an intrinsic content
/// size nor an empty state may renegotiate the divider position.
private struct WorkspaceDetail: View {
    @EnvironmentObject var app: AppState
    @AppStorage("workspace.bottomPanelHeight") private var preferredHeight = WorkspacePanelLayout.defaultPanelHeight
    @GestureState private var dragOffset: CGFloat = 0
    @State private var hoveringDivider = false

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                let resting = WorkspacePanelLayout(availableHeight: Double(geometry.size.height),
                    preferredPanelHeight: preferredHeight, isVisible: app.showBottomPanel)
                let layout = WorkspacePanelLayout(availableHeight: Double(geometry.size.height),
                    preferredPanelHeight: resting.panelHeight - Double(dragOffset), isVisible: app.showBottomPanel)
                VStack(spacing: 0) {
                    EditorArea()
                        .frame(width: geometry.size.width, height: CGFloat(layout.editorHeight))
                        .clipped()
                    if app.showBottomPanel {
                        Rectangle()
                            .fill(Color(nsColor: .separatorColor))
                            .frame(height: 1)
                            .frame(maxWidth: .infinity)
                            .frame(height: CGFloat(layout.handleHeight))
                            .background(hoveringDivider ? Color.accentColor.opacity(0.18) : Color(nsColor: .textBackgroundColor))
                            .contentShape(Rectangle())
                            .onHover { hoveringDivider = $0 }
                            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("workspace-panel-resize"))
                                .updating($dragOffset) { value, state, _ in state = value.translation.height }
                                .onEnded { value in
                                    preferredHeight = WorkspacePanelLayout(availableHeight: Double(geometry.size.height),
                                        preferredPanelHeight: resting.panelHeight - Double(value.translation.height),
                                        isVisible: true).panelHeight
                                })
                            .onTapGesture(count: 2) { preferredHeight = WorkspacePanelLayout.defaultPanelHeight }
                            .help("Drag to resize the bottom panel. Double-click to reset.")
                            .accessibilityLabel("Bottom panel height")
                            .accessibilityValue("\(Int(layout.panelHeight)) points")
                            .accessibilityAdjustableAction { direction in
                                let delta: Double
                                switch direction {
                                case .increment: delta = 24
                                case .decrement: delta = -24
                                @unknown default: return
                                }
                                preferredHeight = WorkspacePanelLayout(availableHeight: Double(geometry.size.height),
                                    preferredPanelHeight: resting.panelHeight + delta, isVisible: true).panelHeight
                            }
                        BottomPanel()
                            .frame(width: geometry.size.width, height: CGFloat(layout.panelHeight))
                            .clipped()
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
                .coordinateSpace(name: "workspace-panel-resize")
            }
            // Normal layout sibling, not an inset/overlay on an AppKit view.
            StatusBar()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

#Preview("VerilogIDE Main Window") {
    ContentView()
        .environmentObject(AppState())
        .frame(width: 1280, height: 820)
}
