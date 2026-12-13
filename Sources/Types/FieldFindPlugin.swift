import Adornments
import Canvas
import CoreGraphics
import Find
import Foundation
import Titles

extension PluginID {
    public static let fieldFind: PluginID = "field-find"
}

extension ShapeCapability {
    /// The kinds whose shapes show what their `fieldValues` hold on the shape, or on its line: those that say where their
    /// rows go, those whose card says them along its foot, and those that relate (an arrow's values, in its pill).
    static let showingFieldValues = ShapeCapability("showing field values") {
        guard $0.holds(FieldValuesProperty.self) else { return false }
        return $0.registry.typeRows(of: $0.kind) != nil || $0.registry.relates($0.kind)
            || !$0.registry.contributions(to: ValuesFeet.self, for: $0.kind).isEmpty
    }

    /// The kinds whose shapes say them after their title, in its tab.
    static let sayingFieldValuesInItsTab = ShapeCapability("saying field values in its tab") {
        $0.holds(FieldValuesProperty.self) && $0.registry.hasTitleTab($0.kind) && !$0.adopts(.showingFieldValues)
    }
}

/// Field values, for Find: on every kind that shows them, a text for each value a shape has (typed, or worked out by a
/// formula: `FieldBook.shown`), its types' fields first and then its own, as the shape shows it. A hit marks the value where it stands,
/// the same mark for each range of the text.
///
/// - On a note it marks its row's value as a highlighter does; a match inside a row with more in it marks that row's summary
///   (the row gives every text under it, one a line, at any depth), a match in a folded row the fold. A row's pills are not
///   searched: the note each names is found on its own.
/// - On a card's foot, an arrow's pill or a frame's tab it marks the value, or what stands for those there is no room for (`+2 ›`);
///   on an arrow of a relationship type the type's pill, which says the first and opens the rest. On a tab, which may be dark, a hit
///   is ringed, as one in the title is.
///
/// A type's own note gives nothing (its kinds are not values) and a yes or no has no text.
/// A plugin value of its own, after Find and Types, so a list without Find leaves it out.
public struct FieldFindPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .fieldFind }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.forShapes(adopting: .showingFieldValues) { $0.findableFieldValues() }
        registrar.forShapes(adopting: .sayingFieldValuesInItsTab) { tabbed in
            // A tab shows zoomed out too, its title alone.
            tabbed.findableFieldValues(look: .ring) { record, _, context in context.editor.titlePillRect(of: record.id) }
        }
        // A relationship type is a pill with its name on it, and its title pill is hidden (the capsule is the name), so
        // Titles gives Find no text for it: its name is found here, a hit ringing the capsule, which is the shape's whole box.
        registrar.forShapes(holding: RelationshipProperty.self) { relationshipTypes in
            relationshipTypes.findableTexts("relationship type name",
                                            look: .ring,
                                            texts: { record, context in
                                                guard record[RelationshipProperty.self] == true, let title = context.registry.title(of: record) else { return [] }
                                                return [FindableText(field: TitleProperty.key.rawValue, text: title)]
                                            },
                                            rects: { record, _, ranges, context in
                                                guard let bounds = context.editor.shapeContext.geometry(of: record.id)?.bounds, !bounds.isNull else {
                                                    return ranges.map { _ in [] }
                                                }
                                                let ring = CGRect(origin: .zero, size: bounds.size)
                                                return ranges.map { _ in [ring] }
                                            })
        }
    }
}

extension ScopedRegistrar {
    /// The shapes' values as Find's texts, each marked where the shape says it.
    fileprivate mutating func findableFieldValues(look: FindLook = .marker,
                                                  zoomedOut: (@MainActor (AnyShapeRecord, String, FindContext) -> CGRect?)? = nil) {
        // What is said on a label (a pill, a tab) keeps its size on the screen: laid out again at each zoom.
        findableTexts("field value", look: look, followsZoom: true,
                      affected: { changes, context in context.service(RowBook.self)?.reached(by: changes) ?? [] },
                      zoomedOut: zoomedOut,
                      texts: { record, context in context.service(RowBook.self)?.findTexts(of: record) ?? [] },
                      rects: { record, field, ranges, context in
                          guard let bounds = context.editor.shapeContext.geometry(of: record.id)?.bounds, !bounds.isNull,
                                let rect = context.service(RowBook.self)?.findRect(of: record, field: field) else { return ranges.map { _ in [] } }
                          let place = rect.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
                          return ranges.map { _ in [place] }
                      })
    }
}

extension RowBook {
    /// Where a hit in one of a shape's values is marked, world units; nil where the shape shows none of them.
    func findRect(of record: AnyShapeRecord, field key: String) -> CGRect? {
        guard let editor else { return nil }
        if kinds.contains(record.kind) { return findRowRect(of: record, field: key) }
        // A relationship's pill says the first of its values and opens the rest, so a hit marks the pill.
        if editor.registry.relates(record.kind) {
            let graph = editor.relationships?.graph
            let pill = editor.adornmentFrames(of: record.id).first { frame in
                (frame.adornment == .of(RelationshipPill.self) || frame.adornment == .of(TypeChips.self)) && !frame.isOverflow
                    && frame.tag.flatMap { UUID(uuidString: $0.raw) }.map { graph?.isRelationshipType(ShapeID($0)) == true } == true
            }
            if let pill { return pill.rect }
        }
        // Where its values aren't said (a tab turned down its edge, a pill with no room on a short line), what stands for the shape.
        return editor.elsewhere?.findRect(of: record, field: key) ?? editor.titlePillRect(of: record.id) ?? editor.adornmentAnchor(of: record.id)
    }
}
