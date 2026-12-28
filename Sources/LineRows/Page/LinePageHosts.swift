import AppKit
import Canvas

// What each form of a page is shown by: a row's, the shape's own lines', and the line a new row is typed on.

/// A row's form.
@MainActor
final class LinePageRowHost<Model: LineModel>: LineFormHost {
    private weak var page: LinePageBody<Model>?
    private let row: PartID
    private let model: Model
    let context: LineContext

    init(_ page: LinePageBody<Model>, row: PartID) {
        self.page = page
        self.row = row
        model = page.model
        context = LineContext(editor: page.editor, shape: page.shape, row: row)
    }

    var stored: Model.Row? { page?.row(row) }
    func commit(_ row: Model.Row, over held: Model.Row) -> CardCommit { page?.write(row, over: held) ?? .unchanged }
    func commitLead(_ row: Model.Row, over held: Model.Row) -> CardCommit { page?.writeWhole(row, over: held) ?? .unchanged }
    func card(of row: Model.Row) -> LineCard<Model.Row>? { page?.card(of: row) }
    func stepSaysIt(_ row: Model.Row, over before: Model.Row) -> Bool { model.stepSaysIt(row, over: before) }
    func lights(_ light: PartAddress?) {}
    func didResize() { page?.didResize(.row(row)) }
    func isDone() { page?.isDone() }
    func endsEditing() { page?.isDone() }
    var goesOn: Bool { true }
    func passes(_ key: LineKey) -> Bool { page?.passes(key, from: .row(row)) ?? false }
    func follows(_ target: PartAddress) -> Bool { page?.follows(target) ?? false }
    func didFocus() { page?.didFocus(.row(row)) }
}

/// The shape's own lines (`LineModel.pageLines(in:)`).
@MainActor
final class LinePageShapeHost<Model: LineModel>: LineFormHost {
    private weak var page: LinePageBody<Model>?
    private let stepName: String
    let context: LineContext

    init(_ page: LinePageBody<Model>, stepName: String) {
        self.page = page
        self.stepName = stepName
        context = LineContext(editor: page.editor, shape: page.shape)
    }

    var stored: Model.Props? { context.editor.document[context.shape]?.typed(as: Model.Props.self)?.props }
    func commit(_ props: Model.Props, over held: Model.Props) -> CardCommit { page?.write(props, over: held, named: stepName) ?? .unchanged }
    func card(of props: Model.Props) -> LineCard<Model.Props>? { nil }
    func stepSaysIt(_ props: Model.Props, over before: Model.Props) -> Bool { false }
    func lights(_ light: PartAddress?) {}
    func didResize() { page?.didResize(.shape) }
    func isDone() { page?.isDone() }
    func endsEditing() { page?.isDone() }
    var goesOn: Bool { true }
    func passes(_ key: LineKey) -> Bool { page?.passes(key, from: .shape) ?? false }
    func follows(_ target: PartAddress) -> Bool { page?.follows(target) ?? false }
    func didFocus() { page?.didFocus(.shape) }
}

/// The line a new row is typed on: words, until they're written, when they're a row.
@MainActor
final class LinePageWaitingHost<Model: LineModel>: LineFormHost {
    private weak var page: LinePageBody<Model>?
    private let model: Model
    let context: LineContext
    private var isWritten = false

    init(_ page: LinePageBody<Model>) {
        self.page = page
        model = page.model
        context = LineContext(editor: page.editor, shape: page.shape)
    }

    /// One line, read and offered in as a new row's is on the board, saying faintly what goes there.
    var card: LineCard<LineText> {
        let grammar = Self.line(in: model.grammar(for: context.editor.document[context.shape]?.typed(as: Model.Props.self)
            .map { model.roleOfNewRow(at: model.rows(of: $0.props).count, in: $0.props) } ?? ""))
        let line = LineCardLine<LineText>(label: "New \(model.noun.singular)", kind: .text(grammar)).placeholder(model.firstRowPlaceholder).leading()
        return LineCard(header: LineCardHeader(name: "New \(model.noun.singular)"), lines: [line])
    }

    private static func line(in grammar: some LineGrammar<Model.Row>) -> LineCardText<LineText> {
        func read(_ line: LineText, _ context: LineContext) -> LineReading<Model.Row> { grammar.read(line, id: PartID(), in: context) }
        return LineCardText(lines: { line, _ in [line] }, look: { line, context in
            let reading = read(line, context)
            return (reading.spans, reading.mark)
        }, offers: { caret, line, context in grammar.offers(at: caret, in: line, reading: read(line, context), context: context) },
        write: { line, _, _ in line }, substitutions: grammar.substitutions)
    }

    var stored: LineText? { LineText("") }

    func commit(_ line: LineText, over held: LineText) -> CardCommit {
        guard !isWritten, let page else { return .unchanged }
        let result = page.add([line])
        isWritten = result == .written
        return result
    }

    func pastes(_ text: String) -> Bool {
        guard let page, let props = context.editor.document[context.shape]?.typed(as: Model.Props.self)?.props else { return false }
        let grammar = model.grammar(for: model.roleOfNewRow(at: model.rows(of: props).count, in: props))
        guard page.add(grammar.lines(fromPasted: text).map { LineText($0) }) == .written else { return true }
        isWritten = true
        page.waitingIsDone(by: true)
        return true
    }

    func card(of line: LineText) -> LineCard<LineText>? { nil }
    func stepSaysIt(_ line: LineText, over before: LineText) -> Bool { false }
    func lights(_ light: PartAddress?) {}
    func didResize() {}
    func isDone() { page?.waitingIsDone(by: isWritten) }
    func endsEditing() { page?.waitingIsDone(by: false) }
    var goesOn: Bool { true }
    func passes(_ key: LineKey) -> Bool { page?.waitingPasses(key) ?? false }
    func follows(_ target: PartAddress) -> Bool { page?.follows(target) ?? false }
    func didFocus() { page?.didFocus(.waiting) }
    func didLeave() { page?.leaveWaiting() }
}
