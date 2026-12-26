import Canvas
import CoreGraphics
import Foundation
import Queries

/// What one light found for a shape, or a row of one, as the landing reads it: every shape and connection
/// it lit, each with its hop and share (a one-hop answer's all at hop 1, share 1), the rows it came in at,
/// each with its own, and the connections between two shapes of the reach it didn't travel, each with the
/// strength the dim keeps it at and the tier it arrives in. Plain values, made from the engine's answer,
/// so the landing runs off the main actor.
struct ReachFound: Sendable, Equatable {
    var ids: [ShapeID] = []
    var hops: [Int] = []
    var shares: [Double] = []
    var parts: [PartAddress] = []
    var partHops: [Int] = []
    var partShares: [Double] = []
    var spared: [Spared] = []

    struct Spared: Sendable, Equatable {
        var carrier: ShapeID
        var fade: CGFloat
        var tier: Int
    }

    /// One hop's matches: each at hop 1, share 1, the connections with them, and the rows come in at.
    init(oneHop ids: [ShapeID], parts: [PartAddress] = []) {
        self.ids = ids
        hops = Array(repeating: 1, count: ids.count)
        shares = Array(repeating: 1, count: ids.count)
        self.parts = parts
        partHops = Array(repeating: 1, count: parts.count)
        partShares = Array(repeating: 1, count: parts.count)
    }

    /// The reach of `subject`: its shapes, then the connections it travelled at their far ends' hops and
    /// shares, and those it spared at their weaker end's strength (no more than `ReachStyle.sparedMost`),
    /// arriving with their later end; each share as it counts from there (`ReachStyle.counted`).
    init(_ reach: QueryReach, from subject: PartAddress) {
        func counted(_ share: Double) -> Double { ReachStyle.counted(share, from: subject) }
        ids = reach.ids + reach.carriers
        hops = reach.hops + reach.carrierHops
        shares = (reach.shares + reach.carrierShares).map(counted)
        parts = reach.parts
        partHops = reach.partHops
        partShares = reach.partShares.map(counted)
        spared = reach.spared.map { spared in
            let from = ReachStyle.strength(hop: spared.from.hop, share: counted(spared.from.share))
            let to = ReachStyle.strength(hop: spared.to.hop, share: counted(spared.to.share))
            let weaker = from <= to ? spared.from : spared.to
            let fade = min(ReachStyle.fade(hop: weaker.hop, strength: min(from, to)), ReachStyle.sparedMost)
            return Spared(carrier: spared.carrier, fade: fade, tier: ReachLanding.tier(max(spared.from.hop, spared.to.hop, 1)))
        }
    }
}

/// Where a reach is drawn on the board shown, worked out once an answer lands, off the main actor,
/// from the file as it was then: each match as itself on the board shown, else as the shape there
/// that holds it (`file.shape(on:holding:)`: a subboard's card, at any depth, at the strongest of what
/// it holds), none on a board above. The subject is never lit (none of them, where several shapes are hovered as one), nor, where
/// the subject isn't on the board shown, its own card, which Selection outlines faintly instead (it's where the subject is).
/// A row come in at is marked besides, on the board shown alone, in the color of the first light that
/// came in there: of a shape lit, or of the subject's own where the subject is another of its rows.
/// Each light's shapes are in rings as the lights shown together take them: a shape matched by
/// several is in a ring of its own for each, its first light's the first ring, the next light's the
/// next. In groups by tier (the hop, the fourth and on together), ring step and ring, made once, so a
/// step of the pulse only picks groups; and the dim's focus for each step of the pulse.
struct ReachLanding: Sendable {
    /// The shape it's for, or the row of one.
    let subject: PartAddress
    /// Where the shape is drawn on the board shown: itself, its card, or nowhere; and the shapes hovered with it.
    let subjectsDrawn: [ShapeID]
    /// Every shape and connection any light matched, whichever keys show it: what a change must touch
    /// to ask again.
    let matched: Set<ShapeID>
    /// The shapes on the board shown a match is drawn as where it isn't on it, and the subject's.
    let cards: Set<ShapeID>
    /// The keys whose lights found something that isn't the subject, on any board, drawn on the one shown or not.
    let found: Set<Modifiers>
    /// What shows for each set of keys some light is shown with.
    let shown: [Modifiers: Shown]
    /// Whether it was worked out on the main thread, which it never should be.
    var madeOnMainThread = false

