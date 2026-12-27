import Canvas

/// How a highlight looks: what `canvas highlight --style` takes. Whoever points something out picks one by what it says of itself, so the
/// words are the same in the command's help and in the canvas skill, and a style is this: a name, those words, and how it is drawn (`look`).
public enum HighlightStyle: String, Codable, SchemaCases, Sendable {
    case marker, pointer, lift

    /// What a highlight that names no style is drawn as.
    public static let usual = HighlightStyle.marker

    public var schemaTitle: String {
        switch self {
        case .marker: "Marker"
        case .pointer: "Pointer"
        case .lift: "Lift"
        }
    }

    public var schemaDescription: String? {
        switch self {
        case .marker:
            "Drawn on the board like a highlighter pen: a loop round a card, a stroke over a row. Use it to answer a question, for a row, or for several things at once."
        case .pointer:
            "Your own pointer flies there and taps it, and the card comes up. Use it to show where you're working, or to lead someone through steps: name several and it goes from one to the next by itself."
        case .lift:
            "The card comes up off the board, and nothing is drawn. Use it for a card your reply names: with nothing said, it can look like someone is dragging it."
        }
    }

    /// What draws one highlight in it.
    @MainActor
    func look() -> any HighlightLook {
        switch self {
        case .marker: MarkerLook()
        case .pointer: PointerLook()
        case .lift: LiftLook()
        }
    }
}
