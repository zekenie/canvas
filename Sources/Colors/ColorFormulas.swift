import Canvas
import Formulas
import Foundation
import FuzzyMatching
import Palette

// A color that is a formula: `color = if(due < today and not done, 'red')` on a type, for every shape of it, or on one shape. The
// engine works the answer out and knows no color (`FormulaTarget`); here is what a shape's own color is to it, what an answer must be to
// be one, and how a shape comes to be drawn in it (`ColorBook.color(of:)`).

/// The color of a shape as a formula gives it: read as `color` in any formula, kept under `$color`. What is typed on a shape is its own
/// color; an answer is the name of a color the file has, or a hex value.
struct ColorFormulas: FormulaTarget {
    static let name = "color"

    func typed(on record: AnyShapeRecord) -> FormulaValue? { record.ownColor.map { .text($0.text) } }

    func problem(with answer: FormulaValue) -> FormulaProblem? {
        if Self.isNothing(answer) { return nil }
        guard case .text(let text) = answer, ShapeColor(text) != nil else { return Self.noColor(answer.shown(), hint: nil) }
        return nil
    }

    func problem(with answer: FormulaValue, in file: CanvasFile) -> FormulaProblem? {
        if let problem = problem(with: answer) { return problem }
        guard case .text(let text) = answer, let color = ShapeColor(text), let name = color.name, !Self.has(name, in: file) else { return nil }
        let names = Self.names(in: file)
        return Self.noColor(name, hint: Suggestions.closest(to: name, among: names, limit: 1).first)
    }

    /// A name in the spelling of its list (`Red` is `red`), a value as it is stored (`#f00` is `#FF0000`): what a shape given the color by hand
    /// holds.
    func canonical(_ answer: FormulaValue, in file: CanvasFile) -> FormulaValue {
        if Self.isNothing(answer) { return .blank }
        guard case .text(let text) = answer, let color = ShapeColor(text) else { return answer }
        guard let name = color.name else { return .text(color.text) }
        let colors = file[FileColorsProperty.self]
        return .text(BuiltInColors.named(name)?.name ?? colors.index(of: name).map { colors.entries[$0].name } ?? name)
    }

    /// Empty or blank text: no color, as a blank is, so the next color shows.
    static func isNothing(_ answer: FormulaValue) -> Bool {
        guard case .text(let text) = answer else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether the file has a color called so: a built-in one, or one of its own.
    static func has(_ name: String, in file: CanvasFile) -> Bool {
        BuiltInColors.named(name) != nil || file[FileColorsProperty.self].index(of: name) != nil
    }

    /// The names the file's colors go by, the built-in ones first.
    static func names(in file: CanvasFile) -> [String] {
        BuiltInColors.all.map(\.name) + file[FileColorsProperty.self].entries.map(\.name)
    }

    private static func noColor(_ said: String, hint: String?) -> FormulaProblem {
        FormulaProblem(.unfit, short: "no color", message: "“\(said)” is no color here.", hint: hint)
    }
}

/// A color given by a formula, as a plugin value of its own: after Formulas and Colors, so a list without either leaves it out. Colors
/// are the one property that takes a formula here; a shape of any kind that holds a color may.
public struct ColorFormulasPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { "color-formulas" }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.forShapes(holding: ColorProperty.self) { colored in colored.takesFormula(ColorFormulas()) }
        registrar.service { ColorFormulaBook(editor: $0) }
    }
}

/// The colors the engine's answers give the shapes of the file, kept as they land: what `ColorBook.color(of:)` asks for the shapes that
/// have a formula of their own or a type's, and nothing for any other. A shape whose answer moves is drawn again, and what is given to
/// shapes is told (`inheritedColorsDidChange`), so the canvas, the lists' tints and the panel's row follow it. The file's colors
/// changing changes what an answer may be, so the answers are judged again.
@MainActor
final class ColorFormulaBook {
    private unowned let editor: CanvasEditor
    /// What each shape's formula says its color is, where it comes to one the file has: under a color the shape holds too, which is drawn
    /// where the file has that (`ColorBook.color(of:)` asks it first).
    private var answered: [ShapeID: ShapeColor] = [:]
    /// The last change every service has taken in.
    private var settled: Int

    init(editor: CanvasEditor) {
        self.editor = editor
        settled = editor.revision
        guard let book = editor.colors, let formulas = editor.formulas else { return }
        book.formulaColors = self
        formulas.onChange { [weak self] change in self?.answersLanded(change) }
        book.onChange { [weak formulas] in formulas?.targetsDidChange() }
    }

    static var slot: String { ColorFormulas.slot }

    /// The color the formula that fills this shape's color gives it; nil for none.
    func color(of id: ShapeID) -> ShapeColor? {
        if editor.answersAtOnce { return settled == editor.revision ? editor.shape(inFile: id).flatMap(worked(out:)) : nil }
        return answered.isEmpty ? nil : answered[id]
    }

    /// Where answers are worked out as they are asked for, only a shape that has a formula for its color is asked.
    private func worked(out record: AnyShapeRecord) -> ShapeColor? {
        guard let formulas = editor.formulas, let key = formulas.key(of: record),
              record[FormulasProperty.self]?[Self.slot]?.formula != nil || formulas.names(for: key)?.targets[Self.slot]?.formula != nil else { return nil }
        return given(to: record.id).flatMap(Self.color(of:))
    }

    /// Where answers are worked out as they are asked for, none can be while services take a change in, when a list asks for a shape's
    /// tint: whoever asked then asks again once they have.
    private func hearAtOnce() {
        guard editor.answersAtOnce else { return }
        editor.onceSettled { [weak editor] in editor?.colors?.inheritedColorsDidChange() }
    }

