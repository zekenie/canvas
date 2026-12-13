import Canvas

// Working a part out: what a part comes to for each frame, as a list of values (a blank is no value, so a list that is empty).
// Then what a value counts as: one of several is a slip, a test is yes or no, a number is a number or a day.

/// A number, or a day where arithmetic reads one.
enum Numeric {
    case number(Double)
    case day(FormulaDay)
}

extension FormulaRun {
    func work(_ node: FormulaNode, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        if isOneForAll(node, frames) {
            let one = try work(node, [frames[0]])[0]
            return frames.map { _ in one }
        }
        switch node.content {
        case .name, .query, .path:
            return try entries(node, frames).map { $0.map(\.value) }
        default:
            if let answer = try closedValue(of: node, frames) { return answer }
        }
        switch node.content {
        case .constant(let value):
            let values: [FormulaValue] = value.isBlank ? [] : [value]
            return frames.map { _ in values }
        case .not(let part):
            let parts = try work(part, frames)
            var result: [[FormulaValue]] = []
            for values in parts { result.append([.yes(!(try yes(values, part)))]) }
            return result
        case .minus(let part):
            let parts = try entries(part, frames)
            var result: [[FormulaValue]] = []
            for entries in parts { result.append(try oneNumber(entries, part).map { Self.finite(-$0) } ?? []) }
            return result
        case .binary(let op, let left, let right):
            return try operate(node, op, left, right, frames)
        case .call(let call):
            return try self.call(node, call, frames)
        case .name, .query, .path:
            return []
        }
    }

    static func finite(_ number: Double) -> [FormulaValue] {
        // No sign on a zero: what comes to nothing less nothing is 0.
        number.isFinite ? [.number(number == 0 ? 0 : number)] : []
    }

    // MARK: What a value counts as

    /// The one thing a part came to: none is blank, several are a slip.
    func entry(of entries: [Entry], _ node: FormulaNode) throws(FormulaHalt) -> Entry? {
        if entries.count <= 1 { return entries.first }
        throw manyValues(entries.map(\.value), node)
    }

    func one(_ values: [FormulaValue], _ node: FormulaNode) throws(FormulaHalt) -> FormulaValue? {
        if values.count <= 1 { return values.first }
        throw manyValues(values, node)
    }

    private func manyValues(_ values: [FormulaValue], _ node: FormulaNode) -> FormulaHalt {
        let ways: [String], what: (String, String)
        switch values[0] {
        case .shape: (ways, what) = (["count", "first"], ("shapes", "one value fits"))
        case .yes: (ways, what) = (["any", "all", "count"], ("values", "one fits"))
        case .text: (ways, what) = (["join", "first", "unique"], ("values", "one fits"))
        case .day: (ways, what) = (["max", "min", "first"], ("values", "one fits"))
        default: (ways, what) = (["sum", "avg", "max", "first"], ("values", "one fits"))
        }
        return halt(.value, "\(values.count) \(what.0)", "\(values.count) \(what.0) where \(what.1): \(ways.joined(separator: ", "))…", at: node.range, options: ways)
    }

    /// In a test: yes and no are themselves, blank and an empty list are no, a shape is yes since it is there, and anything else
    /// isn't a yes or a no.
    func yes(_ values: [FormulaValue], _ node: FormulaNode) throws(FormulaHalt) -> Bool {
        if values.isEmpty { return false }
        if values.allSatisfy(\.isShape) { return true }
        guard let value = try one(values, node) else { return false }
        switch value {
        case .blank: return false
        case .yes(let yes): return yes
        case .shape: return true
        default:
            let said = written(node.range)
            throw halt("“\(said)” is \(Self.kind(of: value)), not yes or no.", hint: "\(said) != blank", at: node.range)
        }
    }

    static func kind(of value: FormulaValue) -> String {
        switch value {
        case .day: "a date"
        case .number: "a number"
        case .text: "text"
        default: "a value"
        }
    }

