import Canvas
import DetailPanel
import SwiftUI

/// What a card says, in the panel: whether it's the person's turn, its lines as status lines, an agent's line, and its page. Every card's own tab
/// has it, made from the face the card is drawn from.
struct CardStatus<Rows: View>: View {
    let face: CardFace
    /// What's under its lines: a stack's rows.
    @ViewBuilder var rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: CardStyle.panelSpacing) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                DetailStatusLine(line, isBusy: face.isWaiting && line.text == CardWords.waiting)
            }
            rows
            DetailCommandButton(command: .openOnGitHub, systemImage: "arrow.up.forward.square").padding(.top, CardStyle.panelSpacing)
        }
    }

    /// Its status lines: what's wrong said as wrong, what waits for the person as a warning, the rest plainly.
    private var lines: [DetailStatus] {
        let turn = face.tone == .bright ? [DetailStatus(CardWords.turn, tone: .info)] : []
        let note = face.note.map { [DetailStatus($0)] } ?? []
        let lines = face.lines.map { DetailStatus($0.spoken, tone: Self.tone($0.mark)) }
        let says = face.says.map { [DetailStatus($0, tone: .info)] } ?? []
        return turn + note + lines + says + (face.isWaiting && face.lines.isEmpty ? [DetailStatus(CardWords.waiting)] : [])
    }

    private static func tone(_ mark: CardFace.Mark?) -> DetailStatus.Tone {
        switch mark?.ink {
        case .wrong: .error
        case .waits: .warning
        case .well, .merged, .quiet, nil: .neutral
        }
    }
}

extension CardStatus where Rows == EmptyView {
    init(face: CardFace) { self.init(face: face) {} }
}
