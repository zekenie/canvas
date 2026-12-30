import AppKit
import Canvas
import Foundation
import Observation

/// What a file asks of the calendar, for as long as it's open.
struct CalendarWant: Equatable {
    var from: Date
    var to: Date
    /// The events its cards are of, wherever they are now.
    var also: Set<EventKey> = []
    /// A reading from before this says too little: its last day is over, and it wants to know how that ended.
    var since: Date?
    /// Whether the person may be asked for their calendars on its account: it follows them, and is in front of them.
    var mayAsk = false
}

/// A file's hold on the hub: what it wants, whose timers the hub may go by, and where it hears of a reading.
@MainActor
final class CalendarLease {
    fileprivate(set) var want: CalendarWant?
    let scheduler: any Scheduler
    let heard: @MainActor (CalendarNews) -> Void

    init(scheduler: any Scheduler, heard: @escaping @MainActor (CalendarNews) -> Void) {
        self.scheduler = scheduler
        self.heard = heard
    }
}

enum CalendarNews {
    /// The calendar was read. `isNew`: and it says something else than it did.
    case reading(isNew: Bool)
    /// Whether it may be read changed.
    case access
    /// The Mac woke, the day changed, or it is in another time zone.
    case time
}

/// What's known of the calendar, for the whole app: one, held by the plugin's value, and read by a service of each editor (`CalendarBoard`).
/// It reads the days open files follow, again whenever the calendar changes, and tells the files. It writes no board; and to the calendar
/// only what a file asks for a block of its own (`write`), in the one round that reads it too, so no file hears of an event before the file
/// that had it made has.
///
/// It asks nothing until a file wants something, and never by the clock: a reading comes of a file opened, a change on the calendar, a
/// calendar shown or left out, the Mac waking, a day gone by or a time zone crossed, those that come together as one.
@MainActor
@Observable
public final class CalendarHub {
    @ObservationIgnored public let source: any CalendarSource
    @ObservationIgnored let clock: @Sendable () -> Date
    /// The time zone and the week days are counted by, read afresh each time (a Mac travels).
    @ObservationIgnored let zone: @Sendable () -> Calendar
    @ObservationIgnored let choices: CalendarChoices

    /// Whether the calendar may be read; nil until it's known.
    public internal(set) var access: CalendarAccess?
    /// Every calendar there is, in the order the Settings pane lists them; none until they are read.
    public internal(set) var calendars: [CalendarName] = []
    /// The calendars the person leaves out, by id, kept in the app's preferences; before they choose, those they only subscribe to.
    public internal(set) var hidden: Set<String> = []

    /// Opens a page of the person's: a meeting's link, or System Settings. A test's opens nothing.
    @ObservationIgnored let opener: @MainActor (URL) -> Void

    @ObservationIgnored private var leases: [CalendarLease] = []
    /// The last reading, for every file at once; nil before one, and once the calendar may no longer be read.
    @ObservationIgnored private(set) var reading: CalendarReading?
    @ObservationIgnored private var events: [EventKey: CalendarEvent] = [:]
    /// What it was a reading of.
    @ObservationIgnored private var stretches: [DateInterval] = []
    @ObservationIgnored private var asked: Set<EventKey> = []

    /// +1 each time the calendar may say something else than it did, or its days are counted otherwise.
    @ObservationIgnored private var revision = 0
    /// What `revision` was as the last reading was begun.
    @ObservationIgnored private var readRevision = 0
    /// Whether the calendar may say something the last reading doesn't, until one begun since lands.
    private var isStale: Bool { revision != readRevision }
    /// Whether it may be read is to be found out again.
    @ObservationIgnored private var isAccessStale = true
    /// The person asked to be asked.
    @ObservationIgnored private var isAskedFor = false
    @ObservationIgnored private var hasAsked = false
    /// The list of calendars is wanted, whatever files are open.
    @ObservationIgnored private var wantsCalendars = false
    @ObservationIgnored private var waiting: (task: ScheduledTask, lease: CalendarLease?, due: Duration)?
    /// Whether the calendar is being asked something now.
    @ObservationIgnored public private(set) var isAtWork = false
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    /// What files asked to be written, in order, and who hears what came of each.
    @ObservationIgnored private var asks: [(ask: BlockPlan.Ask, heard: @MainActor (BlockPlan.Ask, CalendarAnswer) -> Void)] = []

