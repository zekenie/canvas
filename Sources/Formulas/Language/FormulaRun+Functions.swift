import Canvas
import Foundation

// The functions of the language, worked out for every frame at once. A function of a list takes several things as a spreadsheet's
// does, and reads them all together. Values are never shapes: handed those, a function asks which of their values is meant.

extension FormulaRun {
    func call(_ node: FormulaNode, _ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        guard let function = functions.function(named: call.name) else {
            throw .problem(functions.unknown(call.name, written: written(call.nameRange), range: call.nameRange))
        }
        switch function.implementation {
        case .values(let apply): return try applying(apply, node, call, frames)
        case .builtIn(let built): return try builtIn(built, node, call, frames)
        }
    }

    private func builtIn(_ built: FormulaBuiltIn, _ node: FormulaNode, _ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        let arguments = call.arguments
        if let answer = try sharedValue(of: node, frames) { return [answer] }
        switch built {
        case .sum:
            return try numbers(node, call, frames).map { Self.finite($0.reduce(0, +)) }
        case .avg:
            return try numbers(node, call, frames).map { $0.isEmpty ? [] : Self.finite($0.reduce(0, +) / Double($0.count)) }
        case .min, .max:
            return try least(node, call, frames, sign: built == .max ? 1 : -1)
        case .count:
            return try gather(call, frames).map { [.number(Double($0.count))] }
        case .any, .all:
            return try tested(built, call, frames)
        case .first, .last, .unique, .sort, .take:
            return try picked(built, node, call, frames).map { $0.map(\.value) }
        case .join:
            return try join(call, frames)
        case .contains:
            let lists = try work(arguments[0], frames), items = try work(arguments[1], frames)
            try prefetchTitles((lists + items).flatMap { $0.compactMap(\.shapeID) })
            var result: [[FormulaValue]] = []
            for index in frames.indices {
                let target = try one(items[index], arguments[1]), all = lists[index]
                var found = false
                for value in all {
                    if all.count > 1 {
                        found = try same(value, target, arguments[0], arguments[1])
                    } else if case .text(let text) = value, case .text(let part)? = target {
                        found = text.lowercased().contains(part.lowercased())
                    } else {
                        found = try same(value, target, arguments[0], arguments[1])
                    }
                    if found { break }
                }
                result.append([.yes(found)])
            }
            return result
        case .if:
            return try ifThen(call, frames)
        case .round:
            return try rounded(call, frames)
        case .abs:
            var result: [[FormulaValue]] = []
            for values in try entries(arguments[0], frames) {
                result.append(try oneNumber(values, arguments[0]).map { Self.finite(Swift.abs($0)) } ?? [])
            }
            return result
        case .date:
            return try dates(node, call, frames)
        case .year, .month, .day:
            var result: [[FormulaValue]] = []
            for values in try work(arguments[0], frames) {
                guard let day = try dayOf(values, arguments[0]) else {
                    result.append([])
                    continue
                }
                let parts = day.parts
                result.append([.number(Double(built == .year ? parts.year : built == .month ? parts.month : parts.day))])
            }
            return result
        }
    }

    // MARK: What the arguments come to

    /// Everything the arguments come to, for each frame, in order.
    private func gather(_ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        var result: [[FormulaValue]] = Array(repeating: [], count: frames.count)
        for argument in call.arguments {
            let values = try work(argument, frames)
            for index in frames.indices { result[index] += values[index] }
        }
        return result
    }

    /// Whether one of the values is yes, or every one. All are read, so what is neither yes nor no is said, where it stands, however
    /// the others stand.
    private func tested(_ built: FormulaBuiltIn, _ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        var given: [[[FormulaValue]]] = []
        for argument in call.arguments { given.append(try work(argument, frames)) }
        var result: [[FormulaValue]] = []
        for index in frames.indices {
            var all = 0, held = 0
            for (argument, values) in zip(call.arguments, given) {
                for value in values[index] {
                    all += 1
                    if try yes([value], argument) { held += 1 }
                }
            }
            if built == .any { result.append([.yes(held > 0)]) } else { result.append(all == 0 ? [] : [.yes(held == all)]) }
        }
        return result
    }

