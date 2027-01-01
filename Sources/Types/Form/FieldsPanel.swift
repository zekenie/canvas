import Canvas
import CanvasRPC
import DetailPanel
import Formulas
import Foundation
import AppKit
import LanguageModels
import Mentions
import Selection
import SwiftUI
import TextEditing

// The panel's Fields, in the Types tab after the Types rows: each value the shape has, those its types give it and those of its own,
// a control by its kind, the formula that fills it or stands under it, and a line that adds another. Every write goes through the
// one writer (`FieldWriter`), so a hand change here is a step named for its field, as a row's is. What a field with more in it looks
// like is `FieldForm`'s; what a value says of formulas is `FormulaSay`'s.

extension TypesStyle {
    static let fieldsTitle = "Fields"
    /// Under the fields while the model reads the words for them (`FieldFill`).
    static let filling = "Filling fields…"
    /// Between a field's name and the form under it.
    static let formSpacing: CGFloat = 2
    /// A number, a date or an either: one line, as the text view lays it out. Public for TypesTests alone
    /// (a test target cannot `@testable import`, and the hosted panel gives it the height only as a number).
    public static let fieldLine: CGFloat = 22
}

/// One row of the section. Public, with `FieldsPanelModel`, for TypesTests alone: the audit refuses
/// `@testable`, and a hosted panel does not say which control a field was given. Nothing else reads it.
public enum FieldsPanelRow {
    /// A field a box, a checkbox or a menu suits: the kinds it takes (an either's two), and what it holds.
    case plain(Resolved.Field, [PlainKind], JSONValue?)
    /// Every other kind: a field with more in it, `Other`.
    case form(Resolved.Field, FieldKind)

    public var field: Resolved.Field {
        switch self {
        case .plain(let field, _, _), .form(let field, _): field
        }
    }
}

/// Every decision the section makes, with no view.
@MainActor
public enum FieldsPanelModel {
    /// The values in row order, each with its control: those its types give it, then its own.
    public static func rows(of record: AnyShapeRecord, book: FieldBook) -> [FieldsPanelRow] { rows(of: record, book: book, typing: nil) }

    /// The same with the value of its own that is typed in (`typing`) where it stood, though it is emptied.
    static func rows(of record: AnyShapeRecord, book: FieldBook, typing: OwnValueTyping?) -> [FieldsPanelRow] {
        let values = record[FieldValuesProperty.self] ?? FieldValues(), fields = book.all(of: record)
        return (typing?.among(fields) ?? fields).map { field in
            let value = values[field.field.name]
            switch field.isOwn && value == nil ? book.kind(of: field).typedOver : book.kind(of: field) {
            case .plain(let kind): return .plain(field, [kind], value)
            case .either(.plain(let first), .plain(let second)): return .plain(field, [first, second], value)
            case let kind: return .form(field, kind)
            }
        }
    }

    /// The wrong problems at the field's own path, in the check's order: what the section says in words
    /// under a field. A needed field left empty is no error and is said nowhere in words. Those deeper
    /// (in a group, an item) are said at their own rows, by the form.
    public static func problems(of field: Resolved.Field, in check: FieldCheck) -> [FieldProblem] {
        check.problems(at: FieldPath(field: field.field.name)).filter { $0.kind == .wrong }
    }

    /// Whether the field's name carries the amber dot: the check finds a value it needs missing at the field or
    /// anywhere inside it, and nothing wrong (a wrong value is said in words, and red where it is). As a type's row
    /// has it, with no words.
    public static func isNeeded(_ field: Resolved.Field, in check: FieldCheck) -> Bool {
        check.mark(at: FieldPath(field: field.field.name)) == .needed
    }

    /// How a box shows what is stored: the kinds' own forms, except that a text keeps its line breaks, and
    /// a yes or no in an either shows as `true` or `false`, which is what the box reads back (`yes` would
    /// become the text `yes` on the next edit).
    public static func shown(_ value: JSONValue?, as kinds: [PlainKind]) -> String {
        guard let value else { return "" }
        if case .bool(let bool) = value, kinds.count > 1, kinds.contains(.yesNo) { return bool ? "true" : "false" }
        let shown = FieldText.shown(value, asOneOf: kinds)
        if case .string(let text) = value, text.contains(where: \.isNewline), shown == FieldText.shown(.string(text), asOneOf: []) { return MentionText.plainText(stored: text) }
        return shown
    }

