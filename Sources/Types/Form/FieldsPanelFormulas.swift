import AppKit
import Canvas
import CanvasRPC
import DetailPanel
import Formulas
import Mentions
import SwiftUI
import TextEditing

// What the panel's Fields say of formulas: the formula under a value (a type's said quietly, a shape's own typed where it stands), a
// formula that is being begun, and the line that adds a value. All of it written through the same writers as the board's, each field one
// step.

extension TypesStyle {
    /// A box as tall as its text is a line or two, and scrolls past them.
    static var formulaBoxHeight: CGFloat { DetailStyle.textAreaHeight / 2 }
    /// What a box takes of its width round its text, and a point each side so that the last word isn't sent to a line out of sight.
    static let boxInset: CGFloat = 20
    /// Between a value's `=` and its box, and between the lines a value says.
    static let answerSpacing: CGFloat = 4
    static let valueSpacing: CGFloat = 4
    /// The most of a value's line the answer it stands over takes, and the least room it is worth saying in, in a note's row too.
    static let coveredWidth: CGFloat = 60
    static let coveredLeast: CGFloat = 16

    static func boxTextWidth(_ text: String) -> CGFloat { (text as NSString).size(withAttributes: [.font: DetailStyle.textFont]).width }

    /// What the answer that a value stands over may take of a line `width` wide beside the box of the value, which says `text` on one line
    /// or on two: what is left once the value is read whole, where it can be.
    static func coveredRoom(beside text: String, isOneLine: Bool, in width: CGFloat) -> CGFloat {
        // A text of two lines breaks at its words, so a line holds less than its width.
        let least = boxInset + boxTextWidth(text) / (isOneLine ? 1 : 1.5)
        return least > width ? coveredWidth : min(coveredWidth, width - answerSpacing - least)
    }
}

/// A box as tall as its text at the width it has: a line where it fits one, else two.
struct FittedBox<Box: View>: View {
    let text: String
    @ViewBuilder let box: (_ height: CGFloat) -> Box
    /// Nil until the box is laid out.
    @State private var width: CGFloat?

    var body: some View {
        box(height).onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }

    private var height: CGFloat {
        let isOneLine = !text.contains(where: \.isNewline)
            && (width.map { TypesStyle.boxTextWidth(text) <= $0 - TypesStyle.boxInset } ?? true)
        return isOneLine ? TypesStyle.fieldLine : TypesStyle.formulaBoxHeight
    }
}

/// A line typed as keyed in the panel's boxes, where Return and the keyboard leaving mean different things: a formula, with what is wrong
/// in it underlined as a wrong value is, and a value's name.
@MainActor
final class FieldsTextView: EditingTextView, DetailTextContent {
    /// Where in the text, in characters, what is wrong is.
    var wrong: Range<Int>? {
        didSet { if wrong != oldValue { markWrong() } }
    }

    static func make() -> FieldsTextView {
        let view = FieldsTextView(usingTextLayoutManager: false)
        view.font = DetailStyle.textFont
        view.isRichText = false
        view.importsGraphics = false
        view.usesRuler = false
        view.usesFontPanel = false
        view.commitsOnLeaving = false
        view.typeAsKeyed()
        return view
    }

    var value: String { string }

    /// Where the caret is, in characters.
    var caret: Int { (string as NSString).substring(to: min(NSMaxRange(selectedRange()), (string as NSString).length)).count }

    func show(_ value: String) {
        string = value
        setSelectedRange(NSRange(location: (value as NSString).length, length: 0))
        markWrong()
    }

    private func markWrong() {
        guard let layout = layoutManager else { return }
        let all = NSRange(location: 0, length: (string as NSString).length)
        layout.removeTemporaryAttribute(.underlineStyle, forCharacterRange: all)
        layout.removeTemporaryAttribute(.underlineColor, forCharacterRange: all)
        guard let wrong, !string.isEmpty else { return }
        let text = string
        let from = text.index(text.startIndex, offsetBy: min(wrong.lowerBound, text.count))
        let to = text.index(text.startIndex, offsetBy: min(max(wrong.upperBound, wrong.lowerBound), text.count))
        let range = NSRange(from..<to, in: text)
        guard range.length > 0 else { return }
        layout.addTemporaryAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue | NSUnderlineStyle.patternDot.rawValue,
                                       .underlineColor: TypesStyle.wrongInk], forCharacterRange: range)
    }
}

