import AppKit
import Canvas
import Formulas
import Selection
import Validation

extension CanvasCommand {
    /// Go › Bring What Was Read Into View: the shapes the answer looked at read, out of view, brought in.
    public static let showWhatWasRead: CanvasCommand = "showWhatWasRead"
}

/// Go's section of what an answer was worked out from, after the section of walking issues.
public enum WhatWasReadSection {}
extension WhatWasReadSection: MenuBarSection {
    public static var menu: MenuBarMenu { "Go" }
    public static var order: Order<Self> { .after(IssuesSection.self) }
}

/// Resting on an answer, by the pointer or by keys: what it was worked out from is lit, the board's rest dimmed, the formula said in a
/// pill after its type's name (`FormulaLooking`, `editor.formulaFaces`); what was read past the window's edge is counted there. Needs
/// `FormulasPlugin`, whose answers it lights, and `SelectionPlugin`, whose spots, parts and buttons it is reached by.
public struct FormulaFacesPlugin: ListedPlugin {
    private let reducesMotion: @MainActor () -> Bool

    public init() { self.init(reducesMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) }

    /// Whether to show what is lit with no fade and the pill with no opening: the system's Reduce Motion, or what a test says.
    public init(reducesMotion: @escaping @MainActor () -> Bool) { self.reducesMotion = reducesMotion }

    public var id: PluginID { .formulaFaces }

    public func register(into registrar: inout PluginRegistrar) {
        let reducesMotion = reducesMotion
        registrar.service { FormulaLooking(editor: $0, reducesMotion: reducesMotion) }
        registrar.shapeSpots { editor, record, _ in editor.formulaFaces?.isLit(record) == true ? LitShape() : nil }
        registrar.shapeSpots { editor, record, point in editor.formulaFaces?.spot(on: record, at: point) }
        registrar.canvasButtons(at: { editor, point in editor.formulaFaces?.button(atViewPoint: point) },
                                click: { button, editor in editor.formulaFaces?.click(button) })
        registrar.overlay(FacesOverlay())
        registrar.overlay(FarEdgesOverlay())
        registrar.outlines { $0.formulaFaces?.outlines ?? Outlines() }
        registrar.command(.showWhatWasRead, title: "Bring What Was Read Into View", in: WhatWasReadSection.self, runs: .betweenPresses,
                          isEnabled: { $0.editor.formulaFaces?.canBringIntoView ?? false }) { $0.editor.formulaFaces?.bringIntoView() }
    }
}
