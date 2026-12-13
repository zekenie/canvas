import Adornments
import AppKit
import Canvas
import Colors
import Formulas
import Palette
import Titles

// A shape's color as a formula gives it, shown where it is read: a dot of it after the chip of the type whose formula it is, or, where
// the shape's own formula gives it, after its title (a note's pill, a frame's tab before its values). The dot is the answer's place
// (`FormulaCell`, slot `$color`): resting on it lights what the formula read, a press opens the formula, and it is a part of its shape
// for the keys. Spoken `Task, red by its formula`.

@MainActor
enum ColorDots {
    /// What a shape's color formula gave it: the color the file has, and whose formula it is.
    struct Given {
        let color: ShapeColor
        let source: FormulaSource
        /// What the color is called in the file: `red`, `Brand`, `#FF0000`.
        var name: String { color.text }
    }

    static var slot: String { TypeColorDirective.key }

    /// The color a shape's formula gives it, where the file has that color; nil for none, and for a shape holding a color of its own.
    static func given(to shape: ShapeID, in editor: CanvasEditor) -> Given? {
        guard let record = editor.shape(inFile: shape), let given = editor.colors?.colorByFormula(of: record) else { return nil }
        return Given(color: given.color, source: given.source)
    }

    /// `red by its formula`.
    static func spoken(_ given: Given) -> String { "\(given.name) by its formula" }

    /// The dot as a part of a label's line, `gap` after what comes before it.
    static func part(of shape: ShapeID, spoken: String, gap: CGFloat) -> AdornmentPart {
        AdornmentPart(AdornmentPartID(FormulaCell(shape, slot)), words: [AdornmentPart.Word(glyph, ink: .value)], gap: gap, spoken: spoken)
    }

    /// What a chip or a pill is named by its dot: the part and what VoiceOver calls it.
    static func dot(of shape: ShapeID, given: Given) -> (part: AdornmentPartID, spoken: String) {
        (AdornmentPartID(FormulaCell(shape, slot)), spoken(given))
    }

    static let glyph = AdornmentLabel.dotNote

    /// The color the dot is drawn in: the color's `solid`, in the appearance it is on.
    static func ink(of shape: ShapeID, onDark: Bool, in editor: CanvasEditor) -> CGColor? {
        guard let given = given(to: shape, in: editor), let swatch = editor.colors?.swatch(for: given.color) else { return nil }
        return NSColor(swatch.solid[dark: onDark]).cgColor
    }

    /// Whether the dot is on this chip: of the type whose formula gives the color, or of the first of a shape's types whose chain reaches that type.
    static func chip(for given: Given, among links: [TypeLink], in book: FieldBook) -> ShapeID? {
        guard case .giver(let giver) = given.source else { return nil }
        if links.contains(where: { $0.shape == giver }) { return giver }
        return links.first { book.fields(types: [$0.shape]).directiveFormulas[slot]?.source == giver }?.shape
    }
}
