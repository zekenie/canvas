import Canvas
import Foundation

// What a person types for the thing a connection goes on to, as code says it: whose it is and what of it is called,
// `RefundsService.create(order) → Refund`, `Refunds::Create.call`, `RefundsService#create`, `$refunds->create()`, `Stripe API.POST
// /v1/refunds`; one name alone, `refunds`; or what's called alone, `validate(order)`, `self.validate`, `POST /v1/refunds`. What ⌘L's
// list looks for, and offers to make, is read by it. Pure.

/// Words typed for what a connection goes on to: a name (a class's, a table's, an API's) and the method or endpoint of it they go on to.
public struct CallWords: Hashable, Sendable {
    public enum Member: Hashable, Sendable {
        case method(ClassMethod)
        case endpoint(Endpoint)
    }
    /// Empty where the words say only what's called (`validate(order)`), or that it's the caller's own (`isOwn`).
    public var owner: String
    public var member: Member?
    /// Whether they say it's the caller's own: `self.validate(order)`, `this.validate()`.
    public var isOwn = false
}

public enum CallGrammar {
    /// What `typed` says; nil for nothing typed. A name and what of it are parted by the last dot or `#` among the names (never a dot
    /// between two digits, a version's), or by a `::` before a small letter (a static method's; `Refunds::Create` is one name); what it
    /// takes and gives back is the method's. An HTTP method before a path is an endpoint, with the API's name before it.
    public static func read(_ typed: String) -> CallWords? {
        let line = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty else { return nil }
        if let at = endpoint(in: line), case .endpoint(let endpoint)? = EndpointGrammar.read(String(line[at...])) {
            return CallWords(owner: line[..<at].trimmingCharacters(in: CharacterSet(charactersIn: " .#")), member: .endpoint(endpoint))
        }
        return call(of: dotted(line))
    }

    private static func call(of line: String) -> CallWords {
        // The names end where what's taken or given back starts.
        let end = ["(", "->", MethodGrammar.arrow].compactMap { line.range(of: $0)?.lowerBound }.min() ?? line.endIndex
        let names = line[..<end]
        guard let mark = parting(names) else {
            return end == line.endIndex ? CallWords(owner: line) : CallWords(owner: "", member: MethodGrammar.read(line).map(CallWords.Member.method))
        }
        var owner = names[..<mark.lowerBound].trimmingCharacters(in: .whitespaces)
        let member = MethodGrammar.read(String(line[mark.upperBound...])).map(CallWords.Member.method)
        // The caller's own is called by a word for it; what it holds (`this.gateway.refund`), by the name it holds it by.
        if selves.contains(owner) { return CallWords(owner: "", member: member, isOwn: true) }
        if let held = selves.lazy.map({ $0 + "." }).first(where: owner.hasPrefix) { owner.removeFirst(held.count) }
        return CallWords(owner: owner, member: member)
    }

    /// What a method calls the thing it's a method of.
    private static let selves = ["self", "this", "$this", "Self", "static", "cls"]

    /// A line with PHP's and C++'s `->` between two names written as the dot other languages say it with (`refunds->create(order)`), over
    /// its names alone. One with a space round it, or before a capital with no bracket after it, says what's given back (`create->Refund`).
    private static func dotted(_ line: String) -> String {
        let open = line.firstIndex(of: "(") ?? line.endIndex
        func isName(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" }
        var rest = line[..<open], read = ""
        while let mark = rest.range(of: "->") {
            let after = rest[mark.upperBound...], name = after.prefix(while: isName)
            let isCall = rest[..<mark.lowerBound].last.map(isName) == true
                && name.first.map { $0.isLowercase || $0 == "_" || name.endIndex == open && open < line.endIndex } == true
            read += rest[..<mark.lowerBound] + (isCall ? "." : "->")
            rest = after
        }
        return read + rest + line[open...]
    }

    /// Where a name ends and what's called of it starts: the mark between them.
    private static func parting(_ names: Substring) -> Range<String.Index>? {
        var index = names.endIndex
        while index > names.startIndex {
            index = names.index(before: index)
            guard index > names.startIndex else { return nil }
            let character = names[index], after = names.index(after: index), before = names.index(before: index)
            switch character {
            case ".", "#":
                let next = after < names.endIndex ? names[after] : " "
                let betweenDigits = character == "." && names[before].isNumber && next.isNumber
                if !betweenDigits, names[before] != ".", next != "." { return index..<after }
            case ":" where names[before] == ":" && before > names.startIndex:
                if after < names.endIndex, names[after].isLowercase || names[after] == "_" { return before..<after }
            default: break
            }
        }
        return nil
    }

    /// Where an endpoint starts in a line: an HTTP method, a space and a path.
    private static func endpoint(in line: String) -> String.Index? {
        var start = line.startIndex
        while let at = line[start...].firstIndex(where: \.isLetter) {
            let end = line[at...].firstIndex { !$0.isLetter } ?? line.endIndex
            if EndpointGrammar.method(String(line[at..<end])) != nil, line[end...].hasPrefix(" /") { return at }
            start = end
        }
        return nil
    }
}
