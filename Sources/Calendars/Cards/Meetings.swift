import AppKit
import Boards
import Canvas
import Connections
import ContextMenus
import DetailPanel
import Find
import Mentions
import Moving
import Palette
import Publishing
import SwiftUI
import TableOfContents
import Titles

/// A meeting, on the board of its day, at its hours. Its title is on the card, so no pill is over the hour before it; it opens to its own
/// board.
struct MeetingDefinition {}

extension MeetingDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<MeetingCard>, in context: RenderContext) {
        guard let cards = context.service(CalendarCards.self) else { return }
        MeetingDrawing.draw(cards.face(of: shape), cards.glimpse(of: BoardID(owner: shape.id)), in: shape.frame, context)
    }

    func indicatorPath(of shape: ShapeRecord<MeetingCard>, in context: ShapeContext) -> CGPath { MeetingDrawing.path(context.frame(of: shape)) }
}

extension MeetingDefinition: BoardOwning {}

/// Arrows a person drew to it go with it.
extension MeetingDefinition: TakesBoundShapes {}

extension MeetingDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<MeetingCard>, in context: RenderContext) {
        guard let cards = context.service(CalendarCards.self) else { return }
        MeetingDrawing.drawSkeleton(cards.face(of: shape), in: shape.frame, context)
    }
}

/// What the calendar says of a meeting, at the top left of its board.
struct MeetingDetailsDefinition {}

extension MeetingDetailsDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<MeetingDetails>, in context: RenderContext) {
        guard let cards = context.service(CalendarCards.self) else { return }
        DetailsDrawing.draw(cards.face(of: shape.props), in: shape.frame, context)
    }

    func indicatorPath(of shape: ShapeRecord<MeetingDetails>, in context: ShapeContext) -> CGPath { MeetingDrawing.path(context.frame(of: shape)) }
}

extension MeetingDetailsDefinition: TakesBoundShapes {}

/// What a picker offers is the meeting: its details would be a second of the same name.
extension MeetingDetailsDefinition: NeverPublic {}

extension MeetingDetailsDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<MeetingDetails>, in context: RenderContext) {
        guard let cards = context.service(CalendarCards.self) else { return }
        DetailsDrawing.drawSkeleton(cards.face(of: shape.props), in: shape.frame, context)
    }
}

extension CanvasCommand {
    /// A meeting's link: its call joined, or its page opened.
    public static let openMeetingLink: CanvasCommand = "openMeetingLink"
}

enum MeetingTab {}

extension MeetingTab: DetailTab {
    static var title: String { "Meeting" }
    static var order: Order<Self> { .first }
}

