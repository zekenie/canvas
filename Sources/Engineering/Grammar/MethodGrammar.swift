import Canvas
import Foundation

// A class's methods, a line each: `name(argument, argument: Type) → what it gives back`, each part after the name left out as it
// may be. People write methods the way their language does, so the reader takes the words as they come: the name is everything
// before the brackets (`self.find`, `async run`, `valid?`, `Refunds::Create.call`), what it takes is split at the commas between
// the brackets, a type after a colon, and what it gives back follows `→` (`->` typed), a colon after the brackets (TypeScript,
// Kotlin, PHP) or `returns` (gRPC). Pure, shared by typing, a pasted block and `canvas draw`'s `methods:`. Printing what was read
// loses no word.

/// The method grammar's reader and printer: a class's method as a line.
public enum MethodGrammar {
    /// What a method gives back follows.
    public static let arrow = ColumnGrammar.arrow
    static let typedArrow = ColumnGrammar.typedArrow
    /// What gRPC writes in the arrow's place: `rpc Create(NewRefund) returns (Refund)`.
    static let returnsWord = "returns"

    /// What each run of a method's line is.
    public enum WordRole: Hashable, Sendable {
        /// Its name, with the words before it.
        case name
        /// A bracket, a comma, the colon before a type: the line's own marks.
        case mark
        /// An argument's name.
        case argument
        /// An argument's type.
        case argumentType
        /// Words between the brackets and the arrow, kept as written.
        case unread
        /// What the return follows: the arrow, or what was typed for it.
        case arrow
        /// What it gives back.
        case returns
    }

    /// A run of a line and what it is (UTF-16).
    public struct Word: Hashable, Sendable {
        public var role: WordRole
        public var range: NSRange
        public var text: String
    }

    /// A line read: the method it says (nil for a line with nothing on it), and each run's role and place, in order.
    public struct Scan: Sendable {
        public var method: ClassMethod?
        public var words: [Word]
    }

    /// The method a line says, its id `id`; nil for a line with nothing on it.
    public static func read(_ line: String, id: PartID = PartID()) -> ClassMethod? { scan(line, id: id).method }

    /// The methods of a block, one a line, blank lines left out, each a new id, marked as their signs say.
    public static func read(lines text: String) -> [ClassMethod] {
        DiffLines.rows(of: text, names: { $0.map(\.name) }) { read($0) }
    }

    /// Reads a line as `read` does, saying too what each run is and where.
    public static func scan(_ line: String, id: PartID = PartID()) -> Scan {
        let text = Characters(line)
        guard let whole = text.trimmed(0..<text.count) else { return Scan(method: nil, words: []) }
        var words: [Word] = []
        func note(_ role: WordRole, _ range: Range<Int>) {
            words.append(Word(role: role, range: NSRange(location: range.lowerBound, length: range.count), text: text.string(range)))
        }
        var method = ClassMethod(id: id, name: "")
        let firstArrow = text.arrow(in: whole)
        let open = opening(of: text, in: whole.lowerBound..<(firstArrow?.lowerBound ?? whole.upperBound))
        var rest = whole
        if let open {
            if let name = text.trimmed(whole.lowerBound..<open) {
                method.name = text.string(name)
                note(.name, name)
            }
            // A bracket never closed runs to the arrow, or the line's end: what it takes, typed so far.
            let close = text.closing(of: open, in: whole)
            let end = close ?? firstArrow?.lowerBound ?? whole.upperBound
            note(.mark, open..<(open + 1))
            method.arguments = arguments(of: text, in: (open + 1)..<max(open + 1, end), note: note)
            if let close { note(.mark, close..<(close + 1)) }
            rest = min(close.map { $0 + 1 } ?? end, whole.upperBound)..<whole.upperBound
        }
        let split = returns(of: text, in: rest, afterBrackets: open != nil)
        if let before = text.trimmed(split.before) {
            let kept = split.returns == nil && open != nil ? text.closed(before) : before
            if open == nil {
                method.name = text.string(before)
                note(.name, before)
            } else if !kept.isEmpty {
                method.unread = text.string(kept)
                note(.unread, kept)
            }
        }
        if let arrow = split.arrow { note(.arrow, arrow) }
        if let given = split.returns {
            method.returns = TypeRef(text.string(given))
            note(.returns, given)
        }
        return Scan(method: method, words: words)
    }

