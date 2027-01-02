import Canvas
import CanvasRPC
import Formulas
import Foundation
import Mentions

// The line that adds a value, typed as it will read: `cost 1480`, `owner: Dana`, `cost = sum(incoming.cost)`. Where the name ends and the
// value begins is told at an `=`, a `:`, or a space before a number, a currency sign or a day; a line that is nothing but a name waits for its
// value, and one that is nothing but a value or a formula has no name yet. Where the line may mention shapes it is mention text in its
// stored form, and the first mention begins the value as a number does (`owner @Dana`), as an `@` where a word starts does before anything is
// picked: a name mentions nothing. Read here for every place one is typed in.

public enum NewValueLine {
    /// What a line says: the name, and the text after it, a value or (`isFormula`: it came after an `=`) a formula. Either may be empty.
    public struct Reading: Equatable, Sendable {
        public var name: String
        public var text: String
        public var isFormula = false
        /// The name has ended, or there is none: what is typed next is the value's. False while the line is nothing but a name.
        public var isPastName = true

        public init(name: String, text: String, isFormula: Bool = false, isPastName: Bool = true) {
            self.name = name
            self.text = text
            self.isFormula = isFormula
            self.isPastName = isPastName
        }
    }

    /// `takesMentions` false for a line that gives no value (a type's next field, whose name may be `@id`), in which `@` is a letter.
    public static func read(_ line: String, takesMentions: Bool = true) -> Reading {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.first != "=", let reading = readingMentions(line) { return reading }
        // A formula names shapes in words of its own.
        if line.first == "=" { return Reading(name: "", text: FormulaEntry.text(MentionText.plainText(stored: line)), isFormula: true) }
        let end = nameEnd(in: line)
        if takesMentions, let at = mentionStart(in: line), end.map({ at < $0 }) ?? true {
            return Reading(name: line[..<at].trimmingCharacters(in: .whitespaces), text: String(line[at...]))
        }
        if let end {
            return Reading(name: line[..<end].trimmingCharacters(in: .whitespaces),
                           text: line[line.index(after: end)...].trimmingCharacters(in: .whitespaces), isFormula: line[end] == "=")
        }
        if OwnValues.looked(at: line) != nil { return Reading(name: "", text: line) }
        var space = line.startIndex
        while let next = line[space...].firstIndex(where: \.isWhitespace) {
            let rest = line[next...].trimmingCharacters(in: .whitespaces)
            if OwnValues.looked(at: rest) != nil { return Reading(name: line[..<next].trimmingCharacters(in: .whitespaces), text: rest) }
            space = line.index(after: next)
        }
        return Reading(name: line, text: "", isPastName: false)
    }

    /// A line that mentions shapes, mention text in its stored form: the first of them begins the value, as a number does (`owner @Dana`),
    /// unless the name ended before it. Nil for one that mentions none.
    private static func readingMentions(_ line: String) -> Reading? {
        guard MentionText.mayMention(stored: line) else { return nil }
        var runs = MentionText(stored: line).runs, name = ""
        guard let first = runs.firstIndex(where: { if case .mention = $0 { true } else { false } }) else { return nil }
        if first > 0, case .text(let before) = runs[0] {
            runs.removeFirst()
            if let end = nameEnd(in: before) {
                // A formula names shapes in words of its own.
                if before[end] == "=" { return read(MentionText.plainText(stored: line)) }
                name = String(before[..<end])
                let rest = before[before.index(after: end)...].drop(while: \.isWhitespace)
                if !rest.isEmpty { runs.insert(.text(String(rest)), at: 0) }
            } else {
                name = before
            }
        }
        return Reading(name: name.trimmingCharacters(in: .whitespaces), text: MentionText(runs).stored)
    }

    /// The first `@` that starts a word of a line, with a name being typed after it or nothing yet.
    private static func mentionStart(in line: String) -> String.Index? {
        line.indices.first { place in
            line[place] == "@" && (place == line.startIndex || line[line.index(before: place)].isWhitespace) && line[line.index(after: place)...].first?.isWhitespace != true
        }
    }

    /// The first `=` or `:` of a line, where what is before it can be a name: it has a letter in it, which a time (`5:30`) has not. The `:`
    /// of an address (`https://`) ends none.
    private static func nameEnd(in line: String) -> String.Index? {
        guard let end = line.firstIndex(where: { $0 == "=" || $0 == ":" }), line[..<end].contains(where: \.isLetter),
              !line[end...].hasPrefix("://") else { return nil }
        return end
    }
}

extension FieldWriter {
    /// What a line typed where the next value goes came to.
    public enum Added: Equatable, Sendable {
        /// It is a value of the shape now.
        case done
        /// Nothing is there to add yet: a name that waits for its value.
        case waiting
        /// The name can't be had, and why.
        case refused(String)
    }

    /// Adds what a line says as a value of the shape, in one step: typed, a formula (kept as one where it reads, else as a draft; a number
    /// and nothing else is the value), or, where there is no name, a draft of its words (after `= `, a formula's) that nothing counts until
    /// it has one. A formula under the name of a property that takes one (`color = …`) is that property's.
    public func addValue(_ line: NewValueLine.Reading, to shape: ShapeID, step: FieldWriteStep = .ownRun) -> Added {
        guard !line.text.isEmpty, let editor, let record = editor.shape(inFile: shape) else { return .waiting }
        if line.name.isEmpty {
            guard held("", of: shape) == HeldValue() else { return .refused(FieldWords.hasUnnamed) }
            let words = line.isFormula ? FormulaEntry.said(line.text) : line.text
            return put([shape: HeldValue(formula: KeptFormula(draft: words))], as: "", step: step, named: FieldName.stepName("Add", "value")) ? .done : .waiting
        }
        if line.isFormula, let slot = editor.formulaProperty(named: line.name, on: record) {
            return writeOwnFormula(line.text, ofValue: slot, on: shape, isDone: true, step: step) ? .done : .waiting
        }
        if let said = editor.fieldBook?.problem(withName: line.name, on: record) { return .refused(said) }
        return addValue(entered(line, on: record), named: line.name, to: shape, step: step) == nil ? .waiting : .done
    }

    /// What the text of a line is kept as once it has a name.
    func entered(_ line: NewValueLine.Reading, on record: AnyShapeRecord) -> HeldValue {
        guard line.isFormula, let formulas = editor?.formulas else { return HeldValue(typed: FieldText.value(from: line.text)) }
        if let number = FormulaEntry.number(line.text) { return HeldValue(typed: .number(number)) }
        return HeldValue(formula: FormulaEntry.kept(line.text, over: nil, for: formulas.key(of: record), in: formulas))
    }
}
