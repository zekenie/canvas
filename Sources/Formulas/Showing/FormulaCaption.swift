import SwiftUI

/// A formula said quietly under the value it gives, in a panel: the formula as its pieces, what it reads in full ink.
public struct FormulaCaption: View {
    let text: String
    let wrong: (range: Range<Int>, ink: Color)?

    /// `wrong` is where in the text what is wrong with it is, and the ink that says so.
    public init(_ text: String, wrong: (range: Range<Int>, ink: Color)? = nil) {
        self.text = text
        self.wrong = wrong
    }

    public var body: some View {
        Text(attributed)
            .font(.footnote)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(text)
    }

    private var attributed: AttributedString {
        var result = AttributedString("= ")
        result.foregroundColor = .secondary
        for piece in FormulaPiece.of(text) {
            var part = AttributedString(piece.text)
            part.foregroundColor = switch piece.part {
            case .reference: Color.primary
            case .words, .quiet: Color.secondary
            }
            if let wrong, wrong.range.overlaps(piece.range) {
                part.underlineStyle = .single
                part.foregroundColor = wrong.ink
            }
            result += part
        }
        return result
    }
}