    /// Where what it takes opens: the first bracket outside any other, but for one that comes before the name where another follows, a
    /// decorator's (`@Post(':id') create(dto)`) or the receiver of a Go method (`func (s *Service) Create(ctx)`).
    private static func opening(of text: Characters, in line: Range<Int>) -> Int? {
        let opens = text.opens(in: line)
        var from = line.lowerBound
        for open in opens.dropLast() {
            let before = text.trimmed(from..<open).map(text.string) ?? ""
            let isBeforeTheName = before.split(separator: " ").last?.hasPrefix("@") == true || from == line.lowerBound && before == goFunction
            guard isBeforeTheName, let close = text.closing(of: open, in: line) else { return open }
            from = close + 1
        }
        return opens.last ?? text.first("(", in: line)
    }
    private static let goFunction = "func"

    /// What's between the brackets, split at the commas outside any bracket or quote inside them: each argument's name, and its
    /// type after the first colon that's one (`dto: NewRefund`; never `::`, nor a colon with nothing on one side of it, Ruby's
    /// `order:` and `:order`).
    private static func arguments(of text: Characters, in inside: Range<Int>, note: (WordRole, Range<Int>) -> Void) -> [MethodArgument] {
        var found: [MethodArgument] = []
        for (piece, comma) in text.pieces(of: inside) {
            if let whole = text.trimmed(piece) {
                if let colon = text.colon(in: whole), let name = text.trimmed(whole.lowerBound..<colon), let type = text.trimmed((colon + 1)..<whole.upperBound) {
                    note(.argument, name)
                    note(.mark, colon..<(colon + 1))
                    note(.argumentType, type)
                    found.append(MethodArgument(text.string(name), type: TypeRef(text.string(type))))
                } else {
                    note(.argument, whole)
                    found.append(MethodArgument(text.string(whole)))
                }
            }
            if let comma { note(.mark, comma..<(comma + 1)) }
        }
        return found
    }

    /// Where what a method gives back is in what follows its brackets (all of a line that has none): the words before what it
    /// follows, that mark, and the return, its closing punctuation left out (`{`, `;`, `:`, which a declaration ends with). An arrow
    /// with nothing after it says nothing yet.
    private static func returns(of text: Characters, in rest: Range<Int>, afterBrackets: Bool) -> (before: Range<Int>, arrow: Range<Int>?, returns: Range<Int>?) {
        func given(_ range: Range<Int>) -> Range<Int>? {
            guard let whole = text.trimmed(range) else { return nil }
            let closed = text.closed(whole)
            return closed.isEmpty ? nil : closed
        }
        if let arrow = text.arrow(in: rest) { return (rest.lowerBound..<arrow.lowerBound, arrow, given(arrow.upperBound..<rest.upperBound)) }
        if afterBrackets {
            guard let whole = text.trimmed(rest) else { return (rest.lowerBound..<rest.lowerBound, nil, nil) }
            if text[whole.lowerBound] == ":", whole.count == 1 || text[whole.lowerBound + 1] != ":" {
                return (rest.lowerBound..<rest.lowerBound, whole.lowerBound..<(whole.lowerBound + 1), given((whole.lowerBound + 1)..<whole.upperBound))
            }
            if let word = text.firstWord(of: whole), text.string(word) == returnsWord, let type = given(word.upperBound..<whole.upperBound) {
                // Its one name in brackets is the name.
                let bare = text[type.lowerBound] == "(" && text.closing(of: type.lowerBound, in: type) == type.upperBound - 1
                    ? text.trimmed((type.lowerBound + 1)..<(type.upperBound - 1)) : nil
                return (rest.lowerBound..<rest.lowerBound, word, bare.map { text.pieces(of: $0).count == 1 ? $0 : type } ?? type)
            }
            return (rest, nil, nil)
        }
        // With no brackets, `total: Money`: a colon a space follows.
        if let colon = text.colon(in: rest), colon + 1 < rest.upperBound, text[colon + 1].isWhitespace, let type = given((colon + 1)..<rest.upperBound),
           text.trimmed(rest.lowerBound..<colon) != nil {
            return (rest.lowerBound..<colon, colon..<(colon + 1), type)
        }
        return (rest, nil, nil)
    }

