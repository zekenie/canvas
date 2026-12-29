import AppKit
import Boards
import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import ContextMenus
import Geometry
import CoreGraphics
import Foundation
import Keyboard
import Scheduling
import Selection
import SlashCommands
import TestKit

/// Plain stand-ins for the day's and the meetings' cards, which are another part's to draw.
@MainActor
struct PlainDay {}
extension PlainDay: BoardOwning {
    func render(_ shape: ShapeRecord<DayCard>, in context: RenderContext) {
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: shape.frame, xRadius: 8, yRadius: 8).fill()
        guard let day = shape.props.day else { return }
        (DayWords.day(day) as NSString).draw(at: CGPoint(x: shape.frame.minX + 8, y: shape.frame.minY + 8),
                                             withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor])
    }
}

@MainActor
struct PlainMeeting {}
extension PlainMeeting: BoardOwning {
    func render(_ shape: ShapeRecord<MeetingCard>, in context: RenderContext) {
        NSColor.systemBlue.blended(withFraction: 0.55, of: .windowBackgroundColor)!.setFill()
        let path = NSBezierPath(roundedRect: shape.frame, xRadius: 8, yRadius: 8)
        path.fill()
        NSColor.systemBlue.setStroke()
        path.stroke()
        (shape.props.name as NSString).draw(at: CGPoint(x: shape.frame.minX + 12, y: shape.frame.minY + min(8, max(0, (shape.frame.height - 16) / 2))),
                                             withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor.labelColor])
    }
}

struct PlainCards: CanvasPlugin {
    var id: PluginID { "plain-calendar-cards" }
    func register(into registrar: inout PluginRegistrar) {
        registrar.shape(PlainDay()) { $0.opensBoard(placeholder: "Day", systemImage: "calendar") }
        registrar.shape(PlainMeeting()) { _ in }
        registrar.dayHours()
        registrar.today()
    }
}

@MainActor
struct Days {
    let harness: EditorHarness
    let hub: CalendarHub
    var editor: CanvasEditor { harness.editor }
    var board: CalendarBoard { editor.calendar! }

    /// A file of `count` days from the week's Monday, now at `day` and `clock`, with meetings on the Monday, or none.
    init(count: Int = 1, now day: CivilDay = Week.monday, clock: String = "10:12", meetings: [(String, String?)] = [],
         heard: Date? = nil, access: CalendarAccess = .allowed, view: CGSize = CGSize(width: 1000, height: 900)) throws {
        let moment = Week.at(day, clock), zone = Week.zone
        let hub = CalendarHub(source: PretendCalendar(access: access), clock: { moment }, zone: { zone }, open: { _ in })
        self.hub = hub
        let span = CalendarSpan(first: Week.monday, count: count, heard: heard)
        var root: [AnyShapeRecord] = [], boards: [ShapeID: CanvasDocument] = [:]
        if count > 1 {
            root = span.days.map { AnyShapeRecord(ShapeRecord(id: CalendarID.day($0), DayCard(frame: WeekLayout.frame(of: $0, in: span), day: $0))) }
        }
        let frames = DayLayout.frames(of: meetings.map { MeetingTime(day: Week.monday, slot: $0.1.flatMap { Slot($0) }) })
        let cards = zip(meetings, frames).map { meeting, frame in
            AnyShapeRecord(ShapeRecord(id: ShapeID(), MeetingCard(frame: frame, name: meeting.0,
                                                                            when: MeetingTime(day: Week.monday, slot: meeting.1.flatMap { Slot($0) }))))
        }
        if count == 1 { root = cards } else if !cards.isEmpty { boards[CalendarID.day(Week.monday)] = CanvasDocument(shapes: cards) }
        var file = CanvasFile(root: CanvasDocument(shapes: root), children: boards)
        file[CalendarSpanProperty.self] = span
        harness = try EditorHarness(plugins: [KeyboardPlugin(), SelectionPlugin(), SlashCommandsPlugin(), ContextMenusPlugin(), BoardsPlugin(), SchedulingPlugin(),
                                              CalendarPlugin(hub: hub), PlainCards()], file: file)
        editor.viewportDidResize(to: view)
        editor.setOnScreen(true)
        // Until the hub knows whether it may read, and has.
        let scheduler = harness.scheduler
        spinRunLoop(until: {
            scheduler.advance(by: .milliseconds(100))
            return hub.access != nil && !hub.isAtWork
        })
    }

    var mondayBoard: BoardID { BoardID(owner: CalendarID.day(Week.monday)) }
}
