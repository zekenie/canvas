import AppKit
import Canvas
import Connections
import Draw
import LineRows
import Mentions
import Palette
import TextEditing
import Titles
import Topology

// What a row does, in its card (an endpoint's, a class's method's; E4 panel 1): a line each, `writes refunds`, `reads payments`,
// `calls RefundsService.create`, the relation in its pill and what it goes to after it. Each is its arrow (the arrows leaving the
// row on `writes`, `reads` and `calls`), nothing kept on the row: the lines are read from Topology's edges, and a line written makes,
// changes or takes out the arrow, in a step of the line's own named by what changed (Connect, Change Relation, Change Connection,
// Delete Arrow). After a relation the list offers what it goes to: the file's tables after writes and reads, nearest first, and after
// calls what can be called, endpoints, classes and their methods, each lit; what's on another board is reached through a pill on
// this one, as a key's table is (a row's pill stands for the row). Typing never makes a shape public: a far shape no pill can stand
// for as it is makes no arrow, and the line's words stay unwritten.

/// One thing a row does as its card's line says it: the relation and where it goes (a table, an endpoint's or a method's row, a class).
public struct RowLink: Hashable, Sendable {
    public var channel: ChannelID
    public var target: PartAddress

    public init(channel: ChannelID, target: PartAddress) {
        self.channel = channel
        self.target = target
    }
}

/// The relations a row's card writes, in the order its list offers them.
@MainActor
enum RowRelations {
    /// Each relation, its word, and its tint as one `NSColor`, so a span's fill is equal to itself from line to line.
    static let all: [(id: ChannelID, title: String, tint: NSColor)] = [
        (Writes.id, KitStyle.writesTitle, NSColor(KitStyle.writesTint)),
        (Reads.id, KitStyle.readsTitle, NSColor(KitStyle.readsTint)),
        (Calls.id, KitStyle.callsTitle, NSColor(KitStyle.callsTint)),
    ]

    static func channel(titled word: String) -> ChannelID? { all.first { $0.title == word.lowercased() }?.id }
    static func title(of channel: ChannelID) -> String? { all.first { $0.id == channel }?.title }
    static func tint(of channel: ChannelID) -> NSColor? { all.first { $0.id == channel }?.tint }

    /// Whether a relation ends on a table as a whole (writes, reads), not on what can be called (calls).
    static func endsOnTable(_ channel: ChannelID) -> Bool { channel != Calls.id }

    /// Whether a relation can go to `target` (of a shape of `kind`): writes and reads to a shape as a whole, a table; calls to a row
    /// (an endpoint, a method), or to a class as a whole.
    static func canEnd(_ channel: ChannelID, at target: PartAddress, of kind: ShapeKind) -> Bool {
        endsOnTable(channel) ? target.part == nil : target.part != nil || kind == CodeClass.kind
    }
}

/// A row's connection line: its relation's word in a pill of its tint, then what it goes to, a table's or a class's name, or a row's
/// after its shape's (`Stripe API.POST /v1/refunds`, `RefundsService.create`), standing for it once it names one. Printed with live
/// names.
struct RowLinkGrammar: LineGrammar {
    typealias Row = RowLink

    func read(_ line: LineText, id: PartID, in context: LineContext) -> LineReading<RowLink> {
        let text = line.string as NSString
        let words = ColumnGrammar.placedWords(of: line.string)
        guard let first = words.first, let channel = RowRelations.channel(titled: first.text), let tint = RowRelations.tint(of: channel) else {
            return LineReading(row: nil, spans: words.map { LineSpan($0.range, .plain) })
        }
        var spans = [LineSpan(first.range, .chip(tint, ink: .white))]
        guard words.count > 1 else { return LineReading(row: nil, spans: spans) }
        let start = words[1].range.location, end = NSMaxRange(words[words.count - 1].range)
        let range = NSRange(location: start, length: end - start)
        let words2 = text.substring(with: range)
        let target = Self.target(words2, at: range, in: line, channel: channel, context)
        spans.append(LineSpan(range, target == nil ? .plain : .code))
        return LineReading(row: target.map { RowLink(channel: channel, target: $0) }, spans: spans)
    }

