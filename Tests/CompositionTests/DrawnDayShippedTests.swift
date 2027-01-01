import Calendars
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import CoreGraphics
import Foundation
import Geometry
import LanguageModels
import Palette
import Scheduling
import ShippedTesting
import TestKit
import Titles

// A plan of days drawn by an agent on an ordinary board, as shipped: a trip, its towns frames with their days in them, and what is done each
// day at its time.

@MainActor private final class TripDesk {
    let source = PretendCalendar(calendars: [CalendarName(id: "w", title: "Work", color: "#1BADF8")])
    let h: EditorHarness
    var editor: CanvasEditor { h.editor }

    init() {
        let hub = CalendarHub(source: source, clock: { CivilDay("2027-01-01")!.start(in: .current).addingTimeInterval(9 * 3600) }, open: { _ in })
        h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, model: ScriptedLanguageModel(), calendar: hub) }
        editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        editor.setOnScreen(true)
    }

    @discardableResult func draw(_ script: String) throws -> JSON { try drawnInProcess(script, on: editor) }

    func run(_ command: String, _ parameters: JSON) throws -> JSON {
        let commands = editor.registry.hostCommands
        return try awaitResult { try await commands.run(command, parameters, self.editor) }
    }

    /// The one shape of the file called `title`.
    func shape(_ title: String) throws -> AnyShapeRecord {
        let found = editor.file.everyBoard.flatMap { editor.file[$0].shapes }.filter { editor.registry.title(of: $0) == title }
        expectEqual(found.count, 1, title)
        return try require(found.first)
    }

    func drawTowns() throws {
        try draw("""
        frame "Oakton" size: 520x420
        calendar-day "2027-06-15" in "Oakton"
        calendar-day "2027-06-16" in "Oakton" right of "2027-06-15"
        """)
    }
}

