import AppKit
import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import CoreGraphics
import DetailPanel
import Foundation
import Geometry
import Scheduling
import Selection
import SlashCommands
import TestKit
import Titles

/// A day with a block on it, in view and selected.
@MainActor
private struct PutOnDesk {
    let world: CalendarWorld
    let h: EditorHarness
    let block: ShapeID
    var editor: CanvasEditor { h.editor }

    init(_ times: String = "14:00-15:30", calendars: [CalendarName] = [Week.work, Week.home], access: CalendarAccess = .allowed, on: CalendarName? = nil) throws {
        world = try CalendarWorld(calendars: calendars, access: access)
        h = world.open(world.file())
        h.editor.turn(CalendarKit.self, on: true)
        block = world.block("Write the memo", times, of: h)
        world.settle()
        h.editor.camera = Camera(origin: CGPoint(x: 0, y: 1000), zoom: 1)
        if let on {
            h.editor.calendar!.putOn(on, [block])
            world.settle()
        }
        h.editor.selection = block
    }

    /// Where a person finds the pill, in the view; nil where there's none.
    var pill: CGRect? {
        guard let rect = part?.rect else { return nil }
        return CGRect(origin: editor.camera.toView(rect.origin), size: CGSize(width: rect.width * editor.camera.zoom, height: rect.height * editor.camera.zoom))
    }
    var part: ShapePart? { editor.shapeParts(of: block).first { $0.title.contains("Calendar") } }
    var frame: CGRect { editor.shapeContext.frame(of: editor.document[block]!)! }
    /// The menu a click on the pill opens.
    func click() throws -> NSMenu {
        let pill = try require(pill)
        h.click(at: CGPoint(x: pill.midX, y: pill.midY))
        let menu = try require(editor.menuToPopUp?.menu)
        editor.menuDidPopUp()
        return menu
    }
    var lines: [DetailStatus] { editor.detailPanel!.statuses(for: editor.document[block]!) }
    var line: String? { lines.first { $0.text == "Calendar" }?.actions.first?.title }
}