    /// Everything the arguments come to, with where each was read, where none is a shape: handed shapes, a function asks which of
    /// their values is meant, and never guesses.
    private func values(_ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[Entry]] {
        var result: [[Entry]] = Array(repeating: [], count: frames.count)
        for argument in call.arguments {
            let entries = try entries(argument, frames)
            for index in frames.indices {
                let shapes = entries[index].filter { $0.value.isShape }
                var isMissing = false
                if shapes.isEmpty, entries[index].isEmpty { isMissing = try isShapely(argument) }
                if !shapes.isEmpty || isMissing { throw try which(shapes, argument) }
                result[index] += entries[index]
            }
        }
        return result
    }

    /// Words among numbers are left out, as a shape with no such value is, and what was read says so. Nothing but words is said.
    private func sifted(_ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[Entry]] {
        let all = try values(call, frames)
        var result: [[Entry]] = []
        for entries in all {
            let words = entries.filter(Self.isWords)
            if words.isEmpty || words.count == entries.count {
                result.append(entries)
                continue
            }
            result.append(entries.filter { !Self.isWords($0) })
        }
        if frames.count == 1, frames[0].isTraced, let first = all.first, first.contains(where: Self.isWords), !first.allSatisfy(Self.isWords) {
            for argument in call.arguments {
                guard let read = reads[argument.range] else { continue }
                for item in read.items where Self.isWords(item) { read.withoutValue.append(FormulaWorking.Without(shape: item.shape, via: item.via, name: "", step: nil, value: item.value)) }
                read.items = read.items.filter { !Self.isWords($0) }
            }
        }
        return result
    }

    private static func isWords(_ entry: Entry) -> Bool {
        if case .text(let text) = entry.value { return FormulaDay(iso: text.trimmingWhitespace()) == nil }
        return false
    }

    private func numbers(_ node: FormulaNode, _ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[Double]] {
        let at = call.arguments.count == 1 ? call.arguments[0] : node
        var result: [[Double]] = []
        for entries in try sifted(call, frames) {
            var numbers: [Double] = []
            for entry in entries {
                switch try numeric(entry, at) {
                case .number(let number)?: numbers.append(number)
                case .day(let day)?:
                    let given = call.arguments.map { written($0.range) }.joined(separator: ", ")
                    throw halt(.value, "a date, not a number", "\(day.shown(today: today)) is a date, not a number.", hint: "max(\(given))", at: node.range, options: ["max", "min"])
                case nil: break
                }
            }
            result.append(numbers)
        }
        return result
    }

    private func least(_ node: FormulaNode, _ call: FormulaNode.Call, _ frames: [Frame], sign: Double) throws(FormulaHalt) -> [[FormulaValue]] {
        var result: [[FormulaValue]] = []
        for entries in try sifted(call, frames) {
            let values = entries.map { entry -> FormulaValue in
                if case .text(let text) = entry.value, let day = FormulaDay(iso: text.trimmingWhitespace()) { return .day(day) }
                return entry.value
            }
            guard !values.isEmpty else {
                result.append([])
                continue
            }
            if let day = values.first(where: \.isDay), let number = values.first(where: \.isNumber) {
                throw halt(.value, "doesn’t compare", "\(day.shown()) and \(number.shown()) don’t compare.", at: node.range)
            }
            func rank(_ value: FormulaValue) -> Double? {
                switch value {
                case .number(let number): number
                case .day(let day): Double(day.number)
                default: nil
                }
            }
            var best = values[0]
            for value in values {
                guard let ranked = rank(value) else {
                    throw halt(.value, "\(value.quoted()) isn’t a number", "\(value.quoted()) isn’t a number.", at: node.range)
                }
                if sign * (ranked - (rank(best) ?? ranked)) > 0 { best = value }
            }
            result.append([best])
        }
        return result
    }

    // MARK: One of a list, or the list another way

    /// What picks from what it is given, each still where it was read: `last(sort(contains, quantity)).quantity` is the arrow's.
    func picked(_ built: FormulaBuiltIn, _ node: FormulaNode, _ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[Entry]] {
        if built == .sort { return try sort(node, call, frames) }
        if built == .take { return try taken(call, frames) }
        var all: [[Entry]] = Array(repeating: [], count: frames.count)
        for argument in call.arguments {
            let entries = try entries(argument, frames)
            for index in frames.indices { all[index] += entries[index] }
        }
        switch built {
        case .unique:
            return all.map { entries in
                var seen: Set<FormulaValue.Sameness> = []
                return entries.filter { seen.insert($0.value.sameness).inserted }
            }
        case .first:
            return all.map { entries in entries.first { $0.value != .text("") }.map { [$0] } ?? [] }
        default:
            return all.map { entries in entries.last { $0.value != .text("") }.map { [$0] } ?? [] }
        }
    }

