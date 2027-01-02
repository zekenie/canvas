import AppKit
import Canvas
import CanvasRPC
import CoreGraphics
import Foundation
import Mentions

// A row's value that mentions shapes: its text with a pill for each mention, on the row's one line, as the note's words have them. What is
// drawn is what Mentions is told is there (`mentionTexts(in:)`), so a pill in a row is one in the words to everything that reads them: the
// pointer, a double-click, ⌥Tab and VoiceOver. A value with no mention is a line of plain text, and nothing here is asked of it.

/// A value that mentions shapes, as its row says it: laid out for the row's width, its pills by the names their shapes have now.
public struct RowMentions: Equatable, Sendable {
    public var line: FittedMentions
    /// The row ends in `›`: there is more in the value than its line.
    public var hasMore: Bool
    /// What the whole value reads as, for what says the row aloud.
    public var spoken: String

    public var width: CGFloat { line.width }
}

extension ShapeCapability {
    /// The kinds that say where their rows go (`typeRows(drawnIn:)`).
    static let drawingTypeRows = ShapeCapability("with rows") { $0.registry.typeRows(of: $0.kind) != nil }
}

/// How the text of a row that mentions shapes looks: the row's, its pills those of a note's words.
@MainActor
enum RowMentionStyle {
    private static let font = NSFont.systemFont(ofSize: TypesStyle.rowFontSize)
    /// The height of its line: the font's own, which a pill beside words would otherwise be a point over where pills are looked for, and not
    /// where they are drawn.
    static let lineHeight = ceil(font.ascender - font.descender)
    static let plain = MentionTextStyle(font: font, color: TypesStyle.rowInk, lineHeight: lineHeight)
    static let needed = MentionTextStyle(font: font, color: TypesStyle.neededTextInk, lineHeight: lineHeight)
    static let wrong = MentionTextStyle(font: font, color: TypesStyle.wrongInk, lineHeight: lineHeight)

    static func of(_ look: RowLook) -> MentionTextStyle {
        switch look {
        case .wrong: wrong
        case .neededInside: needed
        case .plain, .empty, .needed: plain
        }
    }
}

/// Registers what the rows of a note draw of mentions, for the pointer and the keys (Mentions' faces and parts).
@MainActor
func registerRowMentions(into registrar: inout PluginRegistrar) {
    registrar.forShapes(adopting: .drawingTypeRows) { rowed in
        rowed.mentionTexts(in: "values") { record, editor in editor.rowBook?.mentionPlacements(of: record) ?? [] }
    }
}

extension RowBook {
    /// What a value that mentions shapes says in a column `width` wide: as much of it as fits, a pill that runs past the end cut with `…`.
    /// Nil for text that mentions nothing.
    func mentioning(_ stored: String, width: CGFloat, hasMore: Bool, on note: ShapeID) -> RowMentions? {
        let text = MentionText(stored: stored)
        guard text.mentionsAny else { return nil }
        file(text, on: note)
        return RowMentions(line: fit.fit(text, width: max(0, width - (hasMore ? Self.chevronRoom : 0))), hasMore: hasMore,
                           spoken: text.plainText(label: label(of:)).trimmingCharacters(in: .whitespaces))
    }

    /// The same for a list's items, as many as fit with the rest counted: `@Ann, @Sam +2`.
    func mentioning(_ items: [String], width: CGFloat, on note: ShapeID) -> RowMentions? {
        let texts = items.map { MentionText(stored: $0) }
        guard texts.contains(where: \.mentionsAny) else { return nil }
        for text in texts { file(text, on: note) }
        return RowMentions(line: fit.fit(texts, width: max(0, width - Self.chevronRoom)), hasMore: true,
                           spoken: MentionFit.joined(texts).plainText(label: label(of:)))
    }

    /// What the row of a value left with no name yet says, its mentions by the names their shapes have.
    func words(ofUnnamed draft: String, on note: ShapeID) -> String {
        if MentionText.mayMention(stored: draft) { file(MentionText(stored: draft), on: note) }
        return editor?.fieldBook?.liveWords(ofUnnamed: draft) ?? draft
    }

    /// Where each of a note's rows draws text that mentions shapes, in world units.
    func mentionPlacements(of record: AnyShapeRecord) -> [MentionTextPlacement] {
        guard record[FieldValuesProperty.self]?.mayMention == true, let subject = subject(of: record), !subject.isType,
              let block = rowsRect(of: record) else { return [] }
        return shownRows(of: record, subject: subject, template: template(subject), block: block).rows.compactMap { row in
            guard case .mentioning(let mentions) = row.content, !row.isTypedIn else { return nil }
            return placement(of: mentions, in: row.offset(by: block.origin), style: RowMentionStyle.plain)
        }
    }

    /// Where a row draws it: its line in the middle of the row, where the line of a value with no mention is.
    func placement(of mentions: RowMentions, in row: ShownRow, style: MentionTextStyle) -> MentionTextPlacement {
        let height = RowMentionStyle.lineHeight
        let box = CGRect(x: row.valueRect.minX, y: row.rect.midY - height / 2, width: mentions.width + 1, height: height + 1)
        return MentionTextPlacement(mentions.line.text, in: box, style: style, lines: 1, names: mentions.line.names)
    }

    // MARK: Laying out

    private func label(of target: PartAddress) -> String? { editor?.mentions?.resolve(target).appearance?.label }

    private var fit: MentionFit { MentionFit(style: RowMentionStyle.plain, mentions: editor?.mentions) }

    /// Files each shape a text mentions with the name it is laid out with, and the note that shows it, so a rename finds the rows that say
    /// it, as it does for a relation row's pills. A row's own name is its shape's to change, and any change of the shape lets the note go.
    private func file(_ text: MentionText, on note: ShapeID) {
        for target in text.mentionedTargets {
            pillLabels[target.shape] = pillLabel(of: target.shape)
            holders[target.shape, default: []].insert(note)
            if target.part != nil { viaHolders[target.shape, default: []].insert(note) }
        }
    }
}
