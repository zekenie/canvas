import Foundation
import Scheduling
import os

/// A pretend calendar read from a file, for demonstrations and to see the app without the person's own (`CANVAS_CALENDAR`, its path). Its
/// days are counted from one, so it can be of whatever day it's shown on, and it is read again as it's saved: move a meeting in it, and
/// the board moves it. A block put on it is an event more in the file, by an `id` of its own.
///
///     { "from": "monday",
///       "calendars": [{ "title": "Work", "color": "#1BADF8" }],
///       "events": [{ "title": "Webhooks design", "day": 0, "time": "14:00-15:00", "calendar": "Work", "organizer": "Priya Nair",
///                    "people": ["Priya Nair", "Dana Reyes", "Sam Okafor: maybe"], "place": "Room 4", "link": "https://…" }] }
///
/// `from`: a day (`2026-12-28`), `today`, or `monday`, this week's. An event with a list of days is one of a series on each; with no
/// `time`, it takes the whole of its day, and with `days` that many. `cancelled` leaves it out. `id` is what it's known by from one
/// reading to the next, its title where it has none; one of a series is `id/` and its day, for one moved by itself.
public final class CalendarFile: Sendable {
    /// The environment's name for the file.
    public static let key = "CANVAS_CALENDAR"

    let file: URL
    private let clock: @Sendable () -> Date
    private let zone: @Sendable () -> Calendar
    /// What the person answered, where the file says they haven't been asked.
    private let answered = OSAllocatedUnfairLock<CalendarAccess?>(initialState: nil)

    public init(_ file: URL, clock: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> Calendar = { .autoupdatingCurrent }) {
        self.file = file
        self.clock = clock
        self.zone = zone
    }

    public struct Contents: Decodable {
        struct Named: Decodable {
            var title: String
            var color: String?
            var subscribed: Bool?
            /// Somebody else's, to look at.
            var shared: Bool?
        }
        struct Event: Decodable {
            var id: String?
            var title: String
            var day: Days
            var days: Int?
            var time: String?
            var calendar: String?
            var place: String?
            var notes: String?
            var link: URL?
            var organizer: String?
            var people: [String]?
            var cancelled: Bool?
        }
        /// A day, or a list of them.
        enum Days: Decodable {
            case one(Int)
            case series([Int])
            init(from decoder: any Decoder) throws {
                let value = try decoder.singleValueContainer()
                if let day = try? value.decode(Int.self) { self = .one(day) } else { self = .series(try value.decode([Int].self)) }
            }
        }
        var from: String?
        var access: String?
        var answer: String?
        var calendars: [Named]
        var events: [Event]
    }

    public enum Trouble: Error, Equatable, CustomStringConvertible {
        case day(String), time(String), calendar(String), access(String)
        public var description: String {
            switch self {
            case .day(let text): "\"\(text)\" is no day (2026-12-28, today or monday)"
            case .time(let text): "\"\(text)\" is no time (14:00-15:00)"
            case .calendar(let text): "no calendar is called \"\(text)\""
            case .access(let text): "\"\(text)\" is no access (allowed, refused or notAsked)"
            }
        }
    }

    private func contents() throws -> Contents { try JSONDecoder().decode(Contents.self, from: Data(contentsOf: file)) }

    static func access(_ text: String?) throws -> CalendarAccess {
        switch text ?? "allowed" {
        case "allowed": .allowed
        case "refused": .refused
        case "notAsked": .notAsked
        case let other: throw Trouble.access(other)
        }
    }