@MainActor let putOnTests = Suite("Put on Calendar", [
    test("A pill beside the block selected opens the calendars, and once it's on one says which") {
        let desk = try PutOnDesk()
        expectEqual(desk.part?.title, "Put on Calendar")
        let pill = try require(desk.pill), frame = desk.frame
        expectEqual(pill.minX, frame.maxX + 12)
        expectEqual(pill.minY, frame.minY - 1000)
        expectEqual(try desk.click().outline, ["Work", "Home"])
        expectEqual(desk.editor.selectedShapeIDs, [desk.block], "a click on it is no click on the canvas")
        try desk.click().choose("Work")
        desk.world.settle()
        expectEqual(desk.world.listed, ["Write the memo Work 0 14:00-15:30"])
        expectEqual(desk.part?.title, "Calendar, Work")
        expectEqual(try desk.click().outline, ["✓ Work", "Home", "—", "Take Off Calendar"])
        try desk.click().choose("Home")
        desk.world.settle()
        expectEqual(desk.world.listed, ["Write the memo Home 0 14:00-15:30"])
        try desk.click().choose("Take Off Calendar")
        desk.world.settle()
        expectEqual(desk.world.listed, [])
        expectEqual(desk.editor.undoHistory.undoName, "Take Off Calendar")
    },
    test("It's there for one block alone, with nothing under way, near enough to read, and on a day that isn't over") {
        let desk = try PutOnDesk(), other = desk.world.block("Other", "16:00-17:00", of: desk.h)
        expect(desk.pill != nil)
        desk.editor.selectedShapeIDs = [desk.block, other]
        expect(desk.pill == nil)
        desk.editor.selection = desk.block
        let grip = CGPoint(x: desk.frame.midX, y: desk.frame.midY - 1000)
        desk.h.press(at: grip)
        desk.h.drag(to: CGPoint(x: grip.x, y: grip.y + 40))
        expect(desk.pill == nil, "while it's dragged")
        desk.h.escape()
        desk.h.release()
        expect(desk.pill != nil)
        desk.h.zoom(to: 0.1)
        expect(desk.pill == nil)
        desk.h.zoom(to: 1)
        desk.editor.turn(CalendarKit.self, on: false)
        expect(desk.pill == nil && desk.line == nil, "with the kit off")
        desk.editor.turn(CalendarKit.self, on: true)
        expect(desk.pill != nil)
        desk.world.wake(at: Week.at(Week.monday + 1, "09:00"))
        expect(desk.pill == nil)
        expectEqual(desk.line, nil)
    },
    test("With no room to the right it's under the block's foot, and it stays in view while the block is") {
        let desk = try PutOnDesk()
        desk.editor.viewportDidResize(to: CGSize(width: desk.frame.maxX + 60, height: 700))
        let under = try require(desk.pill)
        expectEqual(under.minY, desk.frame.maxY - 1000 + 9)
        expectEqual(under.maxX, desk.frame.maxX)
        desk.editor.viewportDidResize(to: CGSize(width: 900, height: 700))
        desk.editor.camera.origin.y = desk.frame.midY
        expectEqual(try require(desk.pill).minY, 8)
        desk.editor.camera.origin.y = desk.frame.maxY + 10
        expect(desk.pill == nil)
    },
    test("Beside a short block it's clear of the dot an arrow is drawn from") {
        let desk = try PutOnDesk("14:00-14:30")
        expectEqual(try require(desk.pill).minX, desk.frame.maxX + 28)
    },
    test("Its panel says which calendar it's on, with the same calendars, and what one wouldn't take") {
        let desk = try PutOnDesk()
        expectEqual(desk.line, "None")
        let menu = try require(desk.lines.first { $0.text == "Calendar" }?.actions.first?.menu)
        expectEqual(menu.map(\.title), ["Work", "Home"])
        menu[0].perform()
        desk.world.settle()
        expectEqual(desk.line, "Work")
        expectEqual(desk.lines.first { $0.text == "Calendar" }?.actions.first?.menu?.map { "\($0.isOn) \($0.title)" }, ["true Work", "false Home", "false Take Off Calendar"])
        desk.world.source.refuses = true
        desk.world.edit(desk.block, in: desk.h) { $0[SlotProperty.self] = Slot("09:00-10:00") }
        expect(desk.lines.contains { $0.text == "Work didn’t take the change" && $0.tone == .warning }, "\(desk.lines.map(\.text))")
    },
    test("The context menu and the slash commands offer the same, for several at once too") {
        let desk = try PutOnDesk(), other = desk.world.block("Other", "16:00-17:00", of: desk.h)
        desk.editor.selectedShapeIDs = [desk.block, other]
        let menu = try require(desk.h.secondaryClick(at: CGPoint(x: desk.frame.midX, y: desk.frame.midY - 1000)))
        let lines = menu.outline, at = try require(lines.firstIndex(of: "Put on Calendar ▸"), "\(lines)")
        expectEqual(Array(lines[at...].prefix(3)), ["Put on Calendar ▸", "  Work", "  Home"])
        expect(!lines.contains("Take Off Calendar"))
        try menu.choose("Put on Calendar", "Home")
        desk.world.settle()
        expectEqual(desk.world.listed, ["Other Home 0 16:00-17:00", "Write the memo Home 0 14:00-15:30"])
        expectEqual(desk.editor.undoHistory.undoName, "Put on Calendar")

        let commands = try require(desk.editor.slashCommands), target = SlashTarget.selection([desk.block])
        let put = try require(commands.command(named: "put-on-calendar", for: target))
        expectEqual(put.choices().map(\.title), ["Work", "Home"])
        expect(commands.run("put-on-calendar", for: target, choosing: put.choices()[0]))
        desk.world.settle()
        expectEqual(desk.world.listed, ["Other Home 0 16:00-17:00", "Write the memo Work 0 14:00-15:30"])
        expect(commands.run("take-off-calendar", for: .selection([desk.block, other]), with: SlashArguments("")))
        desk.world.settle()
        expectEqual(desk.world.listed, [])
        expect(commands.command(named: "take-off-calendar", for: target) == nil)
        let loose = desk.world.put(on: nil, of: desk.h)
        expect(commands.command(named: "put-on-calendar", for: .selection([loose])) == nil)
    },
    test("Two calendars of one name say whose they are, one that takes nothing isn't listed, and with none there's nothing to pick") {
        let mine = CalendarName(id: "1", title: "Work", color: "#1BADF8", account: "iCloud"), google = CalendarName(id: "2", title: "Work", color: "#63DA38", account: "Google")
        let team = CalendarName(id: "3", title: "Team", color: "#CC73E1", isWritable: false)
        let desk = try PutOnDesk(calendars: [mine, google, team])
        expectEqual(try desk.click().outline, ["Work (iCloud)", "Work (Google)"])
        let none = try PutOnDesk(calendars: [team])
        expect(none.pill == nil)
        expectEqual(none.line, nil)
    },
    test("Without access there's a way to give it, and nothing else") {
        let desk = try PutOnDesk(access: .refused)
        expectEqual(try desk.click().outline, ["Calendar Access…"])
        try desk.click().choose("Calendar Access…")
        expectEqual(desk.world.pages, [CalendarHub.settingsPage])
        expectEqual(desk.lines.first { $0.text == "Calendar" }?.actions.first?.menu?.map(\.title), ["Calendar Access…"])
    },
    test("One on a calendar has its color down the left, and says so; with others asked to it there's nothing to pick") {
        let desk = try PutOnDesk()
        let edge = CGPoint(x: desk.frame.minX + 2, y: desk.frame.midY - 1000)
        @MainActor func color() -> NSColor? { renderBitmap(desk.editor, size: CGSize(width: 900, height: 700)).colorAt(x: Int(edge.x), y: Int(edge.y))?.usingColorSpace(.deviceRGB) }
        let plain = color()
        desk.editor.calendar!.putOn(Week.work, [desk.block])
        let blue = try require(color())
        expect(plain != blue && blue.blueComponent > blue.redComponent + 0.3, "\(blue)")
        desk.world.settle()
        let said = desk.editor.accessibleDescription(of: desk.block)
        expect((said?.label ?? "").contains("on Work"), "\(String(describing: said))")
        desk.world.change { $0.events[0].people = [EventPerson(name: "Sam Okafor", answer: .waiting)] }
        expect(desk.pill == nil)
        expect(desk.lines.contains { $0.text == "On Work" && $0.actions.isEmpty }, "\(desk.lines.map(\.text))")
    },
])
