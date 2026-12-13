import Formulas
import Foundation

/// What a row is called, and the step a write to it is called, whichever surface writes it.
public enum FieldName {
    /// The field's own `title` when it is a non-empty string (trimmed of surrounding spaces, otherwise as written: a title is the author's), else
    /// its key's words.
    public static func words(of field: ChainField) -> String {
        if let title = field.schema["title"]?.string, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return title.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return words(ofKey: field.name)
    }

    /// What a value kept under this key is called where nothing names it otherwise, split into words, lower case: `shippingAddress`,
    /// `shipping_address` and `shipping-address` all read `shipping address`. As a formula calls it (`FormulaText.words(ofKey:)`), and a
    /// property that takes a formula by its name, `color` for `$color`.
    public static func words(ofKey key: String) -> String { FormulaText.words(ofKey: SchemaDirectives.name(key) ?? key) }

    /// `Change Shipping Address`: "Change " and the name's words, each starting with a capital. The undo
    /// step of every write of that field.
    public static func stepName(of field: ChainField) -> String { stepName("Change", words(of: field)) }

    /// The step of doing this to what is called so: `Add Unit Price`.
    public static func stepName(_ verb: String, _ name: String) -> String {
        ([verb] + name.split(whereSeparator: \.isWhitespace).map { $0.prefix(1).uppercased() + $0.dropFirst() }).joined(separator: " ")
    }
}