    /// What words after a relation name: the run's reference (printed or picked), else a table by name (writes, reads) or what can be
    /// called by its shape's name and its own, or either alone (calls), nearest first.
    static func target(_ words: String, at range: NSRange, in line: LineText, channel: ChannelID, _ context: LineContext) -> PartAddress? {
        let editor = context.editor
        if let found = line.references.first(where: { NSIntersectionRange($0.range, range).length > 0 })?.target, let record = editor.shape(inFile: found.shape),
           RowRelations.canEnd(channel, at: found, of: record.kind) {
            return found
        }
        let names = editor.service(KitNames.self)
        if RowRelations.endsOnTable(channel) { return names?.tableNamed(words, besides: context.shape).map { PartAddress($0) } }
        // Its own class is nothing a method calls.
        return names?.callable(named: words, near: context.shape).flatMap { $0 == PartAddress(context.shape) ? nil : $0 }
    }

    func print(_ link: RowLink, in context: LineContext) -> LineText {
        guard let title = RowRelations.title(of: link.channel), let written = Self.written(link.target, context.editor) else { return LineText("") }
        let start = (title as NSString).length + 1
        return LineText("\(title) \(written)", references: [LineReference(range: NSRange(location: start, length: (written as NSString).length), target: link.target)])
    }

    /// What a line says a connection goes to, by the names it has now: a table's name, or `Stripe API.POST /v1/refunds`. Nil for one
    /// that's gone, or has no name.
    static func written(_ target: PartAddress, _ editor: CanvasEditor) -> String? {
        guard let record = editor.shape(inFile: target.shape), let name = editor.registry.title(of: record) else { return nil }
        guard let part = target.part else { return name }
        guard let row = editor.registry.parts(of: record)?.first(where: { $0.id == part }) else { return nil }
        return "\(name).\(row.name)"
    }

    func offers(at caret: Int, in line: LineText, reading: LineReading<RowLink>, context: LineContext) -> LineOffers? {
        let words = ColumnGrammar.placedWords(of: line.string)
        let at = words.firstIndex { caret >= $0.range.location && caret <= NSMaxRange($0.range) }
        let index = at ?? words.filter { NSMaxRange($0.range) < caret }.count
        if index == 0 {
            let range = at.map { words[$0].range } ?? NSRange(location: caret, length: 0)
            let typed = at.map { String(words[$0].text.utf16.prefix(caret - words[$0].range.location)) ?? "" } ?? ""
            return LineOffers(range: range, query: typed, items: RowRelations.all.map { relation in
                LineOffer(CaretCompletion(label: relation.title, insert: relation.title + " ", chip: relation.tint))
            })
        }
        guard let channel = words.first.flatMap({ RowRelations.channel(titled: $0.text) }), words.count >= 1 else { return nil }
        // What it goes to: the words after the relation, as far as the caret, one run.
        let start = words.count > 1 ? words[1].range.location : caret
        let end = max(caret, words.count > 1 ? NSMaxRange(words[words.count - 1].range) : caret)
        guard caret >= start else { return nil }
        let range = NSRange(location: start, length: end - start)
        let typed = (line.string as NSString).substring(with: NSRange(location: start, length: caret - start))
        let editor = context.editor
        guard let names = editor.service(KitNames.self) else { return nil }
        if RowRelations.endsOnTable(channel) {
            var seen: Set<String> = []
            return LineOffers(range: range, query: typed, items: names.tables.compactMap { table in
                guard seen.insert(table.name).inserted else { return nil }
                return LineOffer(CaretCompletion(label: table.name, detail: names.boardName(table.board), insert: table.name), light: PartAddress(table.id))
            })
        }
        // What can be called, its shape's name before it: the line says whose it is, the list too.
        return LineOffers(range: range, query: typed, items: names.callables.compactMap { callable in
            // Not itself, nor the shape it's a row of.
            guard callable.address.shape != context.shape || callable.address.part != nil && callable.address.part != context.row else { return nil }
            return LineOffer(CaretCompletion(label: callable.label, detail: callable.detail, insert: callable.written), light: callable.address)
        })
    }

