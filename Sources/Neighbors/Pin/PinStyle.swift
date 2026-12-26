import AppKit
import Palette

/// The pin's key, words and look (`PinState`). Its ring is the reach's (`ReachStyle.pinned`), and its pill's size and shape `EdgeStyle`'s.
@MainActor
enum PinStyle {
    nonisolated static let key: Character = "x"

    nonisolated static let pin = "Pin Connections"
    nonisolated static let unpin = "Unpin Connections"
    nonisolated static let go = "Go to Pinned Shape"
    // What VoiceOver hears.
    nonisolated static func pinned(_ name: String) -> String { "Pinned \(name)" }
    nonisolated static let unpinned = "Unpinned"
    nonisolated static let nothing = NeighborStyle.empty

    nonisolated static let symbol = "pin.fill"
    // Dark on either canvas: a control over the board, not a shape on it.
    static let fill = NSColor(light: RGB(hex: 0x2C2C2E), dark: RGB(hex: 0x2C2C2E))
    static let hovered = NSColor(light: RGB(hex: 0x3F3F43), dark: RGB(hex: 0x3F3F43))
    static let pressed = NSColor(light: RGB(hex: 0x1C1C1E), dark: RGB(hex: 0x1C1C1E))
    static let ink = NSColor.white
}
