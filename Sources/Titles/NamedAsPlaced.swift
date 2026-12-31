import Adornments
import AppKit
import Canvas
import CoreGraphics

// Named as it's put down: what a titled kind with nothing else to type on the canvas adopts (a frame, a subboard, the engineering
// kit's database), so its shapes land with the caret in their name, as a table's do, and not with a placeholder someone must find
// the panel to fill. It's edited then and at no other time: Return, a double-click and a click on one mean what they meant.

/// A titled box kind whose shapes are named as they're put down. Its tool's placement is an editing one
/// (`editingPlacement(size:minimumSize:props:)`), and a command that puts one down around others says so too
/// (`editor.place(_:around:…editing: true)`); then the caret is in a field over the pill or the tab its title shows in, as that
/// is drawn, in its colors, and what's typed is the title, in the step that put the shape down. Return, Escape, Tab and a click
/// anywhere else leave it, selected, whether anything was typed or not; but a kind may have Escape with no name typed take it back
/// (`isTakenBack(_:)`). Conform in an extension:
///
///     extension FrameDefinition: NamedAsPlaced {
///         var kindName: String { "Frame" }
///     }
public protocol NamedAsPlaced: Editable where Props: BoxShapeProps {
    /// What one is called: its field is "Frame name" to VoiceOver, it says "Untitled Frame", dimmed, where its pill or its tab has
    /// no placeholder of its own, and the step that names one again is "Rename Frame".
    var kindName: String { get }
    /// What typing `typed` leaves in the field, for a kind whose names have a shape they're held to as they're typed. By default all of it.
    func fixedName(_ typed: String) -> String
    /// What follows the name of a shape being left, by how typing ended. By default nothing.
    @MainActor func didName(_ ending: TitleField.Ending, context: EditContext<Props>)
    /// Whether Escape with no name typed takes away a shape just put down that holds nothing (`EditContext.endTakingBack`): one that
    /// a stray drag may make (a block on a day's hours). Default false: it stays, with no name.
    func isTakenBack(_ shape: ShapeRecord<Props>) -> Bool
}

extension NamedAsPlaced {
    public func fixedName(_ typed: String) -> String { typed }
    public func didName(_ ending: TitleField.Ending, context: EditContext<Props>) {}
    public var opensByEditing: Bool { false }
    public func isTakenBack(_ shape: ShapeRecord<Props>) -> Bool { false }
    /// Its field goes where its pill or its tab is, which only the board shown draws.
    public var editsThroughStandIn: Bool { false }
    public var editingStepName: String? { "Rename \(kindName)" }

    /// Over its tab, wherever that stands (it gives way to other shapes' tabs, and to the rows of what it holds), or the row its
    /// pill is in: the title's alone, so the pointer over the shape is over the canvas.
    public func editingFrame(of shape: ShapeRecord<Props>, in context: ShapeContext) -> CGRect? {
        let frame = context.frame(of: shape)
        guard context.registry.hasTitleTab(Props.kind) else { return TitleField.pillRow(above: frame, zoom: context.zoom) }
        let tab = context.adornmentFrames(of: shape.id).first { $0.adornment == .of(TitleTab.self) }
        return TitleField.tabRow(at: tab?.rect.origin, on: frame, zoom: context.zoom)
    }

    public func makeEditingView(for shape: ShapeRecord<Props>, context: EditContext<Props>) -> EditingView {
        let registry = context.registry, dress = registry?.titleDress(of: AnyShapeRecord(shape), in: TitleLookContext(context))
        let field = TitleField(title: shape[TitleProperty.self], systemImage: dress?.symbol, tint: dress?.tint,
                               placeholder: dress?.placeholder ?? "Untitled \(kindName)", overTab: registry?.hasTitleTab(Props.kind) == true,
                               name: "\(kindName) name")
        let id = shape.id
        field.began = { [weak field] in
            if let field { context.keepInView(field.chipRect, skippingNudges: true) }
        }
        field.typed = { [weak field] text in
            let fixed = fixedName(text)
            // The caret stays after what's before it, and what an input method is still composing is left to it.
            if let view = field?.field, fixed != text, !view.hasMarkedText() {
                let before = fixedName((text as NSString).substring(to: min(view.selectedRange().location, text.utf16.count)))
                view.string = fixed
                view.setSelectedRange(NSRange(location: min(before.utf16.count, fixed.utf16.count), length: 0))
            }
            let title = TitleProperty.folded(fixed)
            // A change that changes nothing (the same blank twice) is no step.
            if context.shape?[TitleProperty.self] != title { context.transact(editingStepName) { $0.update(id) { $0[TitleProperty.self] = title } } }
            if let field { context.keepInView(field.chipRect) }
        }
        field.finished = { ending in
            if ending == .escape, let shape = context.shape, shape[TitleProperty.self] == nil, isTakenBack(shape) { return context.endTakingBack() }
            context.end()
            didName(ending, context: context)
        }
        return EditingView(view: field, firstResponder: field.field)
    }
}