    private func answersLanded(_ change: FormulaAnswersChange) {
        var moved = false
        for (id, slots) in change.slots where slots.contains(Self.slot) {
            let color = given(to: id).flatMap(Self.color(of:))
            guard answered[id] != color else { continue }
            answered[id] = color
            moved = true
        }
        if moved { editor.colors?.inheritedColorsDidChange() }
    }

    /// The answer of the formula that gives a shape its color: the one that shows, else, under a color the shape holds, the nearest that comes to
    /// anything. Nil for none.
    func given(to id: ShapeID) -> FormulaAnswer? {
        guard let formulas = editor.formulas else { return nil }
        return formulas.answer(of: id, Self.slot) ?? formulas.covered(of: id, Self.slot).first { $0.value?.isBlank != true }
    }

    /// What an answer says the color is; nil for one that is nothing or no color.
    static func color(of answer: FormulaAnswer) -> ShapeColor? {
        guard case .text(let text)? = answer.value else { return nil }
        return ShapeColor(text)
    }
}

extension ColorFormulaBook: EditorService {
    /// Nothing lands for a shape that is gone.
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        hearAtOnce()
        guard !answered.isEmpty else { return }
        for id in changes.removed { answered[id] = nil }
    }

    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) { settled = editor.revision }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) { hearAtOnce() }

    func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) { settled = editor.revision }
}

extension ColorBook {
    /// The color a shape's formula gives it, where the file has that color; nil for none. One lookup for a shape of a file with colors
    /// given by formulas, and none for any other.
    func formulaColor(of id: ShapeID) -> ShapeColor? {
        formulaColors?.color(of: id).flatMap(canonical)
    }

    /// The color a formula gives a shape, as the shape is drawn in it, and whose formula it is (its own, or a type's): what says why the shape
    /// is that color. Nil for a shape drawn in a color of its own, and for one no formula gives a color.
    public func colorByFormula(of record: AnyShapeRecord) -> (color: ShapeColor, source: FormulaSource)? {
        guard record.ownColor.map(has) != true, let answer = formulaColors?.given(to: record.id),
              let color = ColorFormulaBook.color(of: answer).flatMap(canonical) else { return nil }
        return (color, answer.source)
    }
}

/// The words of a color in a formula: where they begin in its text, in characters, and the color as it is drawn.
public struct ColorWord: Sendable {
    public let offset: Int
    public let swatch: Swatch
}

extension ColorBook {
    /// The slot a formula that gives a color fills.
    public static var formulaSlot: String { ColorFormulas.slot }

    /// The words in quotes of a formula that are a color of the file's, or a hex value, in the order they stand: what shows a dot of each
    /// before it.
    public func colorWords(in formula: String) -> [ColorWord] {
        FormulaPiece.of(formula).filter { $0.part == .words }.compactMap { piece in
            let name = piece.text.trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            return ShapeColor(name).flatMap(swatch(for:)).map { ColorWord(offset: piece.range.lowerBound, swatch: $0) }
        }
    }

    /// What a formula that gives a color says one is and the file has none of, each once, in the order they stand: the words it may come to
    /// as they are (`'Brand'`, a branch of an `if`), whichever of them any shape gets. None for a formula that doesn't read.
    public func lackingColors(in formula: String) -> [String] {
        func given(by node: FormulaNode) -> [String] {
            switch node.content {
            case .constant(.text(let text)): [text]
            case .call(let call) where call.name == "if": call.arguments.dropFirst().flatMap(given)
            case .call(let call) where call.name == "first": call.arguments.flatMap(given)
            default: []
            }
        }
        guard let tree = try? FormulaTree(reading: formula) else { return [] }
        var lacking: [String] = []
        for name in given(by: tree.root) where !lacking.contains(name) && !ColorFormulas.isNothing(.text(name)) && ShapeColor(name).map(has) != true { lacking.append(name) }
        return lacking
    }
}

extension CanvasEditor {
    /// Whether a formula may give this shape's color, where a person picks one: Formulas is in the list, the shape's kind takes one, the shape
    /// can change, and it shows the line for its next value, where the formula is written (a relationship type's pill has none).
    public func canWriteColorFormula(of shape: ShapeID) -> Bool {
        guard formulaLight != nil, let record = self.shape(inFile: shape), !isReadOnly(inFile: shape),
              registry.contributions(to: FormulaTargets.self, for: record.kind).contains(where: { type(of: $0).slot == ColorFormulas.slot }) else { return false }
        return formulaPlace(of: FormulaCell(shape, "", .new)) != nil
    }

    /// Opens the field where a formula that colors the shape is written: the one it has where that stands (a type's row, the dot of the
    /// color it gave), else its line for the next value, `color = ` and what it says. A color set by hand gives way to the formula once
    /// it is kept. On a type it colors every shape of it. False where nothing opens.
    @discardableResult
    public func writeColorFormula(of shape: ShapeID) -> Bool {
        guard canWriteColorFormula(of: shape), let record = self.shape(inFile: shape), let light = formulaLight else { return false }
        let slot = ColorFormulas.slot, own = record[FormulasProperty.self]?[slot]
        for cell in [FormulaCell(shape, slot, .formula), FormulaCell(shape, slot)] where cell.content == .formula || own != nil {
            if formulaPlace(for: cell) != nil { return light.open(FormulaOpening(cell, part: .formula)) }
        }
        let said = own.flatMap { kept in kept.draft ?? kept.formula.map { formulas?.worded($0, for: formulas?.key(of: record)).text ?? $0.text } } ?? ""
        return light.open(FormulaOpening(FormulaCell(shape, "", .new), typed: "\(ColorFormulas.name) = \(said)"))
    }
}