    // MARK: Printed

    /// A method printed as its line reads: `name(argument: Type) unread → returns`, what it has.
    public static func print(_ method: ClassMethod) -> String {
        var line = method.name + arguments(method)
        func add(_ words: String) { line += line.isEmpty ? words : " " + words }
        if !method.unread.isEmpty { add(method.unread) }
        if let given = method.returns, !given.words.isEmpty { add("\(arrow) \(given.words)") }
        return line
    }

    /// What it takes, in its brackets: `(order, amount: Int)`; nothing where it has none.
    public static func arguments(_ method: ClassMethod) -> String {
        method.arguments.map { "(\($0.map(print).joined(separator: ", ")))" } ?? ""
    }

    /// An argument: `amount: Int`, or its name alone.
    public static func print(_ argument: MethodArgument) -> String {
        guard let type = argument.type, !type.words.isEmpty else { return argument.name }
        return "\(argument.name): \(type.words)"
    }

    /// A method as its line would read it back, its id, its summary and its mark kept: what one written by anything but a line (an agent's JSON)
    /// is kept as, so its first edit by hand changes nothing it didn't mean to.
    public static func normalized(_ method: ClassMethod) -> ClassMethod {
        var method = method
        // Words nothing reads come after brackets: without any they would be read as its name.
        if method.arguments == nil, !method.unread.isEmpty { method.arguments = [] }
        guard var read = read(print(method), id: method.id) else { return method }
        (read.summary, read.diff, read.was) = (method.summary, method.diff, method.was)
        // What its types name stays theirs while their words do.
        if let given = method.returns, read.returns?.words == given.words { read.returns = given }
        if let held = method.arguments, let now = read.arguments, held.count == now.count {
            read.arguments = zip(held, now).map { $0.name == $1.name && $0.type?.words == $1.type?.words ? $0 : $1 }
        }
        return read
    }

    /// Methods a statement wrote joined onto those a class holds, by id, else by name: one it names takes what it says, keeping its id; a
    /// new one goes after the one written before it, else before the first held one written after it, else last. One the statement
    /// leaves out stays where it is.
    public static func merge(_ written: [ClassMethod], onto held: [ClassMethod]) -> [ClassMethod] {
        var methods = held, after: PartID?
        let matches = matches(of: written.map { ($0.id, $0.name) }, in: held)
        for (index, method) in written.enumerated() {
            if let id = matches[index], let at = methods.firstIndex(where: { $0.id == id }) {
                var now = keeping(methods[at], in: method)
                now.id = id
                methods[at] = now
                after = id
                continue
            }
            let at: Int
            if let after, let place = methods.firstIndex(where: { $0.id == after }) {
                at = place + 1
            } else if let later = matches[(index + 1)...].lazy.compactMap({ $0 }).first, let place = methods.firstIndex(where: { $0.id == later }) {
                at = place
            } else {
                at = methods.count
            }
            methods.insert(method, at: at)
            after = method.id
        }
        return methods
    }

    /// The method of `held` each one written is: the one with its id, else the first with its name that no other is, so two of a name
    /// (overloads) are told apart by their order.
    static func matches(of written: [(id: PartID?, name: String?)], in held: [ClassMethod]) -> [PartID?] {
        let ids = Set(held.map(\.id))
        var found = written.map { $0.id.flatMap { ids.contains($0) ? $0 : nil } }
        var taken = Set(found.compactMap { $0 })
        for index in written.indices where found[index] == nil {
            guard let match = held.first(where: { $0.name == written[index].name && !taken.contains($0.id) }) else { continue }
            taken.insert(match.id)
            found[index] = match.id
        }
        return found
    }

