import Canvas
import SwiftUI

/// What File ▸ New from Calendar ▸ Sprint… asks: the day it starts and how many weeks it runs.
public struct SprintChoice: Equatable {
    public var start: CivilDay
    public var weeks: Int

    public static let lengths = 1...4
    static let usualWeeks = 2

    /// This week's Monday, or next week's once today is past Wednesday; as long as the one chosen last.
    public init(today: CivilDay, last weeks: Int?) {
        start = today.weekday > 2 ? today.monday + 7 : today.monday
        self.weeks = weeks.flatMap { Self.lengths.contains($0) ? $0 : nil } ?? Self.usualWeeks
    }

    public var span: CalendarSpan { CalendarSpan(first: start, count: weeks * 7) }
    /// `28 Dec – 10 Jan`.
    public var dates: String { "\(DayWords.date(span.first!)) – \(DayWords.date(span.last!))" }
}

/// Where the length last chosen is kept: the app's preferences, but for a test's.
public struct SprintLengths {
    public var read: @MainActor () -> Int?
    public var write: @MainActor (Int) -> Void

    public static var standard: SprintLengths {
        SprintLengths(read: { UserDefaults.standard.object(forKey: key) as? Int }, write: { UserDefaults.standard.set($0, forKey: key) })
    }
    public init(read: @escaping @MainActor () -> Int?, write: @escaping @MainActor (Int) -> Void) {
        self.read = read
        self.write = write
    }

    private static let key = "CalendarSprintWeeks"
}

@MainActor
enum SprintStyle {
    static let starts = "Starts"
    static let length = "Weeks"
    static let dates = "Dates"
    static let cancel = "Cancel"
    static let create = "Create"
    static let width: CGFloat = 320
    static let buttonSpacing: CGFloat = 8
    static let margin: CGFloat = 20
}

/// The small window's form. All by keys: Tab between its controls, ⌘1 to ⌘4 for the weeks whatever has the keyboard, Return and Escape.
public struct SprintForm: View {
    private let zone: Calendar
    private let kit: KitID
    private let lengths: SprintLengths
    private let done: @MainActor (NewFile?) -> Void
    @State private var choice: SprintChoice

    public init(today: CivilDay, zone: Calendar, kit: KitID, lengths: SprintLengths, done: @escaping @MainActor (NewFile?) -> Void) {
        self.zone = CivilDay.gregorian(zone)
        self.kit = kit
        self.lengths = lengths
        self.done = done
        _choice = State(initialValue: SprintChoice(today: today, last: lengths.read()))
    }

    init(hub: CalendarHub, kit: KitID, lengths: SprintLengths, done: @escaping @MainActor (NewFile?) -> Void) {
        self.init(today: hub.today, zone: hub.calendar, kit: kit, lengths: lengths, done: done)
    }

    /// The picker's moment is its day's noon, so no change of clocks makes it another day.
    private var start: Binding<Date> {
        Binding(get: { choice.start.start(in: zone).addingTimeInterval(12 * 3600) }, set: { choice.start = CivilDay(of: $0, in: zone) })
    }

    public var body: some View {
        VStack(spacing: 0) {
            Form {
                LabeledContent(SprintStyle.starts) {
                    DateField(label: SprintStyle.starts, date: start, calendar: zone)
                        .fixedSize()
                }
                Picker(SprintStyle.length, selection: $choice.weeks) {
                    ForEach(SprintChoice.lengths, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent(SprintStyle.dates, value: choice.dates)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: SprintStyle.buttonSpacing) {
                Spacer()
                Button(SprintStyle.cancel, role: .cancel) { done(nil) }
                    .keyboardShortcut(.cancelAction)
                Button(SprintStyle.create) { create() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .bottom], SprintStyle.margin)
        }
        .frame(width: SprintStyle.width)
        // A segmented control takes the keyboard only with macOS's Keyboard navigation on.
        .background {
            ForEach(SprintChoice.lengths, id: \.self) { weeks in
                Button("") { choice.weeks = weeks }
                    .keyboardShortcut(KeyEquivalent(Character("\(weeks)")), modifiers: .command)
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    private func create() {
        lengths.write(choice.weeks)
        done(CalendarFiles.file(choice.span, kit: kit))
    }
}
