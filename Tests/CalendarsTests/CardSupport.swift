import Adornments
import AppKit
import Boards
import Calendars
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Connections
import ContextMenus
import DetailPanel
import Draw
import Find
import Keyboard
import Mentions
import Moving
import Queries
import Scheduling
import Selection
import SlashCommands
import SwiftUI
import TableOfContents
import TestKit
import Titles
import Topology
import Validation

/// What the calendar and the clock say in a test, by hand, the pages opened, and a file made of it: the board's reading of the calendar isn't
/// asked.
@MainActor
final class CalendarDesk {
    var now = Week.at(Week.monday, "13:00")
    var events: [ShapeID: CalendarEvent] = [:]
    private(set) var opened: [URL] = []
    private(set) var root: [AnyShapeRecord] = []
    private var boards: [ShapeID: CanvasDocument] = [:]
    private var span = CalendarSpan(first: Week.monday, count: 1)

    /// A meeting's card where a day has it, its details on its board with `on` besides, and what the calendar says of it. `name` is its title
    /// and what its ids are made of.
    func meeting(_ name: String, _ times: String?, day: CivilDay = Week.monday, was: String? = nil, off: MeetingOff? = nil, calendar: CalendarName = Week.work,
                 frame: CGRect? = nil, on: [AnyShapeRecord] = [], known: Bool = true, _ change: (inout CalendarEvent) -> Void = { _ in }) -> AnyShapeRecord {
        let when = MeetingTime(day: day, slot: times.flatMap { Slot($0) }), made = "\(name)/\(when.text)", id = CalendarID.meeting(made: made)
        if known {
            var event = Week.event(name, day, times, calendar: calendar)
            change(&event)
            events[id] = event
        }
        boards[id] = CanvasDocument(shapes: [AnyShapeRecord(ShapeRecord(id: CalendarID.details(made: made), MeetingDetails(frame: MeetingLayout.details, made: made)))] + on)
        return AnyShapeRecord(ShapeRecord(id: id, MeetingCard(frame: frame ?? DayLayout.frames(of: [when], with: [])[0], name: name, when: when,
                                                              was: was.flatMap { MeetingTime($0) }, calendar: calendar.title, calendarColor: calendar.color, off: off,
                                                              event: made, made: made)))
    }

    /// The file is of one day, and this is on it.
    func day(_ shapes: [AnyShapeRecord]) { root += shapes }

    /// The file is of a week, or of so many, and this is on one of its days.
    func week(_ days: [Int: [AnyShapeRecord]], of weeks: Int = 1) {
        span = CalendarSpan(first: Week.monday, count: weeks * 7)
        for offset in 0..<weeks * 7 {
            let day = Week.monday + offset, id = CalendarID.day(day)
            boards[id] = CanvasDocument(shapes: days[offset] ?? [])
            root.append(AnyShapeRecord(ShapeRecord(id: id, DayCard(frame: WeekLayout.frame(of: day, in: span), day: day))))
        }
    }

    func plugins() -> [any CanvasPlugin] {
        let zone = Week.zone
        let hub = CalendarHub(source: PretendCalendar(), clock: { .distantPast }, zone: { zone }, open: { [weak self] in self?.opened.append($0) })
        return kitPlugins(hub, CalendarFacts(now: { [weak self] _ in self?.now ?? .distantPast }, event: { [weak self] id, _ in self?.events[id] })) + [PlansPlugin()]
    }

    func file() -> CanvasFile { CanvasFile(root: CanvasDocument(shapes: root), children: boards) }

    /// 1000 × 800 at 100%, the board's corner at the view's.
    func harness() throws -> EditorHarness {
        let h = try EditorHarness(plugins: plugins(), file: file())
        h.editor.transact { $0.setFileValue(CalendarSpanProperty.self, to: span) }
        h.editor.turn(CalendarKit.self, on: true)
        h.editor.undoHistory.seal()
        h.editor.viewportDidResize(to: CGSize(width: 1000, height: 800))
        return h
    }

    func window() throws -> CalendarWindow { try CalendarWindow(self, span) }
}

