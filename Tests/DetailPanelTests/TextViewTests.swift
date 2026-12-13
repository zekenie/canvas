import AppKit
import Canvas
import CanvasTesting
import DetailPanel
import Selection
import SwiftUI
import TestKit
import TextEditing

enum CodeTab {}
extension CodeTab: DetailTab { static var title: String { "Code" } }

/// How often each box in the Code tab said it was done.
@MainActor var codeCommits = 0
@MainActor var wordCommits = 0
@MainActor var typedCommits = 0
/// How often the code editor wrote its text.
@MainActor var codeWrites = 0
/// What the code editor said of its completion list, in order: open (true), closed (false).
@MainActor var codeCompleting: [Bool] = []

/// A Code tab for the gadget: its remark as code, which completes fruit (read-only while its count
/// isn't 0, as a box a model is writing is), and its name as words that commit, and again as a value
/// typed as keyed.
struct CodeBoxesPlugin: CanvasPlugin {
    var id: PluginID { "code-boxes" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.details(Gadget.self) {
            DetailSection("Code", in: CodeTab.self) { $gadget in
                let remark = $gadget.remark
                DetailCodeEditor(Binding(get: { remark.wrappedValue }, set: { codeWrites += 1; remark.wrappedValue = $0 }),
                                 coloring: digitsAndXs, completions: fruitCompletions, onCompleting: { codeCompleting.append($0) },
                                 onCommit: { codeCommits += 1 })
                    .detailUpdating(gadget.count > 0)
            }
            DetailSection("Words", in: CodeTab.self) { $gadget in
                DetailTextArea($gadget.name, placeholder: "Name it", onCommit: { wordCommits += 1 })
            }
            DetailSection("Typed", in: CodeTab.self) { $gadget in
                DetailTextArea($gadget.name, asTyped: true, onCommit: { typedCommits += 1 })
            }
        }
    }
}

enum LabeledTab {}
extension LabeledTab: DetailTab { static var title: String { "Labeled" } }

/// Where each label of the Labeled tab is, in the panel (its row's number is the key).
@MainActor var labelFrames: [Int: CGRect] = [:]

/// A row's label that records where it is, and lines up on the baseline it says: its bottom edge, or, as text, its own.
struct LabelMark: View {
    let row: Int
    var body: some View {
        Color.clear.frame(width: 6, height: 6)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { labelFrames[row] = $0 }
    }
}

/// A Labeled tab for the gadget: a box of words, one typed as keyed, a code editor and a taller box, each in a
/// `LabeledContent` whose label is a `LabelMark`, and a box with a text label.
struct LabeledBoxesPlugin: CanvasPlugin {
    var id: PluginID { "labeled-boxes" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.details(Gadget.self) {
            DetailSection("Labeled", in: LabeledTab.self) { $gadget in
                LabeledContent { DetailTextArea($gadget.name, height: DetailStyle.textAreaHeight / 2, placeholder: "Name it") } label: { LabelMark(row: 0) }
                LabeledContent { DetailTextArea($gadget.name, asTyped: true) } label: { LabelMark(row: 1) }
                LabeledContent { DetailCodeEditor($gadget.remark) } label: { LabelMark(row: 2) }
                LabeledContent { DetailTextArea($gadget.name, height: DetailStyle.textAreaHeight / 2) } label: {
                    Text("report").onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { labelFrames[3] = $0 }
                }
            }
        }
    }
}

/// A language where digits are numbers and an x doesn't belong.
func digitsAndXs(_ text: String) -> [DetailCodeSpan] {
    let units = Array(text.utf16)
    return units.indices.compactMap { i in
        switch units[i] {
        case UInt16(UInt8(ascii: "0"))...UInt16(UInt8(ascii: "9")): DetailCodeSpan(.number, NSRange(location: i, length: 1))
        case UInt16(UInt8(ascii: "x")): DetailCodeSpan(.invalid, NSRange(location: i, length: 1))
        default: nil
        }
    }
}

extension PanelWindow {
    /// The Code tab's boxes: the code editor's text view (monospaced), and the words'.
    var code: NSTextView? { textViews.first { !$0.isFieldEditor && $0.font?.isFixedPitch == true } }
    var words: NSTextView? { textViews.first { !$0.isFieldEditor && $0.font?.isFixedPitch == false && ($0 as? EditingTextView)?.spelling != nil } }
    /// The value typed as keyed: words' font, no spelling.
    var typed: NSTextView? { textViews.first { !$0.isFieldEditor && $0.font?.isFixedPitch == false && ($0 as? EditingTextView)?.spelling == nil } }

