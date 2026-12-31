import Adornments
import AppKit
import Canvas
import Geometry
import Titles
import LanguageModels
import Selection

/// What Claude reads of a skill, about how many tokens of it, and when.
struct SkillWeight {
    /// Its name and description, always.
    var always: Int
    /// `SKILL.md`, when the skill is used.
    var used: Int
    /// The other pages, each when it's asked for.
    var asked: [(path: String, tokens: Int)]

    /// The pages no page names, which are never asked for.
    var unasked = 0

    var askedTokens: Int { asked.reduce(0) { $0 + $1.tokens } }
    var isLong: Bool { used > SkillContents.advisedTokens }
    /// All its pages together.
    var total: Int { used + askedTokens + unasked }

    @MainActor var label: String { "\(PageSheet.tokenText(total)) \(total == 1 ? "token" : "tokens")" }

    /// The rows the press opens: what, which, how much.
    var rows: [(title: String, detail: String, tokens: Int)] {
        var rows = [("Always", "name and description", always), ("When it’s used", FilePath.main.text, used)]
        if !asked.isEmpty { rows.append(("If it asks", asked.count == 1 ? asked[0].path : "\(asked.count) files", askedTokens)) }
        return rows
    }

    @MainActor var spoken: String { label + ": " + rows.map { "\($0.title.lowercased()) \($0.tokens.formatted())" }.joined(separator: ", ") }
}

/// The part of a skill's drawing that stands on its top edge beside its name.
enum SkillEdge: Hashable, Sendable {
    case tokens
}

extension PluginRegistrar {
    mutating func skillTokens() {
        selectionChanged { editor, _, _ in
            guard let keeper = editor.skillKeeper, let open = keeper.openTokens, editor.selection != open else { return }
            keeper.openTokens = nil
        }
        overlay(SkillTokensOverlay())
        decorationHits(withParts: { editor, point, include in
            editor.skillKeeper?.edgeHit(at: point, where: include)
        })
        shapeFaces(atPart: { _, shape, part -> SkillEdge? in shape.kind == Skill.kind ? part : nil },
                   click: { _, editor in
                       guard let id = editor.selection else { return }
                       editor.skillKeeper?.turnTokens(id)
                   })
        shapeParts(on: Skill.self, named: "token count") { editor, skill in
            guard let keeper = editor.skillKeeper, let pill = keeper.pill(of: skill.id) else { return [] }
            return [ShapePart(id: SkillEdge.tokens, title: keeper.weight(of: skill.id).spoken, role: .button, rect: editor.camera.toWorld(pill)) { editor in
                editor.skillKeeper?.turnTokens(skill.id)
            }]
        }
    }
}

extension SkillKeeper {
    func weight(of skill: ShapeID) -> SkillWeight {
        if let weight = weights[skill] { return weight }
        var weight = SkillWeight(always: 0, used: 0, asked: [])
        if let contents = SkillContents(of: skill, on: editor.document) {
            // As the folder has them, and a run: a pull's lines are what it costs.
            let pulls = GuardedPulls(editor.file[PulledLinesProperty.self]), unlinked = editor.skillLinks(in: skill)?.unlinked ?? []
            func written(_ file: SkillContents.File) -> String { pulls.writtenOut(file.props.text, of: file.id) }
            let main = contents.main.map(written) ?? "", matter = FrontMatter(main)
            let name = editor.document[skill]?[TitleProperty.self] ?? ""
            let described = [name, matter?.description ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
            weight.always = ModelTokens.estimate(described)
            weight.used = PageCost.tokens(of: main, isMain: true)
            var asked: [(path: String, tokens: Int)] = []
            for file in contents.files where file.path?.isMain != true && file.props.isPage {
                // One no page names is never asked for.
                if let path = file.path, !unlinked.contains(file.id) { asked.append((path.text, ModelTokens.estimate(written(file)))) }
                else { weight.unasked += ModelTokens.estimate(written(file)) }
            }
            weight.asked = asked
        }
        weights[skill] = weight
        return weight
    }

    func forgetWeights(_ changes: ChangeSet) {
        guard !weights.isEmpty else { return }
        if changes.replacedDocument || changes.fileValues.contains(PulledLinesProperty.key) { return weights = [:] }
        for id in changes.shapeIDs.subtracting(changes.moved) {
            weights[id] = nil
            if let home = editor.document[id]?.container { weights[home] = nil }
            if let home = changes.before(id)?.container { weights[home] = nil }
        }
    }

    func turnTokens(_ skill: ShapeID) {
        openTokens = openTokens == skill ? nil : skill
        editor.setNeedsDisplay()
    }

    /// The count's pill, in view points, on the skill's top edge at its far end; nil where there's nothing to count, or zoomed out.
    func pill(of skill: ShapeID) -> CGRect? {
        guard !editor.drawsSkeletons, let frame = editor.shapeContext.frame(of: skill), weight(of: skill).total > 0 else { return nil }
        let box = editor.camera.toView(frame), size = SkillTokensStyle.size(of: weight(of: skill).label)
        let pill = CGRect(x: (box.maxX - SkillTokensStyle.margin - size.width).rounded(), y: (box.minY - size.height / 2).rounded(), width: size.width, height: size.height)
        // The name has the edge first, on a skill too narrow for both.
        if let tab = editor.titlePillRect(of: skill), editor.camera.toView(tab).maxX + SkillTokensStyle.margin > pill.minX { return nil }
        return pill
    }

    /// The count, where it is under a world point.
    func edgeHit(at point: CGPoint, where include: (AnyShapeRecord) -> Bool) -> DecorationHit? {
        let reach = SkillTokensStyle.height / editor.camera.zoom
        let near = editor.paintOrder(in: CGRect(origin: point, size: .zero).insetBy(dx: -reach, dy: -reach * 2))
        for record in near.reversed() where record.kind == Skill.kind && include(record) {
            if pill(of: record.id)?.contains(editor.camera.toView(point)) == true { return DecorationHit(shape: record.id, part: SkillEdge.tokens) }
        }
        return nil
    }
}

@MainActor
enum SkillTokensStyle {
    static let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    static let titleFont = NSFont.systemFont(ofSize: 12, weight: .semibold)
    static let detailFont = NSFont.systemFont(ofSize: 11)
    /// The name's tab across the edge from it.
    static let height = AdornmentLayout.tabHeight
    static let inset: CGFloat = 7
    static let margin = AdornmentLayout.tabInset
    static let radius = AdornmentLayout.tabRadius
    static let popoverWidth: CGFloat = 190
    static let popoverPadding: CGFloat = 11
    static let popoverGap: CGFloat = 6
    static let popoverRadius: CGFloat = 8
    static let popoverFill = NSColor(white: 0.23, alpha: 1)
    static let popoverInk = NSColor.white
    static let popoverQuiet = NSColor(white: 0.72, alpha: 1)

