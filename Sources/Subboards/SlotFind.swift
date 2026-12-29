import Canvas
import Colors
import CoreGraphics
import Find
import Scheduling
import TableOfContents
import Titles

extension PluginID {
    public static let subboardFind: PluginID = "subboard-find"
}

/// A subboard's name for Find while it has a time: its card says it then, and its pill, where Titles' would find it, is hidden. A hit rings the whole
/// name, which may be cut short; zoomed out, where Titles says it over the card, it's tinted there. A plugin value of its own, after Find and
/// `SubboardsPlugin`, so a list without Find leaves it out.
public struct SubboardFindPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .subboardFind }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.findableTexts("name in a slot", of: Subboard.self, look: .ring, names: true,
                                zoomedOut: { sub, _, context in context.editor.titleCover(of: sub.id)?.rect },
                                texts: { sub, _ in
                                    guard sub[SlotProperty.self] != nil, let name = SlotCard.name(of: sub) else { return [] }
                                    return [FindableText(field: TitleProperty.key.rawValue, text: name)]
                                },
                                rects: { sub, _, ranges, context in
                                    guard let slot = sub[SlotProperty.self] else { return ranges.map { _ in [] } }
                                    let editor = context.editor, size = editor.shapeContext.frame(of: sub).size
                                    let face = SlotCard.face(of: sub, slot, height: size.height, from: editor.tableOfContents)
                                    let name = SlotCard.sheet(face, size, SlotCard.Inks(editor.colors?.colors(of: sub))).name
                                    return ranges.map { _ in name.map { [$0.insetBy(dx: -SlotStyle.ringOutset, dy: 0)] } ?? [] }
                                })
    }
}