    /// The same as the text of a box that may mention shapes, with the mentions the value has.
    static func typed(_ value: JSONValue?, as kinds: [PlainKind]) -> MentionText {
        if case .string(let text)? = value, MentionText.mayMention(stored: text) { return MentionText(stored: text) }
        return MentionText(plain: shown(value, as: kinds))
    }
}

extension FieldBook {
    /// Whether the section is shown: the shape's types give it a field, or it holds a value or a formula of its own. A kept lookup.
    func givesFieldsOrValues(_ record: AnyShapeRecord) -> Bool {
        !fields(of: record).fields.isEmpty || record[FieldValuesProperty.self] != nil || record[FormulasProperty.self] != nil
    }
}

@MainActor
func registerFieldsPanel(into registrar: inout PluginRegistrar) {
    registrar.service { FieldsPanelState(editor: $0) }
    // On the kinds that can be of a type. A type's own note shows kinds on the note, never values; a note
    // that was a Person and is none now still holds its values, so they can be seen and removed.
    registrar.forShapes(holding: IsAProperty.self) { typeable in
        typeable.details {
            DetailSection(TypesStyle.fieldsTitle, in: TypesTab.self, id: "fields") { $record in FieldsList(record: $record) }
                .enabledWhileReadOnly()
                .shownWhile { shape, context in
                    shape[TypeSchemaProperty.self] == nil
                        && (context.service(FieldBook.self)?.givesFieldsOrValues(shape) == true || context.service(FieldsPanelState.self)?.holds(shape.id) == true)
                }
        }
    }
}

/// The values of a shape, and the line that adds one.
struct FieldsList: View {
    @ShapeBinding var record: AnyShapeRecord

    var body: some View {
        let id = $record.shapeID, writer = $record.service(FieldWriter.self), checks = $record.service(FieldChecks.self)
        // A type's change reaches this view (a field added to Order shows on a selected Order).
        let _ = $record.service(TypeIndex.self)?.observeChanges()
        // What a formula comes to lands with no commit to the shape.
        let state = $record.service(FieldsPanelState.self)
        let _ = state?.observe(id)
        let isReadOnly = writer?.editor?.isReadOnly(id) ?? true
        let check = checks?.check(of: record) ?? .clean
        if let writer, let state, let book = $record.service(FieldBook.self) {
            ForEach(FieldsPanelModel.rows(of: record, book: book, typing: state.typing(in: id)).map { (row: $0, id: state.row(of: $0.field.field.name, on: id)) }, id: \.id) { entry in
                let row = entry.row, field = row.field, isNeeded = FieldsPanelModel.isNeeded(field, in: check)
                let context = FieldsPanelContext(field: field, id: id, say: book.say(of: record, field: field), writer: writer, state: state, isReadOnly: isReadOnly)
                switch row {
                case .plain(_, let kinds, let value):
                    FieldRowView(context: context, kinds: kinds, value: value, checks: checks, isNeeded: isNeeded)
                case .form(_, let kind):
                    FieldFormRow(context: context, kind: kind, isEmpty: record[FieldValuesProperty.self]?[field.field.name] == nil, isNeeded: isNeeded)
                }
                FieldProblems(problems: FieldsPanelModel.problems(of: field, in: check))
            }
            if !isReadOnly { NewValueRow(id: id, writer: writer) }
        }
        // Where the values' fill from the words is, under them: the box that turns it off is folded away (Advanced).
        if let fill = $record.service(FieldFill.self) {
            FillLine(status: fill.status(of: id), fill: fill, id: id)
        }
    }
}

/// Where a shape's fill is, at the foot of its Fields: filling, with a spinner, or why it failed, with what can be done:
/// Retry, or for want of a sign-in Open Settings… (signing in tries again by itself); nothing for Claude declining, as it
/// would again. Nothing while there's nothing to say.
struct FillLine: View {
    let status: FieldFillStatus
    weak var fill: FieldFill?
    let id: ShapeID

    var body: some View {
        switch status {
        case .idle:
            EmptyView()
        case .filling:
            DetailStatusLine(DetailStatus(TypesStyle.filling), isBusy: true)
        case let .failed(failure):
            DetailStatusLine(DetailStatus(failure.message, tone: .warning), actions: actions(for: failure.remedy))
        }
    }

