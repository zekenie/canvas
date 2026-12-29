import AppKit
import Palette
import SwiftUI

/// The calendars, a checkbox each in its color, those only subscribed to after the person's own. One stop: ↑ and ↓ go through them, scrolled
/// to keep the one chosen in view, and Space shows it or leaves it out. A table, as SwiftUI's list doesn't scroll to what the arrows choose.
struct CalendarList: NSViewRepresentable {
    let calendars: [CalendarName]
    let hidden: Set<String>
    let takesFocus: Bool
    let show: @MainActor (CalendarName, Bool) -> Void

    enum Row: Equatable {
        case heading
        case calendar(CalendarName)
    }

    static func rows(of calendars: [CalendarName]) -> [Row] {
        let own = calendars.filter { !$0.isSubscribed }, subscribed = calendars.filter(\.isSubscribed)
        return own.map(Row.calendar) + (subscribed.isEmpty ? [] : [.heading] + subscribed.map(Row.calendar))
    }

    static func height(of calendars: [CalendarName]) -> CGFloat {
        let count = rows(of: calendars).count, shown = CGFloat(min(count, CalendarSettingsStyle.rowsShown))
        // An inset table is padded above and below; one that scrolls shows half the next row, to say there is more.
        let below = count > CalendarSettingsStyle.rowsShown ? CalendarSettingsStyle.rowHeight / 2 : CalendarSettingsStyle.tableInset
        return shown * CalendarSettingsStyle.rowHeight + CalendarSettingsStyle.tableInset + below
    }

    final class Table: NSTableView {
        var takesFocus = false
        var toggle: (() -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard takesFocus else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
            }
        }

        /// With the keyboard it has a row chosen, so there is something Space acts on.
        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            if selectedRow < 0, numberOfRows > 0 { selectRowIndexes([0], byExtendingSelection: false) }
            return true
        }

        override func keyDown(with event: NSEvent) {
            if event.charactersIgnoringModifiers == " ", event.modifierFlags.isDisjoint(with: [.command, .control, .option]) {
                toggle?()
            } else {
                super.keyDown(with: event)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var list: CalendarList
        var rows: [Row] = []
        weak var table: Table?

        init(_ list: CalendarList) { self.list = list }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row] != .heading }

        func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
            guard case .calendar(let calendar) = rows[row] else {
                let heading = NSTextField(labelWithString: CalendarSettingsStyle.subscribed)
                heading.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
                heading.textColor = .secondaryLabelColor
                return Self.cell(heading)
            }
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(clicked(_:)))
            box.attributedTitle = Self.title(of: calendar)
            box.state = list.hidden.contains(calendar.id) ? .off : .on
            box.tag = row
            box.lineBreakMode = .byTruncatingTail
            // The table is the stop, not each box.
            box.refusesFirstResponder = true
            box.setAccessibilityLabel(calendar.title)
            return Self.cell(box)
        }

        private static func cell(_ view: NSView) -> NSView {
            let cell = NSTableCellView()
            view.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
                view.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor),
                view.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }

        /// A dot in the calendar's color, and its name.
        private static func title(of calendar: CalendarName) -> NSAttributedString {
            let color = RGB(hexString: calendar.color).map { NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1) } ?? .secondaryLabelColor
            let title = NSMutableAttributedString(string: "● ", attributes: [.foregroundColor: color])
            title.append(NSAttributedString(string: calendar.title, attributes: [.foregroundColor: NSColor.labelColor]))
            title.addAttribute(.font, value: NSFont.systemFont(ofSize: NSFont.systemFontSize), range: NSRange(location: 0, length: title.length))
            return title
        }

        @objc func clicked(_ box: NSButton) {
            guard rows.indices.contains(box.tag), case .calendar(let calendar) = rows[box.tag] else { return }
            table?.selectRowIndexes([box.tag], byExtendingSelection: false)
            list.show(calendar, box.state == .on)
        }

        func toggle() {
            guard let row = table?.selectedRow, rows.indices.contains(row), case .calendar(let calendar) = rows[row] else { return }
            list.show(calendar, list.hidden.contains(calendar.id))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = Table()
        table.addTableColumn(NSTableColumn(identifier: .init("calendar")))
        table.headerView = nil
        table.style = .inset
        table.backgroundColor = .clear
        table.rowHeight = CalendarSettingsStyle.rowHeight
        table.intercellSpacing = .zero
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.takesFocus = takesFocus
        table.toggle = { [weak coordinator = context.coordinator] in coordinator?.toggle() }
        table.setAccessibilityLabel(CalendarSettingsStyle.title)
        context.coordinator.table = table
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let table = context.coordinator.table else { return }
        context.coordinator.list = self
        context.coordinator.rows = Self.rows(of: calendars)
        let chosen = table.selectedRowIndexes
        table.reloadData()
        table.selectRowIndexes(chosen, byExtendingSelection: false)
    }
}
