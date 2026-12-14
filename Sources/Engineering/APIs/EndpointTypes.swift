import Canvas
import Foundation
import LineRows
import TextEditing
import Types

// An endpoint's body and responses are typed notes, as everything a row of the kit names a type in is (`RowTypes`): where its card
// writes them, a line each, and the path they're of, whose words say which types are likelier.

extension RowTypes {
    /// The full path of the endpoint a line is of, as it's held (its header's prefix and its own path); "" for a row not held yet.
    static func path(of context: LineContext) -> String {
        guard let row = context.row, let rows = context.editor.document[context.shape]?.typed(as: API.self)?.props.endpoints,
              let index = rows.firstIndex(where: { $0.id == row }), rows[index].endpoint != nil else { return "" }
        return APIGroups.fullPath(of: index, in: rows)
    }

    /// `path`, typed in the line of the row a context is of, as a full path: under the header the row is held under, if it is held.
    static func fullPath(_ path: String, in context: LineContext) -> String {
        guard let row = context.row, let rows = context.editor.document[context.shape]?.typed(as: API.self)?.props.endpoints,
              let index = rows.firstIndex(where: { $0.id == row }), let header = APIGroups.header(of: index, in: rows) else { return path }
        return APIGroups.joined(header.prefix, path)
    }

    /// The words of a path's last segment that isn't a parameter, in the singular (`refunds` is `refund`): a type whose name has
    /// one in it is the likelier of the types offered, and comes first among those a typed word matches alike.
    static func stems(ofPath path: String) -> [String] {
        let segments = path.split(separator: "/").filter { !$0.hasPrefix("{") }
        guard let last = segments.last else { return [] }
        let word = last.lowercased().filter { $0.isLetter }
        return word.count > 3 && word.hasSuffix("s") ? [String(word.dropLast())] : word.isEmpty ? [] : [word]
    }
}

/// A body's type, in an endpoint's card: the type's words in its pill (dashed while they name none); the file's types offered,
/// "New type X" last.
struct TypeNameGrammar: LineGrammar {
    /// On the paper (a line of the API) or on a card's bubble.
    var onPaper = false

    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<TypeRef> {
        // The whole line is the type's name: it may be more than one word.
        let text = line.string as NSString
        var start = 0, end = text.length
        while start < end, CharacterSet.whitespaces.contains(Unicode.Scalar(text.character(at: start)) ?? " ") { start += 1 }
        while end > start, CharacterSet.whitespaces.contains(Unicode.Scalar(text.character(at: end - 1)) ?? " ") { end -= 1 }
        guard end > start else { return LineReading(row: nil) }
        var range = NSRange(location: start, length: end - start)
        var name = text.substring(with: range)
        // A leading arrow, as the card prints it, isn't part of it.
        if name.hasPrefix(EndpointGrammar.arrow) || name.hasPrefix(EndpointGrammar.typedArrow) {
            let words = ColumnGrammar.placedWords(of: line.string)
            guard words.count > 1 else { return LineReading(row: nil, spans: words.map { LineSpan($0.range, .keyword) }) }
            range = NSRange(location: words[1].range.location, length: end - words[1].range.location)
            name = text.substring(with: range)
        }
        let shape = RowTypes.bound(name, at: range, in: line, near: context.shape, context.editor)
        var spans = [LineSpan(range, RowTypes.look(of: shape, context.editor, onPaper: onPaper))]
        if range.location > start { spans.append(LineSpan(NSRange(location: start, length: range.location - start), .keyword)) }
        return LineReading(row: TypeRef(name, shape: shape), spans: spans)
    }

    func print(_ ref: TypeRef, in context: LineContext) -> LineText {
        let name = RowTypes.printed(ref, context.editor)
        let head = onPaper ? "" : "\(EndpointGrammar.arrow) "
        let start = (head as NSString).length
        guard let shape = RowTypes.resolved(ref, types: context.editor.types) else { return LineText(head + name) }
        return LineText(head + name, references: [LineReference(range: NSRange(location: start, length: (name as NSString).length), target: PartAddress(shape))])
    }

    func offers(at caret: Int, in line: LineText, reading: LineReading<TypeRef>, context: LineContext) -> LineOffers? {
        let words = ColumnGrammar.placedWords(of: line.string).filter { $0.text != EndpointGrammar.arrow && $0.text != EndpointGrammar.typedArrow }
        // The name, as far as it's typed: from its first word to the caret, over every word it has.
        guard let first = words.first, caret >= first.range.location else {
            return RowTypes.offers("", range: NSRange(location: caret, length: 0), stems: stems(context), context)
        }
        let end = max(caret, NSMaxRange(words[words.count - 1].range))
        let range = NSRange(location: first.range.location, length: end - first.range.location)
        let typed = (line.string as NSString).substring(with: NSRange(location: first.range.location, length: min(caret, end) - first.range.location))
        return RowTypes.offers(typed, range: range, stems: stems(context), context)
    }