/// What a box of `FieldsTextView` keeps where the view, made once, reaches the latest of it.
@MainActor
final class FieldsTextSession {
    weak var view: FieldsTextView?
    /// The keyboard left the box.
    var left: () -> Void = {}
    /// What the value held when typing began: what a formula emptied and left goes back to. Nil while nothing is typed.
    var before: HeldValue?
    /// What the last key wrote: a value that holds anything else was changed from elsewhere.
    var wrote: HeldValue?

    var hasKeyboard: Bool { view.map { $0.window?.firstResponder === $0 } ?? false }

    func make() -> FieldsTextView {
        let view = FieldsTextView.make()
        view.onLeave = { [weak self] in self?.left() }
        self.view = view
        return view
    }
}

/// A formula of a shape's own, typed where it stands: a quiet `=` and the box. Each key writes it, Return is done with it, and one emptied
/// and left goes back to what there was.
struct FormulaBox: View {
    let key: String
    /// What the value is called.
    let name: String
    /// The formula as it is kept; nil for one that is being begun.
    let line: FormulaSay.Line?
    let begun: FieldsPanelState.Begun?
    let id: ShapeID
    let writer: FieldWriter
    /// Where the caret is, in characters, while the formula is typed: what is wrong with it waits for it (`FormulaSay.Line.said`).
    @Binding var caret: Int?
    /// Return on an emptied box took the formula away, and with the keyboard on its way to the value's box.
    let tookAway: () -> Void
    /// What was begun is a formula now, or was left.
    let ended: () -> Void
    @State private var text: String
    @State private var session = FieldsTextSession()

    init(key: String, name: String, line: FormulaSay.Line?, begun: FieldsPanelState.Begun?, id: ShapeID, writer: FieldWriter, caret: Binding<Int?>,
         tookAway: @escaping () -> Void, ended: @escaping () -> Void) {
        self.key = key
        self.name = name
        self.line = line
        self.begun = begun
        self.id = id
        self.writer = writer
        _caret = caret
        self.tookAway = tookAway
        self.ended = ended
        _text = State(initialValue: line?.text ?? "")
    }

    var body: some View {
        let session = session, kept = line?.text ?? ""
        let _ = { session.left = { stopTyping(); text = kept; ended() } }()
        HStack(alignment: .firstTextBaseline, spacing: TypesStyle.answerSpacing) {
            Text("=").foregroundStyle(.tertiary).accessibilityHidden(true)
            FittedBox(text: text) { height in
                DetailTextBox<FieldsTextView>(Binding(get: { text }, set: { typed($0) }), height: height, takesKeyboard: begun != nil,
                                              label: FieldWords.formulaOf(name), onCommit: done, make: { session.make() })
            }
        }
        .onChange(of: kept) { _, new in
            // What a key wrote may be spelled as the formula reads it: the box goes on with what was typed, and takes what was written
            // elsewhere.
            if session.hasKeyboard, let wrote = session.wrote, wrote == writer.held(key, of: id) { return }
            stopTyping()
            text = new
        }
        .onChange(of: line?.said(whileTypedAt: caret).wrong, initial: true) { _, new in session.view?.wrong = new }
        .onDisappear {
            stopTyping()
            ended()
        }
    }

    private func typed(_ new: String) {
        if session.before == nil { session.before = begun?.before ?? writer.held(key, of: id) }
        text = new
        writer.writeOwnFormula(new, ofValue: key, on: id, isDone: false, before: session.before)
        session.wrote = writer.held(key, of: id)
        caret = session.view?.caret
    }

    /// Return: what is typed stands, and is said to be wrong where it is; an emptied formula is taken away, and the keyboard goes to the
    /// value it filled.
    private func done() {
        let isEmptied = FormulaEntry.text(text).isEmpty, before = session.before ?? begun?.before
        stopTyping()
        guard isEmptied else {
            writer.writeOwnFormula(text, ofValue: key, on: id, isDone: true, before: before)
            return ended()
        }
        tookAway()
        if let view = session.view { view.window?.selectKeyView(preceding: view) }
        writer.writeOwnFormula("", ofValue: key, on: id, isDone: true, before: before)
    }

    private func stopTyping() {
        session.before = nil
        session.wrote = nil
        if caret != nil { caret = nil }
    }
}

