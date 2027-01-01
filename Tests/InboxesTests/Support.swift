import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Colors
import Constraints
import ContextMenus
import DetailPanel
import Inboxes
import Keyboard
import LanguageRules
import Mentions
import Selection
import SlashCommands
import TableOfContents
import TestKit
import Titles
import Topology
import Transform
import Types

/// Every plugin an inbox contributes to, CanvasTesting's fixtures for boxes to put in one, and cards, which claim the double-click and the
/// insert a note would.
@MainActor func inboxPlugins() -> [any CanvasPlugin] {
    [KeyboardPlugin(), SelectionPlugin(), TopologyPlugin(), FixturesPlugin(), InboxesPlugin(), ColorsPlugin(), ConstraintsPlugin(), DetailPanelPlugin(), ContextMenusPlugin(),
     SlashCommandsPlugin(), TableOfContentsPlugin(), AdornmentsPlugin(), TitlesPlugin(), MentionsPlugin(), TransformPlugin(), TypesPlugin(), LanguageRulesPlugin(),
     FreezingPlugin(log: RefusalLog())]
}

@MainActor func inboxHarness() throws -> EditorHarness {
    let h = try EditorHarness(plugins: inboxPlugins())
    h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
    return h
}

extension EditorHarness {
    /// An empty inbox with its top left corner at (100, 100): to (400, 210).
    func addInbox(title: String? = nil, color: ShapeColor? = nil) -> ShapeID {
        var inbox = ShapeRecord(Inbox(frame: CGRect(origin: CGPoint(x: 100, y: 100), size: Inbox.emptySize)))
        inbox[TitleProperty.self] = title
        inbox[ColorProperty.self] = color
        editor.transact { $0.insert(inbox) }
        return inbox.id
    }
}

/// The canvas, 600 × 500, in either appearance.
@MainActor func render(_ editor: CanvasEditor, dark: Bool) -> NSBitmapImageRep { renderBitmap(editor, size: CGSize(width: 600, height: 500), dark: dark) }

@MainActor func expectColor(_ actual: [Int], _ expected: [Int], _ what: String, within tolerance: Int = 4,
                            file: StaticString = #fileID, line: UInt = #line) {
    expect(zip(actual, expected).allSatisfy { abs($0 - $1) <= tolerance }, "\(what): \(actual) is not about \(expected)", file: file, line: line)
}
