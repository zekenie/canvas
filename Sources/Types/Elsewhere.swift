import Adornments
import AppKit
import Canvas
import Colors
import Connections
import Formulas
import Palette
import Selection
import Titles

extension PluginID {
    public static let typeFormulaElsewhere: PluginID = "type-elsewhere"
}

/// An arrow's pill that says its values, where no relationship type gives it one: its first value in the line's words, and `+2 ›` for the
/// rest, after the word of its channel where that has one (`writes`, on that pill's own color). The relationship's own pill
/// (`RelationshipPill`) is first where both would show. It is no button: a press on a value is that value's, anywhere else it is the arrow's.
public enum ValuesPill {}

extension ValuesPill: Adornment {
    public static var placement: AdornmentPlacement { .inLabelLead }
    /// Before the pill of its channel, which it begins with, and the dashed one a selected arrow offers.
    public static var order: Order<Self> { .before(ChannelPill.self) }
}

extension ValuesPill {
    /// What the pill says: the first value of the line, and how many more there are. A dot where the line is too short for it, which stands for them
    /// all, or its channel's word alone. Nil for a shape of a kind that doesn't relate, with no values to say, or with a relationship's pill, and
    /// for one line drawn for several (`writes · 9`): a value is one connection's.
    @MainActor
    static func label(of record: AnyShapeRecord, in context: AdornmentContext) -> AdornmentLabel? {
        guard context.registry.relates(record.kind), RelationshipPill.link(of: record, in: context) == nil, let book = context.service(FieldBook.self),
              context.layoutInput(ConnectionBundle.input, of: record)?.count ?? 1 == 1 else { return nil }
        let channel = ChannelPill.label(of: record, in: context)
        guard let values = ElsewhereWords.line(of: record, in: book, gaps: .label, beginsLine: channel == nil, first: true, showsColor: true) else { return nil }
        if let channel { return channel.following(values).narrowing(to: [channel]) }
        let spoken = values.parts.map(\.spoken) + (values.unseen > 0 ? ["\(values.unseen) more"] : [])
        let dot = AdornmentLabel.mark(.dot).tinted(TypesStyle.valuesTint).standing(for: values.more, spoken: spoken.joined(separator: ", "))
        return AdornmentLabel.saying(values).tinted(TypesStyle.valuesTint).narrowing(to: [dot])
    }
}

extension TypesStyle {
    /// The pill's color: gray, its ink the canvas's own.
    static let valuesTint = AdornmentTint(.systemGray, ink: .labelColor, style: .light)
}