    private func actions(for remedy: TypeSyncFailure.Remedy) -> [DetailStatusAction] {
        let id = id
        switch remedy {
        case .retry: return [DetailStatusAction(TypePanelText.retry) { [weak fill] in fill?.retry(id) }]
        case .signIn: return [DetailStatusAction(TypePanelText.openSettings) { AnthropicSettingsView.showSettings() }]
        case .editByHand: return []
        }
    }
}

/// What each part of a value's row needs: whose value it is, what it says of formulas, and how it is written.
@MainActor
struct FieldsPanelContext {
    let field: Resolved.Field
    let id: ShapeID
    let say: FormulaSay?
    let writer: FieldWriter
    let state: FieldsPanelState
    let isReadOnly: Bool

    var key: String { field.field.name }
    var words: String { FieldName.words(of: field.field) }
    var path: FieldPath { FieldPath(field: key) }
    var begun: FieldsPanelState.Begun? { state.begun(key, of: id) }

    /// What VoiceOver calls the value's control where nothing is typed: its name, and what a formula came to.
    func spoken(isTyped: Bool) -> String {
        guard !isTyped, let answer = say?.spokenAnswer else { return words }
        return "\(words), \(answer)"
    }
}

/// One value's label and control: a text box, a one-line box, a checkbox or a menu. Where a formula fills it the answer stands in the
/// control, after a quiet `=`, and typing there types over it; beside what stands over a type's formula is the answer that came to, struck
/// out, which a click goes back to. The formula is under it, which is the shape's own to edit and a type's to read.
struct FieldRowView: View {
    let context: FieldsPanelContext
    let kinds: [PlainKind]
    let value: JSONValue?
    weak var checks: FieldChecks?
    let isNeeded: Bool
    @State private var caret: Int?
    @State private var nameProblem: String?
    /// The width of the control and what ends its line; nil until it is laid out.
    @State private var width: CGFloat?

    var body: some View {
        let key = context.key
        LabeledContent {
            VStack(alignment: .leading, spacing: TypesStyle.valueSpacing) {
                // A value with no name yet is its words, which nothing reads until it has one.
                if !key.isEmpty || context.field.isOwn {
                    HStack(spacing: TypesStyle.answerSpacing) {
                        if key.isEmpty { UnnamedValue(text: context.say?.line?.text ?? "") } else { control }
                        FieldRowEnds(context: context, room: room)
                    }
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
                }
                if !key.isEmpty { FieldFormula(context: context, isTextBox: isTextBox, caret: $caret) }
            }
        } label: {
            FieldRowName(context: context, isNeeded: isNeeded, problem: $nameProblem)
        }
        FieldRowProblems(context: context, nameProblem: nameProblem, caret: caret)
    }

    /// What the answer the value stands over may take beside its box, which is the rest of the line; nil for a control as wide as what it says.
    private var room: CGFloat? {
        guard isTextBox else { return nil }
        let text = value == nil ? context.say?.standing?.string ?? "" : FieldsPanelModel.shown(value, as: kinds)
        return width.map { TypesStyle.coveredRoom(beside: text, isOneLine: kinds != [.text], in: $0) } ?? TypesStyle.coveredWidth
    }

    private var isTextBox: Bool {
        if case .choice? = kinds.first, kinds.count == 1 { return false }
        return kinds != [.yesNo]
    }

    @ViewBuilder
    private var control: some View {
        let path = context.path, id = context.id, writer = context.writer, say = context.say, label = context.spoken(isTyped: value != nil)
        if !isTextBox, value == nil, say?.isWorkedOut == true { Text("=").foregroundStyle(.tertiary).accessibilityHidden(true) }
        Group {
            if kinds == [.yesNo] {
                DetailCheckbox("", isOn: Binding(get: { value?.boolValue ?? say?.box ?? false }, set: { writer.set(.bool($0), at: path, of: id) }))
                    .accessibilityLabel(label)
            } else if case .choice(let options)? = kinds.first, kinds.count == 1 {
                FieldChoicePicker(options: options, stored: value, answer: say?.answerWords, path: path, id: id, writer: writer)
                    .accessibilityLabel(label)
            } else {
                FieldTextBox(context: context, kinds: kinds, stored: value, checks: checks, label: label)
            }
        }
        .disabled(context.isReadOnly)
    }
}