    func spoken(_ link: RowLink, in context: LineContext) -> String {
        guard let title = RowRelations.title(of: link.channel) else { return "" }
        return [title, context.editor.accessibleName(of: link.target) ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// What a row does, read from the board and written as arrows.
@MainActor
enum RowLinks {
    /// The arrows leaving `row` (of `shape`) on the three relations, in the order of their edges, each with what it
    /// goes to (through a pill, what the pill stands for and the row its binding names). Only the arrows on the board shown, which
    /// the card can change (one on another board, from a pill of this row, is not its line), each once: a pill that finds several
    /// shapes is one arrow, and the first it finds is its line.
    static func held(_ row: PartID, of shape: ShapeID, in editor: CanvasEditor) -> [(link: RowLink, arrow: ShapeID)] {
        guard let topology = editor.topology else { return [] }
        let types = RowRelations.all.map { EdgeTypeID(rawValue: $0.id.rawValue) }
        var seen: Set<ShapeID> = []
        return topology.edges(of: shape, part: row, .outgoing, types: .only(types), view: .resolved).compactMap { edge in
            guard edge.isConnection, edge.sourcePart == row, editor.document[edge.carrier] != nil, seen.insert(edge.carrier).inserted else { return nil }
            return (RowLink(channel: ChannelID(rawValue: edge.type.rawValue), target: PartAddress(edge.target, part: edge.targetPart)), edge.carrier)
        }
    }

    /// The links a card shows: those that print.
    static func shown(_ row: PartID, of shape: ShapeID, in editor: CanvasEditor) -> [RowLink] {
        held(row, of: shape, in: editor).map(\.link).filter { RowLinkGrammar.written($0.target, editor) != nil }
    }

    /// Writes `links` as what `row` does, one step named by what changed: a link the board doesn't have is made (an arrow on
    /// its relation from the row; one to a shape on another board through a pill here), one the lines no longer say is deleted, and one
    /// line changed from one to the other is its arrow re-aimed, keeping its id, label, color and bend (a relation changed alone
    /// keeps the arrow too). `unreadLines` counts the lines with words that read to no link (a name mistyped): while any is there
    /// nothing is taken out or re-aimed, so a typo never costs an arrow. False, with nothing written, where an arrow can't be made
    /// (the board takes nothing, the shape is locked, no pill can reach the far shape).
    static func write(_ links: [RowLink], unreadLines: Int = 0, for row: PartID, of shape: ShapeID, in editor: CanvasEditor) -> Bool {
        var wanted: [RowLink] = []
        for link in links where !wanted.contains(link) { wanted.append(link) }
        let held = held(row, of: shape, in: editor).filter { RowLinkGrammar.written($0.link.target, editor) != nil }
        var removed = held, added: [RowLink] = []
        for link in wanted {
            if let at = removed.firstIndex(where: { $0.link == link }) { removed.remove(at: at) } else { added.append(link) }
        }
        guard !removed.isEmpty || !added.isEmpty else { return true }
        // A line changed: its arrow, re-aimed. Only a relation changed: the arrow keeps everything but its channel.
        var rechanneled: [(arrow: ShapeID, channel: ChannelID)] = []
        for (index, link) in added.enumerated().reversed() where !removed.isEmpty {
            if let at = removed.firstIndex(where: { $0.link.target == link.target }) {
                rechanneled.append((removed[at].arrow, link.channel))
                removed.remove(at: at)
                added.remove(at: index)
            }
        }
        if unreadLines > 0 && !removed.isEmpty {
            editor.refuseChanges(to: [shape])
            return false
        }
        let pairs = min(removed.count, added.count)
        let reaimed = Array(zip(removed.prefix(pairs).map(\.arrow), added.prefix(pairs)))
        let gone = Set(removed.dropFirst(pairs).map(\.arrow))
        let made = Array(added.dropFirst(pairs))
        let step: String = if !rechanneled.isEmpty && added.isEmpty && removed.isEmpty { RowStyle.changeRelationStep }
            else if pairs > 0 { RowStyle.changeConnectionStep }
            else if !added.isEmpty { RowStyle.connectStep }
            else { RowStyle.deleteArrowStep }
        let registry = editor.registry
        let done: Bool? = editor.transactWhole(step, shaking: [shape]) { transaction in
            guard let source = transaction.document[shape], !transaction.isReadOnly(source) else { throw Transaction.Refused([shape]) }
            for (arrow, channel) in rechanneled {
                transaction.update(arrow) { $0[ChannelProperty.self] = channel }
            }
            if !gone.isEmpty { transaction.delete(gone) }
            var put: [CGRect] = []
            @MainActor func request(_ link: RowLink) throws -> ConnectionRequest {
                guard let end = reach(link.target, from: shape, row: row, avoiding: put, in: &transaction, editor: editor) else { throw Transaction.Refused([shape]) }
                if let box = transaction.document[end.address.shape]?.box, editor.document[end.address.shape] == nil { put.append(box) }
                return ConnectionRequest(from: shape, to: end.address.shape, fromPart: row, toPart: end.address.part, channel: link.channel)
            }
            // Re-aimed: the same arrow bound anew at its far end, on its new relation.
            for (arrow, link) in reaimed {
                guard var old = transaction.document[arrow] else { throw Transaction.Refused([shape]) }
                old[ChannelProperty.self] = link.channel
                let aimed = try request(link)
                guard let remade = registry.connection(aimed, existing: old, in: transaction.shapes) else { throw Transaction.Refused([shape]) }
                transaction.update(arrow) { $0 = remade }
            }
            for link in made {
                let aimed = try request(link)
                guard let new = registry.connection(aimed, in: transaction.shapes) else { throw Transaction.Refused([shape]) }
                transaction.insert(new)
                guard transaction.document[new.id] != nil else { throw Transaction.Refused([shape]) }
            }
            return true
        }
        guard done == true else { return false }
        editor.announce(step)
        return true
    }

    /// Where a link to `target` ends on the transaction's board: the shape (or row) itself, there; else a pill for it there, reused or
    /// made and put down, the row on the binding (a row's own pill). Nil where none can be (typing never makes a shape public).
    private static func reach(_ target: PartAddress, from shape: ShapeID, row: PartID, avoiding put: [CGRect], in transaction: inout Transaction,
                              editor: CanvasEditor) -> (address: PartAddress, kind: ShapeKind?)? {
        if transaction.document[target.shape] != nil { return (target, nil) }
        guard editor.board == transaction.board, let far = editor.shape(inFile: target.shape) else { return nil }
        let verdicts = FarVerdicts(editor)
        let named = target.part.flatMap { part in editor.registry.parts(of: far)?.first { $0.id == part } }
        let alone = named?.standsAlone == true, called = editor.registry.title(of: far) ?? ""
        let label = named.map { alone ? $0.name(in: called) : $0.name } ?? called
        guard verdicts.verdict(of: target.shape) == .reads, let route = verdicts.route,
              let placed = route.placePill(standingFor: target.shape, row: alone ? target.part : nil, onBinding: alone ? nil : target.part, label: label, beside: shape, from: row, edgeIs: .from,
                                           sharing: .any, avoiding: put, reading: transaction.document, verdicts: verdicts, in: editor),
              (try? placed.claim(in: &transaction, registry: editor.registry)) != nil, let pill = try? placed.put(in: &transaction) else { return nil }
        return (PartAddress(pill, part: target.part), placed.farKind)
    }
}

extension KitNames {
    /// What a list says of a board, as Boards calls it (a subboard's title, the file's name for the root), the board shown's too: the
    /// frames' offers say `refunds  shop` for a table beside the API.
    func boardName(_ board: BoardID) -> String { editor.mentions?.boardName(of: board) ?? "" }

    /// Something of the file that can be called: an endpoint, a class's method, or a class as a whole.
    struct Callable {
        let address: PartAddress
        /// What it's called alone: `POST /v1/refunds`, `create`, `RefundsService`.
        let name: String
        /// What the shape it's a row of is called, "" for a class as a whole.
        let shape: String
        /// Whether its name is read after its shape's wherever it's listed (a method, `RefundsService.create`).
        let isReadWithShape: Bool

        /// As a line writes it: `Stripe API.POST /v1/refunds`, `RefundsService.create`, `RefundsService`.
        var written: String { shape.isEmpty ? name : "\(shape).\(name)" }
        /// As a list says it, and what it says after.
        var label: String { isReadWithShape ? written : name }
        var detail: String { shape.isEmpty ? CodeClass.kindWord : isReadWithShape ? "" : shape }
    }

    /// What can be called in the file, of the shapes that have a name, the board shown's first: each API's endpoints, an endpoint
    /// standing alone (its name as its API's), and each class with its methods after it.
    var callables: [Callable] {
        let file = editor.file, registry = editor.registry, shown = editor.board
        let boards = [shown] + file.everyBoard.filter { $0 != shown }.sorted { ($0.owner?.description ?? "") < ($1.owner?.description ?? "") }
        var found: [Callable] = []
        for board in boards {
            for record in file[board].shapes where record.kind == API.kind || record.kind == StandaloneEndpoint.kind || record.kind == CodeClass.kind {
                guard let shape = registry.title(of: record), let parts = registry.parts(of: record) else { continue }
                if record.kind == CodeClass.kind { found.append(Callable(address: PartAddress(record.id), name: shape, shape: "", isReadWithShape: false)) }
                for part in parts where part.standsAlone {
                    found.append(Callable(address: PartAddress(record.id, part: part.id), name: part.name, shape: shape, isReadWithShape: part.isReadWithShape))
                }
            }
        }
        return found
    }

    /// What `words` name of what can be called, nearest `shape`: its shape's name, a dot and its own, or its own name alone.
    func callable(named words: String, near shape: ShapeID) -> PartAddress? {
        let folded = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let all = callables
        return (all.first { $0.written == folded } ?? all.first { $0.name == folded })?.address
    }
}
