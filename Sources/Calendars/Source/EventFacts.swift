import CoreGraphics
import Foundation

/// An event as the Mac's calendar gives it, member by member, before anything is decided about it: what it is to a board
/// (`CalendarEvent`) is worked out from this alone, so none of it needs a calendar to be tested.
public struct EventFacts: Sendable {
    public struct Person: Sendable {
        /// EventKit's own four and more, in its words.
        public enum Status: Sendable { case unknown, pending, accepted, declined, tentative, delegated, completed, inProcess }
        public var name: String?
        /// `mailto:…`, which tells two people of one name apart.
        public var address: URL?
        /// A room or another thing that was booked.
        public var isThing = false
        public var status: Status = .unknown
        /// The calendar's own person, which says whether an event was declined, as Calendar has it, and never who is reading: in a calendar
        /// that somebody shares, it is them.
        public var isMe = false

        public init(name: String? = nil, address: URL? = nil, isThing: Bool = false, status: Status = .unknown, isMe: Bool = false) {
            (self.name, self.address, self.isThing, self.status, self.isMe) = (name, address, isThing, status, isMe)
        }
    }

    /// Its name on its server, the same for every one of a series; and the Mac's own for it, which a sync may change.
    public var serverID: String?
    public var itemID: String
    public var calendar: CalendarName
    public var title: String?
    public var start: Date?
    public var end: Date?
    public var isAllDay = false
    /// In no time zone: at the hour it says, wherever the Mac is.
    public var isFloating = false
    public var repeats = false
    /// One of a series that was changed by itself, which doesn't repeat any more but is still that one.
    public var isDetached = false
    /// When this one is by the series, wherever it was moved to.
    public var occurrence: Date?
    public var isCancelled = false
    public var place: String?
    public var notes: String?
    public var url: URL?
    public var organizer: Person?
    public var attendees: [Person] = []

    public init(serverID: String?, itemID: String, calendar: CalendarName, title: String? = nil, start: Date? = nil, end: Date? = nil) {
        (self.serverID, self.itemID, self.calendar, self.title, self.start, self.end) = (serverID, itemID, calendar, title, start, end)
    }
}