@MainActor let drawnDayShippedTests = Suite("A plan of days an agent draws, as shipped", [
    test("a day is drawn by its date in the frame of a town, on a board of no calendar's, and is called by its name from then on") {
        let desk = TripDesk()
        try desk.drawTowns()
        let town = try desk.shape("Oakton"), first = try desk.shape("Tue 15 Jun"), second = try desk.shape("Wed 16 Jun")
        expectEqual([first, second].map { $0.typed(as: DayCard.self)?.props.day?.text }, ["2027-06-15", "2027-06-16"])
        expectEqual([first, second].map { desk.editor.shapeContext.container(of: $0.id) }, [town.id, town.id])
        let frames = try [first, second].map { try require($0.box) }
        expectEqual(frames[0].minY, frames[1].minY, "level, so their hours are")
        expect(frames[0].maxX < frames[1].minX)
        expectEqual(desk.source.readings, 0, "nobody's calendar is read")

        // Said again, by its date or by its name, it is that day.
        try desk.draw(#"calendar-day "2027-06-15" size: 200x340"#)
        try desk.draw(#"calendar-day "Wed 16 Jun" size: 200x340"#)
        expectEqual(desk.editor.document.shapes.count { $0.kind == DayCard.kind }, 2)
        expectEqual(try [desk.shape("Tue 15 Jun"), desk.shape("Wed 16 Jun")].map { $0.box?.size }, [CGSize(width: 200, height: 340), CGSize(width: 200, height: 340)])
        try desk.draw(#"calendar-day "Tue 15 Jun" title: "2027-06-14""#)
        expectEqual(try desk.shape("Mon 14 Jun").id, first.id)
        let taken = try refusedInProcess(#"calendar-day "Wed 16 Jun" title: "2027-06-14""#, on: desk.editor)
        expectEqual(taken.reason, "duplicate", "two days of one name: \(taken.message)")
        try desk.draw(#"delete "Wed 16 Jun""#)
        expectEqual(desk.editor.document.shapes.count { $0.kind == DayCard.kind }, 1)
    },
    test("what is done on a day goes to its hours at its time, in its color on the day's card, and is moved to another time by it") {
        let desk = TripDesk()
        try desk.drawTowns()
        try desk.draw("""
        subboard "Bus to the Mill" in "Tue 15 Jun" time-slot: "09:30-10:45" color: yellow
        subboard "The Mill" in "Tue 15 Jun" time-slot: "10:45-14:30" color: orange
        """)
        let day = try desk.shape("Tue 15 Jun"), own = BoardID(owner: day.id), village = try desk.shape("The Mill"), bus = try desk.shape("Bus to the Mill")
        expectEqual(desk.editor.file.board(containing: village.id), own)
        let hours = try require(desk.editor.hours(on: own))
        expectEqual([bus, village].map { desk.editor.frame(inFile: $0.id) }, [hours.frame(of: Slot("09:30-10:45")!), hours.frame(of: Slot("10:45-14:30")!)])
        let rep = renderBitmap(desk.editor, size: CGSize(width: 1200, height: 800)), card = try require(day.box)
        @MainActor func color(at minute: CGFloat) -> [Int] {
            // The card's hours are 8 to 18, under the room of one bar.
            let top = card.minY + 30, y = top + (minute / 60 - 8) / 10 * (card.maxY - 8 - top)
            return pixel(rep, at: desk.editor.camera.toView(CGPoint(x: card.minX + 150, y: y)))
        }
        let morning = color(at: 620), noon = color(at: 780), evening = color(at: 1000)
        expect(morning != evening && noon != evening && morning != noon, "\(morning) \(noon) \(evening)")
        try desk.draw(#"subboard "The Mill" in "Tue 15 Jun" time-slot: "11:00-13:00""#)
        expectEqual(desk.editor.frame(inFile: village.id), hours.frame(of: Slot("11:00-13:00")!))
        // Two at one time are side by side, in the order written, and a note drawn with them is beside the hours, on none of them.
        try desk.draw("""
        subboard "Lunch" in "Wed 16 Jun" time-slot: "12:00-13:00"
        sticky-note "Pack" in "Wed 16 Jun" text: "Coins for the lockers"
        subboard "Soup" in "Wed 16 Jun" time-slot: "12:00-13:00"
        """)
        let names = ["Lunch", "Soup", "Pack"]
        let there = try names.map { try require(desk.editor.frame(inFile: desk.shape($0).id), $0) }
        expectEqual(there[0].minY, there[1].minY)
        expect(there[0].maxX < there[1].minX, "\(there)")
        expect(!there[2].intersects(there[0]) && !there[2].intersects(there[1]), "\(there)")
        // One placed beside a time is clear of what else is then, and says what it went past; an evening's, later than the hours drawn so far,
        // is clear of a note too.
        let beside = try desk.draw("""
        subboard "Breakfast" in "Wed 16 Jun" time-slot: "08:00-09:00"
        subboard "Market" in "Wed 16 Jun" time-slot: "08:00-09:00"
        sticky-note "Menu" in "Wed 16 Jun" right of "Breakfast"
        """)
        let market = try require(desk.editor.frame(inFile: desk.shape("Market").id)), menu = try require(desk.editor.frame(inFile: desk.shape("Menu").id))
        expect(!menu.intersects(market), "\(menu) \(market)")
        expect("\(beside)".contains("Market"), "\(beside)")
        try desk.draw("""
        subboard "Parade" in "Wed 16 Jun" time-slot: "19:00-22:00"
        sticky-note "Coat" in "Wed 16 Jun"
        """)
        let lanterns = try require(desk.editor.frame(inFile: desk.shape("Parade").id)), coat = try require(desk.editor.frame(inFile: desk.shape("Coat").id))
        expect(!coat.intersects(lanterns), "\(coat) \(lanterns)")
        // What goes with it is on its own board.
        try desk.draw(#"sticky-note "Ticket" in "The Mill" text: "Pay on the bus""#)
        expectEqual(desk.editor.file.board(containing: try desk.shape("Ticket").id), BoardID(owner: village.id))
    },
    test("a query finds the days and what's on each, and a formula counts a town's") {
        let desk = TripDesk()
        try desk.drawTowns()
        try desk.draw(#"subboard "Harvest Fair" in "Wed 16 Jun" time-slot: "13:00-16:30""#)
        let days = try require(try desk.run("query", ["query": "calendar-day"])["rows"]?.arrayValue)
        expectEqual(Set(days.compactMap { $0["properties"]?["day"]?.stringValue }), ["2027-06-15", "2027-06-16"])
        let planned = try require(try desk.run("query", ["query": #"calendar-day[day="2027-06-16"] subboard"#])["rows"]?.arrayValue)
        expectEqual(planned.map { $0["title"]?.stringValue }, ["Harvest Fair"])
        @MainActor func value(_ formula: String, of query: String? = nil) throws -> JSON? {
            let answer = try desk.run("calculate", query.map { ["query": .string($0), "formula": .string(formula)] } ?? ["formula": .string(formula)])
            return answer["answer"] ?? answer["rows"]?.arrayValue?.first?["answer"]
        }
        expectEqual(try value("max({calendar-day}.day)"), "2027-06-16")
        expectEqual(try value("count(inside)", of: #""Oakton""#), 2, "the nights slept there")
        expectEqual(try value("date(year(parent.day), month(parent.day) - 1, day(parent.day))", of: #""Harvest Fair""#), "2027-05-16", "when its tickets go on sale")
    },
    test("a day with no date, or one no month has, is refused and says how one is written") {
        let desk = TripDesk()
        for script in [#"calendar-day"#, #"calendar-day "Tue 15 Jun""#, #"calendar-day "2027-06-31""#] {
            let error = try refusedInProcess(script, on: desk.editor)
            expectEqual(error.reason, "invalid_value", "\(script): \(error.message)")
            expect("\(error.message) \(error.hint ?? "")".contains("2026-12-28"), "\(script): \(error.message) \(error.hint ?? "")")
        }
        expectEqual(desk.editor.document.shapes.count, 0)
    },
])