/// What a shape says of its values where it isn't a note: a frame's tab, the foot of a subboard's card, an arrow's pill. Each value is a part
/// of its shape (`FormulaCell`): lit by the mark it has, pointed at, opened by a press where it stands (Writing's field, `formulaLight.open`) and
/// reached by the keys, and stands somewhere for whoever lights or writes it (`FormulaPlaces`). A plugin value of its own, after Types, Titles and
/// Formulas, so a list without them leaves it out.
public struct TypeFormulaElsewherePlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .typeFormulaElsewhere }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.service { ElsewhereValues(editor: $0) }
        registrar.forShapes(holding: FieldValuesProperty.self) { valued in
            valued.titleTabFollowers { record, context in
                context.service(FieldBook.self).flatMap { ElsewhereWords.line(of: record, in: $0, gaps: .label, beginsLine: false, showsColor: true) }
            }
            // A note's title says the color its own formula gave it: a dot after the pill's words.
            valued.titlePillLook { record, _, context in
                guard let editor = context.service(FieldBook.self)?.editor, let given = ColorDots.given(to: record.id, in: editor), given.source == .own else { return nil }
                return TitlePillLook(dot: ColorDots.dot(of: record.id, given: given))
            }
            valued.adornment(ValuesPill.self) { record, context in ValuesPill.label(of: record, in: context) }
            valued.formulaPlaces { editor, record in editor.elsewhere?.places(of: record) ?? [] }
            valued.shapeParts(named: "ElsewhereValues") { editor, record in editor.elsewhere?.parts(of: record) ?? [] }
        }
        registrar.adornmentPartLooks { editor, _, part, onDark in
            guard let cell = part.base.base as? FormulaCell else { return nil }
            let mark = editor.formulaMark(of: cell)
            guard cell.slot == ColorDots.slot, let ink = ColorDots.ink(of: cell.shape, onDark: onDark(), in: editor) else {
                return mark.map { AdornmentPartLook(FormulaMarkLook($0, onDark: onDark())) }
            }
            // The dot of a color a formula gave is that color, lit or not, and what is looked at is the shape it colors: only what reads the
            // color lights it.
            var look = mark.flatMap { $0.part == .answer ? nil : AdornmentPartLook(FormulaMarkLook($0, onDark: onDark())) } ?? AdornmentPartLook()
            look.ink = ink
            return look
        }
        // A press on a part drawn for a shape is the shape's: it selects it and a drag moves it, as one on a row does. Released, it opens the value.
        registrar.shapeFaces(atPart: { (_: CanvasEditor, shape: AnyShapeRecord, cell: FormulaCell) -> FormulaCell? in cell.shape == shape.id ? cell : nil },
                             click: { cell, editor in ElsewhereValues.open(cell, in: editor) })
        registrar.shapeFaces(atPart: { (_: CanvasEditor, shape: AnyShapeRecord, more: MoreValues) -> MoreValues? in more.shape == shape.id ? more : nil },
                             click: { more, editor in FieldCards.revealInPanel(more.shape, in: editor) })
        // The foot of a card is on the shape itself, where its values are opened as a row's are (`FormulaPlaces`); what stands for the rest is a
        // face of its own.
        registrar.shapeFaces(at: { editor, shape, point in editor.elsewhere?.more(at: point, on: shape) },
                             click: { more, editor in FieldCards.revealInPanel(more.shape, in: editor) })
    }
}

extension CanvasEditor {
    var elsewhere: ElsewhereValues? { service(ElsewhereValues.self) }
}

/// What the shapes that say their values elsewhere than in rows keep and answer: a card's foot, its words set, kept by shape until a commit or an
/// answer changes them; where each value stands; its parts for the keys.
@MainActor
final class ElsewhereValues {
    unowned let editor: CanvasEditor
    /// The foot of each card asked about (nothing in one that has none to say), until what it says changes.
    private var kept: [ShapeID: KeptFoot] = [:]