    /// A number, or a day, where arithmetic reads one; blank is no number. Words that write a day are that day.
    func numeric(_ entry: Entry?, _ node: FormulaNode) throws(FormulaHalt) -> Numeric? {
        guard let entry else {
            if try isShapely(node) { throw try which([], node) }
            return nil
        }
        switch entry.value {
        case .number(let number): return .number(number)
        case .day(let day): return .day(day)
        case .text(let text):
            if let day = FormulaDay(iso: text.trimmingWhitespace()) { return .day(day) }
        case .shape: throw try which([entry], node)
        default: break
        }
        // Words where a number goes: the shape that holds them is named where the part says which of its values.
        let quoted = entry.value.quoted()
        if let shape = try holder(of: entry, node), case .path(_, let steps) = node.content, let last = steps.last(where: { if case .name = $0.kind { true } else { false } }),
           case .name(let name) = last.kind {
            let title = try self.title(of: shape) ?? "–", label = try said(shape, name)
            throw halt(.value, "\(title): \(quoted)", "\(title)’s \(label) is \(quoted), not a number.", at: node.range, shapes: [shape])
        }
        throw halt(.value, "\(quoted) isn’t a number", "\(quoted) isn’t a number.", at: node.range)
    }

    /// The shape that holds a value a part came to. An answer kept for the file doesn't say whose it is: the part is read again for it.
    private func holder(of entry: Entry, _ node: FormulaNode) throws(FormulaHalt) -> ShapeID? {
        if entry.shape != nil || closed[node.range] == nil { return entry.shape }
        return try path(node, [Frame()])[0].first { $0.value == entry.value }?.shape
    }

    /// What a name is called on a shape, as its row says it.
    func said(_ shape: ShapeID, _ name: String) throws(FormulaHalt) -> String {
        guard let subject = try subject(shape), let reference = key(name).value(in: subject) else { return name }
        return reference.label
    }

    // MARK: Operators

    private func operate(_ node: FormulaNode, _ op: FormulaOperator, _ left: FormulaNode, _ right: FormulaNode, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        // Both sides are read, so a working shows both and a slip in either is said.
        if op == .and || op == .or {
            let lefts = try work(left, frames), rights = try work(right, frames)
            var result: [[FormulaValue]] = []
            for index in frames.indices {
                let l = try yes(lefts[index], left), r = try yes(rights[index], right)
                result.append([.yes(op == .and ? l && r : l || r)])
            }
            return result
        }
        if op == .equal || op == .notEqual { try checkChoice(left, right, frames) }
        let lefts = try entries(left, frames), rights = try entries(right, frames)
        try prefetchTitles((lefts + rights).flatMap { $0.compactMap { $0.value.shapeID } })
        var result: [[FormulaValue]] = []
        for index in frames.indices {
            let a = try entry(of: lefts[index], left), b = try entry(of: rights[index], right)
            switch op {
            case .join:
                result.append([.text(try text(of: a?.value) + text(of: b?.value))])
            case .equal, .notEqual:
                let same = try same(a?.value, b?.value, left, right)
                result.append([.yes(op == .equal ? same : !same)])
            case .less, .lessOrEqual, .greater, .greaterOrEqual:
                let (x, y) = try pair(a?.value, b?.value, left, right)
                guard let x, let y else {
                    result.append([])
                    continue
                }
                result.append([.yes(try compare(x, y, op, node))])
            default:
                result.append(try arithmetic(op, try numeric(a, left), try numeric(b, right), node))
            }
        }
        return result
    }

    private func arithmetic(_ op: FormulaOperator, _ a: Numeric?, _ b: Numeric?, _ node: FormulaNode) throws(FormulaHalt) -> [FormulaValue] {
        guard let a, let b else { return [] }
        switch (a, b) {
        case (.number(let x), .number(let y)):
            switch op {
            case .add: return Self.finite(x + y)
            case .subtract: return Self.finite(x - y)
            case .multiply: return Self.finite(x * y)
            default: return y == 0 ? [] : Self.finite(x / y)
            }
        case (.day(let x), .number(let y)):
            if op == .add { return Self.day(x, after: y) }
            if op == .subtract { return Self.day(x, after: -y) }
        case (.number(let x), .day(let y)):
            if op == .add { return Self.day(y, after: x) }
        case (.day(let x), .day(let y)):
            if op == .subtract { return [.number(Double(x.number - y.number))] }
        }
        let what: String
        switch op {
        case .add: what = "added to a date"
        case .subtract: what = "taken from a number"
        case .multiply: what = "multiplied"
        default: what = "divided"
        }
        throw halt(.value, "doesn’t add up", "A date can’t be \(what).", at: node.range)
    }

