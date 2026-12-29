import Canvas
import Chrome
import SwiftUI

/// At the foot of the file's days while the calendar is refused: what is off, and the way to let it in.
struct CalendarNotice: View {
    let editor: CanvasEditor
    let onExit: @MainActor () -> Void

    var body: some View {
        if let state = editor.dayHoursState {
            // Read so it follows another board being shown, and the file's days changing.
            let _ = (state.board, state.revision)
            if editor.showsAccessNotice {
                HStack(spacing: HoursStyle.noticeSpacing) {
                    Text(HoursStyle.refused)
                    Button(HoursStyle.openSettings) {
                        editor.calendar?.hub.askForAccess()
                        onExit()
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.accentColor)
                }
                .font(Font(ChromeStyle.floatPillFont))
                .padding(.horizontal, ChromeStyle.floatPillPadding)
                .frame(height: ChromeStyle.floatPillHeight)
                .floatingSurface(in: Capsule())
                .padding(.bottom, ChromeStyle.floatMargin)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(HoursStyle.refused)
                .onExitCommand { onExit() }
            }
        }
    }
}
