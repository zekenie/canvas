import Canvas
import Foundation

// A kept formula says what its names meant when it was written, and a name that is renamed after leaves it saying what it said:
// a title in braces and a row bound to an arrow follow by what they name, and a value's key is written anew here.

/// What was renamed.
public enum FormulaRename: Sendable {
    /// A value's key, or a row's name where no arrow binds it: each name of the text that is it, as written or by its letters and
    /// digits, is written `to`, in quotes where it can't be said bare.
    case name(from: String, to: String)
    /// A value of one shape's own: each name that is read off that shape by its title alone in braces (`{"Budget"}.cost`), and,
    /// where the formula is the shape's own (`isIts`), off the shape it is for, bare or after `me`. One read off whatever a list
    /// holds (`inside.cost`) goes on reading the others.
    case value(of: ShapeID, from: String, to: String, isIts: Bool)
    /// The queries in braces written anew, as the engine that reads them says they are now (a title in one renamed), and the names
    /// that stand for their titles kept under the titles as written now (`keys`: the old key and the new).
    case queries(@Sendable (String) -> String, keys: [String: String])
}

extension FormulaText {
    /// The formula after something it names was renamed; as it was where it doesn't read or names nothing renamed. Pure.
    public func renamed(_ rename: FormulaRename) -> FormulaText {
        guard let tree = try? FormulaTree(reading: text) else { return self }
        var changes: [(range: Range<Int>, text: String)] = []
        var names = self.names
        switch rename {
        case .name(let from, let to):
            let wanted = FormulaWords.plain(from)
            for use in tree.names where use.name == from || (!wanted.isEmpty && FormulaWords.plain(use.name) == wanted) {
                // A name bound to an arrow is that row whatever it is called.
                guard self.names[use.name] == nil, let written = use.place.writing(to) else { continue }
                changes.append((use.range, written.text))
            }
        case .value(let shape, let from, let to, let isIts):
            let wanted = FormulaWords.plain(from), steps = tree.root.firstSteps(off: { root in
                switch root {
                case .name(let name): isIts && FormulaWords.plain(name) == FormulaWord.me.rawValue
                case .query(let query): names.contains { $0.value == shape && FormulaPrinter.titled($0.key) == query.trimmingCharacters(in: .whitespaces) }
                default: false
                }
            })
            for use in tree.names where use.name == from || (!wanted.isEmpty && FormulaWords.plain(use.name) == wanted) {
                guard isIts && use.place == .shape || steps.contains(use.range), self.names[use.name] == nil, let written = use.place.writing(to) else { continue }
                changes.append((use.range, written.text))
            }
        case .queries(let rewrite, let keys):
            for use in tree.queries {
                let written = rewrite(use.text)
                if written != use.text { changes.append((use.range, "{" + written + "}")) }
            }
            names = Dictionary(self.names.map { (keys[$0.key] ?? $0.key, $0.value) }, uniquingKeysWith: { first, _ in first })
        }
        return FormulaText(text(with: changes), names: names, order: order)
    }

    /// The text with some parts of it written another way.
    func text(with changes: [(range: Range<Int>, text: String)]) -> String {
        var characters = Array(text)
        for change in changes.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
            characters.replaceSubrange(change.range, with: Array(change.text))
        }
        return String(characters)
    }
}

extension FormulaNode {
    /// Where the names that follow a dot straight after some root stand (`{"Budget"}.cost`), wherever in the formula that is.
    fileprivate func firstSteps(off isRoot: (Content) -> Bool) -> Set<Range<Int>> {
        var found = Set<Range<Int>>(), left = [self]
        while let node = left.popLast() {
            if case .path(let root, let steps) = node.content, case .name? = steps.first?.kind, let step = steps.first, isRoot(root.content) { found.insert(step.range) }
            left.append(contentsOf: node.content.parts)
        }
        return found
    }
}

extension FormulaTree {
    /// What the last thing it reads is called, which is what a value made of it most likely is too: `points` of `sum(inside.points)`.
    /// Nil where that is a word of the language, and where it reads nothing with a name.
    public var lastNameRead: String? {
        guard let last = references.last else { return nil }
        let name: String? = switch last.node.content {
        case .name(let name): name
        case .path(let root, let steps):
            steps.compactMap { step in if case .name(let name) = step.kind { name } else { nil } }.last ?? { if case .name(let name) = root.content { name } else { nil } }()
        default: nil
        }
        return name.flatMap { FormulaText.isWord($0) ? nil : $0 }
    }
}

extension FormulaText {
    /// Whether a name is a word formulas use already, however it is written: no value can be called one, since nothing could read it.
    public static func isWord(_ name: String) -> Bool { words.contains(FormulaWords.plain(name)) }

    private static let words = Set(FormulaWord.allCases.filter { $0 != .color }.map(\.rawValue)).union(FormulaWords.joiners).union(["yes", "no", "true", "false", "blank"])
}

/// A formula with some of its names written another way, and where each part of it stood before.
struct FormulaRewriting: Sendable {
    /// A name, where the text it was written from has it, and as it is written now.
    struct Change: Sendable {
        let range: Range<Int>
        let text: String
    }

    let formula: FormulaText
    /// In the order they stand.
    let changes: [Change]

    /// Where a part of the formula stands in the text it was written from.
    func back(_ range: Range<Int>) -> Range<Int> { Self.place(of: range, by: places.map { ($0.now, $0.before) }) }

    /// Where a part of the text it was written from stands in the formula.
    func forth(_ range: Range<Int>) -> Range<Int> { Self.place(of: range, by: places.map { ($0.before, $0.now) }) }

    /// Where each change stood in the text, and stands in the formula.
    private var places: [(before: Range<Int>, now: Range<Int>)] {
        var moved = 0
        return changes.map { change in
            let start = change.range.lowerBound + moved, now = start..<start + change.text.count
            moved = now.upperBound - change.range.upperBound
            return (change.range, now)
        }
    }

    /// A part of one text in the other: what is inside a change is all of it.
    private static func place(of range: Range<Int>, by places: [(from: Range<Int>, to: Range<Int>)]) -> Range<Int> {
        func place(_ position: Int, isEnd: Bool) -> Int {
            guard let last = places.last(where: { $0.from.lowerBound < position }) else { return position }
            if position < last.from.upperBound { return isEnd ? last.to.upperBound : last.to.lowerBound }
            return position + last.to.upperBound - last.from.upperBound
        }
        return place(range.lowerBound, isEnd: false)..<place(range.upperBound, isEnd: true)
    }
}

extension FormulaNameUse.Place {
    /// What says a name where this one stands, and the name it is then read as, and where: bare where it can be said so, else in
    /// quotes, which a name has after a dot. Nil where it can't be said there.
    func writing(_ name: String) -> (text: String, name: String, place: Self)? {
        if let bare = FormulaSpelling.bare(name) { return (bare, bare, self) }
        return switch self {
        case .shape: ("me." + FormulaPrinter.quoted(name), name, .step)
        case .step: (FormulaPrinter.quoted(name), name, .step)
        case .item: nil
        }
    }
}
