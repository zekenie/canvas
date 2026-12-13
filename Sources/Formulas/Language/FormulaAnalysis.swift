// What a tree says of itself, found in one walk: the names and the queries it holds, the parts that read shapes, and the parts that
// read the same for every shape. A part works on the shape the formula is for, or on an item (inside a test, a `.( )`, or what a
// sort goes by), where a bare name is the item's.

struct FormulaAnalysis {
    private(set) var names: [FormulaNameUse] = []
    private(set) var queries: [FormulaQueryUse] = []
    private(set) var references: [FormulaReference] = []
    private(set) var closed: [FormulaNode] = []
    private(set) var shared: [Range<Int>: FormulaSharedPart] = [:]

    /// What a part is for: the shape itself, or an item.
    private enum Scope {
        case shape, item
    }

    private struct Reading {
        /// It reads the shape the formula is for.
        var readsShape = false
        /// It reads the item it works on.
        var readsItem = false
        /// It finds shapes by a query.
        var readsShapes = false
        /// The largest closed parts inside it, or itself where it is one.
        var parts: [FormulaNode] = []

        mutating func include(_ other: Reading) {
            readsShape = readsShape || other.readsShape
            readsItem = readsItem || other.readsItem
            readsShapes = readsShapes || other.readsShapes
            parts += other.parts
        }
    }

    init(_ root: FormulaNode) {
        let reading = visit(root, .shape)
        closed = reading.parts
        collectReferences(root, argumentOf: nil)
    }

    private mutating func visit(_ node: FormulaNode, _ scope: Scope) -> Reading {
        var reading = Reading()
        switch node.content {
        case .constant:
            break
        case .name(let name):
            names.append(FormulaNameUse(name: name, range: node.range, place: scope == .shape ? .shape : .item))
            let plain = FormulaWords.plain(name)
            reading.readsShape = plain == FormulaWord.me.rawValue || (scope == .shape && plain != FormulaWord.today.rawValue)
            reading.readsItem = scope == .item && plain != FormulaWord.me.rawValue && plain != FormulaWord.today.rawValue
        case .query(let text):
            queries.append(FormulaQueryUse(text: text, range: node.range))
            reading.readsShapes = true
            reading.readsShape = Self.asksForScope(text)
        case .path(let root, let steps):
            reading.include(visit(root, scope))
            for step in steps {
                switch step.kind {
                case .name(let name):
                    names.append(FormulaNameUse(name: name, range: step.range, place: .step))
                case .each(let part), .test(let part):
                    reading.include(visitForEach(part))
                }
            }
        case .not(let part), .minus(let part):
            reading.include(visit(part, scope))
        case .binary(_, let left, let right):
            reading.include(visit(left, scope))
            reading.include(visit(right, scope))
        case .call(let call):
            for (index, argument) in call.arguments.enumerated() {
                // What a sort goes by is worked out for each item.
                reading.include(call.name == "sort" && index == 1 ? visitForEach(argument) : visit(argument, scope))
            }
            // What a test reads is its item's, and asked for each.
            if scope == .shape, let part = FormulaSharedPart(node, call) { shared[node.range] = part }
        }
        if !reading.readsShape, !reading.readsItem, reading.readsShapes { reading.parts = [node] }
        return reading
    }

    /// A part worked out for each of some items, which are its own and not those of what it stands in.
    private mutating func visitForEach(_ part: FormulaNode) -> Reading {
        var reading = visit(part, .item)
        reading.readsItem = false
        return reading
    }

    private mutating func collectReferences(_ node: FormulaNode, argumentOf function: String?) {
        switch node.content {
        case .constant:
            break
        case .name, .query, .path:
            references.append(FormulaReference(node: node, argumentOf: function))
        case .not(let part), .minus(let part):
            collectReferences(part, argumentOf: nil)
        case .binary(_, let left, let right):
            collectReferences(left, argumentOf: nil)
            collectReferences(right, argumentOf: nil)
        case .call(let call):
            for (index, argument) in call.arguments.enumerated() where !(call.name == "sort" && index == 1) {
                collectReferences(argument, argumentOf: call.name)
            }
        }
    }

    /// Whether a query says `:scope` outside its quotes.
    static func asksForScope(_ query: String) -> Bool {
        let characters = Array(query), word = Array(":scope")
        var quote: Character?
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if let open = quote {
                if character == "\\" { index += 1 } else if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if characters[index...].starts(with: word) {
                let after = index + word.count < characters.count ? characters[index + word.count] : nil
                if let after, after.isLetter || after.isNumber || after == "-" || after == "_" {
                    index += word.count
                    continue
                }
                return true
            }
            index += 1
        }
        return false
    }
}

extension FormulaSharedPart {
    /// The functions that make one value of a list, whichever arrow led to each thing in it.
    private static let makers: Set<String> = ["sum", "avg", "min", "max", "count", "any", "all"]

    /// Nil for a part that says anything else than a name of the formula's shape and steps from there that read nothing of the
    /// formula's shape, nor find shapes by a query.
    fileprivate init?(_ node: FormulaNode, _ call: FormulaNode.Call) {
        guard Self.makers.contains(call.name), call.arguments.count == 1, case .path(let root, let steps) = call.arguments[0].content,
              case .name(let name) = root.content, FormulaWord(rawValue: FormulaWords.plain(name)).map({ $0 != .me && $0 != .today }) ?? true,
              case .name(let first)? = steps.first?.kind, !steps.contains(where: { $0.part.map(Self.readsMore) ?? false }) else { return nil }
        self.root = root
        self.first = first
        let me = FormulaNode(root.range, .name(FormulaWord.me.rawValue)), own = FormulaNode(call.arguments[0].range, .path(me, steps))
        text = FormulaPrinter.text(of: FormulaNode(node.range, .call(FormulaNode.Call(name: call.name, nameRange: call.nameRange, arguments: [own]))))
    }

    private static func readsMore(_ node: FormulaNode) -> Bool {
        switch node.content {
        case .query: true
        case .name(let name): FormulaWords.plain(name) == FormulaWord.me.rawValue
        default: node.content.parts.contains(where: readsMore)
        }
    }
}
