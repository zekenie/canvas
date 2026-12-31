import AppKit
import Arrows
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Formulas
import StickyNotes
import Foundation
import Geometry
import LanguageModels
import Mentions
import Neighbors
import Palette
import Prompts
import Queries
import Selection
import ShippedTesting
import TestKit
import Titles
import Topology

// Hovering in a skill lights as hovering in the engineering kit does: a section of SKILL.md the files it links to, a file the sections
// and pages that link to it, the arrows drawn for those links in the light's color, and each section come in at marked.

/// A section long enough that the page is shown by its headings.
private func filler(_ words: String) -> String { String(repeating: "\(words) is done a step at a time.\n", count: 24) }

private let main = """
    # Baking

    Read [ovens.md](ovens.md) before anything.

    ## Dough

    \(filler("Mixing"))
    The hydration table is in [flour.md](flour.md).

    ## Baking

    \(filler("Baking"))
    Temperatures are in [ovens.md](ovens.md).

    ## Cleaning up

    \(filler("Cleaning"))
    """

/// A skill and its files on the shipped board at 100%, all of it in view, its reach settled at once when the pointer has rested.
@MainActor private final class SkillBoard {
    let h: EditorHarness
    private let pasteboard = NSPasteboard.withUniqueName()
    var editor: CanvasEditor { h.editor }
    let skill: ShapeID
    let page: ShapeID
    let flour: ShapeID
    let ovens: ShapeID
    let model = ScriptedLanguageModel()

    init(_ text: String = main) throws {
        let pasteboard = pasteboard, model = model
        h = try EditorHarness { scheduler in
            CanvasEditor(registry: try ShippedPlugins.registry(pasteboard: pasteboard, model: model, reach: ReachSettings(reducesMotion: { true })),
                         document: CanvasDocument(), scheduler: scheduler)
        }
        h.editor.viewportDidResize(to: CGSize(width: 2000, height: 1400))
        h.editor.turn(PromptKit.self, on: true)
        let editor = h.editor
        func put<P: ShapeProps>(_ props: P, _ title: String, in container: ShapeID?) -> ShapeID {
            var record = ShapeRecord(props)
            record[TitleProperty.self] = title
            editor.transact { $0.insert(record) }
            if let container { editor.put([record.id], in: container) }
            return record.id
        }
        let skill = put(Skill(frame: CGRect(x: 0, y: 0, width: 1100, height: 800)), "baking", in: nil)
        func file(_ path: String, _ text: String, at origin: CGPoint) -> ShapeID {
            put(SkillFile(frame: CGRect(origin: origin, size: CGSize(width: 420, height: 100)), text: text), path, in: skill)
        }
        self.skill = skill
        page = file("SKILL.md", text, at: CGPoint(x: 24, y: 40))
        flour = file("flour.md", "# Flour\n\nStrong flour takes more water. See [ovens.md](ovens.md).\n", at: CGPoint(x: 620, y: 40))
        ovens = file("ovens.md", "# Ovens\n\nA stone holds heat.\n", at: CGPoint(x: 620, y: 420))
        h.editor.camera = Camera(origin: CGPoint(x: -60, y: -60), zoom: 1)
        h.editor.selectedShapeIDs = []
        h.wait(100)
    }

    isolated deinit { pasteboard.releaseGlobally() }

    func row(_ name: String, of file: ShapeID) throws -> PartAddress {
        let record = try require(editor.document[file])
        return PartAddress(file, part: try require(editor.registry.pointedRows(of: record)?.first { $0.name == name }, name).id)
    }

    func point(_ address: PartAddress) throws -> CGPoint {
        let geometry = try require(editor.shapeContext.geometry(of: address.shape))
        let rect = if let part = address.part { try require(geometry.parts.frame(part)).rect } else { geometry.bounds }
        return editor.camera.toView(CGPoint(x: rect.midX, y: rect.minY + (address.part == nil ? 8 : rect.height / 2)))
    }

    /// The pointer moved there and at rest.
    func hover(_ address: PartAddress) throws {
        h.move(to: try point(address))
        rest()
    }

