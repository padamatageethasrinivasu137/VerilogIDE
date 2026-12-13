import Foundation

/// Pure shortcut decoding. AppKit routing separately verifies the actual
/// first responder belongs to the explorer before consuming any event.
public enum SidebarKeyCommand: Equatable, Sendable {
    case rename, trash, permanentDelete, copy, cut, paste, duplicate, selectAll

    public static func resolve(keyCode: UInt16, characters: String?,
                               command: Bool, option: Bool, shift: Bool, control: Bool) -> Self? {
        guard !shift, !control else { return nil }
        if !command {
            return !option && (keyCode == 36 || keyCode == 76) ? .rename : nil
        }
        if keyCode == 51 || keyCode == 117 {
            return option ? .permanentDelete : .trash
        }
        guard !option else { return nil }
        switch characters?.lowercased() {
        case "c": return .copy
        case "x": return .cut
        case "v": return .paste
        case "d": return .duplicate
        case "a": return .selectAll
        default: return nil
        }
    }
}