    static func size(of label: String) -> CGSize {
        CGSize(width: ceil(label.size(withAttributes: [.font: font]).width) + inset * 2, height: height)
    }
}

private struct SkillTokensOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        let editor = context.editor
        guard !context.drawsSkeletons, let keeper = editor.skillKeeper else { return }
        let reach = SkillTokensStyle.height / editor.camera.zoom
        for record in editor.paintOrder(in: context.visibleRect.insetBy(dx: -reach, dy: -reach)) where record.kind == Skill.kind {
            guard let pill = keeper.pill(of: record.id) else { continue }
            let weight = keeper.weight(of: record.id), path = PromptStyle.path(pill.insetBy(dx: 0.5, dy: 0.5), radius: SkillTokensStyle.radius)
            context.cg.addPath(path)
            context.cg.setFillColor(PromptStyle.region.cgColor)
            context.cg.fillPath()
            context.cg.addPath(path)
            context.cg.setStrokeColor(PromptStyle.border.cgColor)
            context.cg.setLineWidth(1)
            context.cg.strokePath()
            let ink = weight.isLong ? PromptStyle.Tone.amber.ink : PromptStyle.quiet
            let text = weight.label as NSString, attributes: [NSAttributedString.Key: Any] = [.font: SkillTokensStyle.font, .foregroundColor: ink]
            let size = text.size(withAttributes: attributes)
            text.draw(at: CGPoint(x: pill.minX + SkillTokensStyle.inset, y: (pill.midY - size.height / 2).rounded()), withAttributes: attributes)
        }
        if let open = keeper.openTokens, let pill = keeper.pill(of: open) { popover(keeper.weight(of: open), under: pill, in: context) }
    }

    private func popover(_ weight: SkillWeight, under pill: CGRect, in context: OverlayContext) {
        let rows: [CardPiece] = weight.rows.map { row in
            let inner = SkillTokensStyle.popoverWidth - SkillTokensStyle.popoverPadding * 2
            return .column([
                .line([.words(row.title, font: SkillTokensStyle.titleFont, color: SkillTokensStyle.popoverInk)],
                      end: [.words(row.tokens.formatted(), font: SkillTokensStyle.font, color: SkillTokensStyle.popoverQuiet)], width: inner),
                .words(row.detail, font: SkillTokensStyle.detailFont, color: SkillTokensStyle.popoverQuiet, width: inner),
            ])
        }
        let padding = SkillTokensStyle.popoverPadding
        let piece = CardPiece.column(rows, gap: SkillTokensStyle.popoverGap).inset(NSEdgeInsets(top: padding, left: padding, bottom: padding, right: padding))
        let corner = CGPoint(x: (pill.maxX - piece.size.width).rounded(), y: (pill.maxY + SkillTokensStyle.popoverGap).rounded())
        SkillTokensStyle.popoverFill.setFill()
        NSBezierPath(roundedRect: CGRect(origin: corner, size: piece.size), xRadius: SkillTokensStyle.popoverRadius, yRadius: SkillTokensStyle.popoverRadius).fill()
        piece.draw(at: corner)
    }
}
