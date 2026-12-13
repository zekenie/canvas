import Formulas

/// Which slot of a shape a name in a formula stands for: what a working says was read off a shape, by the name it was read by.
public enum ReachNames {
    /// The slot, for the shapes that answer to `names` and hold `typedKeys` besides, in a formula whose names are read in `order`
    /// (`FormulaNames.slot`).
    public static func slot(of name: String, in names: FormulaNames?, typedKeys: [String] = [], order: FormulaText.NameOrder = .keysFirst) -> String? {
        FormulaNames.slot(of: name, in: names, typedKeys: typedKeys, order: order)
    }

    /// What a shape is called, as a slot.
    public static let titleSlot = FormulaNames.titleSlot
    /// The word of the language for the day it is, which no value is called.
    static let todayName = "today"

    /// A name by its letters and digits alone, in lower case.
    static func plain(_ name: String) -> String {
        var result = ""
        for character in name.lowercased() where character.isLetter || character.isNumber { result.append(character) }
        return result
    }
}
