import Canvas
import Foundation

// How values read as text: a number to two decimals, or three figures under 0.1, with separators from five figures (or from four
// where told); a day `Dec 12`, and `Dec 12, 2025` where it isn't this year; `yes` and `no`. A number typed on a shape and one worked
// out read alike: `1480` is `1480`.

extension FormulaDay {
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// `Dec 12`, and `Dec 12, 2025` where `today` is in another year, or isn't told.
    public func shown(today: FormulaDay? = nil) -> String {
        let (year, month, day) = parts
        let name = Self.months[min(max(month, 1), 12) - 1]
        return "\(name) \(day)" + (year == today?.parts.year ? "" : ", \(year)")
    }
}

extension FormulaValue {
    /// As a person reads it: a blank is `–`. A shape is what `title` makes of it, `–` where it makes nothing.
    ///
    /// - Parameters:
    ///   - today: where it is a day of this year it is written without it.
    ///   - grouped: separators from four figures where the numbers stand beside others that have them (`8,146` under `28,649`).
    ///   - title: what a shape is called.
    public func shown(today: FormulaDay? = nil, grouped: Bool = false, title: ((ShapeID) -> String?)? = nil) -> String {
        switch self {
        case .blank: "–"
        case .number(let number): Self.shown(number: number, grouped: grouped)
        case .text(let text): text
        case .yes(let yes): yes ? "yes" : "no"
        case .day(let day): day.shown(today: today)
        case .shape(let id): title?(id) ?? "–"
        case .list(let items): items.map { $0.shown(today: today, grouped: grouped, title: title) }.joined(separator: ", ")
        case .group(let members):
            "{" + members.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.shown(today: today, grouped: grouped, title: title))" }.joined(separator: ", ") + "}"
        }
    }

    /// A number to two decimals, or to three figures where it is under 0.1.
    public static func shown(number: Double, grouped: Bool = false) -> String {
        guard number.isFinite else { return "–" }
        let two = abs(number) < 1e15 ? (number * 100 + 0.5).rounded(.down) / 100 : number
        if abs(two) >= (grouped ? 1e3 : 1e4) { return separated(two) }
        if abs(number) > 0, abs(number) < 0.1 { return threeFigures(number) }
        return two.writtenOut
    }

    /// Thousands set apart by commas, two decimals at most.
    private static func separated(_ number: Double) -> String {
        let text = String(format: "%.2f", abs(number))
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        var whole = "", count = 0
        for digit in parts[0].reversed() {
            if count > 0, count % 3 == 0 { whole.append(",") }
            whole.append(digit)
            count += 1
        }
        var fraction = parts.count > 1 ? String(parts[1]) : ""
        while fraction.hasSuffix("0") { fraction.removeLast() }
        return (number < 0 ? "-" : "") + String(whole.reversed()) + (fraction.isEmpty ? "" : "." + fraction)
    }

    /// `0.00123` for 0.001234: three figures, written out.
    private static func threeFigures(_ number: Double) -> String {
        // A half goes up, as it does at two decimals: the number halfway is written a little over it.
        let text = String(format: "%.2e", abs(number).nextUp)
        let parts = text.split(separator: "e")
        guard parts.count == 2, let exponent = Int(parts[1]) else { return "\(number)" }
        var digits = parts[0].filter { $0 != "." }
        while digits.hasSuffix("0") { digits.removeLast() }
        return (number < 0 ? "-" : "") + "0." + String(repeating: "0", count: max(0, -exponent - 1)) + digits
    }

    /// In a sentence: words in curly quotes, `yes` and `no`, a day or a number as shown.
    func quoted(today: FormulaDay? = nil) -> String {
        if case .text(let text) = self { return "“\(text)”" }
        return shown(today: today)
    }
}

