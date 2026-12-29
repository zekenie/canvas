import AppKit

/// The look of a day's hours, the time now and the notice. World units unless they say view points.
@MainActor
enum HoursStyle {
    static let todayCommand = "Today"
    static let accessCommand = "Calendar Access…"
    static let refused = "Calendar access is off"
    static let openSettings = "System Settings…"

    /// How far the lines go past the lane.
    static let overhang: CGFloat = 8
    /// Between an hour's label and the lane.
    static let labelGap: CGFloat = 20
    /// The room an area leaves for the labels, the time now's among them.
    static let labelRoom: CGFloat = 72
    /// Room right of the lane for a person's own things.
    static let sideRoom: CGFloat = 440
    static let areaPad: CGFloat = 16
    /// Room round a file's days, the pills over the first row among it.
    static let daysRoom = NSEdgeInsets(top: 72, left: 120, bottom: 96, right: 120)

    static let fontSize: CGFloat = 12
    /// The least a label is on screen, in view points.
    static let leastFont: CGFloat = 9.5
    /// The least between two labels, and two lines, on screen, in view points: fewer hours say theirs below it.
    static let labelPitch: CGFloat = 40
    static let linePitch: CGFloat = 10

    static var line: NSColor { .labelColor.withAlphaComponent(0.10) }
    static var label: NSColor { .secondaryLabelColor }
    static var now: NSColor { .systemRed }
    /// View points.
    static let lineWidth: CGFloat = 1
    static let nowWidth: CGFloat = 2
    static let dot: CGFloat = 4.5

    static let noticeSpacing: CGFloat = 12
}