/// A field with more in it: its name over its form, with what a formula says of it between and under them.
struct FieldFormRow: View {
    let context: FieldsPanelContext
    let kind: FieldKind
    /// Nothing is typed, and an answer stands where it would be.
    let isEmpty: Bool
    let isNeeded: Bool
    @State private var caret: Int?
    @State private var nameProblem: String?

    var body: some View {
        if let editor = context.writer.editor {
            VStack(alignment: .leading, spacing: TypesStyle.formSpacing) {
                HStack(spacing: TypesStyle.answerSpacing) {
                    FieldRowName(context: context, isNeeded: isNeeded, problem: $nameProblem)
                        .foregroundStyle(.secondary)
                    Spacer()
                    FieldRowEnds(context: context)
                }
                if isEmpty, let say = context.say, let words = say.standing {
                    Text(AttributedString(words))
                        .textSelection(.enabled)
                        .accessibilityLabel(context.spoken(isTyped: false))
                }
                FieldForm(FieldFormContext(editor: editor, shape: context.id, path: context.path, field: context.field, kind: kind,
                                           mode: .values, isReadOnly: context.isReadOnly, presentation: .panel, step: .ownRun))
                    .frame(maxWidth: .infinity, alignment: .leading)
                FieldFormula(context: context, isTextBox: false, caret: $caret)
            }
            FieldRowProblems(context: context, nameProblem: nameProblem, caret: caret)
        }
    }
}

/// A value's name: a field's, or one of the shape's own, which a press changes.
struct FieldRowName: View {
    let context: FieldsPanelContext
    let isNeeded: Bool
    @Binding var problem: String?

    var body: some View {
        if context.field.isOwn {
            OwnValueName(key: context.key, words: context.words, id: context.id, writer: context.writer, state: context.state, isReadOnly: context.isReadOnly, problem: $problem)
        } else {
            FieldNameLabel(words: context.words, isNeeded: isNeeded)
        }
    }
}

/// What ends a value's line: the answer of its type's formula that what it says stands over, struck out, which is cut, and then left out,
/// before the value is; and the minus that takes one of the shape's own away.
struct FieldRowEnds: View {
    let context: FieldsPanelContext
    /// What the answer may take beside a box; nil beside what takes no more than it needs.
    var room: CGFloat?

    var body: some View {
        if let covered = context.say?.covered, room.map({ $0 >= min(TypesStyle.coveredLeast, width(of: covered)) }) ?? true {
            let width = min(width(of: covered), room ?? TypesStyle.coveredWidth)
            Button { context.writer.useFormula(ofTypeFor: context.key, on: [context.id]) } label: {
                Text(covered).strikethrough().foregroundStyle(.secondary).lineLimit(1)
            }
            .buttonStyle(.borderless)
            .frame(minWidth: room == nil ? 0 : width, maxWidth: width, alignment: .leading)
            .layoutPriority(-1)
            .help(covered)
            .accessibilityLabel(FieldWords.useFormula(covered))
            .disabled(context.isReadOnly)
        }
        if context.field.isOwn { OwnValueMinus(key: context.key, id: context.id, writer: context.writer, state: context.state, isReadOnly: context.isReadOnly) }
    }

    private func width(of covered: String) -> CGFloat { ceil(TypesStyle.boxTextWidth(covered)) + 1 }
}

/// The formula under a value: the shape's own, or one being begun, in a box where it stands; a type's, said quietly.
struct FieldFormula: View {
    let context: FieldsPanelContext
    /// Whether the value over it is a text box, which takes the keyboard back as its formula is taken away.
    let isTextBox: Bool
    @Binding var caret: Int?

    var body: some View {
        let key = context.key, id = context.id, state = context.state, line = context.say?.line, begun = context.begun
        if line?.isOwn == true || begun != nil {
            FormulaBox(key: key, name: context.words, line: line?.isOwn == true ? line : nil, begun: begun, id: id, writer: context.writer, caret: $caret,
                       tookAway: { if isTextBox { state.goBack(to: key, of: id) } },
                       ended: { state.endBegun(key, of: id) })
                .disabled(context.isReadOnly)
        } else if let line {
            FormulaCaption(line.text, wrong: line.wrong.map { ($0, Color(nsColor: TypesStyle.wrongInk)) })
        }
    }
}

/// What is wrong with a value's formula, or with the name typed for it, in words under the row.
struct FieldRowProblems: View {
    let context: FieldsPanelContext
    let nameProblem: String?
    let caret: Int?