extension EventFacts {
    /// One of a series is its series' name and when it is by the series. EventKit names one that was changed by itself with `/RID=` and a
    /// number on the end, which is taken off. What Exchange names one isn't handled: its card is found by its calendar, title and time,
    /// while those still say it.
    public var key: EventKey {
        let name = serverID.flatMap { $0.isEmpty ? nil : $0 } ?? itemID
        guard repeats || isDetached, let occurrence = occurrence ?? start else { return EventKey(name) }
        return EventKey(event: name.replacing(#//RID=[0-9]+$/#, with: ""), occurrence: occurrence)
    }

    /// The key in a time zone: one that is in none itself comes as the moment its hour is here, which is another moment on a Mac that
    /// has travelled, so it's kept as though here were Greenwich.
    public func key(in calendar: Calendar) -> EventKey {
        guard isAllDay || isFloating, repeats || isDetached, let occurrence = occurrence ?? start else { return key }
        var fixed = self
        fixed.occurrence = occurrence.addingTimeInterval(TimeInterval(calendar.timeZone.secondsFromGMT(for: occurrence)))
        return fixed.key
    }

    /// What a board has of it; nil for one that is cancelled, that the person declined, or that has no time.
    public func event(in calendar: Calendar) -> CalendarEvent? {
        guard !isCancelled, let start, !attendees.contains(where: { $0.isMe && $0.status == .declined }) else { return nil }
        let place = EventFacts.words(place)
        return CalendarEvent(key: key(in: calendar), calendar: self.calendar, title: EventFacts.words(title) ?? "", start: start, end: max(end ?? start, start), isAllDay: isAllDay,
                             isFloating: isFloating, place: place, notes: EventNotes.of(notes), link: EventLink.of(url, place: place, notes: notes), people: people)
    }

    /// Who is in it: whoever called it first, whether they were asked along or not, then the others as the calendar has them.
    public var people: [EventPerson] {
        func isOrganizer(_ person: Person) -> Bool {
            guard let organizer else { return false }
            return person.address != nil ? person.address == organizer.address : person.name != nil && person.name == organizer.name
        }
        var people: [EventPerson] = [], hasOrganizer = false
        for person in attendees where !person.isThing {
            guard let name = person.called else { continue }
            let calls = !hasOrganizer && isOrganizer(person)
            let one = EventPerson(name: name, answer: person.answer, isOrganizer: calls)
            if calls {
                hasOrganizer = true
                people.insert(one, at: 0)
            } else {
                people.append(one)
            }
        }
        if !hasOrganizer, !people.isEmpty, let organizer, !organizer.isThing, let name = organizer.called {
            people.insert(EventPerson(name: name, answer: .going, isOrganizer: true), at: 0)
        }
        return people
    }

    static func words(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

extension EventFacts.Person {
    /// Their name, or their address where the calendar has none.
    var called: String? {
        if let name = EventFacts.words(name) { return name }
        guard let address, address.scheme?.lowercased() == "mailto" else { return nil }
        return EventFacts.words(String(address.absoluteString.dropFirst("mailto:".count)).removingPercentEncoding)
    }

    var answer: EventPerson.Answer {
        switch status {
        case .accepted, .completed, .inProcess: .going
        case .tentative: .maybe
        case .declined: .declined
        case .unknown, .pending, .delegated: .waiting
        }
    }
}

/// An event's notes as somebody wrote them.
public enum EventNotes {
    /// Without what Google Calendar keeps in them for a Meet call: a block of its own, between two rules of `-::~:~::~:~…::-`, of how to
    /// join, which is the event's link (`EventLink` reads the notes with it there). A rule alone, its other cut off, goes by itself.
    public static func of(_ text: String?) -> String? {
        guard let text else { return nil }
        let rules = text.ranges(of: #/-::[:~]{16,}::-/#)
        var kept: [Substring] = [], from = text.startIndex
        for index in stride(from: 0, to: rules.count, by: 2) {
            kept.append(text[from..<rules[index].lowerBound])
            from = rules[min(index + 1, rules.count - 1)].upperBound
        }
        kept.append(text[from...])
        return EventFacts.words(kept.compactMap { EventFacts.words(String($0)) }.joined(separator: "\n\n"))
    }
}

/// An event's link: its page, or where it's joined. Only a web page's: an invitation comes from anybody, and what it links to is opened.
public enum EventLink {
    public static func of(_ url: URL?, place: String?, notes: String?) -> URL? {
        if let url, isPage(url) { return url }
        return [place, notes].lazy.compactMap { $0 }.flatMap(links).first(where: joins)
    }

    private static func isPage(_ url: URL) -> Bool { ["https", "http"].contains(url.scheme?.lowercased()) && url.host?.isEmpty == false }

    /// The https links of a text, plain or HTML, in order.
    static func links(in text: String) -> [URL] {
        text.matches(of: #/https://[^\s<>"'()\[\]{}|]+/#.ignoresCase()).compactMap { match in
            var link = String(match.output).replacing("&amp;", with: "&")
            while let last = link.last, ".,;:!?*_".contains(last) { link.removeLast() }
            return URL(string: link)
        }
    }

    /// Where calls are joined: the hosts, and how their paths begin, so a page of help or of dial-in numbers isn't taken for one.
    private static let calls: [(host: String, paths: [String])] = [
        ("zoom.us", ["/j/", "/my/", "/w/", "/s/", "/wc/"]), ("zoomgov.com", ["/j/", "/my/", "/w/", "/s/"]),
        ("meet.google.com", ["/"]), ("teams.microsoft.com", ["/l/meetup-join/", "/meet/"]), ("teams.live.com", ["/meet/"]),
        ("webex.com", ["/meet/", "/join/", "/m/", "/j.php", "/wbxmjs/"]), ("whereby.com", ["/"]), ("chime.aws", ["/"]),
        ("meet.goto.com", ["/"]), ("gotomeet.me", ["/"]), ("app.slack.com", ["/huddle/"]), ("facetime.apple.com", ["/join"]), ("meet.jit.si", ["/"]),
        ("around.co", ["/r/"]), ("tuple.app", ["/c/"]), ("discord.gg", ["/"]), ("bluejeans.com", ["/"]),
    ]

    static func joins(_ link: URL) -> Bool {
        guard let host = link.host?.lowercased(), link.path.count > 1 else { return false }
        return calls.contains { call in
            guard host == call.host || host.hasSuffix("." + call.host) else { return false }
            // Webex puts a site's name first: /acme/j.php.
            return call.paths.contains { link.path.lowercased().hasPrefix($0) } || call.host == "webex.com" && link.path.lowercased().hasSuffix("/j.php")
        }
    }
}

/// A calendar's color as a card keeps it.
public enum ColorText {
    /// `#1BADF8`, in sRGB; a gray for a color that has none there.
    public static func of(_ color: CGColor?) -> String {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let parts = color?.converted(to: space, intent: .defaultIntent, options: nil)?.components, parts.count >= 3
        else { return "#8E8E93" }
        return "#" + parts.prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}

/// How a stretch of time is asked for. The Mac's calendar answers for four years at most, and says nothing of what it left out.
public enum Stretch {
    static let most: TimeInterval = 3 * 365 * 24 * 3600

    public static func pieces(from: Date, to: Date) -> [(from: Date, to: Date)] {
        guard from < to else { return [] }
        var pieces: [(Date, Date)] = [], start = from
        while start < to {
            let end = min(start.addingTimeInterval(most), to)
            pieces.append((start, end))
            start = end
        }
        return pieces
    }

    /// Where one of a series that isn't where it was is looked for: the calendar finds a series by name, and one moved by itself only by
    /// when it is now. One moved further than this reads as cancelled.
    static func around(from: Date, to: Date) -> (from: Date, to: Date) {
        (from.addingTimeInterval(-31 * 24 * 3600), to.addingTimeInterval(183 * 24 * 3600))
    }
}