    func rest() {
        h.wait(0)
        spinRunLoop(until: { editor.reach?.isAsking == false })
        h.wait(150)
    }

    /// Where a place of the page is, on the board.
    func rect(_ name: String) throws -> CGRect {
        let address = try row(name, of: page)
        let geometry = try require(editor.shapeContext.geometry(of: page))
        let part = try require(address.part)
        return try require(geometry.parts.frame(part)).rect
    }

    /// How far down, on the board, the one lit arrow leaving the page does, as drawn just past the card's right side.
    func departure() throws -> CGFloat {
        let card = try require(editor.shapeContext.frame(of: page))
        let x = editor.camera.toView(CGPoint(x: card.maxX + 12, y: card.minY))
        let picture = renderBitmap(editor, size: CGSize(width: 1400, height: 1000), scale: 2)
        let drawn = try extent(picture, across: x.x...x.x + 1, down: x.y...editor.camera.toView(CGPoint(x: 0, y: card.maxY)).y, where: hasColor)
        return editor.camera.toWorld(CGPoint(x: x.x, y: (drawn.top + drawn.bottom) / 2)).y
    }

    func name(_ id: ShapeID) -> String { editor.document[id].flatMap { editor.registry.title(of: $0) } ?? "?" }

    /// What's ringed, by name, with the direction its color says: "ovens.md →" for green, "← SKILL.md" for purple.
    var lit: Set<String> {
        var lit: Set<String> = []
        for group in editor.outlines.tinted {
            for id in group.shapes { lit.insert(said(name(id), group.color)) }
            // A row the card shows: a line inside a closed section has no place to be marked.
            for row in group.parts where row.part.map({ editor.shapeContext.geometry(of: row.shape)?.parts.frame($0) != nil }) == true {
                let part = editor.document[row.shape].flatMap { editor.registry.pointedRows(of: $0)?.first { $0.id == row.part } }
                lit.insert(said("\(name(row.shape))#\(part?.name ?? "?")", group.color))
            }
        }
        return lit
    }

    /// The arrows of the skill that are lit, "SKILL.md → ovens.md" with the light's direction.
    func arrows() throws -> Set<String> {
        var lit: Set<String> = []
        for file in [page, flour, ovens] {
            let shape = try require(editor.document[file]?.typed(as: SkillFile.self))
            let rows = PointedLinks(editor, shape)
            for (target, sections) in rows.links {
                if let color = editor.lineTint(from: file, at: sections, to: target) { lit.insert(said("\(name(file)) > \(name(target))", color)) }
            }
        }
        return lit
    }

    private func said(_ name: String, _ color: NSColor) -> String {
        let resolved = NSColor.resolved(in: NSAppearance(named: .darkAqua)!) { color }.usingColorSpace(.sRGB)!
        // Green is mostly green, purple mostly blue.
        return resolved.greenComponent > resolved.blueComponent ? "\(name) →" : "← \(name)"
    }
}

/// Each file a page's words link to, with the places the words are in: what its arrows are asked about.
@MainActor private struct PointedLinks {
    var links: [(ShapeID, [PartID])] = []

    init(_ editor: CanvasEditor, _ file: ShapeRecord<SkillFile>) {
        var found: [ShapeID: [PartID]] = [:]
        for edge in editor.topology?.edges(of: file.id, .outgoing, types: .only(LinkEdge.id)) ?? [] {
            found[edge.target, default: []] += [edge.sourcePart].compactMap { $0 }
        }
        links = found.sorted { $0.key.description < $1.key.description }.map { ($0.key, $0.value) }
    }
}

/// Whether a pixel is of a band, a ring or a lit line: the board, its cards and their words are gray.
private func hasColor(_ color: NSColor) -> Bool {
    max(color.redComponent, color.greenComponent, color.blueComponent) - min(color.redComponent, color.greenComponent, color.blueComponent) > 0.04
}