    /// The calendars and events a file says, on a day, in a time zone.
    public static func events(of contents: Contents, now: Date, in calendar: Calendar) throws -> (calendars: [CalendarName], events: [CalendarEvent]) {
        let calendars = contents.calendars.map { its in
            CalendarName(id: its.title, title: its.title, color: its.color ?? "#1BADF8", isSubscribed: its.subscribed ?? false, isWritable: its.shared == true ? false : nil)
        }
        let from = try from(contents, now: now, in: calendar)
        func moment(_ day: CivilDay, _ minute: Int) -> Date {
            minute >= 24 * 60 ? moment(day + 1, minute - 24 * 60)
                : calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day.start(in: calendar)) ?? day.start(in: calendar)
        }
        var events: [CalendarEvent] = []
        for event in contents.events where event.cancelled != true {
            guard let its = event.calendar.map({ title in calendars.first { $0.title == title } }) ?? calendars.first else { throw Trouble.calendar(event.calendar ?? "") }
            let name = event.id ?? event.title.lowercased()
            var people = (event.people ?? []).map { person(EventPersonText($0), organizer: event.organizer) }
            if let organizer = event.organizer, !people.contains(where: \.isOrganizer) {
                people.insert(EventPerson(name: organizer, answer: .going, isOrganizer: true), at: 0)
            }
            let days: [(day: Int, key: String)] = switch event.day {
            case .one(let day): [(day, name)]
            case .series(let days): days.map { ($0, "\(name)/\($0)") }
            }
            for (offset, key) in days {
                let day = from + offset
                var (start, end) = (day.start(in: calendar), (day + max(event.days ?? 1, 1)).start(in: calendar))
                if let text = event.time {
                    guard let (first, last) = minutes(text) else { throw Trouble.time(text) }
                    (start, end) = (moment(day, first), moment(day, last > first ? last : last + 24 * 60))
                }
                events.append(CalendarEvent(key: EventKey(key), calendar: its, title: event.title, start: start, end: end, isAllDay: event.time == nil, isFloating: true,
                                            place: event.place, notes: EventNotes.of(event.notes), link: EventLink.of(event.link, place: event.place, notes: event.notes), people: people))
            }
        }
        return (calendars, events)
    }

    /// The day its days are counted from.
    private static func from(_ contents: Contents, now: Date, in calendar: Calendar) throws -> CivilDay {
        let today = CivilDay(of: now, in: calendar)
        return switch contents.from ?? "today" {
        case "today": today
        case "monday": today.monday
        case let text: try CivilDay(text) ?? { throw Trouble.day(text) }()
        }
    }

    /// `Sam Okafor: maybe`; just a name is going.
    private struct EventPersonText {
        var name: String
        var answer = EventPerson.Answer.going
        init(_ text: String) {
            name = text
            guard let colon = text.lastIndex(of: ":"), let said = EventPerson.Answer(rawValue: text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)) else { return }
            (name, answer) = (String(text[..<colon]), said)
        }
    }
    private static func person(_ text: EventPersonText, organizer: String?) -> EventPerson {
        EventPerson(name: text.name, answer: text.answer, isOrganizer: text.name == organizer)
    }

    /// `23:30-00:30` ends on the next day.
    private static func minutes(_ text: String) -> (Int, Int)? {
        let ends = text.split(separator: "-").map { end -> Int? in
            let parts = end.split(separator: ":").map { Int($0) }
            guard parts.count == 2, let hour = parts[0], let minute = parts[1], (0...24).contains(hour), (0..<60).contains(minute), hour * 60 + minute <= 24 * 60 else { return nil }
            return hour * 60 + minute
        }
        guard ends.count == 2, let first = ends[0], let last = ends[1], first < 24 * 60 else { return nil }
        return (first, last)
    }
}

extension CalendarFile: CalendarSource {
    public func access() async -> CalendarAccess {
        // One that can't be read is a mistake in it, said as it's read.
        guard let said = try? Self.access(contents().access) else { return .allowed }
        return said == .notAsked ? answered.withLock { $0 } ?? .notAsked : said
    }

    public func askForAccess() async -> CalendarAccess {
        let now = await access()
        guard now == .notAsked else { return now }
        let answer = (try? Self.access(contents().answer)) ?? .allowed
        answered.withLock { $0 = answer }
        return answer
    }

