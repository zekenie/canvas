import AppKit
import Canvas
import DetailPanel
import FullPage
import Mentions
import Selection
import SwiftUI
import TableOfContents
import Titles

/// A file of a skill, as a card: its page, or what it shows of an asset, under its path in a pill.
@MainActor
struct SkillFileDefinition {}

extension SkillFileDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<SkillFile>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape)
        CardPaper.draw(frame, in: context)
        let reading = context.shapes.layoutInput(PageReading.key, of: shape)
        let sheet = PageSheet.of(shape, reading: reading, looks: context.service(PageLooks.self))
        // Typed in, the fields and the part being typed are the text views'.
        sheet.draw(at: frame.origin, in: context.cg, clip: context.cg.boundingBoxOfClipPath) { slot in
            guard context.isEditing else { return false }
            return if case .chunk(let part) = slot { part == reading?.editing?.chunk } else { true }
        }
        if shape.props.fold != .card, context.service(PageMarks.self)?.isUnlinked(shape.id) == true { sheet.drawNotLinked(at: frame.origin, name: shape[TitleProperty.self] ?? "") }
        if context.service(PromptBoard.self)?.isRead(shape.id) == true { CardPaper.drawRead(frame, in: context) }
    }

    func indicatorPath(of shape: ShapeRecord<SkillFile>, in context: ShapeContext) -> CGPath { PromptStyle.path(context.frame(of: shape)) }
}

extension SkillFileDefinition: PromptKitCard {
    func laidOutSize(of shape: ShapeRecord<SkillFile>, in context: ShapeContext) -> CGSize {
        let sheet = PageSheet.of(shape, reading: context.layoutInput(PageReading.key, of: shape), looks: context.service(PageLooks.self))
        return CGSize(width: shape.frame.width, height: sheet.height)
    }
}

extension SkillFileDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<SkillFile>, in context: RenderContext) {
        let frame = context.shapes.frame(of: shape)
        CardPaper.drawSkeleton(frame, in: context)
        if context.service(PromptBoard.self)?.isRead(shape.id) == true { CardPaper.drawRead(frame, in: context) }
    }
}

extension SkillFileDefinition: Editable {
    var editingStepName: String? { nil }

    /// A new file, with no name and nothing in it, has its path typed in its pill, and so has one double-clicked there; any other is typed in
    /// as a page.
    func makeEditingView(for shape: ShapeRecord<SkillFile>, context: EditContext<SkillFile>) -> EditingView {
        // A card of one line opens.
        if shape.props.fold == .line, let editor = context.service(PageHooks.self)?.editor {
            return elsewhere(context) { editor.service(PageHooks.self)?.fold(shape.id) }
        }
        let isAtPill = context.startClickCount >= 2 && context.startPoint.map { $0.y < (context.frame?.minY ?? -.infinity) } == true
        if isAtPill ? shape.path?.isMain != true : shape[TitleProperty.self] == nil && shape.props.text.isEmpty && shape.props.asset == nil {
            context.service(PageHooks.self)?.naming.insert(shape.id)
            return SkillFileNaming().makeEditingView(for: shape, context: context)
        }
        // A file that isn't a page opens in the person's own editor; SKILL.md keeps its name, so a double-click on it goes to the skill's.
        if let editor = context.service(PageHooks.self)?.editor {
            if !shape.props.isPage { return elsewhere(context) { editor.promptParts?.folder?.openInEditor(shape.id) } }
            if isAtPill, let skill = editor.document[shape.id]?.container {
                return elsewhere(context) { editor.promptParts?.container?.editName(of: skill) }
            }
        }
        let editor = PageEditorView(context: context)
        return EditingView(view: editor, firstResponder: editor.first ?? editor)
    }

    /// Nothing is typed here: editing ends at once and `go` does what was meant.
    private func elsewhere(_ context: EditContext<SkillFile>, _ go: @escaping @MainActor () -> Void) -> EditingView {
        Task { @MainActor in
            context.end()
            go()
        }
        let nothing = NSView(frame: .zero)
        return EditingView(view: nothing, firstResponder: nothing)
    }

    func editingFrame(of shape: ShapeRecord<SkillFile>, in context: ShapeContext) -> CGRect? {
        if context.service(PageHooks.self)?.naming.contains(shape.id) == true { return SkillFileNaming().editingFrame(of: shape, in: context) }
        // A question hung under the card is answered while the page is typed in, so the view reaches it.
        let frame = context.frame(of: shape)
        return PageSheet.asked(on: shape, in: context).map { frame.union($0.rect) } ?? frame
    }
}

/// The field a new file's path is typed in, as a shape named as it's put down has it. Never registered.
private struct SkillFileNaming {}

extension SkillFileNaming: NamedAsPlaced {
    var kindName: String { SkillFileStyle.label }
    var editingStepName: String? { "Rename" }
    /// Return, or Tab, goes on from a new page's name into the page, as a skill's goes on to its description.
    func didName(_ ending: TitleField.Ending, context: EditContext<SkillFile>) {
        guard ending == .done || ending == .tab, let shape = context.shape, shape[TitleProperty.self] != nil,
              shape.props.isPage, shape.props.text.isEmpty else { return }
        context.service(PageHooks.self)?.editor.beginEditing(context.shapeID)
    }
    func render(_: ShapeRecord<SkillFile>, in _: RenderContext) {}
    func indicatorPath(of _: ShapeRecord<SkillFile>, in _: ShapeContext) -> CGPath { CGPath(rect: .zero, transform: nil) }
}

