import AppKit
import Canvas
import LineRows
import Palette
import Types

/// One row of a type laid out, world units: a field's name, with its `?`, and at the right its type, the least and most it may be, and
/// what it is where it's left out. A value, another name and a line of words are from the left, as they're written.
@MainActor
struct FieldRow {
    struct Run {
        let line: RowText.Line
        let x: CGFloat
        let room: CGFloat
    }

    /// From the left: a name, or the whole of a row that is no field.
    private(set) var lead: [Run] = []
    /// At the right: a field's type and what follows it.
    private(set) var trail: [Run] = []
    let middle: CGFloat

    /// `place`: how it stands among the rows (`FieldGrammar.places`).
    init(_ field: TypeField, _ place: FieldGrammar.Place, types: TypeIndex?, in rect: CGRect) {
        let start = Self.start(place, in: rect), end = rect.maxX - KitStyle.trailingInset
        middle = rect.midY
        let lead = Self.lead(of: field, place, types: types).map { RowText.line($0.text, $0.role) }
        let trail = Self.trail(of: field, types: types).map { RowText.line($0.text, $0.role) }
        let leadWidth = Self.width(lead), trailWidth = Self.width(trail)
        // The name is whole wherever it can be; its type has what's left, cut at its end, and goes where that is too little to say any.
        let ellipsis = RowText.line("…", .fieldType).width, left = end - start - leadWidth - TypeCardStyle.gap
        let shows = trailWidth > 0 && left >= min(trailWidth, 3 * ellipsis)
        self.lead = Self.placed(lead, from: start, in: end - start, ellipsis: ellipsis)
        if shows {
            let room = min(trailWidth, left)
            self.trail = Self.placed(trail, from: end - room, in: room, ellipsis: ellipsis)
        }
    }

    static func start(_ place: FieldGrammar.Place, in rect: CGRect) -> CGFloat {
        rect.minX + TypeCardStyle.inset + CGFloat(place.depth) * TypeCardStyle.nestedInset
    }

    private static func width(_ lines: [RowText.Line]) -> CGFloat { lines.reduce(0) { $0 + $1.width } }

    private static func placed(_ lines: [RowText.Line], from start: CGFloat, in room: CGFloat, ellipsis: CGFloat) -> [Run] {
        var x = start
        return zip(lines, RowText.rooms(of: lines.map(\.width), in: max(0, room), ellipsis: ellipsis)).map { line, room in
            defer { x += line.width }
            return Run(line: line, x: x, room: room)
        }
    }

    /// What a removed row has a line through: its name, or the whole of one that is no field.
    var strike: RowStrike {
        let first = lead.first?.x ?? 0, last = lead.last
        return RowStrike(x: first, width: last.map { $0.x + min($0.room, $0.line.width) - first } ?? 0, middle: middle)
    }

    func draw(in cg: CGContext) {
        for run in lead + trail { RowText.draw(run.line, at: run.x, middle: middle, room: run.room, in: cg) }
    }

    // MARK: What it says

    typealias Piece = (text: String, role: RowText.Role)

    static func lead(of field: TypeField, _ place: FieldGrammar.Place, types: TypeIndex?) -> [Piece] {
        if let note = field.note { return [("\(FieldGrammar.noteMark) \(note)", .comment)] }
        if field.isAlias { return [("= ", .faintCode)] + said(of: field, types: types) }
        if field.isValue { return [(field.name, .coloredCode(TypeCardStyle.literalInk))] }
        return (field.modifiers.isEmpty ? [] : [(field.modifiers + " ", .faintCode)]) + [(place.name, .code)] + (field.optional ? [("?", .faintCode)] : [])
    }

    static func trail(of field: TypeField, types: TypeIndex?) -> [Piece] {
        field.isField ? said(of: field, types: types) : []
    }

    /// Its type, its limits and its default.
    private static func said(of field: TypeField, types: TypeIndex?) -> [Piece] {
        var pieces = typePieces(of: field, types: types)
        func add(_ text: String, _ role: RowText.Role) { pieces.append(((pieces.isEmpty ? "" : " ") + text, role)) }
        if !field.limits.isEmpty { add(field.limits, .fieldType) }
        if let value = field.default, !value.isEmpty {
            add("= \(value)", .fieldValue)
        }
        return pieces
    }

    /// A type's words in runs: what names a type of the file in the ink type names are in, by its name now; a value in values'; the
    /// rest grey.
    private static func typePieces(of field: TypeField, types: TypeIndex?) -> [Piece] {
        guard !field.type.isEmpty else { return [] }
        let printed = FieldTypes.printed(field, types: types), words = printed.words as NSString
        var pieces: [Piece] = [], at = 0
        let inked = printed.names.compactMap { name in types.map { (name.range, RowText.Role.coloredType(RowTypes.inkHex(of: name.shape, in: $0))) } }
            + FieldTypes.literals(in: printed.words).map { ($0, .coloredType(TypeCardStyle.literalInk)) }
        for (range, role) in inked.sorted(by: { $0.0.location < $1.0.location }) where range.location >= at {
            if range.location > at { pieces.append((words.substring(with: NSRange(location: at, length: range.location - at)), .fieldType)) }
            pieces.append((words.substring(with: range), role))
            at = NSMaxRange(range)
        }
        if at < words.length { pieces.append((words.substring(from: at), .fieldType)) }
        return pieces
    }

