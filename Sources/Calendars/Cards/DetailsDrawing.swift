import AppKit
import Canvas
import Palette

/// What the calendar says of a meeting, on the meeting's own board: always as big, so nothing a person put beside it is ever under it.
@MainActor
enum DetailsDrawing {
    static let inset: CGFloat = 22
    static let trailing: CGFloat = 18
    static let top: CGFloat = 16
    static let titleHeight: CGFloat = 25
    static let wordsHeight: CGFloat = 20
    static let notesHeight: CGFloat = 18
    static let personHeight: CGFloat = 25
    static let circle: CGFloat = 19
    /// The calendar's name, along the foot.
    static let footHeight: CGFloat = 30
    /// As much of the notes as is ever read for the few lines of them there's room for.
    static let mostNotes = 1200

    static func draw(_ face: DetailsFace, in frame: CGRect, _ context: RenderContext) {
        let cg = context.cg, dark = NSAppearance.currentDrawing().isDark, inks = CardInks.meeting(face.color, face.tone, dark: dark)
        MeetingDrawing.ground(inks, face.tone, in: frame, context)
        cg.saveGState()
        cg.addPath(MeetingDrawing.path(frame))
        cg.clip()
        sheet(face, frame.size, dark: dark).draw(at: frame.origin, in: cg)
        cg.restoreGState()
    }

    static func sheet(_ face: DetailsFace, _ size: CGSize, dark: Bool) -> CardSheet {
        CardSheets.sheet(face, size, dark: dark) { laidOut(face, size, CardInks.meeting(face.color, face.tone, dark: dark), dark: dark) }
    }

    private static func laidOut(_ face: DetailsFace, _ size: CGSize, _ inks: MeetingInks, dark: Bool) -> CardSheet {
        var sheet = CardSheet()
        let room = size.width - inset - trailing, foot = size.height - footHeight
        var y = top
        y += CGFloat(sheet.wrapped(face.title, CalendarStyle.detailsTitle, inks.title, in: CGRect(x: inset, y: y, width: room, height: 0), lineHeight: titleHeight, most: 2,
                                   as: "title").lines) * titleHeight + 4
        func words(_ text: String, _ ink: RGB, as field: String? = nil) {
            sheet.line(text, CalendarStyle.detailsWords, ink, at: inset, middle: y + wordsHeight / 2, room: room, as: field)
            y += wordsHeight
        }
        if let off = face.off { words(off, inks.note) }
        if !face.when.isEmpty {
            let width = sheet.line(face.when, CalendarStyle.detailsWords, inks.words, at: inset, middle: y + wordsHeight / 2, room: room)
            if let was = face.was { sheet.line(was, CalendarStyle.detailsWords, inks.note, at: inset + width + 9, middle: y + wordsHeight / 2, room: room - width - 9) }
            y += wordsHeight
        }
        if let place = face.place { words(CardSheet.oneLine(place), inks.words, as: "place") }
        if !face.people.isEmpty || face.notes != nil {
            y += 7
            sheet.rect(CGRect(x: inset, y: y, width: room, height: 1), inks.rule)
            y += 9
        }
        // People take a row, or two where there's room for what the notes say too.
        let most = Int((foot - y) / personHeight), rows = face.notes == nil ? most : max(1, min(2, Int((foot - y - 2 * notesHeight) / personHeight)))
        // One to a row, so with room for a long name, where all of them and all of the notes fit so.
        let left = foot - y - CGFloat(face.people.count) * personHeight, notes = face.notes.map { 5 + CGFloat(notesLines($0, room: room)) * notesHeight } ?? 0
        let isList = left >= notes
        y += people(face, inks, dark: dark, at: y, room: room, rows: isList ? face.people.count : rows, across: isList ? 1 : 2, &sheet)
        if let notes = face.notes, y < foot {
            if !face.people.isEmpty { y += 5 }
            sheet.wrapped(tidied(notes), CalendarStyle.detailsNotes, inks.words, in: CGRect(x: inset, y: y, width: room, height: 0), lineHeight: notesHeight,
                          most: Int((foot - y) / notesHeight), as: "notes")
        }
        guard !face.calendar.isEmpty else { return sheet }
        let middle = size.height - footHeight / 2 - 1
        sheet.rect(CGRect(x: inset, y: middle - 4, width: 8, height: 8), corner: 4, inks.bar)
        sheet.line(CardSheet.oneLine(face.calendar), CalendarStyle.answerFont, inks.words, at: inset + 14, middle: middle, room: room - 14)
        return sheet
    }

    /// How many lines the notes take in all, as far as that matters: one more than the card has room for is enough.
    private static func notesLines(_ notes: String, room: CGFloat) -> Int {
        var sheet = CardSheet()
        return sheet.wrapped(tidied(notes), CalendarStyle.detailsNotes, .black, in: CGRect(x: 0, y: 0, width: room, height: 0), lineHeight: notesHeight, most: 12).lines
    }

