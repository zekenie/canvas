import AppKit
import Canvas
import DetailPanel
import Palette
import Scheduling
import Selection
import SwiftUI

/// A meeting's way in: a call to join, or a page.
struct MeetingLink: Equatable {
    let url: URL
    let isCall: Bool

    /// Whose links are calls.
    private static let calls = ["zoom.us", "zoomgov.com", "meet.google.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com", "whereby.com",
                                "around.co", "meet.jit.si", "chime.aws", "gotomeeting.com", "goto.com", "bluejeans.com", "app.slack.com", "discord.com"]

    /// Nil for anything but a page of the web: an invitation is written by whoever sent it, and opens nothing else on the Mac.
    init?(_ url: URL?) {
        guard let url, ["https", "http"].contains(url.scheme?.lowercased() ?? ""), let host = url.host()?.lowercased(), !host.isEmpty else { return nil }
        self.url = url
        isCall = MeetingLink.calls.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    var title: String { isCall ? "Join" : "Open Link" }
    var symbol: String { isCall ? "video" : "arrow.up.forward.square" }
}

extension CanvasEditor {
    /// The link of the one meeting of `shapes`, its card or its details, if it has one.
    func meetingLink(of shapes: [ShapeID]) -> MeetingLink? {
        guard shapes.count == 1, let record = file.record(shapes[0]), let cards = service(CalendarCards.self) else { return nil }
        let meeting = record.typed(as: MeetingDetails.self).flatMap { cards.meeting(of: $0.props)?.id } ?? (record.kind == MeetingCard.kind ? record.id : nil)
        return meeting.flatMap { MeetingLink(cards.event(of: $0)?.link) }
    }
}

extension CalendarCards {
    /// `Mon 28 Dec, 2:00 – 3:00`, for a panel's header.
    func when(_ meeting: MeetingCard) -> String? { meeting.when.map { DayWords.when($0, in: calendar) } }

    /// Its row's time in the table of contents.
    func badge(_ meeting: MeetingCard) -> String? { meeting.when?.slot.map { DayWords.clock($0.start, in: calendar) } }

    /// A meeting as VoiceOver says it, after its title: `2:00 to 3:00, 4 people, over`.
    func spoken(_ meeting: ShapeRecord<MeetingCard>) -> [String] {
        let face = face(of: meeting), people = event(of: meeting.id)?.people.count ?? 0
        let state: String? = face.off?.lowercasedFirst ?? (face.tone == .over ? "over" : nil)
        return [face.times.isEmpty ? nil : face.times.replacingOccurrences(of: " – ", with: " to "), face.was,
                people == 0 ? nil : people == 1 ? "1 person" : "\(people) people", state].compactMap { $0 }
    }
}

extension String {
    fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

/// A meeting in the panel, from its card or its details, under when it is (the header's): what the calendar has of it now, the notes in full, and its link. None of it is the
/// file's, so none of it is written.
struct MeetingPanel: View {
    let cards: CalendarCards
    /// The meeting's card's.
    let id: ShapeID

    var body: some View {
        let _ = cards.observe()
        if let meeting = cards.meeting(id) {
            let face = cards.face(of: meeting), event = cards.event(of: id)
            VStack(alignment: .leading, spacing: 10) {
                if let off = face.off { DetailStatusLine(DetailStatus(off, tone: .warning)) }
                if let was = face.was { DetailStatusLine(DetailStatus(was.prefix(1).uppercased() + was.dropFirst(), tone: .info)) }
                if let link = MeetingLink(event?.link) { join(link) }
                if let place = face.place { row("mappin.and.ellipse", place) }
                if !meeting.props.calendar.isEmpty { row("circle.fill", meeting.props.calendar, tint: Color(nsColor: NSColor(face.color))) }
                if let people = event?.people, !people.isEmpty {
                    DetailSectionTitle("People").padding(.top, 6)
                    ForEach(Array(CalendarCards.inOrder(people).enumerated()), id: \.offset) { _, person in PersonRow(person: person) }
                }
                if let notes = event?.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                    DetailSectionTitle("Notes").padding(.top, 6)
                    Text(verbatim: notes).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// In the accent color: what the panel is most often opened for.
    private func join(_ link: MeetingLink) -> some View {
        DetailCommandButton(command: .openMeetingLink) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: link.symbol).frame(width: 18).accessibilityHidden(true)
                Text(link.title).fontWeight(.medium)
            }
            .foregroundStyle(Color.accentColor)
        }
    }

    private func row(_ symbol: String, _ text: String, tint: Color? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: symbol).imageScale(symbol == "circle.fill" ? .small : .medium).foregroundStyle(tint ?? .secondary).frame(width: 18).accessibilityHidden(true)
            Text(verbatim: text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Someone asked to a meeting, and what they answered.
private struct PersonRow: View {
    let person: EventPerson
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 7) {
            Text(verbatim: PersonWords.initial(person)).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).frame(width: 18, height: 18)
                .background(Circle().fill(Color(nsColor: NSColor(PersonWords.color(person, dark: scheme == .dark)))))
            Text(verbatim: PersonWords.name(person)).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 6)
            Text(PersonWords.answer(person)).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
        }
        .opacity(person.answer == .declined ? 0.7 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(PersonWords.name(person)), \(PersonWords.answer(person).lowercased())\(person.isOrganizer ? ", organizer" : "")")
    }
}
