import Calendars
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Find
import Foundation
import GitHub
import LanguageModels
import Scheduling
import Selection
import ShippedTesting
import Subboards
import TestKit
import Titles

// A subboard with a time as shipped: a day's file with its meetings, pull requests an agent puts on the subboard's board, and what the card there
// says of them, an agent reads of it and Find finds of it.

private let zone: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .gmt
    return calendar
}()
private let monday = CivilDay("2026-12-28")!

private func meeting(_ title: String, _ hour: Double, minutes: Int = 60) -> CalendarEvent {
    let start = monday.start(in: zone).addingTimeInterval(hour * 3600)
    return CalendarEvent(key: EventKey(title.lowercased()), calendar: CalendarName(id: "w", title: "Work", color: "#1BADF8"), title: title,
                         start: start, end: start.addingTimeInterval(Double(minutes) * 60), place: nil)
}

/// The file of a day, its meetings on it, on a made-up calendar and a made-up GitHub.
@MainActor private final class Day {
    let h: EditorHarness
    private let source: PretendCalendar, hub: CalendarHub
    var editor: CanvasEditor { h.editor }

    init() throws {
        source = PretendCalendar(calendars: [CalendarName(id: "w", title: "Work", color: "#1BADF8")],
                                 events: [meeting("Webhooks design", 14), meeting("Standup", 10, minutes: 15), meeting("Interview: Priya", 11, minutes: 45)])
        let now = monday.start(in: zone).addingTimeInterval(8 * 3600)
        let hub = CalendarHub(source: source, clock: { now }, zone: { zone }, open: { _ in })
        self.hub = hub
        h = EditorHarness {
            ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, model: ScriptedLanguageModel(), gitHub: everyFaceOfGitHub(), calendar: hub)
        }
        editor.start(try require(editor.registry.newFiles.first { $0.title == "Today" }?.file?()))
        editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
        editor.setOnScreen(true)
        settle { self.editor.document.shapes.contains { $0.kind == MeetingCard.kind } }
    }

    func settle(until done: () -> Bool, file: StaticString = #fileID, line: UInt = #line) {
        for _ in 0..<50 where !done() {
            h.scheduler.advance(by: .seconds(1))
            settleRunLoop()
        }
        expect(done(), "it never came", file: file, line: line)
    }

    func rows(_ query: String) throws -> [JSON] {
        let editor = editor
        return try awaitResult { try await editor.registry.hostCommands.run("query", ["query": .string(query)], editor) }["rows"]?.arrayValue ?? []
    }

    func spoken(_ id: ShapeID) -> String { editor.accessibleDescription(of: id)?.value ?? "" }
}

/// A subboard and, in a run of its own, what goes on its board.
@MainActor private func drawReviews(on editor: CanvasEditor) throws -> JSON {
    let answer = try drawnInProcess(#"subboard "Reviews" time-slot: "15:15-16:30""#, on: editor)
    _ = try drawnInProcess(reviews, on: editor)
    return answer
}

private let reviews = """
pull-request "acme/shop#431" in "Reviews"
pull-request "acme/shop#447" in "Reviews" below "acme/shop#431"
sticky-note "Ask sam about the queue" in "Reviews" below "acme/shop#447"
"""

@MainActor let subboardSlotShippedTests = Suite("A subboard with a time, as shipped", [
    test("an agent sets a time aside and puts pull requests in it: the card is on the hours, says each as GitHub has it, and a query reads its time and what it holds") {
        let day = try Day()
        let answer = try drawReviews(on: day.editor)
        expect((answer["warnings"]?.arrayValue ?? []).isEmpty, "\(answer["warnings"] ?? .null)")
        let sub = try require(day.editor.document.shapes.first { $0.kind == Subboard.kind })
        expectEqual(sub[SlotProperty.self], Slot("15:15-16:30"))
        let frame = try require(day.editor.shapeContext.frame(of: sub.id)), after = try require(day.editor.document.shapes.first { day.editor.registry.title(of: $0) == "Webhooks design" }?.box)
        expectEqual(frame.size, HourScale.size(of: Slot("15:15-16:30")!))
        expectEqual(frame.minX, after.minX)
        expectEqual(frame.minY - after.minY, 1.25 * HourScale.hour)
        day.settle { day.spoken(sub.id).contains("#431") && !day.spoken(sub.id).contains("acme/shop#447") }
        let said = day.spoken(sub.id).components(separatedBy: ". ")
        expectEqual(said.count, 4, "\(said)")
        expect(said[1].hasPrefix("Add refunds to orders, #431, your turn"), "in the order they were put there: \(said)")
        expect(said[2].hasPrefix("Part 447, #447"), "\(said)")
        expectEqual(said.last, "Ask sam about the queue")
        let row = try require(try day.rows("subboard[time-slot]").first)
        expectEqual(row["title"]?.stringValue, "Reviews")
        expectEqual(try day.rows(#"subboard[title="Reviews"] pull-request"#).count, 2)
        expect(day.editor.titlePillRect(of: sub.id) == nil, "no pill over the slot above")

        _ = try drawnInProcess(#"subboard "Reviews" time-slot: null"#, on: day.editor)
        expectEqual(day.editor.shapeContext.frame(of: sub.id)?.size, Subboard.defaultSize)
    },
    test("⌘F finds its name once, on its card, and what's on its board where it is") {
        let day = try Day()
        _ = try drawReviews(on: day.editor)
        let sub = try require(day.editor.document.shapes.first { $0.kind == Subboard.kind }).id, find = try require(day.editor.find)
        find.open()
        find.query = "reviews"
        while find.isIndexing { day.h.scheduler.advance(by: .zero) }
        _ = try awaitResult { await find.settled() }
        expectEqual(find.texts(of: sub).filter { $0 == "Reviews" }.count, 1)
        let hit = try require(find.currentHit?.hit), ring = try require(find.rects(of: hit, in: sub).first)
        expect(day.editor.shapeContext.frame(of: sub)?.contains(ring) == true)
    },
    test("Return on it opens its board") {
        let day = try Day()
        _ = try drawReviews(on: day.editor)
        let sub = try require(day.editor.document.shapes.first { $0.kind == Subboard.kind }).id
        day.editor.selection = sub
        expect(day.h.key(.return))
        expectEqual(day.editor.board, BoardID(owner: sub))
    },
])