/// What of a page is pressed.
private enum PageFace: Hashable {
    case heading(String)
    case pill(PagePill)
    case block(String)
    case more
    /// The line a file's name is on, and a long description's disclosure.
    case fold, description
}

@MainActor
private enum PagePresses {
    /// A card's heading rows, pills and pulled lines.
    static func of(_ shape: ShapeRecord<SkillFile>, in editor: CanvasEditor) -> [CardPress] {
        let shapes = editor.shapeContext, id = shape.id
        guard let frame = shapes.frame(of: AnyShapeRecord(shape)) else { return [] }
        let sheet = PageSheet.of(shape, reading: shapes.layoutInput(PageReading.key, of: shape), looks: editor.service(PageLooks.self))
        var folds: [CardPress] = []
        if let line = sheet.nameLine {
            // Selected, its whole name's line; until then its disclosure, so that a click there only selects it.
            var rect = line
            if editor.selection != id { rect.size.width = PageStyle.disclosureReach }
            let name = shape[TitleProperty.self] ?? ""
            folds.append(CardPress(PageFace.fold, "\(name), headings, \(shape.props.fold == .opened ? "expanded" : "collapsed")", rect: rect) {
                $0.service(PageHooks.self)?.fold(id)
            })
        }
        if let turn = sheet.descriptionTurn {
            folds.append(CardPress(PageFace.description, "description, \(sheet.isDescriptionCut ? "collapsed" : "expanded")", rect: turn.insetBy(dx: -4, dy: 0)) {
                $0.service(PageHooks.self)?.turn(PageSheet.descriptionKey, of: id)
            })
        }
        let headings = sheet.headings.map { heading in
            CardPress(PageFace.heading(heading.anchor), heading.spoken, rect: heading.rect) {
                $0.service(PageHooks.self)?.turn(heading.anchor, of: id)
            }
        }
        let pills = sheet.pills.map { pill in
            var press = CardPress(PageFace.pill(pill.pill), pill.pill.isMissing ? "\(pill.pill.label), missing" : pill.pill.label, rect: pill.rect, lights: pill.pill.target) {
                let hooks = $0.service(PageHooks.self)
                if hooks?.pressPill?(pill.pill, id) != true { hooks?.follow(pill.pill) }
            }
            press.rows = pill.rows
            return press
        }
        let blocks = sheet.blockPresses + sheet.blocks.filter { $0.block.presses.isEmpty }.map { block in
            CardPress(PageFace.block(block.id), "Pulled lines", rect: block.rect) { _ = $0.service(PageHooks.self)?.pressBlock?(block.id, id, 1) }
        }
        let asked = sheet.asked.map { $0.piece.presses(at: $0.origin) } ?? []
        // "+N lines": they're all on its full page.
        let more = sheet.more.map { [CardPress(PageFace.more, $0.words, rect: $0.rect) { _ = $0.openPage(id) }] } ?? []
        return (folds + headings + pills + blocks + asked + more).map { $0.moved(by: frame.origin) }
    }
}

extension PluginRegistrar {
    /// The kind: its look, its name, its panel and what of it is pressed; and what other parts say of a page. No tool places one: a file is
    /// made in a skill.
    mutating func skillFiles() {
        service { PageLooks(editor: $0) }
        service { PageHooks(editor: $0) }
        shape(SkillFileDefinition()) { file in
            file.label(SkillFileStyle.label, systemImage: SkillFileStyle.symbol)
            file.tint(PromptStyle.tint)
            file.title(symbolInPill: true, placeholderInPill: SkillFileStyle.placeholder, coverSurface: PromptStyle.paper)
            // A double-click on its pill is its own editor's, which types the path there, or, on SKILL.md, goes to the skill's name.
            file.decorationDoubleClick { editor, id, point in
                guard editor.titlePillRect(of: id)?.contains(point) == true else { return false }
                editor.selection = id
                editor.beginEditing(id, at: point, clickCount: 2)
                return true
            }
            file.mentionable()
            // A script's pill says it runs.
            // A card that says its name itself has no pill.
            file.titlePillLook { record, _ in
                if record.props.fold != .card { return TitlePillLook(hidesPill: true) }
                return PageMarkStyle.kind(of: record.props) == "script" ? TitlePillLook(symbol: "terminal") : nil
            }
            file.resizable(minimumSize: CGSize(width: SkillFileStyle.minimumWidth, height: PromptStyle.lineHeight))
            file.contentsRow { _, _ in ContentsLabel("", placeholder: SkillFileStyle.placeholder, systemImage: SkillFileStyle.symbol) }
            file.details(header: { $file in TitleHeader($file, placeholder: SkillFileStyle.placeholder, systemImage: SkillFileStyle.symbol) }) {}
        }
        cardPresses(on: SkillFile.self, named: "headings and links") { editor, shape in PagePresses.of(shape, in: editor) }
    }
}