    private struct KeptFoot {
        /// Its values set; nil for a card with none to say.
        let line: AdornmentPartsLine?
        /// Where its parts are, along a strip this wide.
        var laid: (width: CGFloat, parts: [PlacedPart])?
    }

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.formulas?.onChange { [weak self] change in self?.answersLanded(change) }
        editor.fieldNumbers?.onTurn { [weak self] ids in self?.sayAgain(ids) }
        // A type's names or fields changed: what cards say along their feet is said again. The tabs and the pills are made again by the
        // rows' book, which hears the same.
        editor.types?.onChange { [weak self] _ in self?.forgetEverything() }
        editor.colors?.onChange { [weak self] in self?.fileColorsChanged() }
    }

    // MARK: What changes

    /// Answers landed: the shapes whose values moved say them again. A property's answer (`$color`) is none of their values.
    private func answersLanded(_ change: FormulaAnswersChange) {
        sayAgain(Set(change.slots.filter { $0.value.contains { !$0.hasPrefix("$") } }.keys))
        // The dot of a color that moved, on a chip or a title.
        let colored = Set(change.slots.filter { $0.value.contains(ColorDots.slot) }.keys)
        guard !colored.isEmpty else { return }
        editor.adornmentsDidChange(for: colored)
        editor.shapeSpotsDidChange()
    }

    /// The file's colors changed: a shape that holds a color the file had not, or has no more, is in its formula's color or out of it, and
    /// its dot with it.
    private func fileColorsChanged() {
        let holding = Set(editor.document.shapes.lazy.filter { $0.ownColor != nil }.map(\.id))
        if !holding.isEmpty { editor.adornmentsDidChange(for: holding) }
    }

    /// These shapes' values are said another way, with no commit to them: their cards and tabs are made again as they are next drawn. An arrow's
    /// pill is made again by what tells every text of its values (`TypeFormulaNames`, `FieldNumbers`).
    private func sayAgain(_ ids: Set<ShapeID>) {
        guard !ids.isEmpty else { return }
        var tabs: Set<ShapeID> = []
        for id in ids {
            kept[id] = nil
            if let record = editor.document[id], editor.registry.titleTabIsFollowed(record.kind) { tabs.insert(id) }
        }
        if !tabs.isEmpty { editor.adornmentsDidChange(for: tabs) }
        editor.setNeedsDisplay()
        editor.shapeSpotsDidChange()
    }

    private func forgetEverything() {
        kept = [:]
        editor.setNeedsDisplay()
    }

    // MARK: A card's foot

    /// How a kind's card has its foot; nil for a kind with none.
    private func footMark(of kind: ShapeKind) -> ValuesFootMark? {
        editor.registry.memo(FootKind(kind: kind)) { editor.registry.contributions(to: ValuesFeet.self, for: kind).first }
    }

    /// The card a shape's foot is along; nil for one of another kind, and one with no room for a foot now.
    private func footCard(of record: AnyShapeRecord) -> CGRect? { footMark(of: record.kind)?.card(record, editor) }

    private struct FootKind: Hashable { let kind: ShapeKind }

    /// The foot of a shape's card, its values set once and laid out once for a width: nil for one with none to say, and for a kind with no foot.
    func foot(of id: ShapeID, kind: ShapeKind, in card: CGRect, record: () -> AnyShapeRecord) -> ValuesFoot? {
        guard let edge = footMark(of: kind)?.edge else { return nil }
        if kept[id] == nil {
            guard let book = editor.fieldBook else { return nil }
            if kept.count >= 4_096 { kept = [:] }
            let values = ElsewhereWords.line(of: record(), in: book, gaps: .foot, beginsLine: true)
            kept[id] = KeptFoot(line: values.map { AdornmentPartsLine($0, set: ValuesFootStyle.parts, ink: .labelColor) })
        }
        guard let line = kept[id]?.line else { return nil }
        let strip = ValuesFootStyle.strip(of: card, edge: edge), parts: [PlacedPart]
        if let laid = kept[id]?.laid, laid.width == strip.width {
            parts = laid.parts
        } else {
            parts = line.placed(from: ValuesFootStyle.inset, around: strip.height / 2, in: strip.width - 2 * ValuesFootStyle.inset)
            kept[id]?.laid = (strip.width, parts)
        }
        return ValuesFoot(line: line, strip: strip, placed: parts, mark: { [weak editor] in editor?.formulaMark(of: $0) })
    }

    // MARK: Where they stand

    /// What a shape says its values on, laid out: a card's foot, or the labels a frame's tab and an arrow's pill are among. Nil for one drawn as a
    /// skeleton, and for any other kind.
    private func saying(of record: AnyShapeRecord) -> (parts: [AdornmentFrame.Part], labels: [AdornmentFrame])? {
        guard !editor.drawsSkeleton(of: record.id) else { return nil }
        if footMark(of: record.kind) != nil {
            return (footCard(of: record).flatMap { foot(of: record.id, kind: record.kind, in: $0, record: { record })?.parts } ?? [], [])
        }
        guard editor.registry.titleTabIsFollowed(record.kind) || editor.registry.relates(record.kind) else { return nil }
        let labels = editor.adornmentFrames(of: record.id)
        return (labels.flatMap(\.parts), labels)
    }

    /// Where each value of a shape stands, for whoever lights or writes it: a value, a name of its own, what is struck out beside it, and where
    /// the next value goes. A frame's are on its tab, an arrow's in its pill, a card's along its foot; at no other kind.
    func places(of record: AnyShapeRecord) -> [FormulaPlace] {
        let said = saying(of: record)
        // A shape that says its values nowhere but in rows still has the dot of its color, on a chip or its title.
        let parts = said.map { $0.labels.isEmpty ? $0.parts + colorParts(of: record) : $0.parts } ?? colorParts(of: record)
        let labels = said?.labels ?? []
        var places: [FormulaPlace] = []
        for part in parts where !part.isMore {
            guard let cell = part.id.base.base as? FormulaCell else { continue }
            places.append(FormulaPlace(cell.slot, part.rect, cell.content, wordsSize: part.wordsSize, wordsInset: part.wordsInset))
            for word in part.words {
                guard let own = word.id?.base.base as? FormulaCell else { continue }
                places.append(FormulaPlace(own.slot, word.rect, own.content, wordsSize: part.wordsSize, wordsInset: part.wordsInset))
            }
        }
        if let said, let next = footMark(of: record.kind).map({ nextOnFoot(of: record, edge: $0.edge, after: said.parts.last) }) ?? nextOffShape(of: record, labels: labels) {
            places.append(next)
        }
        return places
    }

    /// The dot of the color a formula gave a shape, where it is drawn: after a chip, or its title. None for one drawn as a skeleton.
    private func colorParts(of record: AnyShapeRecord) -> [AdornmentFrame.Part] {
        guard !editor.drawsSkeleton(of: record.id), editor.formulas?.hasFormulas == true else { return [] }
        return editor.adornmentFrames(of: record.id).flatMap(\.parts).filter { ($0.id.base.base as? FormulaCell)?.slot == ColorDots.slot }
    }

    /// Where the next value goes along a card's foot: past the last, or where the first would be; never past the card.
    private func nextOnFoot(of record: AnyShapeRecord, edge: CGFloat, after last: AdornmentFrame.Part?) -> FormulaPlace? {
        guard let card = footCard(of: record) else { return nil }
        let strip = ValuesFootStyle.strip(of: card, edge: edge), outset = FormulaMarkLook.padding, height = ValuesFootStyle.parts.boxHeight
        let width = Self.width(of: FieldWords.addValue, in: ValuesFootStyle.font) + 2 * outset
        let end = last.map { ($0.words.last?.rect ?? $0.rect).maxX - outset + ElsewhereWords.Gaps.foot.values } ?? strip.minX + ValuesFootStyle.inset
        let x = min(end - outset, max(strip.minX, strip.maxX - ValuesFootStyle.inset - width))
        return FormulaPlace("", CGRect(x: x, y: strip.midY - height / 2, width: width, height: height), .new, wordsSize: ValuesFootStyle.font.pointSize)
    }

    /// Where the next value goes off a shape: past the end of a frame's tab, beside one turned down its edge, and where a tab would begin on a frame
    /// with no room for one; where an arrow's pill is, or would be.
    private func nextOffShape(of record: AnyShapeRecord, labels: [AdornmentFrame]) -> FormulaPlace? {
        let font = AdornmentPartsSetting.label.font, size = font.pointSize, inset = AdornmentPartsSetting.label.padding, height = AdornmentLayout.rowHeight
        let width = Self.width(of: FieldWords.addValue, in: font) + height
        if editor.registry.titleTabIsFollowed(record.kind) {
            guard let box = record.box else { return nil }
            // A tab keeps its size on screen.
            let unit = 1 / editor.shapeContext.zoom, tab = labels.first { $0.adornment == .of(TitleTab.self) }?.rect
            let origin = tab.map { CGPoint(x: $0.maxX + AdornmentLayout.spacing * unit, y: $0.minY) }
                ?? CGPoint(x: box.minX + AdornmentLayout.tabInset * unit, y: box.minY - height / 2 * unit)
            return FormulaPlace("", CGRect(x: origin.x, y: origin.y, width: width * unit, height: height * unit), .new, wordsSize: size * unit, wordsInset: inset * unit)
        }
        if let pill = labels.first(where: { [.of(ValuesPill.self), .of(RelationshipPill.self), .of(ChannelPill.self)].contains($0.adornment) })?.rect, pill.width > height {
            return FormulaPlace("", pill, .new, wordsSize: size, wordsInset: inset)
        }
        guard let geometry = editor.shapeContext.geometry(of: record.id), !geometry.outline.isEmpty else { return nil }
        // The middle of its line: the point halfway along its outline, or halfway between the two there.
        let count = geometry.outline.count, before = geometry.outline[(count - 1) / 2], after = geometry.outline[count / 2]
        let middle = geometry.label.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: (before.x + after.x) / 2, y: (before.y + after.y) / 2)
        return FormulaPlace("", CGRect(x: middle.x - width / 2, y: middle.y - height / 2, width: width, height: height), .new, wordsSize: size, wordsInset: inset)
    }

    /// What stands for the values a card's foot has no room for, at a point (world units) on the card.
    func more(at point: CGPoint, on record: AnyShapeRecord) -> MoreValues? {
        guard footMark(of: record.kind) != nil, let last = saying(of: record)?.parts.last, last.isMore, last.rect.contains(point) else { return nil }
        return last.id.base.base as? MoreValues
    }

    /// Where Find marks one of a shape's values: on the value, else on what stands for those the line has no room for. Nil where the shape says none.
    func findRect(of record: AnyShapeRecord, field key: String) -> CGRect? {
        let parts = saying(of: record)?.parts ?? []
        return (parts.first { ($0.id.base.base as? FormulaCell)?.slot == key } ?? parts.first(where: \.isMore))?.rect
    }

    private static func width(of text: String, in font: NSFont) -> CGFloat {
        NSAttributedString(string: text, attributes: [.font: font]).size().width.rounded(.up)
    }

    // MARK: The keys

    /// The values of a shape as its parts (⌥Tab), in the order the board reads them: each named as its line says it (`points, 24, worked out`),
    /// opened by Return, its formula's names stepped over by ← and →; and the part that stands for the others, which opens the panel's values.
    func parts(of record: AnyShapeRecord) -> [ShapePart] {
        let said = saying(of: record)
        return (said.map { $0.labels.isEmpty ? $0.parts + colorParts(of: record) : $0.parts } ?? colorParts(of: record)).compactMap { part in
            if let more = part.id.base.base as? MoreValues {
                return ShapePart(id: more, title: part.spoken, role: .button, rect: part.rect) { FieldCards.revealInPanel(more.shape, in: $0) }
            }
            return (part.id.base.base as? FormulaCell).map { Self.valuePart($0, spoken: part.spoken, rect: part.rect) }
        }
    }

    private static func valuePart(_ cell: FormulaCell, spoken: String, rect: CGRect) -> ShapePart {
        ShapePart(id: cell, title: spoken, role: .button, rect: rect, press: { editor in
            // A loop's pill is pressed before the value is opened (`FormulaLight.press`).
            if editor.formulaLight?.press(cell) != true { open(cell, in: editor) }
        }, adjust: { editor, step in
            switch step.adjacentDirection {
            case .left: editor.formulaLight?.step(by: -1) ?? false
            case .right: editor.formulaLight?.step(by: 1) ?? false
            default: false
            }
        })
    }

    // MARK: Pressing

    /// Opens a value where it stands.
    static func open(_ cell: FormulaCell, in editor: CanvasEditor) { editor.openPart(cell) }
}

extension ElsewhereValues: EditorService {
    /// A commit that names a shape says its card's foot again.
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !kept.isEmpty else { return }
        if changes.replacedDocument { return forgetEverything() }
        for ids in [changes.added, changes.removed, changes.elsewhere] { for id in ids { kept[id] = nil } }
        for id in changes.changed where !changes.moved.contains(id) { kept[id] = nil }
    }

    func boardDidChange(_ change: BoardChange, in editor: CanvasEditor) {
        if change.isFileReplaced { forgetEverything() }
    }
}

extension AdornmentPartLook {
    /// The look of a value that is lit, as the look of a part.
    @MainActor
    init(_ look: FormulaMarkLook) {
        self.init(fill: look.fill, line: look.line, lineWidth: look.lineWidth, ink: look.ink, quietInk: look.quietInk)
    }
}
