import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Connections
import ContextMenus
import DetailPanel
import Find
import Formulas
import FullPage
import Keyboard
import LanguageModels
import Mentions
import Prompts
import ProseMaps
import Queries
import Selection
import SlashCommands
import TableOfContents
import TestKit
import Titles
import Topology
import Types

/// A note, as the product's are: words, a title, and values where it's of a type.
struct Memo: BoxShapeProps {
    static let kind: ShapeKind = "memo"
    static let properties = Properties<Memo>(title: "Memo") {
        Property("frame", \.frame).required()
        Property("text", \.text)
    }
    var frame = CGRect.zero
    var text: MentionText = ""
}

struct MemoDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<Memo>, in context: RenderContext) {}
    func indicatorPath(of shape: ShapeRecord<Memo>, in context: ShapeContext) -> CGPath { CGPath(rect: shape.frame, transform: nil) }
}

struct MemosPlugin: CanvasPlugin {
    let id: PluginID = "memos"
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(MemoDefinition()) { memo in
            memo.title()
            memo.mentionable()
            memo.typeable()
            memo.textCard(words: { $0.props.text }, make: { Memo(frame: $0, text: $1) }, write: { $0.props.text = $1 })
            memo.makesTextCardsByDefault()
            memo.placedWithoutTool(memo.placement(size: CGSize(width: 220, height: 120)) { Memo() })
        }
    }
}

/// An arrow, as the product's is: a line from one shape to another.
enum Joined {}
extension Joined: EdgeType { static let id: EdgeTypeID = "joined" }

@MainActor func joinsWithLinks() -> Contributor {
    Contributor(id: "joins-with-links") { registrar in
        registrar.connects(Link.self, edgeType: Joined.self, canConnect: { id, shapes in shapes.geometry(of: id)?.isClosed == true }, make: { request, existing, _ in
            var link = existing?.typed(as: Link.self) ?? ShapeRecord(Link())
            link[ChannelProperty.self] = request.channel
            (link.props.from, link.props.to) = (request.from, request.to)
            return AnyShapeRecord(link)
        }, ends: { record in
            guard let link = record.typed(as: Link.self)?.props, let from = link.from, let to = link.to else { return nil }
            return (from, to)
        }) { _, _ in nil }
    }
}

/// What ⌘C does with a card, as Clipboard's does: here only that it was asked.
@MainActor func copies() -> Contributor {
    Contributor(id: "copies") { registrar in
        registrar.command("copy-shapes", title: "Copy", shortcut: KeyChord("c", .command), isEnabled: { !$0.shapes.isEmpty }) { $0.editor.announce("Copied card") }
    }
}

/// Every plugin the kit contributes to, then the kit's three, its folders under a home that isn't there: no test reads or writes the person's.
@MainActor func promptPlugins(folders: SkillFolders = SkillFolders(home: URL(filePath: "/nowhere", directoryHint: .isDirectory))) -> [any CanvasPlugin] {
    [KeyboardPlugin(), copies(), SelectionPlugin(), TopologyPlugin(), FixturesPlugin(), LinksPlugin(), PocketsPlugin(), CorralsPlugin(), MemosPlugin(), PointersPlugin(), DetailPanelPlugin(), ContextMenusPlugin(), SlashCommandsPlugin(), TableOfContentsPlugin(),
     AdornmentsPlugin(), PortsPlugin(), joinsWithLinks(), TitlesPlugin(), MentionsPlugin(), FindPlugin(), MentionFindPlugin(), FreezingPlugin(),
     TypesPlugin(), LanguageModelsPlugin(model: ScriptedLanguageModel()), ProseMapsPlugin(), QueriesPlugin(), FormulasPlugin(today: { FormulaDay(year: 2026, month: 12, day: 12) }),
     FullPagePlugin(), PromptKitPlugin(), PromptsPlugin(folders: folders), PromptFindPlugin()]
}

/// An empty board, 1000 × 800 at 100% (view points are world units), the kit on unless `on` is false.
@MainActor func promptHarness(on: Bool = true) throws -> EditorHarness {
    let h = try EditorHarness(plugins: promptPlugins())
    h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
    if on {
        h.editor.turn(PromptKit.self, on: true)
        h.editor.undoHistory.seal()
    }
    return h
}

extension EditorHarness {
    @discardableResult
    func skill(_ name: String?, at frame: CGRect) -> ShapeID { put(Skill(frame: frame), name, in: nil) }

    @discardableResult
    func file(_ path: String?, _ text: String, in skill: ShapeID, at origin: CGPoint) -> ShapeID {
        put(SkillFile(frame: CGRect(origin: origin, size: CGSize(width: 420, height: 100)), text: text), path, in: skill)
    }

    @discardableResult
    func asset(_ path: String, _ asset: FileAsset, in skill: ShapeID, at origin: CGPoint) -> ShapeID {
        put(SkillFile(frame: CGRect(origin: origin, size: CGSize(width: 420, height: 100)), asset: asset), path, in: skill)
    }

    @discardableResult
    func prompt(_ text: MentionText, at origin: CGPoint) -> ShapeID {
        put(PromptCard(frame: CGRect(origin: origin, size: CGSize(width: 360, height: 100)), text: text), nil, in: nil)
    }

    @discardableResult
    func memo(_ text: MentionText, _ title: String? = nil, at origin: CGPoint) -> ShapeID {
        put(Memo(frame: CGRect(origin: origin, size: CGSize(width: 220, height: 120)), text: text), title, in: nil)
    }

    /// A skill with a `SKILL.md`.
    func skill(_ name: String = "commit-message", saying text: String = "# Hi\n") -> (skill: ShapeID, main: ShapeID) {
        let skill = skill(name, at: CGRect(x: 0, y: 0, width: 520, height: 400))
        return (skill, file("SKILL.md", text, in: skill, at: CGPoint(x: 24, y: 40)))
    }

    func page(_ id: ShapeID) -> ShapeRecord<SkillFile>? { editor.document[id]?.typed(as: SkillFile.self) }

    private func put<P: ShapeProps>(_ props: P, _ title: String?, in container: ShapeID?) -> ShapeID {
        var record = ShapeRecord(props)
        record[TitleProperty.self] = title
        editor.transact { $0.insert(record) }
        if let container { editor.put([record.id], in: container) }
        return record.id
    }
}

extension CanvasEditor {
    /// The arrows from the skills a prompt tries, in the order they stand.
    func arrows(of prompt: ShapeID) -> [ShapeID] { joinedSkills(of: prompt).flatMap(\.arrows) }
}