    /// The first of a list, blanks left out, as many as the second argument says: none for fewer than one and for a blank.
    private func taken(_ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[Entry]] {
        let lists = try entries(call.arguments[0], frames), counts = try entries(call.arguments[1], frames)
        var result: [[Entry]] = []
        for index in frames.indices {
            let count = try oneNumber(counts[index], call.arguments[1]) ?? 0
            let kept = lists[index].filter { $0.value != .text("") }
            result.append(Array(kept.prefix(Int(max(0, min(Double(kept.count), count))))))
        }
        return result
    }

    private func join(_ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        let arguments = call.arguments
        var lists = try work(arguments[0], frames)
        // The last thing given goes between, and all before it are joined.
        for argument in arguments.dropFirst().dropLast() {
            let more = try work(argument, frames)
            for index in frames.indices { lists[index] += more[index] }
        }
        var separators: [FormulaValue?] = Array(repeating: .text(", "), count: frames.count)
        if arguments.count > 1 {
            let parts = try work(arguments[arguments.count - 1], frames)
            for index in frames.indices { separators[index] = try one(parts[index], arguments[arguments.count - 1]) }
        }
        try prefetchTitles(lists.flatMap { $0.compactMap(\.shapeID) })
        var result: [[FormulaValue]] = []
        for index in frames.indices {
            let separator = try text(of: separators[index])
            var words: [String] = []
            for value in lists[index] {
                let word = try text(of: value)
                if !word.isEmpty { words.append(word) }
            }
            result.append(words.isEmpty ? [] : [.text(words.joined(separator: separator))])
        }
        return result
    }

    /// What a sort goes by: numbers come first, then days, yes and no, and words, each least first.
    private enum Rank: Comparable {
        case number(Double), day(Int), yes(Int), text(String)
    }

    /// Least first, those with nothing to go by last, and the list's own order between two that are the same. A list of shapes is
    /// sorted by what is worked out for each, where a shape is what it is called.
    private func sort(_ node: FormulaNode, _ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[Entry]] {
        let arguments = call.arguments
        let lists = try entries(arguments[0], frames)
        var keys: [[FormulaValue?]] = lists.map { $0.map(\.value) }
        if arguments.count > 1 {
            try prefetchSubjects(reached(by: lists))
            var inner: [Frame] = [], owners: [(frame: Int, index: Int)] = []
            for index in frames.indices where !lists[index].isEmpty {
                let asked = try names(of: lists[index], askedBy: arguments[1])
                for (position, entry) in lists[index].enumerated() {
                    inner.append(Frame(item: entry, via: entry.via, asked: asked, among: lists[index]))
                    owners.append((index, position))
                }
            }
            let results = try work(arguments[1], inner)
            for (owner, values) in zip(owners, results) { keys[owner.frame][owner.index] = try one(values, arguments[1]) }
        } else {
            for list in lists where list.contains(where: \.value.isShape) {
                let said = written(arguments[0].range), names = try values(of: list.filter(\.value.isShape), .number)
                let by = names.lazy.compactMap { FormulaNameUse.Place.item.writing($0)?.text }.first
                throw halt("sort needs what to sort “\(said)” by.", hint: by.map { "sort(\(said), \($0))" }, at: node.range)
            }
        }
        try prefetchTitles(keys.flatMap { $0.compactMap { $0?.shapeID } })
        var result: [[Entry]] = []
        for index in frames.indices {
            var ranked: [(rank: Rank, at: Int)] = [], rest: [Int] = []
            for (position, key) in keys[index].enumerated() {
                if let key, let rank = try rank(key) { ranked.append((rank, position)) } else { rest.append(position) }
            }
            ranked.sort { $0.rank == $1.rank ? $0.at < $1.at : $0.rank < $1.rank }
            result.append((ranked.map(\.at) + rest).map { lists[index][$0] })
        }
        return result
    }

    private func rank(_ value: FormulaValue) throws(FormulaHalt) -> Rank? {
        if let day = value.asDay { return .day(day.number) }
        switch value {
        case .number(let number): return .number(number.fifteenFigures)
        case .text(let text): return .text(text.lowercased())
        case .yes(let yes): return .yes(yes ? 1 : 0)
        case .shape(let shape): return try title(of: shape).map { .text($0.lowercased()) }
        default: return nil
        }
    }

