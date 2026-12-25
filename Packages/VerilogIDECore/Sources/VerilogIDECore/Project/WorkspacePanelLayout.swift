import Foundation

/// Layout policy for the right-hand workspace, excluding its status bar.
/// The preferred height is independent of the selected panel and is never
/// overwritten by temporary window-size constraints.
public struct WorkspacePanelLayout: Equatable, Sendable {
    /// Zero restores automatic sizing. Positive saved heights stay in points.
    public static let defaultPanelHeight: Double = 0
    public static let dividerHeight: Double = 8
    public let editorHeight: Double
    public let panelHeight: Double
    public let handleHeight: Double

    public init(availableHeight: Double, preferredPanelHeight: Double, isVisible: Bool) {
        let total = availableHeight.isFinite ? max(0, availableHeight) : 0
        guard isVisible else {
            editorHeight = total; panelHeight = 0; handleHeight = 0
            return
        }
        let handle = min(Self.dividerHeight, total)
        let available = total - handle
        // In a very short window, share the shortage rather than exceeding
        // the parent or covering the status bar.
        let lower = min(176, available * 0.45)
        let upper = max(lower, available - 220)
        // Exclude the editor tab strip and separator from the reference area.
        let automatic = (max(0, available - 31) * 0.36).rounded()
        let preference = preferredPanelHeight.isFinite && preferredPanelHeight > 0
            ? preferredPanelHeight : automatic
        panelHeight = min(upper, max(lower, preference))
        editorHeight = available - panelHeight
        handleHeight = handle
    }

    public func adjusted(by delta: Double) -> Self {
        guard handleHeight > 0, delta.isFinite, delta != 0 else { return self }
        // Dragging past the bottom must clamp without requesting automatic mode.
        return Self(availableHeight: editorHeight + handleHeight + panelHeight,
                    preferredPanelHeight: max(1, panelHeight + delta), isVisible: true)
    }
}

/// Horizontal split. Zero means automatic sizing. Existing positive values
/// remain point preferences even when a narrower window temporarily clamps them.
public struct WorkspaceSidebarLayout: Equatable, Sendable {
    public static let automaticWidth = 0.0
    public let handleWidth: Double
    public let width: Double
    private let lower: Double
    private let upper: Double

    public init(availableWidth: Double, preferredWidth: Double) {
        let total = availableWidth.isFinite ? max(0, availableWidth) : 0
        let spare = max(0, total - 440)
        handleWidth = min(7, spare)
        upper = min(420, spare - handleWidth)
        lower = min(210, upper)
        let requested = preferredWidth.isFinite && preferredWidth > 0
            ? preferredWidth : (total * 0.26).rounded()
        width = min(upper, max(lower, requested))
    }

    /// Start at the visible edge so a clamped divider responds immediately.
    public func adjusted(by delta: Double) -> Double {
        guard delta.isFinite else { return width }
        return min(upper, max(lower, width + delta))
    }
}