    /// An invitation's words without the blank lines and the lines ruled in dashes or the like, and no more of them than could show.
    static func tidied(_ notes: String) -> String {
        String(notes.prefix(mostNotes)).split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in !line.allSatisfy { "_-–—=~*:.# ".contains($0) } }.joined(separator: "\n")
    }

    /// The people, `across` to a row, each with what they answered; the last place says how many more there are. How tall they came out.
    private static func people(_ face: DetailsFace, _ inks: MeetingInks, dark: Bool, at y: CGFloat, room: CGFloat, rows: Int, across: Int, _ sheet: inout CardSheet) -> CGFloat {
        guard !face.people.isEmpty, rows > 0 else { return 0 }
        let gap: CGFloat = 14, width = (room - gap * CGFloat(across - 1)) / CGFloat(across), places = rows * across, shown = face.people.count > places ? places - 1 : face.people.count
        func corner(_ index: Int) -> CGPoint { CGPoint(x: inset + CGFloat(index % across) * (width + gap), y: y + CGFloat(index / across) * personHeight) }
        for (index, person) in face.people.prefix(shown).enumerated() {
            let at = corner(index), middle = at.y + personHeight / 2, isOut = person.answer == .declined
            let hue = PersonWords.color(person, dark: dark), disc = isOut || face.tone != .ahead ? hue.over(inks.fill, alpha: 0.45) : hue
            sheet.rect(CGRect(x: at.x, y: middle - circle / 2, width: circle, height: circle), corner: circle / 2, disc)
            let initial = PersonWords.initial(person), initialWidth = CardSheet.width(of: initial, CalendarStyle.initialFont)
            sheet.line(initial, CalendarStyle.initialFont, Swatch.reading(.white, against: [disc], atLeast: 3), at: at.x + (circle - initialWidth) / 2 + 0.25, middle: middle,
                       room: circle)
            let answer = PersonWords.answer(person), answerWidth = CardSheet.width(of: answer, CalendarStyle.answerFont), start = at.x + circle + 7
            let name = sheet.line(PersonWords.name(person), CalendarStyle.personFont, isOut ? inks.words : inks.title, at: start, middle: middle,
                                  room: at.x + width - start - answerWidth - 7)
            sheet.line(answer, CalendarStyle.answerFont, inks.words, at: start + name + 7, middle: middle + CardSheet.level(CalendarStyle.answerFont, with: CalendarStyle.personFont), room: answerWidth + 2)
        }
        if shown < face.people.count {
            let at = corner(shown)
            let middle = at.y + personHeight / 2, count = "+\(min(face.people.count - shown, 99))", countWidth = CardSheet.width(of: count, CalendarStyle.countFont)
            sheet.rect(CGRect(x: at.x, y: middle - circle / 2, width: circle, height: circle), corner: circle / 2, inks.rule)
            sheet.line(count, CalendarStyle.countFont, inks.title, at: at.x + (circle - countWidth) / 2 + 0.25, middle: middle, room: circle + 4)
            sheet.line("more", CalendarStyle.personFont, inks.words, at: at.x + circle + 7, middle: middle, room: width - circle - 7)
        }
        return CGFloat((min(face.people.count, places) + across - 1) / across) * personHeight
    }

    /// Zoomed out: its tint and color, its title at a size that reads, and bars for the rest while there's room for them.
    static func drawSkeleton(_ face: DetailsFace, in frame: CGRect, _ context: RenderContext) {
        let words = MeetingFace(title: face.title, tone: face.tone, color: face.color, times: "", start: "")
        MeetingDrawing.drawSkeleton(words, in: frame, context)
        let zoom = context.zoom, dark = NSAppearance.currentDrawing().isDark, inks = CardInks.meeting(face.color, face.tone, dark: dark)
        guard frame.height * zoom >= 40 else { return }
        context.cg.setFillColor(inks.words.over(inks.fill, alpha: 0.35).cgColor)
        let lines: [CGFloat] = [0.55, face.place == nil ? 0 : 0.3, face.people.isEmpty ? 0 : 0.8, face.notes == nil ? 0 : 0.85]
        var y = frame.minY + 24 / zoom
        for width in lines where width > 0 && y + 6 / zoom < frame.maxY {
            context.cg.fill(CGRect(x: frame.minX + inset, y: y, width: (frame.width - 2 * inset) * width, height: 3 / zoom))
            y += 8 / zoom
        }
    }
}

/// How a person asked to a meeting is said, on the card, in the panel and to VoiceOver: everybody by name, as Calendar has them, the
/// reader too (`EventFacts.Person.isMe` says why).
enum PersonWords {
    static func name(_ person: EventPerson) -> String { CardSheet.trimmed(person.name) }
    static func initial(_ person: EventPerson) -> String { CardSheet.trimmed(person.name).first.map { String($0).uppercased() } ?? "?" }
    static func answer(_ person: EventPerson) -> String {
        switch person.answer {
        case .going: "Going"
        case .maybe: "Maybe"
        case .declined: "Not going"
        case .waiting: "No answer"
        }
    }

    /// A color of their own, the same in every meeting: from the name alone.
    static func color(_ person: EventPerson, dark: Bool) -> RGB {
        let hues: [Double] = [305, 195, 50, 145, 255, 20, 95, 345]
        let sum = person.name.unicodeScalars.reduce(UInt32(7)) { $0 &* 31 &+ $1.value }
        return OKLCH(lightness: dark ? 0.55 : 0.52, chroma: 0.12, hue: hues[Int(sum % UInt32(hues.count))] * .pi / 180).rgb
    }
}

extension CardSheet {
    nonisolated static func trimmed(_ text: String) -> String { text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces) }
}
