import Canvas
import FuzzyMatching

/// Every mentionable shape on the boards of a file the editor can show, ready for the picker to
/// match: each shape's appearance and board, and its label folded once (`FuzzyMatcher.Label`),
/// the keys of every label back to back in one buffer, so a keystroke reads them in two linear
/// passes with nothing to retain or allocate per shape. A renamed shape's new keys go at the end;
/// the buffer is packed again once half of it is keys no shape uses.
@MainActor
struct MentionCatalog {
    /// One shape's place in the catalog: plain values only, so reading one costs nothing more.
    struct Entry {
        let id: ShapeID
        /// The board it's on.
        var board: BoardID
        /// Its label's keys in `keys`.
        var start: Int
        var count: Int
        /// Its label's length in characters, for ties.
        var labelLength: Int
        /// Where it is among the recent picks, the latest 0; -1 if it isn't one.
        var recentRank: Int
        /// The shape it is directly inside (Topology's `parent(of:)`: its container, else the owner of its board), once a
        /// query by path asked (`hasParent`); read again with the entry, since a commit that changes it changes the shape.
        var parent: ShapeID?
        var hasParent = false
    }

    /// A shape its kind gives no name (the "Untitled …" placeholder), kept aside from the entries: no
    /// keys, no slot, so the named ones are ranked as they were. Only a list that asks for them reads these, but
    /// the catalog holds them (read at open, hashed when any shape is taken out).
    struct Unnamed {
        var board: BoardID
        let kind: ShapeKind
        var appearance: MentionAppearance
    }

    /// The unnamed mentionable shapes, by id.
    private(set) var unnamed: [ShapeID: Unnamed] = [:]

    private(set) var entries: [Entry] = []
    /// Beside `entries`, index for index.
    private(set) var appearances: [MentionAppearance] = []
    private(set) var keys: [UInt32] = []
    private var slots: [ShapeID: Int] = [:]
    /// The entries with a detail of their own, which a query finds them by too.
    private(set) var described: Set<ShapeID> = []
    /// How many entries are on each board.
    private var counts: [BoardID: Int] = [:]
    /// Keys in `keys` no entry uses any longer.
    private var unused = 0

    /// How many entries are on `board`.
    func count(on board: BoardID) -> Int { counts[board] ?? 0 }

    func slot(of id: ShapeID) -> Int? { slots[id] }

    /// What the entry at `slot` is directly inside, asked of `lookup` the first time and kept after: a query of several words
    /// reads it for every shape its last word matches, which would cost more than the match.
    mutating func parent(at slot: Int, using lookup: (ShapeID) -> ShapeID?) -> ShapeID? {
        if entries[slot].hasParent { return entries[slot].parent }
        let parent = lookup(entries[slot].id)
        entries[slot].parent = parent
        entries[slot].hasParent = true
        return parent
    }

    func contains(_ id: ShapeID) -> Bool { slots[id] != nil }

    func appearance(of id: ShapeID) -> MentionAppearance? { slots[id].map { appearances[$0] } }

    /// Puts an unnamed shape in the side table, or updates it.
    mutating func setUnnamed(_ id: ShapeID, kind: ShapeKind, _ appearance: MentionAppearance, on board: BoardID) {
        unnamed[id] = Unnamed(board: board, kind: kind, appearance: appearance)
    }

    mutating func removeUnnamed(_ id: ShapeID) {
        if !unnamed.isEmpty { unnamed[id] = nil }
    }

    /// A shape's appearance, named or not.
    func anyAppearance(of id: ShapeID) -> MentionAppearance? { appearance(of: id) ?? unnamed[id]?.appearance }

    /// Puts a shape in, or updates it: its label's keys are folded again only if its label changed.
    mutating func set(_ id: ShapeID, _ appearance: MentionAppearance, on board: BoardID, recentRank: Int) {
        if appearance.ownDetail != nil { described.insert(id) } else if !described.isEmpty { described.remove(id) }
        if let slot = slots[id] {
            if entries[slot].board != board {
                counts[entries[slot].board]? -= 1
                counts[board, default: 0] += 1
                entries[slot].board = board
            }
            if appearances[slot].label != appearance.label {
                unused += entries[slot].count
                let start = keys.count
                entries[slot].labelLength = FuzzyMatcher.appendKeys(of: appearance.label, to: &keys)
                entries[slot].start = start
                entries[slot].count = keys.count - start
            }
            entries[slot].recentRank = recentRank
            entries[slot].hasParent = false
            appearances[slot] = appearance
        } else {
            let start = keys.count
            let length = FuzzyMatcher.appendKeys(of: appearance.label, to: &keys)
            slots[id] = entries.count
            counts[board, default: 0] += 1
            entries.append(Entry(id: id, board: board, start: start, count: keys.count - start, labelLength: length,
                                 recentRank: recentRank))
            appearances.append(appearance)
        }
        packIfWasteful()
    }

    /// Takes a shape out: the last entry takes its place.
    mutating func remove(_ id: ShapeID) {
        guard let slot = slots.removeValue(forKey: id) else { return }
        if !described.isEmpty { described.remove(id) }
        unused += entries[slot].count
        counts[entries[slot].board]? -= 1
        let last = entries.count - 1
        if slot != last {
            entries[slot] = entries[last]
            appearances[slot] = appearances[last]
            slots[entries[slot].id] = slot
        }
        entries.removeLast()
        appearances.removeLast()
        packIfWasteful()
    }

    /// Marks the recent picks, the latest first; `previous` are those marked before.
    mutating func markRecent(_ recent: [ShapeID], previous: [ShapeID]) {
        for id in previous { if let slot = slots[id] { entries[slot].recentRank = -1 } }
        for (rank, id) in recent.enumerated() { if let slot = slots[id] { entries[slot].recentRank = rank } }
    }

    private mutating func packIfWasteful() {
        guard unused > 4096, unused * 2 > keys.count else { return }
        var packed: [UInt32] = []
        packed.reserveCapacity(keys.count - unused)
        for i in entries.indices {
            let start = packed.count
            packed.append(contentsOf: keys[entries[i].start..<entries[i].start + entries[i].count])
            entries[i].start = start
        }
        keys = packed
        unused = 0
    }
}
