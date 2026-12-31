import Canvas
import Formulas
import Foundation
import LanguageModels
import Queries
import QueryTranslation

/// One editor's writer of formulas from words: asks the editor's language model (the one `--ask` asks, with its settings) for a formula
/// for what a person typed, and checks what it wrote as a person's own is checked, and tries it on the sample; a formula with something
/// wrong with it is asked for again once, told what and where, and then given as it is. Nothing is kept in the document, so nothing
/// lands late: the answer is a text, for whoever asked to put in the field it was asked from.
///
/// On the main actor, awaiting, never holding it: what the sample's rows hold is worked out off it, by the engine, and what the model
/// is told is then read at once (`FormulaWordsReading`). The editor is held weakly, and not by a call across its awaits: a file closed
/// with a question out ends it as a question taken back.
@MainActor
public final class FormulaTranslator {
    /// The system prompt (`Shipped/ask-formula.txt`); nil in an executable that isn't the product, which asks nothing.
    let prompt: String?
    private weak var editor: CanvasEditor?

    init(prompt: String?, editor: CanvasEditor) {
        self.prompt = prompt
        self.editor = editor
    }

    /// Whether a question can be asked: there is a prompt, a model and an engine that works formulas out.
    public var isAvailable: Bool {
        guard prompt != nil, let editor else { return false }
        return editor.languageModel != nil && editor.formulas != nil
    }

    /// The formula the model writes for `words`, as a person would type it (names as the rows say them, no `=` before it), one that
    /// `problem(with:for:)` has nothing against and that comes to something on the sample, where that could be had.
    ///
    /// - Parameters:
    ///   - key: the names the formula reads: the types of the shape it is for.
    ///   - slot: what it fills: a value's key, `$` and a property's name, or `""` for a value with no name yet.
    ///   - sample: a shape of those names to try it on, whose values and rows the model is told the answers of; nil for none.
    /// - Throws: why there is none (`FormulaWordsProblem.words` says it); `cancelled` when the task asking is cancelled, which takes
    ///   the question back, or the file is closed.
    public func ask(_ words: String, for key: FormulaNamesKey, filling slot: String, on sample: ShapeID?) async throws(FormulaWordsProblem) -> String {
        try await ask(words, for: key, filling: slot, as: nil, on: sample)
    }

    /// The formula for words that fill no value, as `test` says them: asked in the same words with the test's own after them. `cannot`
    /// where the model writes none (somebody has to judge it), and `unusable` for one that still has a slip, or comes to what the test
    /// doesn't take, the second time.
    public func ask(_ words: String, for key: FormulaNamesKey, as test: FormulaWordsTest, on sample: ShapeID?) async throws(FormulaWordsProblem) -> String {
        try await ask(words, for: key, filling: "", as: test, on: sample)
    }