extension FormulaKind {
    /// What it is called where values are listed: `number`, `day`, `yes or no`, `text`, `choice of East, West` (the first thirty, and
    /// how many more); nil for a kind that says nothing.
    public var words: String? {
        switch self {
        case .number: "number"
        case .day: "day"
        case .yesNo: "yes or no"
        case .text: "text"
        case .choice(let choices):
            "choice of " + choices.prefix(Self.choicesSaid).map { $0.shown() }.joined(separator: ", ")
                + (choices.count > Self.choicesSaid ? " and \(choices.count - Self.choicesSaid) more" : "")
        case .any: nil
        }
    }

    private static let choicesSaid = 30

    /// What is wrong with a value typed under a name this kind takes, or nil. Only numbers and days are held to their kind: any
    /// other is what it is typed as. The same on the shape that has it and for every formula that reads it, where it is blank.
    public func problem(typed value: FormulaValue) -> FormulaProblem? {
        let noun: String
        switch (self, value) {
        case (_, .blank): return nil
        case (.number, .number): return nil
        case (.number, _): noun = "number"
        case (.day, .day): return nil
        case (.day, _): noun = "date"
        default: return nil
        }
        return FormulaProblem(.value, short: "isn’t a \(noun)", message: "\(value.quoted()) isn’t a \(noun).")
    }

    /// What is wrong with an answer as a value of this kind, or nil: a number where it is a number, one of the choices where it has
    /// choices. `label` is what the value is called where it is said (`Region is East or West.`).
    public func problem(answer value: FormulaValue, label: String) -> FormulaProblem? {
        let fits: Bool, what: String
        switch self {
        case .number: (fits, what) = (value.isNumber, "a number")
        case .day: (fits, what) = (value.isDay, "a date")
        case .yesNo: (fits, what) = (value.isYesNo, "yes or no")
        case .choice(let choices):
            fits = choices.contains { $0.isSame(as: value) }
            what = choices.prefix(4).map { $0.shown() }.joined(separator: " or ")
        case .text, .any: return nil
        }
        if fits || value.isBlank { return nil }
        let name = label.prefix(1).uppercased() + label.dropFirst()
        return FormulaProblem(.unfit, short: "isn’t \(what)", message: "\(name) is \(what).")
    }
}

extension FormulaValue {
    var isNumber: Bool { if case .number = self { true } else { false } }
    var isDay: Bool { if case .day = self { true } else { false } }
    var isYesNo: Bool { if case .yes = self { true } else { false } }
    var isText: Bool { if case .text = self { true } else { false } }
    var isGroup: Bool { if case .group = self { true } else { false } }
    var isShape: Bool { if case .shape = self { true } else { false } }

    var shapeID: ShapeID? { if case .shape(let id) = self { id } else { nil } }

    /// What a value is the same as another by: words whatever their case, a number to 15 figures, a day however it is written, a list
    /// and a group by what they hold.
    enum Sameness: Hashable {
        case blank
        case number(Double), day(FormulaDay), yes(Bool), shape(ShapeID), text(String)
        case list([Sameness]), group([String: Sameness])
    }

    var sameness: Sameness {
        if let day = asDay { return .day(day) }
        switch self {
        case .blank: return .blank
        case .number(let number): return .number(number.fifteenFigures)
        case .text(let text): return .text(text.lowercased())
        case .yes(let yes): return .yes(yes)
        case .day(let day): return .day(day)
        case .shape(let shape): return .shape(shape)
        case .list(let items): return .list(items.map(\.sameness))
        case .group(let members): return .group(members.mapValues(\.sameness))
        }
    }

    /// Two values that a formula reads as the same.
    func isSame(as other: FormulaValue) -> Bool { sameness == other.sameness }

    /// A day, or words that write one.
    var asDay: FormulaDay? {
        switch self {
        case .day(let day): day
        case .text(let text): FormulaDay(iso: text.trimmingWhitespace())
        default: nil
        }
    }
}

extension Double {
    /// The same number with what is past the fifteenth figure dropped, so what sums come to compares as it is written.
    var fifteenFigures: Double {
        if !isFinite || (abs(self) < 1e15 && self == rounded()) { return self }
        return Double(String(format: "%.14e", self)) ?? self
    }
}
