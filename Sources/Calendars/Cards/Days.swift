import Adornments
import AppKit
import Boards
import Canvas
import CanvasRPC
import Connections
import DetailPanel
import Mentions
import Palette
import Queries
import Selection
import SwiftUI
import TableOfContents
import Titles

/// A day of a week or a sprint, as a card that says what's on it and opens to its hours. Its name is in the pill over it, blue today.
struct DayDefinition {}

extension DayDefinition: ShapeDefinition {
    func render(_ shape: ShapeRecord<DayCard>, in context: RenderContext) {
        guard let cards = context.service(CalendarCards.self) else { return }
        DayDrawing.draw(cards.face(of: shape), in: shape.frame, context)
    }

    func indicatorPath(of shape: ShapeRecord<DayCard>, in context: ShapeContext) -> CGPath { DayDrawing.path(context.frame(of: shape)) }
}

extension DayDefinition: BoardOwning {}

/// Arrows a person drew to it go with it.
extension DayDefinition: TakesBoundShapes {}

extension DayDefinition: CustomSkeleton {
    func renderSkeleton(_ shape: ShapeRecord<DayCard>, in context: RenderContext) {
        guard let cards = context.service(CalendarCards.self) else { return }
        DayDrawing.draw(cards.face(of: shape), in: shape.frame, context, isSkeleton: true)
    }
}

@MainActor
private enum DayPill {
    static let today = AdornmentTint(NSColor(CalendarStyle.todayPill), style: .solid)
    /// White words still read at 4.5:1 on it in the light; softer words on it in the dark.
    static let past = AdornmentTint(NSColor(light: RGB(white: 0.45), dark: RGB(white: 0.2)), ink: NSColor(light: .white, dark: RGB(white: 0.68)), style: .solid)
}

enum DayTab {}

extension DayTab: DetailTab {
    static var title: String { "Day" }
    static var order: Order<Self> { .first }
}

extension PluginRegistrar {
    /// The kind: its look, its name, its panel. The calendar makes a file's days, and `canvas draw` one on any board, by its date: a person
    /// has nowhere to say which day it is.
    mutating func days(_ facts: CalendarFacts) {
        service { CalendarCards(editor: $0, facts: facts) }
        shape(DayDefinition()) { day in
            day.label("Day", systemImage: CalendarStyle.daySymbol)
            day.placedWithoutTool(day.placement(size: WeekLayout.day, minimumSize: DayDrawing.least) { DayCard() }.onlyByPrograms())
            day.resizable(minimumSize: DayDrawing.least)
            day.title(writtenTo: DayCard.dayProperty, contents: false, coverSurface: CalendarStyle.dayFill) { $0.props.day.map(DayWords.day) }
            day.opensBoard(placeholder: "Day", systemImage: CalendarStyle.daySymbol)
            day.mentionable(following: .opens)
            day.joinsAnything()
            day.contentsRow { day, _ in ContentsLabel(day.props.day.map(DayWords.day) ?? "", placeholder: "Day", systemImage: CalendarStyle.daySymbol) }
            day.details(header: { $day in DetailHeader(day.day.map(DayWords.day) ?? "Day") }) {
                DetailSection(in: DayTab.self, when: { $0.day != nil }) { $day in
                    if let cards = $day.service(CalendarCards.self), let date = day.day {
                        if $day.shapeID == CalendarID.day(date) { DayMeetings(cards: cards, day: date) } else { DayPlans(cards: cards, day: $day.shapeID) }
                    }
                }
                .named("Day")
                .enabledWhileReadOnly()
            }
            day.accessibility { day, editor in
                guard let date = day.props.day, let cards = editor.service(CalendarCards.self) else { return nil }
                let blocks = cards.face(of: day).blocks, count = blocks.count { $0.isMeeting && $0.tone != .off }
                // One drawn has no meetings to have none of.
                let said = day.id == CalendarID.day(date) ? count == 0 ? "no meetings" : count == 1 ? "1 meeting" : "\(count) meetings"
                    : blocks.isEmpty ? "nothing planned" : "\(blocks.count) planned"
                let state: String? = switch cards.state(of: date) {
                case .today: "today"
                case .past: "over"
                case .ahead: nil
                }
                return AccessibleTraits(labelParts: [said], states: [state].compactMap { $0 })
            }
        }
        // Its day, which the card keeps, as a date to formulas and queries: `parent.day - 30`, `[day>="2027-06-14"]`.
        liveValues(of: DayCard.kind, from: "Calendar", [LiveValue(DayCard.dayProperty, .date, "which day it is", isKept: true)], prepare: { _ in true }) { card, _ in
            LiveReading(card.typed(as: DayCard.self)?.props.day.map { [DayCard.dayProperty: .string($0.text)] } ?? [:])
        }
        forShapes(adopting: ShapeCapability("of kind \(DayCard.kind)") { $0.kind == DayCard.kind }) { days in
            days.titlePillLook { record, _, context in
                guard let day = record.typed(as: DayCard.self)?.props.day, let cards = context.service(CalendarCards.self) else { return nil }
                return switch cards.state(of: day) {
                case .today: TitlePillLook(tint: DayPill.today)
                case .past: TitlePillLook(tint: DayPill.past)
                case .ahead: nil
                }
            }
        }
    }
}

/// A day's meetings in its panel, by when they are: a click, Return or Space goes to one.
struct DayMeetings: View {
    let cards: CalendarCards
    let day: CivilDay

    var body: some View {
        let _ = cards.observe()
        let meetings = cards.meetings(on: day)
        if meetings.isEmpty {
            Text("No meetings").foregroundStyle(.secondary)
        } else {
            DetailRowList(meetings.map { meeting in DetailRowItem(id: meeting.id, height: DetailRowItem<ShapeID>.height(captionLines: 1)) { cards.go(to: meeting.id) } },
                          label: "Meetings") { item in
                if let meeting = meetings.first(where: { $0.id == item.id }) {
                    let face = cards.face(of: meeting)
                    DetailShapeRow(symbol: CalendarStyle.meetingSymbol, tint: NSColor(face.color), name: face.title, lines: [face.line], dimmed: face.tone != .ahead)
                        .detailRowAccessibility(label: ([face.title] + cards.spoken(meeting)).joined(separator: ", "), activate: item.activate)
                }
            }
        }
    }
}

/// What is planned on a day somebody drew, in its panel, as a calendar's day has its meetings.
struct DayPlans: View {
    let cards: CalendarCards
    let day: ShapeID

    var body: some View {
        let _ = cards.observe()
        let plans = cards.planned(on: day)
        if plans.isEmpty {
            Text("Nothing planned").foregroundStyle(.secondary)
        } else {
            DetailRowList(plans.map { plan in DetailRowItem(id: plan.id, height: DetailRowItem<ShapeID>.height(captionLines: 1)) { cards.go(to: plan.id) } },
                          label: "Planned") { item in
                if let plan = plans.first(where: { $0.id == item.id }) {
                    DetailShapeRow(symbol: plan.symbol ?? CalendarStyle.daySymbol, tint: plan.tint, name: plan.name, lines: [plan.times])
                        .detailRowAccessibility(label: "\(plan.name), \(plan.times)", activate: item.activate)
                }
            }
        }
    }
}

extension MeetingFace {
    /// When it is, on one line: `2:00 – 3:00, was 1:00`; what became of it, for one that's off.
    var line: String { off ?? [times, was].compactMap { $0 }.joined(separator: ", ") }
}