    public init(source: any CalendarSource, clock: @escaping @Sendable () -> Date = { Date() }, zone: @escaping @Sendable () -> Calendar = { .autoupdatingCurrent },
                choices: CalendarChoices? = nil, open: @escaping @MainActor (URL) -> Void) {
        self.source = source
        self.clock = clock
        self.zone = zone
        self.choices = choices ?? .memory
        opener = open
    }

    isolated deinit {
        listening?.cancel()
        waiting?.task.cancel()
        for (center, observer) in observers { center.removeObserver(observer) }
    }

    /// The app's: the Mac's calendars, or, with `CANVAS_CALENDAR` set, the pretend ones of the file it names, and then the Mac's are never
    /// touched, nor the person's preferences.
    public static func standard(environment: [String: String] = ProcessInfo.processInfo.environment) -> CalendarHub {
        let open: @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }
        if let path = environment[CalendarFile.key], !path.isEmpty { return CalendarHub(source: CalendarFile(URL(filePath: path)), open: open) }
        return CalendarHub(source: EventKitCalendar(), choices: .kept(in: .standard), open: open)
    }

    public var now: Date { clock() }
    public var calendar: Calendar { zone() }
    public var today: CivilDay { CivilDay(of: now, in: calendar) }

    public func open(_ page: URL) { opener(page) }

    // MARK: What the person says

    /// Shows a calendar's meetings, or leaves them out, in every file that follows the calendar.
    public func show(_ calendar: CalendarName, _ isShown: Bool) {
        var choices = choices.read()
        guard choices[calendar.id] != isShown else { return }
        choices[calendar.id] = isShown
        self.choices.write(choices)
        hidden = CalendarChoices.hidden(calendars, by: choices)
        revision += 1
        go(after: .zero)
    }

    /// System Settings ▸ Privacy & Security ▸ Calendars.
    public static let settingsPage = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!

    /// Asks the person for their calendars, if they haven't been; System Settings' page of it if they have refused.
    public func askForAccess() {
        switch access {
        case .refused: open(Self.settingsPage)
        case .allowed: break
        case .notAsked, nil:
            isAskedFor = true
            go(after: .zero)
        }
    }

    /// Reads which calendars there are, for a list of them with no file open. It asks the person nothing.
    public func readCalendars() {
        watch()
        guard calendars.isEmpty || isStale || access != .allowed else { return }
        wantsCalendars = true
        isAccessStale = true
        go(after: .zero)
    }

    // MARK: Files

    func lease(scheduler: any Scheduler, heard: @escaping @MainActor (CalendarNews) -> Void) -> CalendarLease {
        watch()
        let lease = CalendarLease(scheduler: scheduler, heard: heard)
        leases.append(lease)
        return lease
    }

    /// What a file wants now: read soon, with what others do, unless the last reading has it.
    func want(_ want: CalendarWant?, on lease: CalendarLease) {
        guard want != lease.want else { return }
        lease.want = want
        guard let want else { return }
        if mayAsk { return go(after: .zero) }
        if !has(want) { revision += 1 }
        // Files opened together are read together.
        if isStale || isAccessStale { go(after: .milliseconds(50)) }
    }

    func release(_ lease: CalendarLease) {
        leases.removeAll { $0 === lease }
        guard let waiting, waiting.lease === lease else { return }
        waiting.task.cancel()
        self.waiting = nil
        if !leases.isEmpty { go(after: .milliseconds(50)) }
    }

    /// Whether the last reading answers `want`: never one that's known to be old, as the one that's coming tells the files.
    func has(_ want: CalendarWant) -> Bool {
        guard !isStale, let reading, stretches.contains(where: { $0.start <= want.from && $0.end >= want.to }) else { return false }
        return want.also.allSatisfy { events[$0] != nil || asked.contains($0) } && want.since.map { reading.moment >= $0 } ?? true
    }

    /// Writes to the calendar, and reads it again after: what was read before says nothing of it. It's done whether or not the file is still
    /// open by then.
    func write(_ asks: [BlockPlan.Ask], heard: @escaping @MainActor (BlockPlan.Ask, CalendarAnswer) -> Void) {
        guard !asks.isEmpty else { return }
        self.asks += asks.map { ($0, heard) }
        revision += 1
        go(after: .zero)
    }

    /// The calendars a block can be put on: those shown that take events, in the order Settings lists them.
    public var writable: [CalendarName] { calendars.filter { $0.isWritable && !hidden.contains($0.id) } }

    /// What the calendar says now of a card's event; nil where it isn't known.
    func event(ofKey key: String) -> CalendarEvent? {
        guard !events.isEmpty else { return nil }
        return EventPiece.events(ofKey: key).lazy.compactMap { self.events[$0] }.first
    }

    /// The Mac woke, the day changed, or it's in another time zone or at another time.
    public func timeMoved() {
        // With no file open too: what was read is by the days and hours of before, for the next one as well.
        revision += 1
        guard !leases.isEmpty else { return }
        tell(.time)
        go(after: .milliseconds(50))
    }

    /// The app came forward: someone who had refused may have been to System Settings.
    public func activated() {
        guard !leases.isEmpty || wantsCalendars, access != .allowed else { return }
        isAccessStale = true
        go(after: .zero)
    }

    private func changed() {
        revision += 1
        guard leases.contains(where: { $0.want != nil }) else { return }
        // A sync says so of each thing it brings.
        go(after: .seconds(1))
    }

    // MARK: Reading

    /// Does what there is to do, once `delay` has gone by, or whatever is waited for already, if that's sooner.
    private func go(after delay: Duration) {
        guard !isAtWork else { return }
        let lease = leases.first
        guard delay > .zero, let lease else {
            waiting?.task.cancel()
            waiting = nil
            isAtWork = true
            Task { await work() }
            return
        }
        let due = lease.scheduler.now + delay
        if let waiting {
            if waiting.lease === lease, waiting.due <= due { return }
            waiting.task.cancel()
        }
        waiting = (lease.scheduler.schedule(after: delay) { [weak self] in
            self?.waiting = nil
            self?.go(after: .zero)
        }, lease, due)
    }

    /// Whether the person is to be asked for a file they are looking at: the once.
    private var mayAsk: Bool { access == .notAsked && !hasAsked && leases.contains { $0.want?.mayAsk == true } }

    private func work() async {
        let isAskedFor = isAskedFor
        self.isAskedFor = false
        if isAccessStale || access == nil {
            isAccessStale = false
            take(await source.access())
            // It wasn't known yet that they had refused, as they asked.
            if isAskedFor, access == .refused { open(Self.settingsPage) }
        }
        if access == .notAsked, isAskedFor || mayAsk {
            hasAsked = true
            take(await source.askForAccess())
        }
        while access == .allowed, !asks.isEmpty {
            let (ask, heard) = asks.removeFirst()
            heard(ask, await source.write(ask.change))
            revision += 1
        }
        // What can't be written now is asked again by the next reading there is.
        if access != .allowed { asks = [] }
        if access == .allowed, isStale || wantsCalendars || reading == nil { await read() }
        isAtWork = false
        // What came meanwhile.
        let isWanted = wantsCalendars || leases.contains { $0.want != nil }
        if !asks.isEmpty { return go(after: .zero) }
        if self.isAskedFor || isAccessStale || mayAsk || isStale && isWanted && access == .allowed { go(after: .milliseconds(200)) }
    }

    private func take(_ now: CalendarAccess) {
        guard access != now else { return }
        access = now
        if now == .allowed {
            revision += 1
        } else {
            (reading, events, stretches, asked) = (nil, [:], [], [])
        }
        tell(.access)
    }

    private func read() async {
        let wants = leases.compactMap(\.want)
        guard !wants.isEmpty || wantsCalendars else { return }
        let begun = revision, moment = now, stretches = Self.stretches(of: wants), choices = choices.read(), hiding = CalendarChoices.hidden(calendars, by: choices)
        let also = wants.reduce(into: Set<EventKey>()) { $0.formUnion($1.also) }
        var events: [CalendarEvent] = [], found: Set<EventKey> = [], had: Set<[String]> = [], calendars: [CalendarName] = []
        for (index, stretch) in (stretches.isEmpty ? [DateInterval(start: moment, duration: 0)] : stretches).enumerated() {
            // What isn't in any stretch is looked for once they have all been read.
            let missing = index >= stretches.count - 1 ? also.subtracting(found) : []
            guard let part = await source.reading(from: stretch.start, to: stretch.end, also: missing, hiding: hiding) else {
                // Access taken back is the likely reason; else what was read before stands, until the calendar next changes.
                readRevision = begun
                take(await source.access())
                return
            }
            calendars = part.calendars
            for event in part.events where had.insert([event.key.text, event.calendar.id]).inserted {
                events.append(event)
                found.insert(event.key)
            }
        }
        wantsCalendars = false
        readRevision = begun
        let hidden = CalendarChoices.hidden(calendars, by: self.choices.read())
        // Birthdays and holidays are known for what they are only once they are read.
        events.removeAll { hidden.contains($0.calendar.id) }
        if self.calendars != calendars { self.calendars = calendars }
        if self.hidden != hidden { self.hidden = hidden }
        let isNew = reading.map { $0.events != events || $0.calendars != calendars || $0.hidden != hidden } ?? true
        reading = CalendarReading(calendars: calendars, hidden: hidden, events: events, moment: moment)
        self.events = Dictionary(events.sorted(by: MeetingPlan.before).map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        (self.stretches, asked) = (stretches, also)
        tell(.reading(isNew: isNew))
    }

    private func tell(_ news: CalendarNews) { for lease in leases { lease.heard(news) } }

    /// The stretches of time that cover every file's days: files whose days meet are read as one, so long as that is no more than a year.
    static func stretches(of wants: [CalendarWant]) -> [DateInterval] {
        var stretches: [DateInterval] = []
        for want in wants.filter({ $0.from <= $0.to }).sorted(by: { ($0.from, $0.to) < ($1.from, $1.to) }) {
            if let last = stretches.last, want.from <= last.end {
                let whole = DateInterval(start: last.start, end: max(last.end, want.to))
                if whole.end == last.end || whole.duration <= 366 * 24 * 3600 {
                    stretches[stretches.count - 1] = whole
                    continue
                }
            }
            stretches.append(DateInterval(start: want.from, end: want.to))
        }
        return stretches
    }

    // MARK: The Mac

    private func watch() {
        guard listening == nil else { return }
        let changes = source.changes
        listening = Task { [weak self] in
            for await _ in changes {
                guard let self else { return }
                self.changed()
            }
        }
        func hear(_ name: Notification.Name, in center: NotificationCenter, _ body: @escaping @MainActor (CalendarHub) -> Void) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { body(self) } }
            }))
        }
        hear(NSWorkspace.didWakeNotification, in: NSWorkspace.shared.notificationCenter) { $0.timeMoved() }
        hear(.NSCalendarDayChanged, in: .default) { $0.timeMoved() }
        hear(.NSSystemTimeZoneDidChange, in: .default) { $0.timeMoved() }
        hear(.NSSystemClockDidChange, in: .default) { $0.timeMoved() }
        hear(NSApplication.didBecomeActiveNotification, in: .default) { $0.activated() }
    }
}
