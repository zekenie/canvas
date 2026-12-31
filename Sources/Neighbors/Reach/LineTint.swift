import AppKit
import Canvas
import Selection

// What a line a plugin draws itself is lit in: one that is no shape (a skill's arrow from a line to the file it names), so no
// outline of the reach's covers it as it does a connection's. It is asked by the line's two ends, and answers as the lights on the
// canvas now stand: a hover's, a pin's, a told light's, or the numbers'.

/// Where each light that runs one way has what it lights, at the step of the pulse shown: what a drawn line is judged by.
struct LineLevels {
    struct Level: Equatable {
        /// The hop it is shown at, 0 for the subject, the fourth and on together.
        var tier: Int
        /// Its ring's step of strength.
        var step: Int
    }

    struct Light {
        var light: Int
        var direction: NeighborDirection
        var shapes: [ShapeID: Level] = [:]
        var rows: [ShapeID: [PartID: Level]] = [:]
    }

    var lights: [Light] = []
    private let subjects: Set<ShapeID>
    private let subject: PartAddress

    init(_ landing: ReachLanding, keys: Modifiers, step: Int, lights all: [NeighborLight]) {
        subject = landing.subject
        subjects = Set(landing.subjectsDrawn)
        lights = []
        let last = ReachLanding.lastTier(atStep: step)
        var at: [Int: Int] = [:]
        for group in landing.shown[keys]?.groups ?? [] where group.tier <= last {
            guard let direction = all[group.light].direction else { continue }
            if at[group.light] == nil {
                at[group.light] = lights.count
                lights.append(Light(light: group.light, direction: direction))
            }
            let index = at[group.light]!
            let level = Level(tier: group.tier, step: group.step)
            for shape in group.shapes { lights[index].shapes[shape] = level }
            for row in group.parts {
                guard let part = row.part else { continue }
                lights[index].rows[row.shape, default: [:]][part] = level
            }
        }
    }

    /// Where an end of a line stands in a light: nil where it isn't lit. `parts` are the rows of the shape the end is at, none for
    /// the shape as a whole.
    private func level(of shape: ShapeID, at parts: [PartID], in light: Light) -> Level? {
        if subjects.contains(shape) {
            guard shape == subject.shape, let row = subject.part, !parts.isEmpty, !parts.contains(row) else { return Level(tier: 0, step: 0) }
            return nil
        }
        // Come in at rows, only those are on the way.
        if !parts.isEmpty, let rows = light.rows[shape], !rows.isEmpty {
            let levels = parts.compactMap { rows[$0] }
            guard let nearest = levels.min(by: { $0.tier < $1.tier }) else { return nil }
            // One line said in several rows (a section, and the line in it) is one way to go, which its rows divided among them.
            let steps = levels.filter { $0.tier == nearest.tier }.map(\.step)
            let whole = ReachStyle.ringStep(ReachStyle.strength(hop: nearest.tier, share: 1)) ?? 0
            return Level(tier: nearest.tier, step: max(steps.max() ?? 0, min(whole, steps.reduce(0, +))))
        }
        return light.shapes[shape]
    }

    /// The light a line from `source` to `target` is on the way of, and the step it's lit at: the first of those shown that
    /// stepped along it, its far end a hop past its near one.
    func lit(from source: ShapeID, at sourceParts: [PartID], to target: ShapeID, at targetParts: [PartID]) -> (light: Int, step: Int)? {
        for light in lights {
            guard let from = level(of: source, at: sourceParts, in: light), let to = level(of: target, at: targetParts, in: light) else { continue }
            let (near, far) = light.direction == .downstream ? (from, to) : (to, from)
            if far.tier == near.tier + 1 || near.tier >= ReachStyle.pulseTiers && far.tier >= ReachStyle.pulseTiers { return (light.light, far.step) }
        }
        return nil
    }
}

extension CanvasEditor {
    /// Whether anything is lit that a drawn line could be on the way of: asked first, where finding a line's ends takes reading.
    public var mayTintLines: Bool { reach != nil && (!(reach?.outlines.tinted.isEmpty ?? true) || !(hops?.outlines?.tinted.isEmpty ?? true)) }

    /// What a line a plugin draws itself is lit in, from a shape, or rows of it, to another, or rows of that (no rows: the shape as
    /// a whole): the color a connection between them would be lit in by what is lit now, a hover's, a pin's, a told light's or
    /// ⌘'s numbers. Nil where the line is on no light's way, and without the Neighbors plugin. Observed as the outlines are: it
    /// changes only where they do.
    public func lineTint(from source: ShapeID, at sourceParts: [PartID] = [], to target: ShapeID, at targetParts: [PartID] = []) -> NSColor? {
        guard let reach else { return nil }
        if reach.held == nil, !reach.isToldShowing, let outlines = hops?.outlines {
            let selected = Set(selectedShapeIDs)
            return outlines.tinted.first { group in
                selected.contains(source) && group.shapes.contains(target) || selected.contains(target) && group.shapes.contains(source)
            }?.color
        }
        return reach.lineTint(from: source, at: sourceParts, to: target, at: targetParts)
    }
}