extension PluginRegistrar {
    /// The two kinds: their looks, their panel, and the way to a meeting's call. The calendar makes them, and nothing else makes one: neither
    /// has a tool, a command, or a kind that turns into it.
    mutating func meetings() {
        shape(MeetingDefinition()) { meeting in
            meeting.label("Meeting", systemImage: CalendarStyle.meetingSymbol)
            meeting.title(pill: false, contents: false, repeats: true) { CalendarCards.title($0.props) }
            meeting.titlePillLook { _, _ in TitlePillLook(hidesPill: true) }
            meeting.opensBoard(placeholder: "Meeting", systemImage: CalendarStyle.meetingSymbol)
            meeting.takesDrops()
            meeting.mentionable(detail: { $0.props.when.map { DayWords.day($0.day) } }, following: .opens)
            meeting.joinsAnything()
            meeting.contentsRow { meeting, context in
                ContentsLabel(CalendarCards.title(meeting.props), systemImage: CalendarStyle.meetingSymbol, badge: context.service(CalendarCards.self)?.badge(meeting.props))
            }
            meeting.contextMenu { MenuItem(command: .openMeetingLink, in: BoardsMenuGroup.self) }
            meeting.details(header: { $meeting in DetailHeader(CalendarCards.title(meeting), subtitle: $meeting.service(CalendarCards.self)?.when(meeting)) }) {
                DetailSection(in: MeetingTab.self) { $meeting in
                    if let cards = $meeting.service(CalendarCards.self) { MeetingPanel(cards: cards, id: $meeting.shapeID) }
                }
                .named("Meeting")
                .enabledWhileReadOnly()
            }
            meeting.accessibility { meeting, editor in
                guard let cards = editor.service(CalendarCards.self) else { return nil }
                return AccessibleTraits(labelParts: cards.spoken(meeting), value: cards.spokenValue(meeting))
            }
        }
        // Its color wherever it's listed.
        shapeTints { record, _ in record.typed(as: MeetingCard.self).flatMap { RGB(hexString: $0.props.calendarColor) }.map { NSColor($0) } }
        findableTexts("meeting words", of: MeetingCard.self, names: true, texts: { shape, context in
            guard let face = context.service(CalendarCards.self)?.face(of: shape) else { return [] }
            return [FindableText(field: "title", text: face.title)] + (face.place.map { [FindableText(field: "place", text: CardSheet.oneLine($0))] } ?? [])
        }, rects: { shape, field, ranges, context in
            guard let face = context.service(CalendarCards.self)?.face(of: shape) else { return ranges.map { _ in [] } }
            let sheet = MeetingDrawing.sheet(face, shape.frame.size, dark: false)
            return ranges.map { sheet.rects(of: $0, in: field) }
        })
        meetingDetails()
        command(.openMeetingLink, title: "Open Meeting Link", runs: .whenIdle, isEnabled: { $0.editor.meetingLink(of: $0.shapes) != nil }) { subject in
            if let link = subject.editor.meetingLink(of: subject.shapes) { subject.editor.calendar?.hub.open(link.url) }
        }
    }

    private mutating func meetingDetails() {
        shape(MeetingDetailsDefinition()) { details in
            details.label("Meeting Details", systemImage: CalendarStyle.meetingSymbol)
            details.joinsAnything()
            // It's the meeting whose board it's on, which the list is already inside.
            details.contentsRow(when: { _ in false })
            details.contextMenu { MenuItem(command: .openMeetingLink, in: BoardsMenuGroup.self) }
            details.details(header: { $details in
                let meeting = $details.service(CalendarCards.self)?.meeting(of: details)?.props
                return DetailHeader(meeting.map(CalendarCards.title) ?? "Meeting Details", subtitle: meeting.flatMap { $details.service(CalendarCards.self)?.when($0) })
            }) {
                DetailSection(in: MeetingTab.self) { $details in
                    if let cards = $details.service(CalendarCards.self), let meeting = cards.meeting(of: details) { MeetingPanel(cards: cards, id: meeting.id) }
                }
                .named("Meeting")
                .enabledWhileReadOnly()
            }
            details.accessibility { details, editor in
                guard let cards = editor.service(CalendarCards.self), let meeting = cards.meeting(of: details.props) else { return nil }
                let face = cards.face(of: details.props), people = face.people.map { "\(PersonWords.name($0)), \(PersonWords.answer($0).lowercased())" }
                return AccessibleTraits(name: face.title, labelParts: cards.spoken(meeting), value: ([face.place, face.notes].compactMap { $0 } + people).joined(separator: ". "))
            }
        }
        findableTexts("details words", of: MeetingDetails.self, texts: { shape, context in
            guard let face = context.service(CalendarCards.self)?.face(of: shape.props) else { return [] }
            return [FindableText(field: "title", text: face.title)] + (face.place.map { [FindableText(field: "place", text: CardSheet.oneLine($0))] } ?? [])
                + (face.notes.map { [FindableText(field: "notes", text: DetailsDrawing.tidied($0))] } ?? [])
        }, rects: { shape, field, ranges, context in
            guard let face = context.service(CalendarCards.self)?.face(of: shape.props) else { return ranges.map { _ in [] } }
            let sheet = DetailsDrawing.sheet(face, shape.frame.size, dark: false)
            return ranges.map { sheet.rects(of: $0, in: field) }
        })
    }
}