    /// What the lights shown with one set of keys light.
    struct Shown: Sendable {
        /// Each group of rings: one light's shapes of one tier, at one ring step, in one ring; by light,
        /// then ring, then tier, then step.
        var groups: [Group]
        /// The dim's focus at each step of the pulse, `0...ReachStyle.settledStep`.
        var focus: [[ShapeID: CGFloat]]
    }

    struct Group: Sendable, Equatable {
        var light: Int
        var tier: Int
        var step: Int
        var ring: Int
        var shapes: [ShapeID]
        /// The rows marked, in the first ring's group of their tier and step: a row has no ring.
        var parts: [PartAddress] = []
    }

    /// The pulse's tier for a hop: 1, 2, 3, and the fourth on together.
    static func tier(_ hop: Int) -> Int { min(max(hop, 1), ReachStyle.pulseTiers) }
    /// The last tier shown at a step of the pulse: hop 1 alone at its first.
    static func lastTier(atStep step: Int) -> Int { min(step + 1, ReachStyle.pulseTiers) }

    /// One drawn shape of a light: its nearest hop and strongest strength.
    private struct Drawn {
        var hop: Int
        var strength: Double
    }

    /// Lands `found` (each light's, in light order, nil for one that found nothing or was refused),
    /// whose keys are `keys`, for `subject` and the shapes hovered `with` it, on `board` of `file`. `drawnBy`: the shapes there drawn as
    /// part of another (a closed group's arrows, one line), each with that one, which is lit for it.
    static func land(_ found: [ReachFound?], keys: [Modifiers], subject: PartAddress, with others: ArraySlice<ShapeID> = [], file: CanvasFile,
                     board: BoardID, drawnBy: [ShapeID: ShapeID] = [:]) -> ReachLanding {
        var holders: [BoardID: ShapeID?] = [:]
        func drawn(_ id: ShapeID) -> ShapeID? {
            guard let on = file.board(containing: id) else { return nil }
            if on == board { return drawnBy[id] ?? id }
            if let known = holders[on] { return known }
            let holder = file.shape(on: board, holding: id)
            holders[on] = holder
            return holder
        }
        let subjectDrawn = drawn(subject.shape), subjects = Set(others).union([subject.shape])
        let card = subjectDrawn.flatMap { $0 == subject.shape ? nil : $0 }
        let subjectsDrawn = [subjectDrawn].compactMap { $0 } + others
        var matched: Set<ShapeID> = []
        matched.reserveCapacity(found.reduce(0) { $0 + ($1?.ids.count ?? 0) + ($1?.spared.count ?? 0) })
        // Each light's drawn shapes, the rows it came in at there, and its spared connections on the board shown.
        var lit: [[ShapeID: Drawn]] = []
        var order: [[ShapeID]] = []
        var rows: [[(row: PartAddress, drawn: Drawn)]] = []
        var spared: [[ReachFound.Spared]] = []
        for light in found {
            var shapes: [ShapeID: Drawn] = [:], seen: [ShapeID] = [], marked: [(row: PartAddress, drawn: Drawn)] = [], kept: [ReachFound.Spared] = []
            if let light {
                matched.formUnion(light.ids)
                shapes.reserveCapacity(light.ids.count)
                for index in light.ids.indices {
                    guard let shape = drawn(light.ids[index]), !subjects.contains(shape), shape != card else { continue }
                    let strength = ReachStyle.strength(hop: light.hops[index], share: light.shares[index])
                    if var known = shapes[shape] {
                        known.hop = min(known.hop, light.hops[index])
                        known.strength = max(known.strength, strength)
                        shapes[shape] = known
                    } else {
                        shapes[shape] = Drawn(hop: light.hops[index], strength: strength)
                        seen.append(shape)
                    }
                }
                for index in light.parts.indices {
                    let row = light.parts[index]
                    // A shape hovered as a whole has none of its own rows marked, nor has a row itself.
                    guard row.shape != subject.shape || subject.part != nil, row != subject, file.board(containing: row.shape) == board else { continue }
                    marked.append((row, Drawn(hop: light.partHops[index],
                                              strength: ReachStyle.strength(hop: light.partHops[index], share: light.partShares[index]))))
                }
                for var connection in light.spared {
                    matched.insert(connection.carrier)
                    guard file.board(containing: connection.carrier) == board else { continue }
                    connection.carrier = drawnBy[connection.carrier] ?? connection.carrier
                    kept.append(connection)
                }
            }
            lit.append(shapes)
            order.append(seen)
            rows.append(marked)
            spared.append(kept)
        }
        var shown: [Modifiers: Shown] = [:]
        for set in Set(keys) {
            let lights = keys.indices.filter { keys[$0] == set }
            shown[set] = Self.shown(lights, lit: lit, order: order, rows: rows, spared: spared, subjects: subjectsDrawn)
        }
        let finding = keys.indices.filter { index in
            guard let light = found[index] else { return false }
            return light.ids.contains { !subjects.contains($0) } || (subject.part != nil && light.parts.contains { $0 != subject })
        }
        return ReachLanding(subject: subject, subjectsDrawn: subjectsDrawn, matched: matched, cards: Set(holders.values.compactMap { $0 }),
                            found: Set(finding.map { keys[$0] }), shown: shown, madeOnMainThread: Thread.isMainThread)
    }

