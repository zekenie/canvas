import Canvas
import CanvasRPC
import Foundation

/// What a value is, in a formula and as its answer: nothing, a number, words, yes or no, a day, a shape, several of them, or a
/// group of named ones (a field that holds fields).
public enum FormulaValue: Hashable, Sendable {
    case blank
    /// Always finite: what comes to no number (a division by 0) is blank.
    case number(Double)
    case text(String)
    case yes(Bool)
    case day(FormulaDay)
    case shape(ShapeID)
    case list([FormulaValue])
    case group([String: FormulaValue])
}

extension FormulaValue {
    /// A typed value, as a board keeps one: words that read as a day (`2026-12-31`, with a time or none) are that day.
    public init(_ json: JSONValue) {
        switch json {
        case .null: self = .blank
        case .bool(let yes): self = .yes(yes)
        case .number(let number): self = number.isFinite ? .number(number) : .blank
        case .string(let text): self = FormulaDay(typed: text).map(FormulaValue.day) ?? (text.isEmpty ? .blank : .text(text))
        case .array(let items): self = .list(items.map { FormulaValue($0) })
        case .object(let members): self = .group(members.mapValues { FormulaValue($0) })
        }
    }

    /// As JSON says it: a day `"2026-12-31"`, a blank `null`, a shape its id.
    public var json: JSONValue {
        switch self {
        case .blank: .null
        case .number(let number): .number(number)
        case .text(let text): .string(text)
        case .yes(let yes): .bool(yes)
        case .day(let day): .string(day.iso)
        case .shape(let id): .string(id.rawValue.uuidString)
        case .list(let items): .array(items.map(\.json))
        case .group(let members): .object(members.mapValues(\.json))
        }
    }

    public var isBlank: Bool { self == .blank }
}
