import AppKit
import Automation
import Canvas
import CoreGraphics
import Keyboard
import Selection

// Highlights: an agent pointing something out to the person. `canvas highlight` names a shape, a row, words or an arrow on any board; the view
// goes there, and it is marked for a moment in one of a few styles (`HighlightStyle`), with a few words beside it. It is nobody's selection
// and changes nothing.
//
// On Automation (the command), Find (where words are), the queries (an arrow by its ends), Neighbors (what a thing leads to, lit; the label at
// the view's edge) and Selection (its buttons, and Back). It declares no point and knows no shipped kind: a card, a row and a line are told by
// what the core says of a shape.

extension PluginID {
    public static let highlights: PluginID = "highlights"
}

extension CanvasCommand {
    /// Go › Go to Highlight (⇧H): what the label at the view's edge does.
    public static let goToHighlight: CanvasCommand = "goToHighlight"
}

/// `canvas highlight`, what it shows (`HighlightState`), and the way to what is out of the view.
public struct HighlightsPlugin: ListedPlugin {
    let settings: HighlightSettings

    public init() { self.init(settings: .app) }
    /// `settings`: whether there is less motion, in place of what the system says.
    public init(settings: HighlightSettings) { self.settings = settings }
    public var id: PluginID { .highlights }

    public func register(into registrar: inout PluginRegistrar) {
        let settings = settings
        registrar.service { HighlightState(editor: $0, settings: settings) }
        registrar.overlay(HighlightFloor())
        registrar.shapePaint(HighlightPaint())
        registrar.raisesShapes(HighlightRaising())
        registrar.overlay(HighlightOverlay())
        registrar.minimapOverlay(HighlightMinimap())
        registrar.canvasButtons(at: { editor, point in editor.highlights?.label(at: point).map { HighlightButton(goal: $0.goal) } },
                                // Once the press is over: nowhere is gone to in the middle of one.
                                click: { button, editor in
                                    _ = editor.scheduler.schedule(after: .zero) { [weak editor] in editor?.highlights?.go(to: button.goal) }
                                },
                                help: { _, editor in editor.registry.help(HighlightsStyle.go, forCommand: .goToHighlight) })
        registrar.command(.goToHighlight, title: HighlightsStyle.go, in: NavigationSection.self, shortcut: KeyChord("h", .shift), runs: .whenIdle,
                          isEnabled: { $0.editor.highlights?.canGo == true }) { $0.editor.highlights?.go() }
        HighlightCommand.register(into: &registrar)
    }
}
