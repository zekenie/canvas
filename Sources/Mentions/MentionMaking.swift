import AppKit
import Canvas
import Draw
import Selection
import Titles
import Topology

// What a mention of a name nothing has yet makes: typed after an `@` in a shape's own words, the picker's last word on it is a row that
// makes the thing ("New note “Pricing page”"), so a thought that names something to come puts it on the board and goes on. A kind says
// its shapes are made so (`MentionMakings`): blank, titled with the name, near the shape typed in and never over anything
// (`Surroundings.nearest(to:put:)`), while the keyboard stays in the words. Mentions names no such kind, and a list with none
// offers what it did.

/// The kinds a mention can make a shape of: at most once each, and only a kind that can be mentioned, whose shapes have titles, the
/// name typed, and which a tool places.
public enum MentionMakings {}

extension MentionMakings: KeyedExtensionPoint {
    public typealias Contribution = Bool
    public static var owner: PluginID { .mentions }
    public static var scope: PointScope { .kinds }
    public static func uniqueKeys(of _: Bool, for target: ShapeTarget) -> [AnyHashable] { [target] }
    public static func summary(of _: Bool, for target: ShapeTarget) -> String { "made by a mention → \(target)" }

    public static func check(_ registry: Registry) throws(RegistryError) {
        for contributed in registry.contributions(to: MentionMakings.self) {
            guard case .kind(let kind) = contributed.target else { continue }
            let missing = !registry.isMentionable(kind) ? "can't be mentioned" : !registry.properties(for: kind).contains(TitleProperty.key) ? "holds no title"
                : registry.placement(for: kind) == nil ? "has no tool that places one" : nil
            if let missing { throw .invalid(point: "MentionMakings", reason: "a mention can't make \(kind) shapes (from \(contributed.pluginID)): the kind \(missing)") }
        }
    }
}

extension MentionMakings: KitSwitched {}

extension ShapeRegistrar {
    /// A mention of a name nothing has makes a shape of this kind, titled with it: the `@` picker's "New note “…”", in text of a shape's
    /// own that may mention one.
    public mutating func madeByMention() { contribute(true, to: MentionMakings.self) }
}

/// One kind the `@` picker offers to make a shape of, as its row says it.
public struct MentionMaking: Hashable, Sendable {
    public let kind: ShapeKind
    /// What the kind is called ("Note"), its symbol and its tint.
    let name: String
    let symbol: String?
    let tint: NSColor?

    @MainActor init(_ kind: ShapeKind, in registry: Registry) {
        let label = registry.label(of: kind)
        self.kind = kind
        (name, symbol, tint) = (label.name, label.systemImage, label.tint)
    }

    /// The row: "New note “Pricing page”".
    func title(for name: String) -> String { "New \(self.name.lowercased()) “\(name)”" }
    /// What VoiceOver says for it.
    func spoken(for name: String) -> String { "New \(self.name.lowercased()), \(name)" }
    /// The step that makes one: "New Note".
    var step: String { "New \(name)" }
}

/// A shape a mention made, as it was put down: what the text's undo takes away with the words, and its redo puts back.
@MainActor
final class MentionMade {
    /// The shape as it was last put down: a redo puts it on top of the stack again, at a place there of its own.
    fileprivate(set) var record: AnyShapeRecord
    let step: String
    let key: Key

    /// What its step goes by, so that taking it back goes on with it (`UndoHistory.group(_:goingOnWith:_:)`).
    struct Key: Hashable { let id = ShapeID() }

    fileprivate init(_ record: AnyShapeRecord, step: String, key: Key) {
        self.record = record
        self.step = step
        self.key = key
    }
}

extension MentionState {
    /// What text of `S`, on a shape, may make of a name nothing has: the kinds that say so and that the text may mention; none on a board
    /// that takes nothing.
    func makings<S: MentionScope>(in _: S.Type) -> [MentionMaking] {
        guard !editor.isBoardReadOnly else { return [] }
        let registry = editor.registry
        return editor.contributions(to: MentionMakings.self).compactMap { contributed in
            guard case .kind(let kind) = contributed.target, let placement = registry.placement(for: kind),
                  S.admits(placement.shape(at: .zero), in: registry) else { return nil }
            return MentionMaking(kind, in: registry)
        }
    }

