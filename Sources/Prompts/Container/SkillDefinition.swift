import AppKit
import Canvas
import Geometry
import Connections
import ContextMenus
import DetailPanel
import Keyboard
import Mentions
import Selection
import SwiftUI
import TableOfContents
import Titles

/// A skill: a region of its board that holds the skill's files, its name in a tab on its top edge. Pressed hollow, as a frame is: holding
/// files, only its border and its tab grab it.
@MainActor
struct SkillDefinition {}

extension SkillDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Skill>, in context: RenderContext) {
        let cg = context.cg, width = PromptStyle.borderWidth / context.zoom, inset = shape.frame.insetBy(dx: width / 2, dy: width / 2)
        cg.saveGState()
        cg.addPath(PromptStyle.path(shape.frame, radius: PromptStyle.regionCornerRadius))
        cg.setFillColor(PromptStyle.region.cgColor)
        cg.fillPath()
        if inset.width > 0, inset.height > 0 {
            cg.addPath(PromptStyle.path(inset, radius: PromptStyle.regionCornerRadius - width / 2))
            cg.setStrokeColor(PromptStyle.border.cgColor)
            cg.setLineWidth(width)
            cg.strokePath()
        }
        cg.restoreGState()
        context.shapes.service(SkillKeeper.self)?.drawFoot(of: shape)
    }

    /// Its frame, met level at the middle of a side: where its dot is, so an arrow to a prompt leaves from there.
    func geometry(of shape: ShapeRecord<Skill>, in context: ShapeContext) -> ShapeGeometry {
        ShapeGeometry(outline: shape.frame.polygon, bounds: shape.frame, entries: ShapeEntry.sides(of: shape.frame))
    }

    func indicatorPath(of shape: ShapeRecord<Skill>, in context: ShapeContext) -> CGPath {
        PromptStyle.path(shape.frame, radius: PromptStyle.regionCornerRadius)
    }

    func hitTest(_ point: CGPoint, on shape: ShapeRecord<Skill>, in context: ShapeContext) -> Bool {
        let box = shape.frame, reach = PromptStyle.borderReach / context.zoom
        guard box.insetBy(dx: -reach, dy: -reach).contains(point) else { return false }
        guard context.hasContents(shape.id) else { return true }
        // The strip along the bottom is the skill's own: where it's saved, and Try It.
        let inside = box.insetBy(dx: reach, dy: reach)
        return inside.isEmpty || !inside.contains(point) || point.y >= box.maxY - SkillStyle.footHeight
    }

    var hitMargin: HitMargin { HitMargin(view: PromptStyle.borderReach) }
}

/// It holds only what's put in it: it takes in nothing it lands on, and keeps the strip along its bottom for itself. No page or note put down
/// in it covers another.
extension SkillDefinition: ShapeContaining {
    var takesInWhatItLandsOn: Bool { false }
    var contentInsets: ContentInsets { ContentInsets(bottom: SkillStyle.footRoom) }
    var contentSpacing: ContentSpacing? { SkillSpace.kept }
}

extension SkillDefinition: TakesBoundShapes {}

/// Its name is typed in its tab as it's put down.
extension SkillDefinition: NamedAsPlaced {
    var kindName: String { SkillStyle.label }

    func fixedName(_ typed: String) -> String { SkillName.typed(typed) }

    /// Return, or Tab, goes on from the name to the description.
    func didName(_ ending: TitleField.Ending, context: EditContext<Skill>) {
        if ending == .done || ending == .tab { context.service(SkillKeeper.self)?.describe(context.shapeID) }
    }
}

/// The marquee selects it when it reaches its edge or holds it whole, never drawn wholly inside it.
extension SkillDefinition: BrushHitTesting {
    func brushHitTest(_ brush: CGRect, on shape: ShapeRecord<Skill>, in context: ShapeContext) -> Bool {
        let box = shape.frame
        return !(brush.minX > box.minX && brush.maxX < box.maxX && brush.minY > box.minY && brush.maxY < box.maxY)
    }
}

/// Zoomed out: its surface and its border's ring, two fills; its tab is over it as in full.
extension SkillDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<Skill>, in context: RenderContext) {
        let box = shape.frame, cg = context.cg, width = PromptStyle.borderWidth / context.zoom, inside = box.insetBy(dx: width, dy: width)
        cg.setFillColor(PromptStyle.region.cgColor)
        cg.fill(box)
        if !inside.isEmpty { cg.addRect(inside) }
        cg.addRect(box)
        cg.setFillColor(PromptStyle.border.cgColor)
        cg.fillPath(using: .evenOdd)
    }
}