    var body: some View {
        if let nameProblem { DetailStatusLine(DetailStatus(nameProblem, tone: .error)) }
        if let said = context.say?.problem(whileTypedAt: caret) { DetailStatusLine(DetailStatus(said, tone: .error)) }
    }
}

/// What a value that has no name yet holds: a value as it was typed, a formula after its `=`.
struct UnnamedValue: View {
    let text: String

    var body: some View {
        Group {
            if FormulaEntry.isFormula(text) { FormulaCaption(FormulaEntry.text(text)) } else { Text(text) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The minus that takes a value of a shape's own away, with the formula under it: one step, `Remove Nickname`.
struct OwnValueMinus: View {
    let key: String
    let id: ShapeID
    let writer: FieldWriter
    let state: FieldsPanelState
    let isReadOnly: Bool

    var body: some View {
        Button {
            state.stopTyping(in: key, of: id)
            writer.put([id: HeldValue()], as: key, named: TypesStyle.removeValue(key))
        } label: {
            Image(systemName: "minus.circle")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(TypesStyle.removeValue(key))
        .disabled(isReadOnly)
    }
}

/// A field's name, and the amber dot after it while the check finds a value it needs missing.
struct FieldNameLabel: View {
    let words: String
    let isNeeded: Bool

    var body: some View {
        HStack(spacing: TypesStyle.neededDotGap) {
            Text(words)
            if isNeeded {
                NeededDot()
                    .frame(width: TypesStyle.neededDotSize, height: TypesStyle.neededDotSize)
                    .accessibilityLabel(FieldWords.needed)
            }
        }
    }
}

/// The dot, a view of its own so that a test can find where it is.
struct NeededDot: NSViewRepresentable {
    func makeNSView(context: Context) -> FieldNeededDot { FieldNeededDot() }
    func updateNSView(_ view: FieldNeededDot, context: Context) {}
}

final class FieldNeededDot: NSView {
    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: TypesStyle.neededDotSize, height: TypesStyle.neededDotSize) }

    override func draw(_ dirtyRect: NSRect) {
        TypesStyle.neededInk.setFill()
        NSBezierPath(ovalIn: bounds).fill()
    }
}

extension MentionTextView where Scope == AnyMentionable {
    /// The view of a box in the panel that holds a value of `shape`: nothing typed in it is corrected, and `/` is a letter.
    static func ofValue(_ text: MentionText, on shape: ShapeID, mentions: MentionState?) -> MentionTextView {
        let view = MentionTextView(frame: .zero, text: text, style: .panel, owner: shape, mentions: mentions, hostsSlashCommands: false)
        view.usesRuler = false
        view.usesFontPanel = false
        view.typeAsKeyed()
        return view
    }
}

/// A box that takes what is typed as it is typed: each keystroke is a write. It holds the text typed
/// while it has the caret, and takes the stored form's text only when the value was changed from
/// outside, on Return, and when the keyboard leaves; nothing typed is refused or changed. Where a formula fills the value the
/// answer stands in it, and a text that starts with `=` begins a formula of the shape's own in the box under it. A value of the shape's own
/// is read as what it looks like, and one emptied keeps its row for as long as the box has the keyboard. `@` lists what can be mentioned
/// where the value may be text, and is a letter in a number or a date.
struct FieldTextBox: View {
    let context: FieldsPanelContext
    let kinds: [PlainKind]
    let stored: JSONValue?
    weak var checks: FieldChecks?
    let label: String
    @State private var draft: MentionText
    /// The draft is being typed, and is as it was typed whatever it is read as.
    @State private var isTyping = false

    init(context: FieldsPanelContext, kinds: [PlainKind], stored: JSONValue?, checks: FieldChecks?, label: String) {
        self.context = context
        self.kinds = kinds
        self.stored = stored
        self.checks = checks
        self.label = label
        _draft = State(initialValue: FieldsPanelModel.typed(stored, as: kinds))
    }

    private var isOwn: Bool { context.field.isOwn }

    var body: some View {
        // One of the shape's own is of whatever kind it looks like as it is typed, and is as tall as its words all along.
        FittedBox(text: isOwn ? draft.plainText() : "") { fitted in
            box(height: isOwn ? fitted : kinds == [.text] ? DetailStyle.textAreaHeight / 2 : TypesStyle.fieldLine)
        }
    }

    private var takesMentions: Bool { isOwn || kinds.contains(.text) }

    private func box(height: CGFloat) -> some View {
        let id = context.id, mentions = context.writer.editor?.mentions, takesMentions = takesMentions
        return DetailTextBox(Binding(get: { draft }, set: { typed($0) }), height: height, standing: stored == nil ? context.say?.standing : nil,
                             takesKeyboard: context.state.goesBack(to: context.key, of: context.id), label: label, onCommit: leave, make: {
            MentionTextView<AnyMentionable>.ofValue(draft, on: id, mentions: mentions)
        }, update: { view in
            // A name a type gains while a value is typed under it is that type's field from then on, of its kind.
            if view.takesMentions != takesMentions { view.takesMentions = takesMentions }
        })
            .onChange(of: stored) { if value(of: draft.stored) != stored { draft = FieldsPanelModel.typed(stored, as: kinds) } }
            .onChange(of: kinds) { if !isTyping { draft = FieldsPanelModel.typed(stored, as: kinds) } }
            .onDisappear(perform: stopTyping)
    }

    /// What typed text, mention text in its stored form, is stored as.
    private func value(of text: String) -> JSONValue? {
        isOwn ? FieldText.value(from: text) : FieldText.value(from: text, asOneOf: kinds)
    }

    /// The first keystroke tells the check this field is being typed in (its problem waits), then writes.
    private func typed(_ new: MentionText) {
        let plain = new.plainText()
        if FormulaEntry.isFormula(plain) { return begin(FormulaEntry.text(plain)) }
        draft = new
        isTyping = true
        if let checks, checks.typing?.shape != context.id || checks.typing?.path != context.path { checks.typing = (context.id, context.path) }
        if isOwn, let typing = context.state.type(in: context.key, of: context.id) {
            context.writer.set(value(of: new.stored), typedIn: typing)
        } else {
            context.writer.set(value(of: new.stored), at: context.path, of: context.id)
        }
    }

    /// An `=` at the start: what is after it is a formula of the shape's own from here on, with the keyboard in its box.
    private func begin(_ text: String) {
        let key = context.key, id = context.id, writer = context.writer, before = writer.held(key, of: id)
        stopTyping()
        // What was typed in the value is a step of its own: the keyboard is not in the formula yet, which is what ends one.
        writer.editor?.undoHistory.seal()
        context.state.begin(key, of: id, before: before)
        if !text.isEmpty { writer.writeOwnFormula(text, ofValue: key, on: id, isDone: false, before: before) }
        draft = FieldsPanelModel.typed(writer.held(key, of: id).typed, as: kinds)
    }

    /// Only the box that set it clears it.
    private func stopTyping() {
        isTyping = false
        if let checks, checks.typing?.shape == context.id, checks.typing?.path == context.path { checks.typing = nil }
        if isOwn { context.state.stopTyping(in: context.key, of: context.id) }
    }

    /// Done: the box shows the stored form of what was typed (worked out from the draft, which the stored
    /// value may not have caught up to).
    private func leave() {
        stopTyping()
        draft = FieldsPanelModel.typed(value(of: draft.stored), as: kinds)
    }
}

/// A choice: its options by label, a stored value no option holds (so it is seen and can be changed),
/// then None, which clears, and is the answer (`answer`) where a formula fills what is left empty.
struct FieldChoicePicker: View {
    let options: [FieldOption]
    let stored: JSONValue?
    let answer: String?
    let path: FieldPath
    let id: ShapeID
    let writer: FieldWriter

    var body: some View {
        let strays = stored.flatMap { value in options.contains { $0.value == value } ? nil : value }
        Picker("", selection: Binding<JSONValue?>(get: { stored }, set: { writer.set($0, at: path, of: id) })) {
            ForEach(options, id: \.value) { Text($0.label).tag(Optional($0.value)) }
            if let strays { Text(FieldText.shown(strays, asOneOf: options.isEmpty ? [] : [.choice(options)])).tag(Optional(strays)) }
            Divider()
            Text(stored == nil ? answer ?? FieldWords.none : FieldWords.none).tag(Optional<JSONValue>.none)
        }
        .labelsHidden()
    }
}

/// What the check says of a field, once under it, in its tone.
struct FieldProblems: View {
    let problems: [FieldProblem]

    var body: some View {
        ForEach(problems.indices, id: \.self) { place in
            DetailStatusLine(DetailStatus(problems[place].message, tone: .error))
        }
    }
}