    /// `now` with the type notes its words named in `held` kept where the words are as they were.
    private static func keeping(_ held: ClassMethod, in now: ClassMethod) -> ClassMethod {
        var now = now
        if let given = held.returns, now.returns?.words == given.words, now.returns?.shape == nil { now.returns = given }
        now.arguments = now.arguments.map { arguments in
            arguments.map { argument in
                guard argument.type?.shape == nil, let was = held.arguments?.first(where: { $0.name == argument.name }), was.type?.words == argument.type?.words else { return argument }
                return was
            }
        }
        return now
    }
}

/// What a type is called inside the words that write it: `Refund` in `Refund[]`, `Promise<Refund | null>`, `List[Refund]`, `*Refund`
/// and `[]Refund`. The words say how many and how they come; the name is what a type note is called, so a method that gives back
/// `Refund[]` names the note Refund. Worked out from the words alone, so a note renamed is found, and written, where its old name
/// was.
public enum TypeWords {
    /// Where the name is in `words` (UTF-16): all of them, where nothing wraps it. An empty range for no words.
    public static func name(in words: String) -> NSRange {
        let text = Characters(words)
        guard var range = text.trimmed(0..<text.count) else { return NSRange(location: 0, length: 0) }
        while let inner = unwrapped(range, of: text), !inner.isEmpty, inner != range { range = inner }
        return NSRange(location: range.lowerBound, length: range.count)
    }

    /// The name `words` write, without what wraps it.
    public static func name(of words: String) -> String { (words as NSString).substring(with: name(in: words)) }

    /// `words` with the name in them written `name`.
    public static func renaming(_ words: String, to name: String) -> String {
        (words as NSString).replacingCharacters(in: self.name(in: words), with: name)
    }

    /// What's left of a run with one wrapping taken off; nil where there is none.
    private static func unwrapped(_ range: Range<Int>, of text: Characters) -> Range<Int>? {
        let first = text[range.lowerBound], last = text[range.upperBound - 1]
        func inside(_ from: Int, _ to: Int) -> Range<Int>? { from < to ? text.trimmed(from..<to) : nil }
        // One of several, the others saying there may be none: `Refund | null`.
        let parts = text.pieces(of: range, at: "|").compactMap { text.trimmed($0.piece) }
        if parts.count > 1 {
            let named = parts.filter { !nothing.contains(text.string($0).lowercased()) }
            return named.count == 1 ? named[0] : nil
        }
        // Many: `Refund[]`, `[]Refund`, Swift's `[Refund]`.
        if last == "]", range.count > 2, text[range.upperBound - 2] == "[" { return inside(range.lowerBound, range.upperBound - 2) }
        if first == "[", range.count > 2, text[range.lowerBound + 1] == "]" { return inside(range.lowerBound + 2, range.upperBound) }
        if first == "[", last == "]", text.closing(of: range.lowerBound, in: range) == range.upperBound - 1 {
            return inside(range.lowerBound + 1, range.upperBound - 1).flatMap { text.pieces(of: $0).count == 1 ? $0 : nil }
        }
        // Maybe none, or a pointer to one: `Refund?`, `*Refund`.
        if marks.contains(last) { return inside(range.lowerBound, range.upperBound - 1) }
        if marks.contains(first) { return inside(range.lowerBound + 1, range.upperBound) }
        // In a wrapper of its own, holding it alone: `Promise<Refund>`, `List[Refund]`; never after a space, which a name may have
        // (`Result [v2]`).
        for (open, close) in [("<", ">"), ("[", "]")] as [(Character, Character)] where last == close {
            guard let at = text.first(open, in: range), at > range.lowerBound, !text[at - 1].isWhitespace, text.closing(of: at, in: range) == range.upperBound - 1,
                  let held = inside(at + 1, range.upperBound - 1), text.pieces(of: held).count == 1 else { continue }
            return held
        }
        return nil
    }