    /// A gadget selected, on its Code tab, the counts at zero.
    func showCode(_ gadget: Gadget = Gadget(gadgetFrame)) throws -> ShapeID {
        let id = editor.add(gadget)
        try require(editor.detailPanel).choose(.of(CodeTab.self), for: Gadget.kind)
        editor.selection = id
        window.spin { self.code != nil && self.words != nil && self.typed != nil }
        codeCommits = 0
        wordCommits = 0
        typedCommits = 0
        codeWrites = 0
        codeCompleting = []
        return id
    }

    /// Gives a text view the keyboard, the caret at its end.
    func focus(_ view: NSTextView) {
        window.makeFirstResponder(view)
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        window.settle()
    }
}

@MainActor let textViewTests = Suite("Text boxes", [
    test("text changed from outside leaves the caret where it was in the text: what changed before it moves it along, what changed after it doesn't") {
        let editor = try gadgetEditor([CodeBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        var gadget = Gadget(gadgetFrame)
        gadget.remark = "one two three"
        let id = try panel.showCode(gadget)
        let code = try require(panel.code)
        panel.focus(code)
        @MainActor func caret(at place: Int, after remark: String) -> Int {
            code.setSelectedRange(NSRange(location: place, length: 0))
            editor.transact { $0.update(id, as: Gadget.self) { $0.props.remark = remark } }
            panel.window.spin { code.string == remark }
            return code.selectedRange().location
        }
        expectEqual(caret(at: 7, after: "zero one two three"), 12, "put in before it")
        expectEqual(caret(at: 12, after: "zero one two"), 12, "taken out after it")
        expectEqual(caret(at: 4, after: "zero one two 🍒"), 4)
        expectEqual(caret(at: 15, after: "one two 🍒"), 10, "at the end, past two letters of one sign")
        expectEqual(caret(at: 5, after: "one 🍒"), 4, "in what went")
        expectEqual(caret(at: 6, after: ""), 0)
    },
    test("a code editor types exactly what's keyed: monospaced, no substitutions; ⌥Tab is two spaces, Return keeps the indentation") {
        let editor = try gadgetEditor([CodeBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        let id = try panel.showCode()
        let code = try require(panel.code)
        expect(code.font?.isFixedPitch == true)
        expectEqual([code.isAutomaticQuoteSubstitutionEnabled, code.isAutomaticDashSubstitutionEnabled, code.isAutomaticTextReplacementEnabled,
                     code.isAutomaticSpellingCorrectionEnabled, code.isContinuousSpellCheckingEnabled, code.isGrammarCheckingEnabled,
                     code.isAutomaticLinkDetectionEnabled, code.isAutomaticDataDetectionEnabled, code.isAutomaticTextCompletionEnabled,
                     code.smartInsertDeleteEnabled],
                    [false, false, false, false, false, false, false, false, false, false])
        expectEqual(code.inlinePredictionType, .no, "no predicted words in the code")
        if #available(macOS 15.0, *) {
            expectEqual(code.mathExpressionCompletionType, .no)
            expectEqual(code.writingToolsBehavior, .none, "no Writing Tools rewriting a selection of it")
        }
        expectEqual(code.textContainer?.widthTracksTextView, false, "lines don't wrap")
        expect(code.isHorizontallyResizable && code.enclosingScrollView?.hasHorizontalScroller == true, "a long one scrolls sideways")
        panel.focus(code)
        panel.window.type("{")
        panel.window.pressReturn()
        panel.window.type(#""a": "x -- y","#)
        panel.window.pressReturn()
        panel.window.press(.optionTab)
        panel.window.type("[]")
        panel.window.press("\u{F702}", code: 123)       // ←, between the brackets
        panel.window.pressReturn()
        let expected = "{\n  \"a\": \"x -- y\",\n    [\n      \n    ]"
        code.checkTextInDocument(nil)       // what AppKit does a moment after typing, where substitutions are on
        expectEqual(code.string, expected)
        expectEqual(editor.props(id, as: Gadget.self)?.remark, expected, "written as typed, key by key")
        expectEqual(codeCommits, 0)
    },
    test("Tab and ⇧Tab move the keyboard on and back through every box of the panel, and type nothing; ⌥Tab types a tab in words and two spaces in code") {
        let editor = try gadgetEditor([CodeBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        let id = try panel.showCode()
        let code = try require(panel.code), words = try require(panel.words), typed = try require(panel.typed)
        let before = try require(editor.props(id, as: Gadget.self))
        let boxes = [code, words, typed]
        for box in boxes { expect((box as? EditingTextView)?.tabBehavior == .movesKeyView) }
        panel.focus(code)
        panel.window.recalculateKeyViewLoop()
        var visited: [NSResponder] = [code], steps = 0
        while !boxes.allSatisfy({ box in visited.contains { $0 === box } }), steps < 12 {
            panel.window.press(.tab)
            steps += 1
            if let now = panel.window.firstResponder, !visited.contains(where: { $0 === now }) { visited.append(now) }
        }
        expect(boxes.allSatisfy { box in visited.contains { $0 === box } }, "Tab reaches every box: \(visited.map { String(describing: type(of: $0)) })")
        for _ in 0..<steps { panel.window.press(.backTab) }
        expect(panel.window.firstResponder === code, "⇧Tab undoes each Tab")
        let after = try require(editor.props(id, as: Gadget.self))
        expectEqual([after.remark, after.name], [before.remark, before.name], "the stored text is unchanged by Tab")
        expect(!code.string.contains("\t") && !words.string.contains("\t") && !typed.string.contains("\t"), "no tab typed")
        panel.focus(words)
        panel.window.press(.optionTab)
        expectEqual(words.string.suffix(1), "\t", "⌥Tab types a tab in words")
        panel.focus(code)
        panel.window.press(.optionTab)
        expectEqual(code.string.suffix(2), "  ", "and two spaces in code")
        panel.window.press(.optionBackTab)
        expect(!code.string.hasPrefix(" "), "⌥⇧Tab takes them off")
    },
    test("⌘↩, the keyboard leaving and Escape commit a code editor; Return doesn't") {
        let editor = try gadgetEditor([CodeBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        let id = try panel.showCode()
        let code = try require(panel.code)
        panel.focus(code)
        panel.window.type("ok")
        panel.window.pressReturn()
        expectEqual(codeCommits, 0)
        panel.window.press("\r", code: 36, modifiers: .command)
        expectEqual(codeCommits, 1)
        expectEqual(editor.props(id, as: Gadget.self)?.remark, "ok\n", "⌘↩ is no new line")
        panel.window.makeFirstResponder(panel.canvas)
        expectEqual(codeCommits, 2)
        panel.focus(code)
        panel.window.pressEscape()
        panel.window.spin { panel.canvasHasKeyboard }
        expectEqual(codeCommits, 3)
        expectEqual(panel.exits, 1)
    },
    test("text from elsewhere replaces a code editor's; typing ahead of the panel isn't lost; updating makes it read-only") {
        let editor = try gadgetEditor([CodeBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        let id = try panel.showCode()
        let code = try require(panel.code)
        panel.focus(code)
        panel.window.type("abc")                    // with no turn of the run loop between keys
        expectEqual(editor.props(id, as: Gadget.self)?.remark, "abc")
        panel.window.settle()
        expectEqual(code.string, "abc")
        editor.transact { $0.update(id, as: Gadget.self) { $0.props.remark = "{}" } }
        panel.window.spin { code.string == "{}" }
        editor.transact { $0.update(id, as: Gadget.self) { $0.props.count = 1 } }
        panel.window.spin { !code.isEditable }
        panel.window.type("x")
        expectEqual(code.string, "{}")
        editor.transact { $0.update(id, as: Gadget.self) { $0.props.count = 0 } }
        panel.window.spin { code.isEditable }
    },
    test("a code editor colors the runs its coloring names, as they're typed and written from elsewhere; read-only, it's dimmed") {
        let editor = try gadgetEditor([CodeBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        let id = try panel.showCode()
        let code = try require(panel.code)
        @MainActor func color(at i: Int) -> NSColor? { code.textStorage?.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor }
        @MainActor func underlined(at i: Int) -> Bool { (code.textStorage?.attribute(.underlineStyle, at: i, effectiveRange: nil) as? Int ?? 0) != 0 }
        panel.focus(code)
        panel.window.type("a 12 x")
        expectEqual(color(at: 0), .labelColor)
        let number = try require(color(at: 2))
        expect(number != .labelColor)
        expectEqual(color(at: 3), number)
        expect(underlined(at: 5) && !underlined(at: 2), "what doesn't belong is underlined")
        editor.transact { $0.update(id, as: Gadget.self) { $0.props.remark = "é 7" } }
        panel.window.spin { code.string == "é 7" }
        expectEqual([color(at: 0), color(at: 2)], [.labelColor, number], "counted in UTF-16, as the spans are")
        editor.transact { $0.update(id, as: Gadget.self) { $0.props.remark = "7 x"; $0.props.count = 1 } }
        panel.window.spin { !code.isEditable }
        expectEqual([color(at: 0), color(at: 2)], [.secondaryLabelColor, .secondaryLabelColor])
        expect(!underlined(at: 2))
        editor.transact { $0.update(id, as: Gadget.self) { $0.props.count = 0 } }
        panel.window.spin { code.isEditable }
        expectEqual(color(at: 0), number)
    },
    test("a text area with a commit: Return commits and is no new line, ⇧↩ is one, and the keyboard leaving commits") {
        let editor = try gadgetEditor([CodeBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        let id = try panel.showCode()
        let words = try require(panel.words)
        panel.focus(words)
        panel.window.type("a")
        panel.window.press("\r", code: 36, modifiers: .shift)
        panel.window.type("b")
        expectEqual(editor.props(id, as: Gadget.self)?.name, "a\nb")
        expectEqual(wordCommits, 0)
        panel.window.pressReturn()
        expectEqual(wordCommits, 1)
        expectEqual(editor.props(id, as: Gadget.self)?.name, "a\nb")
        expect(panel.window.firstResponder === words, "it keeps the keyboard")
        panel.window.makeFirstResponder(panel.canvas)
        expectEqual(wordCommits, 2)
        expectEqual(codeCommits, 0)
    },
    test("a box of words checks their spelling as the app does, with a commit or without; a code editor's is code, never checked") {
        let editor = try gadgetEditor([CodeBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        _ = try panel.showCode()
        let words = try require(panel.words as? EditingTextView)
        expect(words.spelling === Spelling.app)
        expectEqual(words.isContinuousSpellCheckingEnabled, Spelling.app.checksWhileTyping)
        let code = try require(panel.code as? EditingTextView)
        expect(code.spelling == nil && !code.isContinuousSpellCheckingEnabled)
        try require(editor.detailPanel).choose(.of(RemarksTab.self), for: Gadget.kind)
        panel.window.spin { panel.textViews.count == 1 }
        let remarks = try require(panel.textViews.first as? EditingTextView, "a text area without a commit, the panel's own view too")
        expect(remarks.spelling === Spelling.app)
    },
    test("a text area as typed keeps what's keyed: no quotes or dashes made, no correction or spelling, the panel's font; Return commits, ⇧↩ is a new line") {
        let editor = try gadgetEditor([CodeBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        let id = try panel.showCode()
        let typed = try require(panel.typed as? EditingTextView)
        expect(typed.spelling == nil)
        expectEqual(typed.font, DetailStyle.textFont)
        expectEqual([typed.isAutomaticQuoteSubstitutionEnabled, typed.isAutomaticDashSubstitutionEnabled, typed.isAutomaticTextReplacementEnabled,
                     typed.isAutomaticSpellingCorrectionEnabled, typed.isContinuousSpellCheckingEnabled, typed.isGrammarCheckingEnabled,
                     typed.isAutomaticLinkDetectionEnabled, typed.isAutomaticDataDetectionEnabled, typed.isAutomaticTextCompletionEnabled,
                     typed.smartInsertDeleteEnabled],
                    [false, false, false, false, false, false, false, false, false, false])
        expectEqual(typed.inlinePredictionType, .no)
        panel.focus(typed)
        panel.window.type(#"say "hi" -- ok  x"#)
        typed.checkTextInDocument(nil)       // what AppKit does a moment after typing, where substitutions are on
        expectEqual(typed.string, #"say "hi" -- ok  x"#)
        expectEqual(editor.props(id, as: Gadget.self)?.name, #"say "hi" -- ok  x"#, "written as typed, key by key")
        panel.window.press("\r", code: 36, modifiers: .shift)
        panel.window.type("b")
        expectEqual(typedCommits, 0)
        panel.window.pressReturn()
        expectEqual(typedCommits, 1)
        expect(editor.props(id, as: Gadget.self)?.name.hasSuffix("\nb") == true, "⇧↩ is a line break, Return none")
        panel.window.makeFirstResponder(panel.canvas)
        expectEqual(typedCommits, 2)
        let words = try require(panel.words as? EditingTextView)
        expect(words.spelling === Spelling.app, "the default box is unchanged")
    },
    test("a text area without a commit is as it was: Return is a new line") {
        let editor = try gadgetEditor(scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        let id = editor.add(Gadget(gadgetFrame))
        try require(editor.detailPanel).choose(.of(RemarksTab.self), for: Gadget.kind)
        editor.selection = id
        panel.window.spin { !panel.textViews.isEmpty }
        let area = try require(panel.textViews.first)
        panel.window.makeFirstResponder(area)
        panel.window.settle()
        panel.window.type("a")
        panel.window.pressReturn()
        panel.window.type("b")
        expectEqual(editor.props(id, as: Gadget.self)?.remark, "a\nb")
    },
    test("a status line of a section's own: its buttons run their actions") {
        final class Pressed { var titles: [String] = [] }
        let pressed = Pressed()
        let line = DetailStatusLine(DetailStatus("It failed.", tone: .error), actions: [
            DetailStatusAction("Again") { pressed.titles.append("Again") },
        ])
        let host = NSHostingView(rootView: line.frame(width: 240))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        window.settle()
        try require(host.descendants(NSButton.self).first).performClick(nil)
        expectEqual(pressed.titles, ["Again"])
    },
    test("a tab's status line draws the buttons its status carries, which run their actions") {
        final class Pressed { var count = 0 }
        let pressed = Pressed()
        let editor = try gadgetEditor([Contributor(id: "alerts") { r in
            r.forEveryShape { scope in
                scope.detailStatus(in: AlertsTab.self) { _, _ in [DetailStatus("It failed.", tone: .error, actions: [DetailStatusAction("Again") { pressed.count += 1 }])] }
            }
        }], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        panel.window.isReleasedWhenClosed = false
        defer { panel.window.close() }
        let box = editor.add(Box(gadgetFrame))
        editor.detailPanel?.choose(.of(AlertsTab.self), for: Box.kind)
        editor.selection = box
        panel.window.spin { !panel.checkboxes.isEmpty }
        try require(panel.checkboxes.first).performClick(nil)
        expectEqual(pressed.count, 1)
    },
    test("a status line's text can be selected, to copy, and isn't a field to type in; with buttons too") {
        for actions in [[], [DetailStatusAction("Retry") {}]] {
            let line = DetailStatusLine(DetailStatus("Invalid JSON: expected a value at line 12, column 3.", tone: .error), actions: actions)
            let host = NSHostingView(rootView: line.frame(width: 240))
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 240, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = host
            window.settle()
            let text = try require(host.descendants(NSTextField.self).first { $0.stringValue.hasPrefix("Invalid JSON") })
            expect(text.isSelectable, "selectable")
            expect(!text.isEditable, "not editable")
        }
    },
    test("a label beside a text box lines up with the first line of its text, not the box's top edge: a box of words, one as typed, a code editor; empty or with text") {
        let editor = try gadgetEditor([LabeledBoxesPlugin()], scheduler: TaskScheduler())
        let panel = PanelWindow(editor)
        let id = editor.add(Gadget(gadgetFrame))
        labelFrames = [:]
        try require(editor.detailPanel).choose(.of(LabeledTab.self), for: Gadget.kind)
        editor.selection = id
        @MainActor func boxes() -> [NSTextView] {
            panel.textViews.filter { !$0.isFieldEditor }.sorted { $0.convert($0.bounds, to: panel.hosting).minY < $1.convert($1.bounds, to: panel.hosting).minY }
        }
        panel.window.spin { labelFrames.count == 4 && boxes().count == 4 }
        /// Where the first line's baseline is in the panel, from the text view's own layout.
        @MainActor func baseline(of box: NSTextView) throws -> CGFloat {
            let layout = try require(box.layoutManager)
            let font = box.font ?? .systemFont(ofSize: NSFont.systemFontSize)
            let inView = layout.numberOfGlyphs > 0
                ? layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).minY + layout.location(forGlyphAt: 0).y
                : layout.defaultBaselineOffset(for: font)
            return box.convert(NSPoint(x: 0, y: box.textContainerOrigin.y + inView), to: panel.hosting).y
        }
        // SwiftUI's global space starts at the top of the window, its title bar included.
        let titleBar = panel.window.frame.height - panel.window.contentLayoutRect.height
        @MainActor func expectLabelsOnTheLine(_ when: String) throws {
            for (row, box) in boxes().enumerated() {
                let label = try require(labelFrames[row]).offsetBy(dx: 0, dy: -titleBar)
                let line = try baseline(of: box)
                // A mark's baseline is its bottom edge; a text's is some way up from its own.
                let sits = row < 3 ? label.maxY : label.minY + NSFont.systemFont(ofSize: NSFont.systemFontSize).ascender
                expect(abs(sits - line) < 2, "\(when), row \(row): the label's baseline is at \(sits), the first line's at \(line) (title bar \(titleBar), the box's top at \(box.convert(box.bounds, to: panel.hosting).minY))")
            }
        }
        try expectLabelsOnTheLine("empty")
        editor.transact { $0.update(id, as: Gadget.self) { $0.props.name = "who was the woodchuck"; $0.props.remark = "{ \"a\": 1 }" } }
        panel.window.spin { boxes().allSatisfy { !$0.string.isEmpty } }
        try expectLabelsOnTheLine("with text")
    },
])