/// The kit, reading `hub`, and the owners of what its cards add to.
@MainActor func kitPlugins(_ hub: CalendarHub, _ facts: CalendarFacts? = nil) -> [any CanvasPlugin] {
    [KeyboardPlugin(), SelectionPlugin(), TopologyPlugin(), FixturesPlugin(), DrawPlugin(), AdornmentsPlugin(), DetailPanelPlugin(), ContextMenusPlugin(), SlashCommandsPlugin(),
     TableOfContentsPlugin(), FindPlugin(), ValidationPlugin(), TitlesPlugin(), TitleNamesPlugin(), TitleFindPlugin(), MentionsPlugin(), PortsPlugin(),
     BoardsPlugin(), MovingPlugin(), PathValidationPlugin(), SchedulingPlugin(), QueriesPlugin(), CalendarPlugin(hub: hub), facts.map { CalendarCardsPlugin(facts: $0) } ?? CalendarCardsPlugin()]
}

/// A box can be planned for an hour, as a note can in the app.
private struct PlansPlugin: CanvasPlugin {
    let id: PluginID = "plans"
    func register(into registrar: inout PluginRegistrar) { registrar.optIn(Box.self, to: SlotProperty.self) }
}

@MainActor func box(_ frame: CGRect, slot: String? = nil) -> AnyShapeRecord {
    var record = AnyShapeRecord(ShapeRecord(Box(frame)))
    if let slot { record[SlotProperty.self] = Slot(slot) }
    return record
}

extension EditorHarness {
    /// What the pill over a card says, if there's one.
    func pill(of id: ShapeID) -> AdornmentLabel? { editor.adornmentFrames(of: id).map(\.label).first }

    func frame(of id: ShapeID) throws -> CGRect { try require(editor.shapeContext.geometry(of: id)).bounds }

    /// Whether `words` are on a card, where a person sees them.
    func shows(_ words: String, on id: ShapeID) -> Bool { place(of: words, on: id) != nil }
    func place(of words: String, on id: ShapeID) -> CGRect? { editor.findWords(words, on: id).flatMap { editor.rects(of: $0).first } }
}

/// The canvas and the panel side by side in an unshown window, as the app has them.
@MainActor
final class CalendarWindow {
    let editor: CanvasEditor
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
    let canvas: CanvasView
    let panel: NSView

    init(_ desk: CalendarDesk, _ span: CalendarSpan) throws {
        editor = try CanvasEditor(registry: Registry(plugins: desk.plugins()), file: desk.file(), scheduler: TaskScheduler())
        editor.transact { $0.setFileValue(CalendarSpanProperty.self, to: span) }
        editor.turn(CalendarKit.self, on: true)
        editor.undoHistory.clear()
        window.isReleasedWhenClosed = false
        canvas = CanvasView(editor: editor)
        canvas.frame = CGRect(x: 0, y: 0, width: 1000 - DetailStyle.idealWidth, height: 700)
        let canvas = canvas, window = window
        panel = NSHostingView(rootView: DetailPanelView(editor: editor, onExit: { [weak window, weak canvas] in
            if let canvas { window?.makeFirstResponder(canvas) }
        }))
        panel.frame = CGRect(x: 1000 - DetailStyle.idealWidth, y: 0, width: DetailStyle.idealWidth, height: 700)
        let root = NSView(frame: CGRect(x: 0, y: 0, width: 1000, height: 700))
        root.addSubview(canvas)
        root.addSubview(panel)
        window.contentView = root
        window.makeFirstResponder(canvas)
        window.settle()
    }

    func select(_ id: ShapeID) {
        editor.selectedShapeIDs = [id]
        window.settle()
    }

    /// The panel's words, from the top.
    var words: [String] { panel.controls(.staticText).map { $0.label ?? $0.title ?? "" } }
    /// What VoiceOver says of its rows that are one thing each, from the top.
    var spoken: [String] { [NSAccessibility.Role.group, .staticText, .unknown].flatMap { panel.controls($0) }.sorted { $0.frame.minY < $1.frame.minY }.compactMap(\.label) }
    func button(_ name: String) -> DrawnControl? { panel.controls(.button).first { $0.label == name || $0.title == name } }

    func walk(_ names: [ShapeID: String]) -> KeyWalk {
        let editor = editor, canvas = canvas
        return KeyWalk(window, editor: editor, readers: [.canvas(canvas, selection: { editor.selectedShapeIDs.map { names[$0] ?? "?" } }, part: { editor.focusedPart?.title }, frame: {
            guard let rect = editor.focusedPart?.rect ?? editor.selectionBounds else { return nil }
            return editor.shownFrame(ofWorld: rect, in: canvas)
        })], settle: .runLoop)
    }
}