    private func ask(_ words: String, for key: FormulaNamesKey, filling slot: String, as test: FormulaWordsTest?,
                     on sample: ShapeID?) async throws(FormulaWordsProblem) -> String {
        let words = String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(FormulaWordsLimits.words))
        guard !words.isEmpty else { throw .cannot("") }
        guard let prompt, let model = try stillAsked().languageModel, let index = try stillAsked().formulas, let names = index.names(for: key) else { throw .unavailable }
        let lists = FormulaWordsReading.lists(of: names, on: sample, in: index, of: try stillAsked())
        let held = await FormulaWordsReading.held(by: lists, on: sample, in: index)
        var facts = FormulaWordsReading(names: names, key: key, sample: sample, index: index, editor: try stillAsked())
            .facts(words: words, filling: slot, lists: lists, held: held)
        if let test {
            facts.fills = test.accepts == .several ? "\(test.fills). \(FormulaWordsFacts.takesSeveral)" : test.fills
            facts.had = test.had
        }
        var request = facts.request(system: prompt + (test.map { "\n" + $0.prompt } ?? ""), style: try stillAsked().queryTranslator?.style ?? .shipped)
        var isSecond = false
        while true {
            let response: ModelResponse
            do throws(LanguageModelError) {
                response = try await model.respond(to: request)
            } catch {
                throw error == .cancelled ? .cancelled : .model(error)
            }
            _ = try stillAsked()
            switch FormulaWordsAnswer.parse(response) {
            case .declined: throw .declined
            case .cannot(let why): throw .cannot(why)
            case .unusable: throw .unusable
            case .formula(let text):
                let slip = isSecond && test == nil ? nil : await Self.slip(in: text, for: key, filling: slot, accepts: test?.accepts, on: sample, in: index)
                _ = try stillAsked()
                guard let slip else { return Self.worded(text, for: key, in: index) }
                if isSecond { throw .unusable }
                request = FormulaWordsFacts.repairing(request, answer: response.text, formula: text, slip: Self.said(slip, of: text))
                isSecond = true
            }
        }
    }

    /// The editor, for what is read at once; `cancelled` once the task is, or the file has closed: nothing more is asked then.
    private func stillAsked() throws(FormulaWordsProblem) -> CanvasEditor {
        guard !Task.isCancelled, let editor else { throw .cancelled }
        return editor
    }

    /// What is wrong with a formula the model wrote: a slip, as a person's has one, or, tried on the sample, that it reads what it
    /// fills, comes to something that can't go there (what isn't yes or no, of a test that takes that alone), or gives several values
    /// where one goes. What the sample's own values are to blame for (`Total’s cost is “soon”, not a number.`) is nothing to write it
    /// again for. `accepts` is what a test takes, nil for words that fill a slot.
    private static func slip(in text: String, for key: FormulaNamesKey, filling slot: String, accepts: FormulaWordsTest.Accepts?, on sample: ShapeID?,
                             in index: FormulaIndex) async -> FormulaProblem? {
        let formula = FormulaText(text, order: .labelsFirst)
        if let slip = index.problem(with: formula, for: key) { return slip }
        if accepts == .yesNo, let kind = index.likelyKind(of: formula, for: key), kind != .yesNo { return notYesOrNo }
        let ask = FormulaAsk(formula, filling: slot.isEmpty ? nil : slot, on: sample, allowsSeveral: accepts == .several)
        guard sample != nil, let outcome = await index.workings([ask])?.first?.outcome else { return nil }
        switch outcome {
        case .problem(let problem):
            switch problem.kind {
            case .slip, .unfinished, .unfit, .loop: return problem
            case .value: return problem.shapes.isEmpty ? problem : nil
            case .waits: return nil
            }
        case .value(.yes), .value(.blank): return nil
        case .value: return accepts == .yesNo ? notYesOrNo : nil
        }
    }

    private static let notYesOrNo = FormulaProblem(.unfit, short: "not yes or no", message: "It has to come to yes or no.")

    /// The formula with its names as the rows say them, where the model wrote a value's key.
    private static func worded(_ text: String, for key: FormulaNamesKey, in index: FormulaIndex) -> String {
        let worded = index.worded(index.bound(FormulaText(text, order: .labelsFirst), for: key), for: key)
        // One whose names can't be told apart by what they are called stays by key, which a person's text isn't read by.
        return worded.order == .labelsFirst ? worded.text : text
    }

    /// A slip in the words the second try is told: the formula's own message and what was meant, and where it is.
    private static func said(_ slip: FormulaProblem, of text: String) -> String {
        let characters = Array(text)
        guard let range = slip.range, range.lowerBound >= 0, range.upperBound <= characters.count, !range.isEmpty else { return slip.line }
        return "\(slip.line) At characters \(range.lowerBound + 1) to \(range.upperBound): \(String(characters[range]))"
    }
}

extension FormulaTranslator: EditorService {}

extension CanvasEditor {
    /// The editor's writer of formulas from words; nil without `FormulaWordsPlugin`.
    public var formulaWords: FormulaTranslator? { service(FormulaTranslator.self) }
}
