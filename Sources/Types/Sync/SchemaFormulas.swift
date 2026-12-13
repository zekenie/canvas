import Foundation
import Formulas

/// What a type's sync does with the formulas its fields hold: the model is sent each as a person reads it (what its names are
/// called now), and what it writes back is kept as formulas are kept (`FormulaIndex.bound`: a value by its key, a title and a row
/// by the shape they name), unless it is the one it was sent, which stays as it was, letter for letter.
@MainActor
enum SchemaFormulas {
    /// The formula each field of a schema's text says, with the shapes its names mean (`$formulas`); only fields that say one.
    nonisolated static func formulas(in text: String) -> [String: FormulaText] {
        guard text.contains(TypeFormulaBook.keyword), let root = try? JSONReader.read(text), root.isObject else { return [:] }
        let names = TypeFormulaBook.names(in: root)
        var found: [String: FormulaText] = [:]
        for field in root["properties"]?.members ?? [] where SchemaDirectives.isField(field.key) {
            guard let formula = field.value[TypeFormulaBook.keyword]?.string, !TypeFormulaBook.isBlank(formula) else { continue }
            found[field.key] = FormulaText(formula, names: names[field.key] ?? [:])
        }
        return found
    }

    /// The schema with each formula as a person reads it, for the model; unchanged where nothing is called otherwise.
    static func worded(_ text: String, for key: FormulaNamesKey, in index: FormulaIndex) -> String {
        var worded = text
        for (field, formula) in formulas(in: text).sorted(by: { $0.key < $1.key }) {
            let said = index.worded(formula, for: key)
            guard said != formula else { continue }
            worded = writing(said, ofField: field, in: worded)
        }
        return worded
    }

    /// The schema the model wrote, with each formula kept: the one it was sent (`sent`, each as `worded` made it) as the type had
    /// it (`had`), any other as bound for the type.
    static func kept(_ written: String, sent: [String: FormulaText], had: [String: FormulaText], for key: FormulaNamesKey, in index: FormulaIndex) -> String {
        var kept = written
        for (field, answer) in formulas(in: written).sorted(by: { $0.key < $1.key }) {
            let formula: FormulaText
            if let was = had[field], sent[field]?.text == answer.text {
                formula = was
            } else {
                formula = index.bound(FormulaText(answer.text, names: sent[field]?.names ?? [:], order: .labelsFirst), for: key)
            }
            guard formula != answer else { continue }
            kept = writing(formula, ofField: field, in: kept)
        }
        return kept
    }

    /// The text with the field's formula as given, its draft and the rest as they were.
    private static func writing(_ formula: FormulaText, ofField field: String, in text: String) -> String {
        let draft = (try? JSONReader.read(text))?["properties"]?[field]?[TypeFormulaBook.draftKeyword]?.string
        return TypeFormulaBook.text(text, setting: KeptFormula(formula, draft: draft), ofField: field) ?? text
    }

    /// A formula in its one way of writing, so the same value written another way (spaces, case of a function) is no change to a
    /// schema; a text that doesn't read is as it is.
    nonisolated static func canonical(_ text: String) -> String {
        (try? FormulaTree(reading: text))?.canonical ?? text
    }
}