    // MARK: How wide

    /// How wide a type is drawn for each of its rows to read whole, never narrower than a new one nor wider than
    /// `TypeCardStyle.mostWholeWidth`, but as wide as its longest name needs whatever that is.
    static func wholeWidth(of fields: [TypeField], types: TypeIndex?) -> CGFloat {
        var widest = TypeCardStyle.width, longest: CGFloat = 0
        let sides = TypeCardStyle.inset + KitStyle.trailingInset
        for (field, place) in zip(fields, FieldGrammar.places(of: fields)) {
            func width(_ pieces: [Piece]) -> CGFloat { pieces.reduce(0) { $0 + RowText.line($1.text, $1.role).width } }
            let lead = width(lead(of: field, place, types: types)), trail = width(trail(of: field, types: types))
            let own = sides + CGFloat(place.depth) * TypeCardStyle.nestedInset + lead
            if field.isField { longest = max(longest, own) }
            widest = max(widest, own + (trail > 0 ? TypeCardStyle.gap + trail : 0), sides + DiffStyle.wasWidth(field))
        }
        return max(min(widest.rounded(.up), TypeCardStyle.mostWholeWidth), longest.rounded(.up))
    }

    /// Zoomed out: a bar for its name, and one at the right for its type, where both have room.
    static func bars(of field: TypeField, _ place: FieldGrammar.Place, in rect: CGRect) -> [CGRect] {
        let start = start(place, in: rect), end = rect.maxX - KitStyle.trailingInset
        func columns(_ words: String) -> Int { SkeletonText.columns(of: words, upTo: KitStyle.skeletonMostColumns) }
        guard field.isField, !field.type.isEmpty else {
            let words = field.note ?? (field.isAlias ? field.type : place.name)
            return [KitPaper.bar(columns: columns(words), column: TypeCardStyle.skeletonColumn, at: start, in: rect, room: end - start)].compactMap(\.self)
        }
        let type = KitPaper.bar(columns: columns(field.type), column: TypeCardStyle.skeletonTypeColumn, at: end, trailing: true, in: rect, room: (end - start) / 2)
        let name = KitPaper.bar(columns: columns(place.name), column: TypeCardStyle.skeletonColumn, at: start, in: rect, room: (type?.minX ?? end) - TypeCardStyle.wordGap - start)
        return [name, type].compactMap(\.self)
    }
}

/// The types of the file a field's type names, found in its words and said by their names now.
@MainActor
enum FieldTypes {
    /// The type of the file each name in a field's words is: the one it holds, else the one called so, as any row's (`RowTypes.resolved`).
    static func printed(_ field: TypeField, types: TypeIndex?) -> (words: String, names: [(range: NSRange, shape: ShapeID)]) {
        guard let types, !field.type.isEmpty else { return (field.type, []) }
        let ranges = names(in: field.type, known: field.names.map(\.words))
        guard !ranges.isEmpty else { return (field.type, []) }
        var words = field.type, moved = 0, found: [(range: NSRange, shape: ShapeID)] = []
        for range in ranges {
            let said = (field.type as NSString).substring(with: range), ref = field.names.first { $0.words == said } ?? TypeRef(said)
            guard let shape = RowTypes.resolved(ref, types: types), types.isType(shape) else { continue }
            let name = types.name(of: shape) ?? said, at = NSRange(location: range.location + moved, length: range.length)
            if name != said {
                words = (words as NSString).replacingCharacters(in: at, with: name)
                moved += (name as NSString).length - range.length
            }
            found.append((NSRange(location: at.location, length: (name as NSString).length), shape))
        }
        return (words, found)
    }

    /// Where the names are in a type's words: kept, as a frame asks it of every row in view.
    static func names(in words: String, known: [String]) -> [NSRange] {
        let key = Key(words: words, known: known)
        if let ranges = kept[key] { return ranges }
        if kept.count >= RowText.capacity { kept.removeAll(keepingCapacity: true) }
        let ranges = TypeExpression.names(in: words, known: known)
        kept[key] = ranges
        return ranges
    }

    static func literals(in words: String) -> [NSRange] {
        if let ranges = keptLiterals[words] { return ranges }
        if keptLiterals.count >= RowText.capacity { keptLiterals.removeAll(keepingCapacity: true) }
        let ranges = TypeExpression.literals(in: words)
        keptLiterals[words] = ranges
        return ranges
    }

    private struct Key: Hashable {
        let words: String
        let known: [String]
    }
    private static var kept: [Key: [NSRange]] = [:]
    private static var keptLiterals: [String: [NSRange]] = [:]
}