    /// The groups and the pulse's focus for the lights shown together, in light order: a shape's
    /// first light its first ring, and a row's the one it is marked by.
    private static func shown(_ lights: [Int], lit: [[ShapeID: Drawn]], order: [[ShapeID]], rows: [[(row: PartAddress, drawn: Drawn)]],
                              spared: [[ReachFound.Spared]], subjects: [ShapeID]) -> Shown {
        struct Key: Hashable { var ring: Int, tier: Int, step: Int }
        var groups: [Group] = []
        var rings: [ShapeID: Int] = [:], marked: Set<PartAddress> = []
        var steps = Array(repeating: [ShapeID: CGFloat](), count: ReachStyle.settledStep + 1)
        for subject in subjects { for step in steps.indices { steps[step][subject] = 1 } }
        // A shape is kept at its own fade from the step its tier arrives at on, never brighter first: a hop that came in at
        // full for its step and then dropped read as a flicker before the reach settled (the owner, 2026-11-16).
        func keep(_ shape: ShapeID, tier: Int, fade: CGFloat) {
            for step in steps.indices where tier <= lastTier(atStep: step) {
                if fade > steps[step][shape] ?? 0 { steps[step][shape] = fade }
            }
        }
        for light in lights {
            var made: [Key: [ShapeID]] = [:], rowsMade: [Key: [PartAddress]] = [:]
            for (row, found) in rows[light] where !marked.contains(row) {
                guard let step = ReachStyle.ringStep(found.strength) else { continue }
                marked.insert(row)
                rowsMade[Key(ring: 0, tier: tier(found.hop), step: step), default: []].append(row)
            }
            for shape in order[light] {
                guard let found = lit[light][shape], let step = ReachStyle.ringStep(found.strength) else { continue }
                let ring = rings[shape, default: 0]
                rings[shape] = ring + 1
                let tier = tier(found.hop)
                made[Key(ring: ring, tier: tier, step: step), default: []].append(shape)
                keep(shape, tier: tier, fade: ReachStyle.fade(hop: found.hop, strength: found.strength))
            }
            for key in Set(made.keys).union(rowsMade.keys).sorted(by: { ($0.ring, $0.tier, -$0.step) < ($1.ring, $1.tier, -$1.step) }) {
                groups.append(Group(light: light, tier: key.tier, step: key.step, ring: key.ring, shapes: made[key] ?? [], parts: rowsMade[key] ?? []))
            }
            for connection in spared[light] { keep(connection.carrier, tier: connection.tier, fade: connection.fade) }
        }
        return Shown(groups: groups, focus: steps)
    }
}
