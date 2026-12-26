import Canvas
import CoreGraphics
import Keyboard
import Selection

extension PluginID {
    public static let neighborPin: PluginID = "neighbor-pin"
}

extension CanvasCommand {
    /// View › Pin Connections (X): keeps what is lit lit, or lets go of it.
    public static let pinConnections: CanvasCommand = "pinConnections"
    /// Go › Go to Pinned Shape (⇧X): what the pill at the view's edge does.
    public static let goToPinned: CanvasCommand = "goToPinned"
}

/// View's section of what stays lit, after the zoom's.
public enum PinSection {}
extension PinSection: MenuBarSection {
    public static var menu: MenuBarMenu { "View" }
    public static var order: Order<Self> { .after(ViewMenu.Zoom.self) }
}

extension PluginRegistrar {
    /// X with a light's keys (`NeighborLight.keys`), named `title` in the Keyboard Shortcuts window: pins what those keys show, or turns the
    /// pin there is to it (`PinState.press`). Given once for its keys, by the plugin that says their key hint; X with no keys is the pin's own.
    /// Without `NeighborPinPlugin` the key goes on.
    public mutating func pinsLights(with keys: Modifiers, _ title: String) {
        precondition(!keys.isEmpty, "X alone is the pin's own")
        shortcut(KeyChord(PinStyle.key, keys), title, when: { $0.pin?.canPress(keys) == true }) { $0.pin?.press(keys) }
    }
}

/// The pin: its state (`PinState`), X and ⇧X with their items, and the pill at the view's edge. A plugin value of its own, after Neighbors,
/// whose reach it holds, and Selection, whose shapes it goes to and whose buttons its pill is one of, so a list without it keeps the hover.
public struct NeighborPinPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .neighborPin }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.service { PinState(editor: $0) }
        registrar.overlay(PinOverlay())
        registrar.canvasButtons(at: { editor, point in editor.pin?.mark?.rect.contains(point) == true ? PinButton() : nil },
                                // Once the press is over: nowhere is gone to in the middle of one.
                                click: { _, editor in _ = editor.scheduler.schedule(after: .zero) { [weak editor] in editor?.pin?.go() } },
                                help: { _, editor in editor.registry.help(PinStyle.go, forCommand: .goToPinned) })
        registrar.command(.pinConnections, title: PinStyle.pin, in: PinSection.self, shortcut: KeyChord(PinStyle.key), runs: .whenIdle,
                          menuTitle: { $0.pin?.pinned == nil ? PinStyle.pin : PinStyle.unpin },
                          isEnabled: { $0.editor.pin?.canPress() == true }) { $0.editor.pin?.press() }
        registrar.command(.goToPinned, title: PinStyle.go, in: NavigationSection.self, shortcut: KeyChord(PinStyle.key, .shift), runs: .whenIdle,
                          isEnabled: { $0.editor.pin?.canGo == true }) { $0.editor.pin?.go() }
    }
}

extension CanvasEditor {
    /// What's pinned; nil without NeighborPinPlugin.
    public var pin: PinState? { service(PinState.self) }
}