@MainActor
enum SkillStyle {
    /// The Prompt kit's id, which the root declares: a part can't name it.
    static let kit = KitID("prompt-kit")
    static let label = "Skill"
    /// VoiceOver says it after the name: “commit-message, skill, 3 files”.
    static let spokenKind = "skill"
    static let symbol = "book"
    static let readOnlySymbol = "lock"
    static let placeholder = "Untitled Skill"
    /// What the tab says before it has a name.
    static let namePlaceholder = "skill-name"
    /// The strip along the bottom, and what of it a skill grows to keep clear under its files (the rest is the room files have anyway).
    static let footHeight: CGFloat = 46
    static let footRoom: CGFloat = 40
    /// How long a dropped file that was left out is named.
    static let leftOutTime = Duration.seconds(4)
    static let footButtonsGap: CGFloat = 10
    static let fileSize = CGSize(width: 420, height: 100)
    static let promptGap: CGFloat = 80
    /// A skill opened from its folder: how far apart its files of one line are, and how many to a column.
    static let lineGap: CGFloat = 12
    static let linesInAColumn = 20
    /// How tall a plugin's skill's columns of whole cards may be, where `SKILL.md` is shorter.
    static let cardColumn: CGFloat = 1200
    /// Just about its empty SKILL.md; it grows as that does.
    static let size = CGSize(width: 468, height: 240)
    static let minimumSize = CGSize(width: 240, height: 120)

    /// What it holds, by how many: its files, then its notes.
    static func accessibleContents(_ files: Int, notes: Int) -> [String] {
        let said = [(files, "file"), (notes, "note")].filter { $0.0 > 0 }.map { "\($0.0.formatted()) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return said.isEmpty ? ["Empty"] : said
    }
}

extension PluginRegistrar {
    /// The kind: its look, its name, its panel and the Skill tool.
    mutating func skills() {
        shape(SkillDefinition()) { skill in
            skill.label(SkillStyle.label, systemImage: SkillStyle.symbol)
            let place = skill.editingPlacement(size: SkillStyle.size, minimumSize: SkillStyle.minimumSize) { Skill() }
            skill.tool(label: SkillStyle.label, systemImage: SkillStyle.symbol, shortcut: "l", placing: place)
            skill.tint(PromptStyle.tint)
            skill.title(symbolInPill: true, placeholderInPill: SkillStyle.namePlaceholder)
            skill.titlePillLook { skill, _ in skill.props.origin == nil ? nil : TitlePillLook(symbol: SkillStyle.readOnlySymbol) }
            skill.titleTab { _, _ in TitleTabLook(surface: PromptStyle.region, edge: PromptStyle.border) }
            skill.mentionable()
            skill.resizable(minimumSize: place.minimumSize)
            skill.contentsRow { _, _ in ContentsLabel("", placeholder: SkillStyle.placeholder, systemImage: SkillStyle.symbol) }
            skill.details(header: { $skill in TitleHeader($skill, placeholder: SkillStyle.placeholder, systemImage: SkillStyle.symbol) }) {}
            skill.accessibility { skill, editor in
                guard editor.document[skill.id] != nil else { return nil }
                let files = SkillContents(of: skill.id, on: editor.document)?.files.count ?? 0
                return AccessibleTraits(kind: SkillStyle.spokenKind, labelParts: SkillStyle.accessibleContents(files, notes: editor.shapeContext.contents(of: skill.id).count - files))
            }
            skill.connectMakings { _, source, editor in editor.skillKeeper?.makings(from: source.shape) ?? [] }
            skill.contextMenu {
                MenuItem(command: .trySkill)
                MenuItem(command: .newSkillFile)
                MenuItem(command: .copySkill)
                MenuItem(SkillWords.delete, in: SelectionMenuGroup.self, id: CanvasCommand.delete.rawValue,
                         titledFor: { skill, editor in SkillContents(of: skill, on: editor.document).map { SkillWords.deletes($0.files.count) } },
                         perform: { ids, editor in editor.deleteShapes(ids) })
            }
            skill.shapeParts(named: "files") { editor, skill in
                (SkillContents(of: skill.id, on: editor.document)?.files ?? []).compactMap { file in
                    editor.shapeContext.frame(of: file.id).map { frame in
                        ShapePart(id: file.id, title: file.path?.text ?? SkillWords.untitledFile, role: .link, rect: frame) { $0.selection = file.id }
                    }
                }
            }
        }
        skillCommands()
        skillPlacing()
        skillOpening()
    }

    /// What holds of skills whatever kits are on: deleting one takes what's in it along, where a frame lets go of what it holds.
    mutating func skillRules() {
        skillKeeping()
        willDelete { ids, transaction in
            let skills = ids.filter { transaction.document[$0]?.kind == Skill.kind }
            guard !skills.isEmpty else { return }
            transaction.delete(Set(skills.flatMap { transaction.document.contents(of: $0, containingKinds: [Skill.kind]) }))
        }
    }
}
