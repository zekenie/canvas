import AppKit
import SwiftUI

/// A date, typed or stepped, as AppKit's own field has it: it takes the keyboard whether or not macOS's Keyboard navigation is on, has it as
/// the form appears, and VoiceOver can say what it is (a `DatePicker`'s hosted field has no name).
struct DateField: NSViewRepresentable {
    let label: String
    @Binding var date: Date
    let calendar: Calendar

    final class Picker: NSDatePicker {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Once the window has laid the form out, so nothing takes the keyboard after.
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject {
        var date: Binding<Date>
        init(_ date: Binding<Date>) { self.date = date }
        @MainActor @objc func changed(_ picker: NSDatePicker) { date.wrappedValue = picker.dateValue }
    }

    func makeCoordinator() -> Coordinator { Coordinator($date) }

    func makeNSView(context: Context) -> Picker {
        let picker = Picker()
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = .yearMonthDay
        picker.calendar = calendar
        picker.timeZone = calendar.timeZone
        // The calendar's own is the root's, which writes year-month-day whatever the Mac says.
        picker.locale = .current
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed(_:))
        picker.setAccessibilityLabel(label)
        // What VoiceOver focuses is its cell.
        picker.cell?.setAccessibilityLabel(label)
        picker.dateValue = date
        return picker
    }

    func updateNSView(_ picker: Picker, context: Context) {
        context.coordinator.date = $date
        if picker.dateValue != date { picker.dateValue = date }
    }
}