    /// The day so many days after another, in part of a day still that day; none past what a calendar writes.
    private static func day(_ day: FormulaDay, after days: Double) -> [FormulaValue] {
        let number = (Double(day.number) + days).fifteenFigures.rounded(.down)
        guard abs(number) < 1e9 else { return [] }
        return written(FormulaDay(number: Int(number)))
    }

    /// A day a calendar writes with four figures for its year, and any other nothing.
    static func written(_ day: FormulaDay) -> [FormulaValue] {
        (1...9999).contains(day.parts.year) ? [.day(day)] : []
    }

    private func compare(_ x: FormulaValue, _ y: FormulaValue, _ op: FormulaOperator, _ node: FormulaNode) throws(FormulaHalt) -> Bool {
        func order() -> Int? {
            switch (x, y) {
            case (.day(let a), .day(let b)): return a.number < b.number ? -1 : a.number > b.number ? 1 : 0
            case (.text(let a), .text(let b)):
                let (l, r) = (a.lowercased(), b.lowercased())
                return l < r ? -1 : l > r ? 1 : 0
            case (.number(let a), .number(let b)):
                let (l, r) = (a.fifteenFigures, b.fifteenFigures)
                return l < r ? -1 : l > r ? 1 : 0
            case (.yes(let a), .yes(let b)): return a == b ? 0 : a ? 1 : -1
            default: return nil
            }
        }
        guard let order = order() else {
            throw halt(.value, "doesn’t compare", "\(x.quoted()) and \(y.quoted()) don’t compare.", at: node.range)
        }
        switch op {
        case .less: return order < 0
        case .lessOrEqual: return order <= 0
        case .greater: return order > 0
        default: return order >= 0
        }
    }

    /// Two values read as one pair: a shape beside words is its title, a day beside words that write one is that day.
    func pair(_ a: FormulaValue?, _ b: FormulaValue?, _ left: FormulaNode, _ right: FormulaNode) throws(FormulaHalt) -> (FormulaValue?, FormulaValue?) {
        var a = a, b = b
        if case .shape(let shape)? = a {
            if case .text? = b { a = try title(of: shape).map { .text($0) } ?? .blank } else if b != nil { throw try which([Entry(.shape(shape), shape: shape)], left) }
        }
        if case .shape(let shape)? = b {
            if case .text? = a { b = try title(of: shape).map { .text($0) } ?? .blank } else if a != nil { throw try which([Entry(.shape(shape), shape: shape)], right) }
        }
        if case .day? = a, case .text(let text)? = b, let day = FormulaDay(iso: text.trimmingWhitespace()) { b = .day(day) }
        if case .day? = b, case .text(let text)? = a, let day = FormulaDay(iso: text.trimmingWhitespace()) { a = .day(day) }
        return (a, b)
    }

    func same(_ a: FormulaValue?, _ b: FormulaValue?, _ left: FormulaNode, _ right: FormulaNode) throws(FormulaHalt) -> Bool {
        if case .shape(let x)? = a, case .shape(let y)? = b { return x == y }
        if (a?.isShape == true && b == nil) || (b?.isShape == true && a == nil) { return false }
        let (x, y) = try pair(a, b, left, right)
        guard let x, let y else { return x == nil && y == nil }
        return x.isSame(as: y)
    }

    /// What a value is as words: a shape is its title, a day carries its year, a blank is nothing.
    func text(of value: FormulaValue?) throws(FormulaHalt) -> String {
        guard let value else { return "" }
        switch value {
        case .shape(let shape): return try title(of: shape) ?? ""
        case .blank: return ""
        default: return value.shown()
        }
    }
}
