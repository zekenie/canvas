import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import GitHub
import LanguageModels
import Mentions
import Selection
import TestKit
import TextEditing

/// A board with the GitHub field on it, typed in as a person does, GitHub and the model scripted.
@MainActor
final class Asking {
    let desk: CardDesk
    let h: EditorHarness
    private(set) var view: EditingView?

    init(_ desk: CardDesk = CardDesk(), file: CanvasFile = CanvasFile()) throws {
        self.desk = desk
        h = try desk.harness(file: file)
    }

    var editor: CanvasEditor { h.editor }
    var fields: [ShapeRecord<AskCard>] { editor.document.shapes.compactMap { $0.typed(as: AskCard.self) } }
    var items: [String?] { editor.document.shapes.compactMap { $0.typed(as: ItemCard.self)?.props.link?.text } }

    /// The field's text, while it's open.
    func text() throws -> MentionTextView<AnyMentionable> { try require(view?.firstResponder as? MentionTextView<AnyMentionable>) }

    /// G: the field, in the middle of the view, being typed in.
    func open() throws {
        expect(h.key("g"), "G is the tool")
        try reopen()
    }

    /// The editing view of whatever is being edited now.
    func reopen() throws {
        view = try require(editor.makeEditingView())
        view?.view.setBoundsSize(try require(fields.last).props.frame.size)
    }

    /// A letter at a time.
    func type(_ words: String) throws {
        let text = try text()
        for letter in words { text.insertText(String(letter), replacementRange: text.selectedRange()) }
    }

    /// All at once, as ⌘V does it.
    func paste(_ words: String) throws {
        let text = try text()
        text.insertText(words, replacementRange: text.selectedRange())
    }

    func press(_ selector: Selector) throws { try text().doCommand(by: selector) }
    func pressReturn() throws { try press(#selector(NSResponder.insertNewline(_:))) }
    func pressEscape() throws { try press(#selector(NSResponder.cancelOperation(_:))) }

    /// What the field at `id` says to VoiceOver: its words, then what's under them.
    func said(_ id: ShapeID) -> String { editor.accessibleDescription(of: id)?.value ?? "" }
    var isLooking: Bool { fields.contains { said($0.id).hasSuffix("Looking") } }

    /// Runs what it's looking for to its end.
    func wait() {
        for _ in 0..<60 where isLooking {
            for _ in 0..<5 where isLooking { spinRunLoop(until: { true }) }
            desk.pass(1, h)
        }
        expect(!isLooking, "it came to something")
    }

    /// Types `words` into a new field, and Return.
    func ask(_ words: String) throws {
        try open()
        try type(words)
        try pressReturn()
        wait()
    }

    /// The model's requests, each its last message.
    var told: [String] { desk.model.requests.map { $0.messages.last?.text ?? "" } }
}

/// Puts a stack of `count` pull requests on GitHub, #447 the lowest, `merged` of them in.
@MainActor func putStack(of count: Int, merged: Int = 0, in desk: CardDesk) {
    let names = (0..<count).map { "acme/shop#\(447 + $0)" }, facts = stack(names, merged: merged)
    desk.github.put(names.enumerated().map { index, name in
        pull(name, "Part \(index + 1)", by: "zed") { pull in
            pull.stack = facts
            if index < merged { pull.state = .merged }
        }
    })
}