/// The name of a value of the shape's own: a press lets it be typed over. Return, and the keyboard leaving, give the value the name, where
/// it can have it; Escape leaves it as it was. A value that has no name yet says so in amber.
struct OwnValueName: View {
    let key: String
    let words: String
    let id: ShapeID
    let writer: FieldWriter
    let state: FieldsPanelState
    let isReadOnly: Bool
    /// Why what is typed can't be the name, for the row to say.
    @Binding var problem: String?
    @State private var typed: String?
    @State private var session = FieldsTextSession()

    var body: some View {
        if let typed, !isReadOnly {
            let session = session
            let _ = { session.left = { finish(isLeaving: true) } }()
            DetailTextBox<FieldsTextView>(Binding(get: { typed }, set: { self.typed = $0; problem = nil }), height: TypesStyle.fieldLine, placeholder: FieldWords.valueName,
                                          takesKeyboard: true, label: rename, onCommit: { finish(isLeaving: false) }, make: { session.make() })
                .detailDraft(DetailDraft(isHeld: true) {
                    end()
                    if let view = session.view { view.window?.selectKeyView(following: view) }
                })
        } else if isReadOnly {
            name
        } else {
            Button { typed = words } label: { name }
                .buttonStyle(.borderless)
                .accessibilityLabel(rename)
        }
    }

    private var rename: String { key.isEmpty ? FieldWords.nameIt : FieldWords.rename(words) }

    @ViewBuilder
    private var name: some View {
        if key.isEmpty {
            Text(FieldWords.valueName).italic().foregroundStyle(Color(nsColor: TypesStyle.neededInk))
        } else {
            Text(words).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func end() {
        typed = nil
        problem = nil
    }

    /// A name that can't be had says why and stays to be changed, unless the keyboard is leaving it, which leaves the value the name it had.
    private func finish(isLeaving: Bool) {
        guard let new = typed?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        if !new.isEmpty, new != words {
            if let record = writer.editor?.shape(inFile: id), let said = writer.editor?.fieldBook?.problem(withName: new, on: record, besides: key) {
                if !isLeaving { problem = said } else { end() }
                return
            }
            if let kept = key.isEmpty ? writer.nameValue(new, of: id) : writer.renameValue(key, to: new, of: id) { state.renamed(key, to: kept, of: id) }
        }
        end()
        if !isLeaving, let view = session.view { view.window?.selectKeyView(following: view) }
    }
}

/// The line that adds a value to a shape, typed as it will read (`NewValueLine`): Return, and the keyboard leaving, add it and the box is
/// empty again, or it says why not and keeps what was typed. `@` lists what can be mentioned, and the first mention begins the value.
struct NewValueRow: View {
    let id: ShapeID
    let writer: FieldWriter
    @State private var line: MentionText = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: TypesStyle.valueSpacing) {
            FittedBox(text: line.plainText()) { height in
                DetailTextBox($line, height: height, placeholder: FieldWords.addValue, label: FieldWords.addValue, onCommit: add, make: {
                    MentionTextView<AnyMentionable>.ofValue(line, on: id, mentions: writer.editor?.mentions)
                })
            }
            .onChange(of: line) { problem = nil }
            if let problem { DetailStatusLine(DetailStatus(problem, tone: .error)) }
        }
    }

    private func add() {
        switch writer.addValue(NewValueLine.read(line.stored), to: id) {
        case .done: line = ""
        case .waiting: break
        case .refused(let said): problem = said
        }
    }
}

extension FormulaSay {
    /// What stands where nothing is typed: the answer after its quiet `=`, a nothing quietly, a trouble in red. Nil until an answer comes.
    @MainActor
    var standing: NSAttributedString? {
        guard let words = answerWords else { return nil }
        let ink: NSColor = switch answer {
        case .trouble?: TypesStyle.wrongInk
        case .nothing?: .secondaryLabelColor
        default: .labelColor
        }
        let standing = NSMutableAttributedString(string: isWorkedOut ? "= " : "", attributes: [.font: DetailStyle.textFont, .foregroundColor: NSColor.tertiaryLabelColor])
        standing.append(NSAttributedString(string: words, attributes: [.font: DetailStyle.textFont, .foregroundColor: ink]))
        return standing
    }

    /// What is wrong, in words, while the formula is typed in with the caret `caret` characters in (nil: nobody types in it): what is wrong
    /// with the formula, once it is done being written, else why its answer is none.
    func problem(whileTypedAt caret: Int?) -> String? {
        guard let line, line.problem != nil else { return trouble }
        return line.said(whileTypedAt: caret).problem
    }
}
