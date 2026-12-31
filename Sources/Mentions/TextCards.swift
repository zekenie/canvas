import Canvas
import CoreGraphics

// A shape that is its words: a sticky note. A kind that says so is read, made and written by whatever works in
// words and names no such kind (a note's words changed in a skill's folder, a model's answer kept), as `MentionMakings` lets one
// make a shape of a name. Its words are mention text, so what names a shape goes with them.

/// The kinds whose shapes are words, at most once each.
public enum TextCards {}

extension TextCards: KeyedExtensionPoint {
    public typealias Contribution = TextCardContribution
    public static var owner: PluginID { .mentions }
    public static var scope: PointScope { .kinds }
    public static func uniqueKeys(of _: TextCardContribution, for target: ShapeTarget) -> [AnyHashable] { [target] }
    public static func summary(of _: TextCardContribution, for target: ShapeTarget) -> String { "text card → \(target)" }
}

/// The text card a new one is, at most one.
public enum TextCardByDefault {}

extension TextCardByDefault: KeyedExtensionPoint {
    public typealias Contribution = ShapeKind
    public static var owner: PluginID { .mentions }
    public static func uniqueKeys(of _: ShapeKind, for _: ShapeTarget) -> [AnyHashable] { ["the kind a new text card is"] }
    public static func summary(of kind: ShapeKind, for _: ShapeTarget) -> String { "new text cards → \(kind)" }

    public static func check(_ registry: Registry) throws(RegistryError) {
        guard let kind = registry.newTextCardKind, !registry.isTextCard(kind) else { return }
        throw .invalid(point: "TextCardByDefault", reason: "\(kind) shapes make new text cards, and are no text card (`textCard`)")
    }
}

/// How a kind's shapes are read, made and written as words. Only `textCard` makes one.
public struct TextCardContribution {
    let words: @MainActor (AnyShapeRecord) -> MentionText?
    let make: @MainActor (CGRect, MentionText) -> AnyShapeRecord
    let write: @MainActor (inout AnyShapeRecord, MentionText) -> Void
}

extension ShapeRegistrar where Definition.Props: BoxShapeProps {
    /// Its shapes are words: `words` reads them, `make` makes one of words in a rectangle (which it may make taller,
    /// for the words), and `write` puts others in place of one's, fitting it to them as typing would.
    public mutating func textCard(words: @escaping @MainActor (ShapeRecord<Definition.Props>) -> MentionText,
                                  make: @escaping @MainActor (CGRect, MentionText) -> Definition.Props,
                                  write: @escaping @MainActor (inout ShapeRecord<Definition.Props>, MentionText) -> Void) {
        contribute(TextCardContribution(
            words: { $0.typed(as: Definition.Props.self).map(words) },
            make: { AnyShapeRecord(ShapeRecord(make($0, $1))) },
            write: { record, text in
                guard var typed = record.typed(as: Definition.Props.self) else { return }
                write(&typed, text)
                record = AnyShapeRecord(typed)
            }), to: TextCards.self)
    }

    /// A new text card is one of this kind (`registry.newTextCard`): what words become where nothing says which kind.
    public mutating func makesTextCardsByDefault() { contribute(kind, to: TextCardByDefault.self) }
}

extension Registry {
    /// Whether a kind's shapes are words (`textCard`).
    public func isTextCard(_ kind: ShapeKind) -> Bool { textCard(of: kind) != nil }

    private func textCard(of kind: ShapeKind) -> TextCardContribution? { contributions(to: TextCards.self, for: kind).first }

    /// A shape's words, for a text card; nil for any other shape.
    public func words(of record: AnyShapeRecord) -> MentionText? { textCard(of: record.kind)?.words(record) }

    /// Puts `words` in place of a text card's, as its kind does, in no document: what a transaction writes back
    /// (`transaction.update`). False, changing nothing, for a shape that isn't one.
    @discardableResult
    public func write(_ words: MentionText, to record: inout AnyShapeRecord) -> Bool {
        guard let card = textCard(of: record.kind), !record.isOpaque else { return false }
        card.write(&record, words)
        return true
    }

    /// Adds `words` at the end of a text card, as `write` does.
    @discardableResult
    public func append(_ words: MentionText, to record: inout AnyShapeRecord) -> Bool {
        guard let said = self.words(of: record) else { return false }
        return write(said.appending(words), to: &record)
    }

    /// The kind a new text card is (`makesTextCardsByDefault`); nil where none is.
    public var newTextCardKind: ShapeKind? { contributions(to: TextCardByDefault.self).first?.value }

    /// A new text card of `words` in `frame`, in no document; nil where no kind makes one.
    public func newTextCard(_ words: MentionText, in frame: CGRect) -> AnyShapeRecord? {
        newTextCardKind.flatMap(textCard)?.make(frame, words)
    }
}

extension ScopedMentionText {
    /// This text with `more` after it, on a line of its own: what a text card adds at its end. Either alone where the
    /// other says nothing.
    public func appending(_ more: ScopedMentionText) -> ScopedMentionText {
        if more.isBlank { return self }
        if isBlank { return more }
        let ends = if case .text(let text)? = runs.last { text.last?.isNewline == true } else { false }
        return ScopedMentionText(runs + (ends ? [] : [.text("\n")]) + more.runs)
    }
}