    public func reading(from: Date, to: Date, also: Set<EventKey>, hiding: Set<String>) async -> CalendarReading? {
        guard await access() == .allowed else { return nil }
        do {
            let (calendars, events) = try Self.events(of: contents(), now: clock(), in: zone())
            return CalendarReading(of: events, calendars: calendars, from: from, to: to, also: also, hiding: hiding)
        } catch {
            FileHandle.standardError.write(Data("\(CalendarFile.key) \(file.path): \(error)\n".utf8))
            return nil
        }
    }

    /// Only events with an `id`, which those it makes have. The rest of the file stays as it says, set out anew.
    public func write(_ change: CalendarChange) async -> CalendarAnswer {
        guard await access() == .allowed else { return .refused }
        do {
            let contents = try contents(), zone = zone(), now = clock(), from = try Self.from(contents, now: now, in: zone)
            var (calendars, events) = try Self.events(of: contents, now: now, in: zone)
            let answer = CalendarWriting.write(change, to: &events, of: calendars) { EventKey("block-\(UUID().uuidString.prefix(8).lowercased())") }
            guard case .done(let key) = answer, var root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any],
                  var written = root["events"] as? [[String: Any]] else { return answer }
            func says(_ words: EventWords) -> [String: Any] {
                let time = EventPiece.time(from: words.start, to: words.end, in: zone)
                return ["title": words.title, "day": time.day - from, "time": time.slot?.text ?? "", "calendar": words.calendar]
            }
            func index(_ key: EventKey) -> Int? { written.firstIndex { $0["id"] as? String == key.text } }
            switch change {
            case .make(let words): written.append(says(words).merging(["id": key?.text ?? ""]) { $1 })
            case .change(let name, _, let to):
                guard let index = index(name) else { return .refused }
                written[index].merge(says(to)) { $1 }
            case .remove(let name, _):
                guard let index = index(name) else { return .refused }
                written.remove(at: index)
            }
            root["events"] = written
            try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]).write(to: file, options: .atomic)
            return answer
        } catch {
            FileHandle.standardError.write(Data("\(CalendarFile.key) \(file.path): \(error)\n".utf8))
            return .refused
        }
    }

    public var changes: AsyncStream<Void> {
        let file = file
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { listener in
            let watch = FileWatch(file) { listener.yield() }
            listener.onTermination = { _ in watch.stop() }
        }
    }
}

/// Tells of a file written, or put in the place of the one before, as most editors save.
private final class FileWatch: Sendable {
    private struct Watching {
        var folder: (any DispatchSourceFileSystemObject)?
        var file: (any DispatchSourceFileSystemObject)?
    }
    private let watching = OSAllocatedUnfairLock(uncheckedState: Watching())
    private let queue = DispatchQueue(label: "calendar-file")
    private let url: URL
    private let changed: @Sendable () -> Void

    init(_ url: URL, _ changed: @escaping @Sendable () -> Void) {
        self.url = url
        self.changed = changed
        let folder = source(url.deletingLastPathComponent(), [.write]) { [weak self] in
            self?.watchFile()
            self?.changed()
        }
        watching.withLockUnchecked { $0.folder = folder }
        watchFile()
    }

    private func watchFile() {
        let file = source(url, [.write, .extend]) { [weak self] in self?.changed() }
        let old = watching.withLockUnchecked { watching in
            let old = watching.file
            watching.file = file
            return old
        }
        old?.cancel()
    }

    private func source(_ url: URL, _ events: DispatchSource.FileSystemEvent, _ body: @escaping @Sendable () -> Void) -> (any DispatchSourceFileSystemObject)? {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: events, queue: queue)
        source.setEventHandler(handler: body)
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }

    func stop() {
        let (folder, file) = watching.withLockUnchecked { watching in
            defer { watching = Watching() }
            return (watching.folder, watching.file)
        }
        folder?.cancel()
        file?.cancel()
    }
}