    /// The run of `words` the caret at `caret` is in, between the marks that wrap a name: all of them where there are none (`Refund
    /// Re`), `Ref` in `Promise<Ref`. What's being typed, so what fits there takes its place.
    public static func run(at caret: Int, in words: String) -> NSRange {
        let text = Characters(words), caret = min(max(0, caret), text.count)
        func isMark(_ at: Int) -> Bool { "<>()[]{}|,*&?!:".contains(text[at]) }
        var from = caret, to = caret
        while from > 0, !isMark(from - 1) { from -= 1 }
        while to < text.count, !isMark(to) { to += 1 }
        while from < caret, text[from].isWhitespace { from += 1 }
        while to > caret, text[to - 1].isWhitespace { to -= 1 }
        return NSRange(location: from, length: to - from)
    }

    /// Whether `name` looks like a type of the person's own, one a note would be made for: a name with a capital first, or several
    /// words, and none a language comes with (`Integer`, `Promise`).
    public static func looksLikeTheirs(_ name: String) -> Bool {
        guard let first = name.first, first.isUppercase, name.count > 1, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == " " }) else { return false }
        return !languages.contains(name)
    }

    /// The types languages come with, in the capitals they write them: none of the person's own.
    private static let languages: Set<String> = [
        "String", "Integer", "Int", "Int32", "Int64", "Long", "Short", "Byte", "Float", "Double", "Decimal", "BigDecimal", "Number", "Bool", "Boolean", "Symbol", "Char",
        "Date", "Time", "DateTime", "Duration", "Array", "List", "Set", "Map", "Hash", "Dictionary", "Dict", "Tuple", "Object", "Any", "Void", "Unit", "Nil", "None", "Never",
        "Promise", "Future", "Observable", "Optional", "Result", "Iterator", "Generator", "Function", "Proc", "Error", "Exception", "Buffer", "Data", "URL", "UUID",
    ]

    /// What stands for none in a choice of types.
    private static let nothing: Set<String> = ["null", "undefined", "nil", "none", "void"]
    /// What a name wears to say it may be none, or is pointed to.
    private static let marks: Set<Character> = ["?", "!", "*", "&"]
}

/// A line's characters by their places in UTF-16, which every range here is in: what the method grammar and a type's words are read by.
struct Characters {
    private let units: [Character?]
    private let text: NSString

    init(_ line: String) {
        text = line as NSString
        // A character wider than one unit is at its first, its others empty, so a place is a place in the text.
        var units: [Character?] = []
        units.reserveCapacity(text.length)
        for character in line {
            units.append(character)
            for _ in 1..<max(1, character.utf16.count) { units.append(nil) }
        }
        self.units = units
    }

    var count: Int { units.count }
    subscript(_ at: Int) -> Character { units[at] ?? "\u{FFFC}" }

    func string(_ range: Range<Int>) -> String { text.substring(with: NSRange(location: range.lowerBound, length: range.count)) }

    /// A run without the whitespace round it; nil for one with nothing else.
    func trimmed(_ range: Range<Int>) -> Range<Int>? {
        var from = range.lowerBound, to = range.upperBound
        while from < to, self[from].isWhitespace { from += 1 }
        while to > from, self[to - 1].isWhitespace { to -= 1 }
        return from < to ? from..<to : nil
    }

    func first(_ character: Character, in range: Range<Int>) -> Int? { range.first { self[$0] == character } }

    /// Where each round bracket outside any other bracket and quote of a run opens, in order.
    func opens(in range: Range<Int>) -> [Int] {
        var opens: [Int] = []
        walk(range) { at, depth in
            if depth == 0, self[at] == "(" { opens.append(at) }
            return true
        }
        return opens
    }

    /// The first word of a run: up to its first space or bracket.
    func firstWord(of range: Range<Int>) -> Range<Int>? {
        guard let start = trimmed(range)?.lowerBound else { return nil }
        let end = (start..<range.upperBound).first { self[$0].isWhitespace || self[$0] == "(" } ?? range.upperBound
        return start < end ? start..<end : nil
    }

    /// The first arrow of a run outside every bracket and quote opened in it: `→`, or `->` typed.
    func arrow(in range: Range<Int>) -> Range<Int>? {
        var found: Range<Int>?
        let left = walk(range) { at, depth in
            guard depth == 0 else { return true }
            if self[at] == "→" { found = at..<(at + 1) }
            if self[at] == "-", at + 1 < range.upperBound, self[at + 1] == ">" { found = at..<(at + 2) }
            return found == nil
        }
        // Inside a bracket never closed, the arrow ends it: what's being typed.
        return found ?? left.first.flatMap { arrow(in: ($0 + 1)..<range.upperBound) }
    }