    /// What its endpoint's path speaks of.
    private func stems(_ context: LineContext) -> [String] { RowTypes.stems(ofPath: RowTypes.path(of: context)) }

    func spoken(_ ref: TypeRef, in context: LineContext) -> String { RowTypes.printed(ref, context.editor) }
}

/// A response, in an endpoint's card: `201 → Refund`, `404`, `409 Problem` (the arrow may be left out): its status in code, its
/// type's words in their pill; the file's types offered after the status, "New type X" last.
struct ResponseGrammar: LineGrammar {
    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<EndpointResponse> {
        let words = ColumnGrammar.placedWords(of: line.string)
        guard !words.isEmpty else { return LineReading(row: nil) }
        var response = EndpointResponse(status: "")
        var spans: [LineSpan] = []
        var index = 0
        func isArrow(_ word: String) -> Bool { word == EndpointGrammar.arrow || word == EndpointGrammar.typedArrow }
        // A status, first, unless the arrow is (a type alone, `→ Order`); a lone word is a status.
        // Each head word's span runs on over the space after it, so the gap is the code's, as wide as a character, not the text's.
        func headed(_ at: Int) -> NSRange {
            let end = at + 1 < words.count ? words[at + 1].range.location : NSMaxRange(words[at].range)
            return NSRange(location: words[at].range.location, length: end - words[at].range.location)
        }
        if !isArrow(words[0].text), EndpointGrammar.isStatus(words[0].text) || words.count == 1 {
            response.status = words[0].text
            spans.append(LineSpan(headed(0), .code))
            index = 1
        }
        if index < words.count, isArrow(words[index].text) {
            spans.append(LineSpan(headed(index), .keyword))
            index += 1
        }
        if index < words.count {
            // What's left is the type's name, all of it, whatever words it has.
            let first = words[index], last = words[words.count - 1]
            let range = NSRange(location: first.range.location, length: NSMaxRange(last.range) - first.range.location)
            let name = (line.string as NSString).substring(with: range)
            let shape = RowTypes.bound(name, at: range, in: line, near: context.shape, context.editor)
            response.type = TypeRef(name, shape: shape)
            spans.append(LineSpan(range, RowTypes.look(of: shape, context.editor, onPaper: false)))
        }
        return LineReading(row: response, spans: spans)
    }

    func print(_ response: EndpointResponse, in context: LineContext) -> LineText {
        guard let type = response.type, !type.words.isEmpty else { return LineText(response.status) }
        let name = RowTypes.printed(type, context.editor)
        // The arrow is there with a status or without (`→ Order` is a type alone), so it reads back as it was.
        let head = response.status.isEmpty ? "\(EndpointGrammar.arrow) " : "\(response.status) \(EndpointGrammar.arrow) "
        let start = (head as NSString).length
        let references = RowTypes.resolved(type, types: context.editor.types).map { [LineReference(range: NSRange(location: start, length: (name as NSString).length), target: PartAddress($0))] } ?? []
        return LineText(head + name, references: references)
    }

    func offers(at caret: Int, in line: LineText, reading: LineReading<EndpointResponse>, context: LineContext) -> LineOffers? {
        let words = ColumnGrammar.placedWords(of: line.string)
        func isArrow(_ word: String) -> Bool { word == EndpointGrammar.arrow || word == EndpointGrammar.typedArrow }
        // Where a type goes: past the status (the arrow typed or not), or past the arrow alone.
        var head = 0
        if let first = words.first {
            if isArrow(first.text) {
                head = 1
            } else if EndpointGrammar.isStatus(first.text) {
                head = words.count > 1 && isArrow(words[1].text) ? 2 : 1
            }
        }
        guard head > 0, caret > NSMaxRange(words[head - 1].range) else { return nil }
        let stems = RowTypes.stems(ofPath: RowTypes.path(of: context))
        guard let first = words.dropFirst(head).first, caret >= first.range.location else {
            return RowTypes.offers("", range: NSRange(location: caret, length: 0), stems: stems, context)
        }
        let end = max(caret, NSMaxRange(words[words.count - 1].range))
        let range = NSRange(location: first.range.location, length: end - first.range.location)
        let typed = (line.string as NSString).substring(with: NSRange(location: first.range.location, length: min(caret, end) - first.range.location))
        guard !EndpointGrammar.isStatusPrefix(typed) else { return nil }
        return RowTypes.offers(typed, range: range, stems: stems, context)
    }

    var substitutions: [LineSubstitution] { [LineSubstitution(EndpointGrammar.typedArrow, becomes: EndpointGrammar.arrow)] }

    func spoken(_ response: EndpointResponse, in context: LineContext) -> String {
        [response.status, response.type.map { RowTypes.printed($0, context.editor) } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
