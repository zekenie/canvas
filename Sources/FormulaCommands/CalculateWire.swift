import Canvas
import CanvasRPC
import Formulas

/// What `canvas calculate` says a value is: a number, words, `true`, a day as `2026-12-31`, a shape as `{id, title}`, a list, a group,
/// and `null` for blank, and for a list with nothing in it.
enum CalculateWire {
    static func json(_ value: FormulaValue, title: (ShapeID) -> String?) -> JSON {
        switch value {
        case .blank: .null
        case .number(let number): .number(number)
        case .text(let text): .string(text)
        case .yes(let yes): .bool(yes)
        case .day(let day): .string(day.iso)
        case .shape(let id): .object(members(of: id, title: title(id)))
        case .list(let items): items.isEmpty ? .null : .array(items.map { json($0, title: title) })
        case .group(let members): .object(members.mapValues { json($0, title: title) })
        }
    }

    /// What a shape is said with, whose values are the members beside these: one with such a key is under `values`.
    enum Member: String {
        case id, title, values, arrow
    }

    /// A shape: its id, and its title if it has one.
    static func members(of shape: ShapeID, title: String?) -> [String: JSON] {
        var members = [Member.id.rawValue: JSON.string(shape.description)]
        members[Member.title.rawValue] = title.map(JSON.string)
        return members
    }
}