    /// The first colon of a run that says a type: outside brackets and quotes, not one of `::`, with something on both sides, and before
    /// any default (`status = :pending`, whose colon is the default's own).
    func colon(in range: Range<Int>) -> Int? {
        var found: Int?
        walk(range) { at, depth in
            guard depth == 0 else { return true }
            if self[at] == "=" {
                let before = at > range.lowerBound ? self[at - 1] : " ", after = at + 1 < range.upperBound ? self[at + 1] : " "
                return "=<>!".contains(before) || "=>".contains(after)
            }
            guard self[at] == ":" else { return true }
            if at > range.lowerBound, self[at - 1] == ":" { return true }
            if at + 1 < range.upperBound, self[at + 1] == ":" { return true }
            guard trimmed(range.lowerBound..<at) != nil, trimmed((at + 1)..<range.upperBound) != nil else { return true }
            found = at
            return false
        }
        return found
    }

    /// A run in pieces, split at `separator` outside brackets and quotes: each piece, and where the separator after it is.
    func pieces(of range: Range<Int>, at separator: Character = ",") -> [(piece: Range<Int>, separator: Int?)] {
        var pieces: [(piece: Range<Int>, separator: Int?)] = [], from = range.lowerBound
        walk(range) { at, depth in
            if depth == 0, self[at] == separator {
                pieces.append((from..<at, at))
                from = at + 1
            }
            return true
        }
        pieces.append((from..<range.upperBound, nil))
        return pieces
    }

    /// Where the bracket opened at `open` closes; nil where it never does.
    func closing(of open: Int, in range: Range<Int>) -> Int? {
        var found: Int?
        walk(open..<range.upperBound) { at, depth in
            if depth == 0, at > open { found = at; return false }
            return true
        }
        return found
    }

    /// A run without the punctuation a declaration ends with: `Refund {`, `Refund;`, `Refund:`, `(Refund) {}`.
    func closed(_ range: Range<Int>) -> Range<Int> {
        var end = range.upperBound
        while end > range.lowerBound {
            if self[end - 1].isWhitespace || "{;:".contains(self[end - 1]) {
                end -= 1
            } else if end - range.lowerBound > 2, self[end - 1] == "}", self[end - 2] == "{", self[end - 3].isWhitespace {
                end -= 2
            } else {
                break
            }
        }
        return range.lowerBound..<end
    }

    private static let brackets: [Character: Character] = ["(": ")", "[": "]", "{": "}", "<": ">"]

    /// Goes along a run, telling each character outside quotes how deep in brackets it is (a closing one, as deep as what opened it):
    /// false stops. A `<` is a bracket only right after a word (`Map<K, V>`, never `a < b`) and a `>` closes one but in `->` and `=>`;
    /// a bracket that closes ends those left open inside it; and a quote counts only where it's closed, so an apostrophe is a
    /// letter. Where the brackets left open at the end are, in order.
    @discardableResult
    private func walk(_ range: Range<Int>, _ body: (Int, Int) -> Bool) -> [Int] {
        var open: [(at: Int, close: Character)] = [], at = range.lowerBound
        while at < range.upperBound {
            let character = self[at], before = at > 0 ? self[at - 1] : " "
            if character == "\"" || character == "'" || character == "`", at + 1 < range.upperBound,
               let end = ((at + 1)..<range.upperBound).first(where: { self[$0] == character }) {
                at = end + 1
                continue
            }
            if let opened = open.lastIndex(where: { $0.close == character }), character != ">" || before != "-" && before != "=" {
                open.removeSubrange(opened...)
                guard body(at, open.count) else { return open.map(\.at) }
            } else {
                guard body(at, open.count) else { return open.map(\.at) }
                if let close = Self.brackets[character], character != "<" || before.isLetter || before.isNumber || before == "_" { open.append((at, close)) }
            }
            at += 1
        }
        return open.map(\.at)
    }
}