    /// Makes `making` titled `name` near the shape typed in (`owner`, or what stands in for it on the board shown), in one step with the
    /// words that mention it: `mention` puts them in, told the shape's id, and says whether it did. The shape is made as its kind says
    /// one beside another is (a note takes the note's color), and slides out from where the words are. The view moves only where no spot
    /// in it was clear, the least that shows it beside them. The keyboard, the selection and the tool stay. Nil, with nothing changed,
    /// where nothing could be put down (a locked frame with no room round it).
    func make(_ making: MentionMaking, called name: String, for owner: ShapeID?, mentioning mention: (ShapeID) -> Bool) -> MentionMade? {
        let editor = editor
        guard var placement = editor.registry.placementByHand(for: making.kind)?.settled().setting(TitleProperty.self, to: name),
              let surroundings = Surroundings(on: editor.board, moving: placement.size, in: editor) else { return nil }
        let typedIn = [editor.editingStandIn, owner].lazy.compactMap { $0 }.first { editor.document[$0] != nil }
        if let neighbor = typedIn.flatMap({ editor.document[$0] }), let beside = editor.registry.madeBeside(making.kind) {
            placement = placement.mapping { beside($0, neighbor) }
        }
        let put = PutBeside.inView(of: editor), box = typedIn.flatMap(surroundings.box)
        func land(_ surroundings: Surroundings) -> Landing { typedIn.flatMap { surroundings.nearest(to: $0, put: put) } ?? surroundings.anywhere(put: put) }
        let landing = land(surroundings)
        let key = MentionMade.Key()
        var made: AnyShapeRecord?
        editor.undoHistory.group(making.step, goingOnWith: key) {
            guard let id = editor.place(placement, in: landing.rect, spot: { Surroundings(on: editor.board, moving: $0, in: editor).map { land($0).rect } })
            else { return }
            if mention(id) { made = editor.document[id] } else { editor.transact(making.step) { $0.takeBack([id]) } }
        }
        guard let made else { return nil }
        didPick(made.id)
        if let frame = editor.shapeContext.bounds(of: [made.id]) {
            // Never at the cost of the words being typed: where the two don't fit in view together, the view stays on those.
            if !surroundings.shows(landing.rect, put: put), editor.revealTakesAway([], bringing: box?.union(frame) ?? frame) != nil {
                editor.revealIfOffscreen([made.id], keepingFirstOf: [box].compactMap { $0 })
            }
            if let box { editor.glide([made.id: CGPoint(x: frame.midX - box.midX, y: frame.midY - box.midY)]) }
        }
        editor.announce(making.step)
        return MentionMade(made, step: making.step, key: key)
    }

    /// The text's undo of words that made a shape (`isThere` false), or its redo: the shape goes with them, or comes back as it was, and
    /// `words` tells the text's host what the words are now, in the step that made it, so that taken back it leaves no step. A shape
    /// changed since, or joined to another, is no longer only what the words made, and stays.
    func remake(_ made: MentionMade, isThere: Bool, _ words: () -> Void) {
        editor.undoHistory.group(made.step, goingOnWith: made.key) {
            let id = made.record.id
            if isThere, editor.file.record(id) == nil {
                editor.transact(made.step) { $0.insert(made.record) }
                made.record = editor.document[id] ?? made.record
            } else if !isThere, editor.document[id] == made.record, !isJoined(id) {
                editor.transact(made.step) { $0.takeBack([id]) }
            }
            words()
        }
    }

    /// Whether another shape joins this one (an arrow drawn to it); those that mention it only name it.
    private func isJoined(_ id: ShapeID) -> Bool {
        editor.topology?.edges(of: id).contains { $0.carrier != id && $0.type != MentionEdge.id } ?? false
    }
}