    private func ifThen(_ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        let arguments = call.arguments
        let tests = try work(arguments[0], frames)
        var taken: [Int] = [], left: [Int] = []
        for index in frames.indices {
            if try yes(tests[index], arguments[0]) { taken.append(index) } else { left.append(index) }
        }
        var result: [[FormulaValue]] = Array(repeating: [], count: frames.count)
        let yesValues = try work(arguments[1], taken.map { frames[$0] })
        for (index, values) in zip(taken, yesValues) { result[index] = values }
        if arguments.count > 2 {
            let noValues = try work(arguments[2], left.map { frames[$0] })
            for (index, values) in zip(left, noValues) { result[index] = values }
        }
        return result
    }

    /// The one number an argument comes to, or nil for blank. A day is said: nothing makes a number of it.
    func oneNumber(_ entries: [Entry], _ node: FormulaNode) throws(FormulaHalt) -> Double? {
        switch try numeric(try entry(of: entries, node), node) {
        case .number(let number)?: return number
        case .day(let day)?: throw halt(.value, "a date, not a number", "\(day.shown(today: today)) is a date, not a number.", at: node.range)
        case nil: return nil
        }
    }

    private func rounded(_ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        let arguments = call.arguments
        let numbers = try entries(arguments[0], frames)
        let places = arguments.count > 1 ? try entries(arguments[1], frames) : nil
        var result: [[FormulaValue]] = []
        for index in frames.indices {
            guard let value = try oneNumber(numbers[index], arguments[0]) else {
                result.append([])
                continue
            }
            var count = 0.0
            if let places {
                guard let given = try oneNumber(places[index], arguments[1]) else {
                    result.append([])
                    continue
                }
                count = given
            }
            result.append(Self.finite(Self.rounded(value, to: count)))
        }
        return result
    }

    /// A number to some places (before the point, for fewer than none), a half away from zero. One with no more places than that is
    /// itself, and so is one whose places are past what a number holds.
    private static func rounded(_ value: Double, to places: Double) -> Double {
        let power = pow(10, places.rounded(.towardZero))
        guard power > 0 else { return 0 }
        let scaled = Swift.abs(value) * power
        guard power.isFinite, scaled.isFinite, scaled != scaled.rounded() else { return value }
        let magnitude = (scaled.fifteenFigures + 0.5).rounded(.down) / power
        return value < 0 ? -magnitude : magnitude
    }

    private func dates(_ node: FormulaNode, _ call: FormulaNode.Call, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        var parts: [[Int?]] = Array(repeating: [], count: frames.count)
        for argument in call.arguments {
            let entries = try entries(argument, frames)
            for index in frames.indices {
                parts[index].append(try oneNumber(entries[index], argument).map { Int(max(-1e7, min(1e7, $0.rounded(.towardZero)))) })
            }
        }
        return parts.map { part in
            guard let year = part[0], let month = part[1], let day = part[2] else { return [] }
            return Self.written(FormulaDay(year: year, month: month, day: day))
        }
    }

    /// The one day an argument comes to, or words that write one; nil for blank.
    private func dayOf(_ values: [FormulaValue], _ argument: FormulaNode) throws(FormulaHalt) -> FormulaDay? {
        guard let value = try one(values, argument) else {
            if try isShapely(argument) { throw try which([], argument, wanting: .day) }
            return nil
        }
        if let day = value.asDay { return day }
        if case .shape = value { throw try which([Entry(value, shape: value.shapeID)], argument, wanting: .day) }
        throw halt(.value, "\(value.quoted()) isn’t a date", "\(value.quoted()) isn’t a date.", at: argument.range)
    }

    /// A function a plugin added: it takes what each argument comes to, and gives a value.
    private func applying(_ apply: @Sendable ([[FormulaValue]]) throws(FormulaProblem) -> FormulaValue, _ node: FormulaNode, _ call: FormulaNode.Call,
                          _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]] {
        var each: [[[FormulaValue]]] = []
        for argument in call.arguments {
            var perFrame: [[FormulaValue]] = []
            let entries = try entries(argument, frames)
            for list in entries {
                let shapes = list.filter { $0.value.isShape }
                if !shapes.isEmpty { throw try which(shapes, argument) }
                perFrame.append(list.map(\.value))
            }
            each.append(perFrame)
        }
        var result: [[FormulaValue]] = []
        for index in frames.indices {
            do {
                let value = try apply(each.map { $0[index] })
                result.append(Self.flatten(value))
            } catch {
                throw .problem(error.placed(at: error.range ?? node.range))
            }
        }
        return result
    }
}