/// The top and bottom, in view points, of what in a span of a picture drawn at 2x `is` something, looked for row by row.
@MainActor private func extent(_ picture: NSBitmapImageRep, across x: ClosedRange<CGFloat>, down y: ClosedRange<CGFloat>, where matches: (NSColor) -> Bool) throws -> (top: CGFloat, bottom: CGFloat) {
    let rows = (Int(y.lowerBound * 2)...Int(y.upperBound * 2)).filter { row in
        (Int(x.lowerBound * 2)...Int(x.upperBound * 2)).contains { column in picture.colorAt(x: column, y: row)?.usingColorSpace(.sRGB).map(matches) == true }
    }
    return (CGFloat(try require(rows.first)) / 2, CGFloat(try require(rows.last) + 1) / 2)
}

@MainActor let skillHoverShippedTests = Suite("Hovering in a skill, shipped", [
    test("hovering a section row lights the files it links to, and the arrows to them") {
        let board = try SkillBoard()
        let dough = try board.row("Dough", of: board.page)
        try board.hover(dough)
        expectEqual(board.editor.hoveredRow, dough)
        expectEqual(board.editor.reach?.subject, dough)
        expectEqual(board.lit, ["flour.md →", "ovens.md →"], "flour, and on from it to what flour links to")
        expectEqual(try board.arrows(), ["SKILL.md > flour.md →", "flour.md > ovens.md →"])
        expect(board.editor.reach?.dims == true)
        try board.hover(try board.row("Baking", of: board.page))
        expectEqual(board.lit, ["ovens.md →"])
        expectEqual(try board.arrows(), ["SKILL.md > ovens.md →"])
        try board.hover(try board.row("Cleaning up", of: board.page))
        expectEqual(board.lit, [], "a section that links nowhere")
    },
    test("hovering a file lights the sections and pages that link to it, and the files it links to") {
        let board = try SkillBoard()
        try board.hover(PartAddress(board.flour))
        expectEqual(board.lit, ["ovens.md →", "← SKILL.md", "← SKILL.md#Dough"])
        expectEqual(try board.arrows(), ["flour.md > ovens.md →", "← SKILL.md > flour.md"])
        try board.hover(PartAddress(board.ovens))
        expectEqual(board.lit, ["← SKILL.md", "← flour.md", "← SKILL.md#Baking", "← SKILL.md#Dough", "← flour.md#Flour", "← flour.md#Strong flour takes more water. See ovens.md."])
    },
    test("⌥ lights what points to it alone, and hovering the card away from its rows every file it links to") {
        let board = try SkillBoard()
        try board.hover(PartAddress(board.page))
        expectEqual(board.editor.hoveredRow, nil)
        expectEqual(board.lit, ["flour.md →", "ovens.md →"])
        expectEqual(try board.arrows(), ["SKILL.md > flour.md →", "SKILL.md > ovens.md →"])
        board.h.hold(.option)
        try board.hover(PartAddress(board.flour))
        expectEqual(board.lit, ["← SKILL.md", "← SKILL.md#Dough"])
    },
    test("a section opened on the card is hovered on its lines too") {
        let board = try SkillBoard()
        board.h.click(at: try board.point(try board.row("Dough", of: board.page)))
        board.h.wait(400)
        let dough = try board.row("Dough", of: board.page)
        let part = try require(board.editor.shapeContext.geometry(of: board.page)?.parts.frame(try require(dough.part)))
        expect(part.under > 100, "its lines are under it")
        board.h.move(to: board.editor.camera.toView(CGPoint(x: part.rect.minX + 60, y: part.rect.maxY + 40)))
        board.rest()
        expectEqual(board.editor.hoveredRow, dough)
        expectEqual(board.lit, ["flour.md →", "ovens.md →"])
    },
    test("a line of a page shown whole is hovered on its own") {
        let board = try SkillBoard()
        let line = try board.row("Strong flour takes more water. See ovens.md.", of: board.flour)
        try board.hover(line)
        expectEqual(board.editor.hoveredRow, line)
        expectEqual(board.lit, ["ovens.md →", "← SKILL.md", "← SKILL.md#Dough"], "what's said of flour as a whole is said of each of its lines")
    },
    test("a section of a page shown whole is hovered on all of its lines, those after one that links too") {
        let board = try SkillBoard()
        let editor = board.editor
        editor.transact { $0.update(board.flour, as: SkillFile.self) { $0.props.text = "# Flour\n\nKept in tins.\n\n## Storing\n\nSee [ovens.md](ovens.md).\nThen sift it.\n\nAnd again.\n\n## Sifting\n\nTwice.\n" } }
        board.h.wait(200)
        let storing = try board.row("Storing", of: board.flour), link = try board.row("See ovens.md.", of: board.flour)
        let sifting = try board.row("Sifting", of: board.flour)
        let parts = try require(editor.shapeContext.geometry(of: board.flour)).parts
        let line = try require(parts.frame(try require(link.part))).rect, next = try require(parts.frame(try require(sifting.part))).rect
        try board.hover(link)
        expectEqual(editor.hoveredRow, link)
        for y in [line.maxY + 6, (line.maxY + next.minY) / 2, next.minY - 4] {
            board.h.move(to: editor.camera.toView(CGPoint(x: line.midX, y: y)))
            board.rest()
            expectEqual(editor.hoveredRow, storing, "\(y) between \(line.maxY) and \(next.minY)")
            expect(board.lit.contains("ovens.md →"), "\(board.lit)")
        }
        board.h.move(to: editor.camera.toView(CGPoint(x: line.midX, y: next.maxY + 6)))
        board.rest()
        expectEqual(editor.hoveredRow, sifting)
        // The section's place, where it's banded and ringed, is its heading's.
        expect(try require(parts.frame(try require(storing.part))).rect.maxY <= line.minY)
    },
    test("arrows that lie on each other while the board recedes are no brighter for it") {
        // Two of the page's go to the ovens by one column and one head, or one alone does; the pointer is on the flour's section.
        @MainActor func brightest(_ text: String) throws -> CGFloat {
            let board = try SkillBoard(text)
            try board.hover(try board.row("Dough", of: board.page))
            expect(board.editor.reach?.dims == true)
            expect(!(try board.arrows()).contains("SKILL.md > ovens.md →"))
            let card = try require(board.editor.shapeContext.frame(of: board.ovens))
            let end = board.editor.camera.toView(CGPoint(x: card.minX - 22, y: card.minY))
            let picture = renderBitmap(board.editor, size: CGSize(width: 1400, height: 1000), scale: 2, dark: true)
            return (Int(end.y * 2)..<Int(end.y * 2) + 120).compactMap { picture.colorAt(x: Int(end.x * 2), y: $0)?.usingColorSpace(.sRGB)?.brightnessComponent }.max() ?? 0
        }
        let two = "# Baking\n\n## Dough\n\n\(filler("Mixing"))\nSee [flour.md](flour.md).\n\n## Baking\n\nSee [ovens.md](ovens.md).\n\n## Cooling\n\nSee [ovens.md](ovens.md).\n\n## Cleaning\n\n\(filler("Cleaning"))"
        let one = two.replacingOccurrences(of: "## Cooling\n\nSee [ovens.md](ovens.md).", with: "## Cooling\n\nOn a rack.")
        let single = try brightest(one)
        expect(single > 0.15, "a line is there: \(single)")
        expectClose(try brightest(two), single, within: 0.01)
    },
    test("an arrow two steps up is lit as strongly as anything two steps up, however many places of its page its line is in") {
        let board = try SkillBoard()
        let editor = board.editor
        // The flour says it in one place, under its title.
        editor.transact { $0.update(board.flour, as: SkillFile.self) { $0.props.text = "# Flour\n\nSee [ovens.md](ovens.md).\n\n## Storing\n\nIn tins.\n" } }
        board.h.wait(200)
        try board.hover(PartAddress(board.ovens))
        expect(try board.arrows().contains("← SKILL.md > flour.md"))
        let dough = try PointedLinks(editor, require(editor.document[board.page]?.typed(as: SkillFile.self))).links.first { $0.0 == board.flour }?.1 ?? []
        expect(dough.count > 1, "the section, and the line in it")
        let lit = try require(editor.lineTint(from: board.page, at: dough, to: board.flour))
        let light = try require(editor.registry.neighborLights.first { $0.direction == .upstream }).color
        @MainActor func rgb(_ color: NSColor) -> RGB { RGB(NSColor.resolved(in: NSAppearance(named: .darkAqua)!) { color }.cgColor) ?? RGB(white: 0) }
        // What a hop keeps, of the light's color on the canvas (`ReachStyle.strength`).
        let whole = rgb(light).over(Swatch.canvas[dark: true], alpha: 0.6), drawn = rgb(lit)
        expectClose(drawn.red, whole.red, within: 0.03)
        expectClose(drawn.blue, whole.blue, within: 0.03)
    },
    test("a link to a file at its title, or at a heading it doesn't have, lights as one to the file: it, and on from it") {
        for anchor in ["flour", "nowhere"] {
            let board = try SkillBoard(main.replacingOccurrences(of: "[flour.md](flour.md)", with: "[flour.md](flour.md#\(anchor))"))
            let editor = board.editor
            editor.transact { $0.update(board.flour, as: SkillFile.self) { $0.props.text = "# Flour\n\nSee [ovens.md](ovens.md).\n\n## Storing\n\nIn tins.\n" } }
            board.h.wait(200)
            try board.hover(try board.row("Dough", of: board.page))
            expectEqual(board.lit, ["flour.md →", "ovens.md →"], anchor)
            expectEqual(try board.arrows(), ["SKILL.md > flour.md →", "flour.md > ovens.md →"], anchor)
        }
        // Beside one to a heading it has, in the same section: both arrows are lit where they leave their lines.
        let board = try SkillBoard("# Baking\n\n## Dough\n\nThe table is in [flour.md](flour.md#flour).\n\nKept as in [storing](flour.md#storing).\n\n## Baking\n\nHot.\n")
        let editor = board.editor
        editor.transact { $0.update(board.flour, as: SkillFile.self) { $0.props.text = "# Flour\n\nStrong.\n\n## Storing\n\nIn tins.\n" } }
        board.h.wait(200)
        try board.hover(try board.row("Dough", of: board.page))
        let picture = renderBitmap(editor, size: CGSize(width: 1400, height: 1000), scale: 2, dark: true)
        let x = editor.camera.toView(CGPoint(x: try require(editor.shapeContext.frame(of: board.page)).maxX + 5, y: 0)).x
        for line in ["The table is in flour.md.", "Kept as in storing."] {
            let rect = try board.rect(line), top = editor.camera.toView(rect.origin).y
            _ = try extent(picture, across: x...x + 1, down: top...top + rect.height, where: hasColor)
        }
    },
    test("a section row's band, under the pointer and at a light's far end, is the same, with its letters in its middle") {
        let board = try SkillBoard()
        let dough = try board.row("Dough", of: board.page)
        let part = try require(board.editor.shapeContext.geometry(of: board.page)?.parts.frame(try require(dough.part)))
        let left = board.editor.camera.toView(part.rect.origin).x
        let around = board.editor.camera.toView(part.rect.origin).y - 2...board.editor.camera.toView(CGPoint(x: 0, y: part.rect.maxY)).y + 1
        @MainActor func drawn() -> NSBitmapImageRep { renderBitmap(board.editor, size: CGSize(width: 1200, height: 900), scale: 2) }
        // The capital that starts it, before anything is lit: in from the card's side, past its chevron.
        let capital = try extent(drawn(), across: left + 29...left + 38, down: around) { $0.brightnessComponent < 0.5 }
        let letters = (capital.top + capital.bottom) / 2
        // Clear of its name and its count, where only a band or a ring has a color.
        @MainActor func band() throws -> (top: CGFloat, bottom: CGFloat) {
            try extent(drawn(), across: left + 200...left + 210, down: around, where: hasColor)
        }
        try board.hover(dough)
        let pointed = try band()
        try board.hover(PartAddress(board.flour))
        let far = try band()
        // The ring's line reaches a little past the band it's round.
        expect(far.top <= pointed.top && far.bottom >= pointed.bottom, "\(far) round \(pointed)")
        expectClose(far.top, pointed.top, within: 1)
        expectClose(far.bottom, pointed.bottom, within: 1)
        for band in [pointed, far] { expectClose((band.top + band.bottom) / 2, letters, within: 0.75) }
    },
    test("a section opened, hovered and closed: the lights and the arrows are on the right rows throughout, and after it the board is as it was") {
        let board = try SkillBoard()
        let editor = board.editor, codec = BoardCodec(registry: editor.registry)
        var below = ShapeRecord(StickyNote(frame: CGRect(x: 24, y: try require(editor.shapeContext.frame(of: board.page)).maxY + 60, width: 200, height: 200), text: "Under"))
        below[TitleProperty.self] = "under"
        editor.transact { $0.insert(below) }
        editor.put([below.id], in: board.skill)
        board.h.wait(400)
        editor.undoHistory.seal()
        let was = try codec.encode(editor.document), shut = try board.rect("Baking")
        @MainActor func top() -> CGFloat? { editor.shapeContext.frame(of: below.id)?.minY }
        let noted = top()

        board.h.click(at: try board.point(try board.row("Dough", of: board.page)))
        board.h.wait(400)
        expect(try board.rect("Baking").minY > shut.minY + 100, "Dough's lines are between them")
        expect(top()! > noted!, "what's under the page made room")
        try board.hover(try board.row("Baking", of: board.page))
        expectEqual(editor.hoveredRow, try board.row("Baking", of: board.page))
        expectEqual(board.lit, ["ovens.md →"])
        expectEqual(try board.arrows(), ["SKILL.md > ovens.md →"])
        expectClose(try board.departure(), try board.rect("Baking").midY, within: 1)
        try board.hover(try board.row("Dough", of: board.page))
        expectEqual(board.lit, ["flour.md →", "ovens.md →"])
        // Open, its arrow leaves the line that names the file, among its own.
        let leaves = try board.departure()
        let (dough, baking) = (try board.rect("Dough"), try board.rect("Baking"))
        expect(leaves > dough.maxY && leaves < baking.minY, "\(leaves)")
        try board.hover(PartAddress(board.flour))
        expectEqual(board.lit, ["ovens.md →", "← SKILL.md", "← SKILL.md#Dough"])
        expectEqual(try board.arrows(), ["flour.md > ovens.md →", "← SKILL.md > flour.md"])

        board.h.click(at: try board.point(try board.row("Dough", of: board.page)))
        board.h.move(to: CGPoint(x: 1900, y: 1300))
        board.rest()
        board.h.wait(400)
        expectEqual(board.lit, [])
        expectEqual(try board.rect("Baking"), shut)
        expectEqual(top(), noted)
        expectEqual(String(decoding: try codec.encode(editor.document), as: UTF8.self), String(decoding: was, as: UTF8.self))
        try board.hover(try board.row("Baking", of: board.page))
        expectEqual(board.lit, ["ovens.md →"])
        expectClose(try board.departure(), try board.rect("Baking").midY, within: 1)
    },
    test("a prompt that tries the skill still lights with it once its answer has been typed in") {
        let board = try SkillBoard()
        let editor = board.editor
        var prompt = ShapeRecord(PromptCard(frame: CGRect(x: 1250, y: 40, width: 380, height: 200), text: "Bake a loaf"))
        prompt[TitleProperty.self] = "loaf"
        editor.transact {
            $0.insert(prompt)
            _ = $0.join(prompt.id, to: board.skill, by: editor.registry)
        }
        board.model.queue(script: [.text("Keep it warm."), .end(.endTurn)])
        try require(editor.promptParts?.runs).run([prompt.id])
        @MainActor func half(_ words: String) -> ShapePart? { editor.shapeParts(of: prompt.id).first { $0.title.hasPrefix("Claude: \(words)") } }
        spinRunLoop(until: { board.h.wait(50); return half("Keep it warm.") != nil }, timeout: 10)
        try require(half("Keep it warm.")).press(editor)
        let view = try require(try require(editor.makeEditingView()).firstResponder as? NSTextView)
        view.selectAll(nil)
        view.insertText("Keep it cool.", replacementRange: NSRange(location: NSNotFound, length: 0))
        view.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        board.h.wait(400)
        expect(half("Keep it cool., edited") != nil, "\(editor.shapeParts(of: prompt.id).map(\.title))")
        editor.selectedShapeIDs = []
        let edge = try require(editor.shapeContext.geometry(of: board.skill)?.bounds)
        board.h.move(to: editor.camera.toView(CGPoint(x: edge.minX + 3, y: edge.midY)))
        board.rest()
        expectEqual(editor.hovered, board.skill)
        expect(board.lit.contains("loaf →"), "\(board.lit)")
        board.h.hold(.option)
        try board.hover(PartAddress(prompt.id))
        expect(board.lit.contains("← baking"), "\(board.lit)")
    },
    test("the pointer going down a long page reads it once, not at every point it passes") {
        let long = "# Baking\n\n" + (1...150).map { "## Loaf \($0)\n\n\(filler("Loaf \($0)"))\nSee [flour.md](flour.md).\n\n" }.joined()
        let board = try SkillBoard(long)
        let editor = board.editor, record = try require(editor.document[board.page]?.typed(as: SkillFile.self))
        // What one reading costs: of the same page with a letter more, which nothing has read.
        var other = record
        let once = try require((1...3).map { _ -> Duration in
            other.props.text += "a"
            return threadCPUTime { _ = editor.registry.pointedRows(of: AnyShapeRecord(other)) }
        }.min())
        let card = try require(editor.shapeContext.frame(of: board.page))
        board.h.move(to: editor.camera.toView(CGPoint(x: card.midX, y: card.minY + 60)))
        var rows: Set<PartAddress> = []
        let moves = try require((1...3).map { _ in
            threadCPUTime {
                for y in 0..<60 {
                    board.h.move(to: editor.camera.toView(CGPoint(x: card.midX, y: card.minY + 60 + CGFloat(y) * 8)))
                    if let row = editor.hoveredRow { rows.insert(row) }
                }
            }
        }.min())
        expect(rows.count > 5, "\(rows.count)")
        expect(moves < once * 16, "60 moves took \(moves), one reading \(once)")
    },
    test("X keeps a section's lights, pressed while the pointer is on it or the keys are") {
        let board = try SkillBoard()
        let pin = try require(board.editor.pin), baking = try board.row("Baking", of: board.page)
        try board.hover(baking)
        expect(board.h.key("x"))
        expectEqual(pin.pinned, baking)
        board.h.move(to: CGPoint(x: 1900, y: 1300))
        board.rest()
        board.h.wait(400)
        expect(board.lit.contains("ovens.md →"))
        expectEqual(try board.arrows(), ["SKILL.md > ovens.md →"])
        board.h.escape()
        expectEqual(pin.pinned, nil)
        board.rest()
        board.h.wait(400)
        // By keys: the card selected, Tab to the section, X.
        board.editor.selectedShapeIDs = [board.page]
        let part = try require(board.editor.shapeParts(of: board.page).first { $0.row == baking.part }, "\(board.editor.shapeParts(of: board.page).map(\.title))")
        expect(board.editor.focusPart(part.id, of: board.page))
        expect(board.h.key("x"))
        expectEqual(pin.pinned, baking)
        expectEqual(board.editor.accessibleName(of: baking)?.contains("Baking"), true)
    },
    test("a line pinned and out of the view is called by what it reads as, its links by their labels") {
        let board = try SkillBoard("# Baking\n\n## Dough\n\nFrom é to [the flour](flour.md#storing), and the [ovens](ovens.md).\n")
        let line = try board.row("From é to the flour, and the ovens.", of: board.page), rect = try board.rect("From é to the flour, and the ovens.")
        // On its words, clear of its links' pills.
        board.h.move(to: board.editor.camera.toView(CGPoint(x: rect.minX + 24, y: rect.midY)))
        board.rest()
        expect(board.h.key("x"))
        expectEqual(board.editor.pin?.pinned, line)
        board.h.move(to: CGPoint(x: 1900, y: 1300))
        board.editor.camera = Camera(origin: CGPoint(x: 5000, y: 5000), zoom: 1)
        board.h.wait(400)
        expectEqual(board.editor.pin?.mark?.name, "From é to the flour, and the ovens. in SKILL.md")
    },
    test("⌘ numbers what's one step from the page, and lights the arrows to them") {
        let board = try SkillBoard()
        board.editor.selectedShapeIDs = [board.page]
        board.h.move(to: CGPoint(x: 1900, y: 1300))
        board.h.hold(.command)
        board.h.wait(400)
        spinRunLoop(until: { board.h.wait(0); return board.editor.hops?.isAsking == false })
        board.h.wait(0)
        expectEqual(Set(board.editor.hops?.shown.flatMap(\.shapes).map(board.name) ?? []), ["flour.md", "ovens.md"])
        expectEqual(try board.arrows(), ["SKILL.md > flour.md →", "SKILL.md > ovens.md →"])
    },
    test("the queries the canvas skill gives for a page's links find what it says they do") {
        let board = try SkillBoard()
        let page = try String(contentsOf: URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".claude/skills/canvas/reference/query.md"), encoding: .utf8)
        for (says, finds) in [("` finds the files a page points at", ["flour.md", "ovens.md"]), ("` the pages that point at something", ["SKILL.md", "flour.md"])] {
            let before = try require(page.range(of: says), says).lowerBound
            let query = String(try require(page[..<before].split(separator: "`").last))
            let answer = try awaitResult { [queries = try require(board.editor.queries)] in await queries.matches([QueryMatchRequest(query)]) }
            expectEqual(Set(try require(answer.first).get().ids.map(board.name)), Set(finds), query)
        }
    },
    test("a prompt that tries the skill lights with it, and a note pulled into a section with the section") {
        let board = try SkillBoard(main + "\n## Notes\n\n<!--pull:a1-->\n\(filler("Noting"))")
        let editor = board.editor
        var prompt = ShapeRecord(PromptCard(frame: CGRect(x: 1250, y: 40, width: 380, height: 200), text: "Bake a loaf"))
        prompt[TitleProperty.self] = "loaf"
        var note = ShapeRecord(StickyNote(frame: CGRect(x: 1250, y: 500, width: 200, height: 200), text: "Proof it twice"))
        note[TitleProperty.self] = "proofing"
        editor.transact {
            $0.insert(prompt)
            $0.insert(note)
            _ = $0.join(prompt.id, to: board.skill, by: editor.registry)
            $0.update(board.page) { $0[FormulasProperty.self] = ShapeFormulas(["$pull:a1": KeptFormula(FormulaText(#"{"proofing"}"#, names: ["proofing": note.id]))]) }
        }
        board.h.wait(1000)
        // The skill's own card, by its edge: between its files.
        let edge = try require(editor.shapeContext.geometry(of: board.skill)?.bounds)
        board.h.move(to: editor.camera.toView(CGPoint(x: edge.minX + 3, y: edge.midY)))
        board.rest()
        expectEqual(editor.hovered, board.skill)
        expect(board.lit.contains("loaf →"), "\(board.lit)")
        // What points to the prompt, with ⌥ as any shape's.
        board.h.hold(.option)
        try board.hover(PartAddress(prompt.id))
        expect(board.lit.contains("← baking"), "\(board.lit)")
        board.h.hold([])
        try board.hover(try board.row("Notes", of: board.page))
        expectEqual(board.lit, ["proofing →"])
        try board.hover(PartAddress(note.id))
        expect(board.lit.isSuperset(of: ["← SKILL.md", "← SKILL.md#Notes"]), "\(board.lit)")
    },
])
