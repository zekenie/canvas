import AppKit
import Canvas
import Formulas
import Palette

/// A pill's words set out in lines: what each run is, where it stands in view points from the pill's top-left corner, and where each
/// name is for the pointer to find it.
@MainActor
struct PillLayout {
    enum Kind {
        /// The `=`.
        case equals
        /// A function, a sign, a number.
        case quiet
        /// Words in quotes.
        case words
        /// The dot of a color before the words that name it.
        case dot
        /// What the formula reads: stands out, and can be asked about alone.
        case name
        /// A value said after a name that stands nowhere else.
        case also
        /// What is said where there is no answer.
        case message
    }

    struct Run {
        let text: String
        let kind: Kind
        /// Where its line starts it, from the pill's corner.
        let origin: CGPoint
        let width: CGFloat
        /// The name it is part of.
        let name: Range<Int>?
        let isWrong: Bool
        /// The color of a dot.
        var tone: Tone?
        /// Whether the underline of a name goes on to the next run of it (a space between words of one name).
        let continues: Bool
    }

    let size: CGSize
    let runs: [Run]
    /// Each name's places, in view points from the pill's corner, in the order the names are written.
    let names: [(range: Range<Int>, rects: [CGRect])]

    static let font = NSFont.systemFont(ofSize: FacesStyle.pillFont)

    /// A pill's words laid out in at most `maxWidth` points: it wraps at words, and within a word that is longer than a line.
    static func make(_ content: PillContent, maxWidth: CGFloat) -> PillLayout {
        let room = max(FacesStyle.pillLeast, maxWidth - FacesStyle.pillPaddingLeading - FacesStyle.pillPaddingTrailing)
        var pieces: [(text: String, kind: Kind, name: Range<Int>?, isWrong: Bool, tone: Tone?)] = []
        switch content.voice {
        case .message(let words):
            pieces.append((words, .message, nil, false, nil))
        case .formula(let text, let wrong):
            pieces.append(("= ", .equals, nil, false, nil))
            let problem = wrong.map { FormulaProblem(.slip, short: "", message: "", range: $0) }
            for piece in FormulaPiece.of(text, problem: problem) {
                switch piece.part {
                case .reference(let range):
                    pieces.append((piece.text, .name, range, piece.isWrong, nil))
                    if let also = content.alsos[range] { pieces.append((" " + also, .also, nil, false, nil)) }
                case .words:
                    if let tone = content.dots[piece.range.lowerBound] { pieces.append(("\u{25CF} ", .dot, nil, false, tone)) }
                    pieces.append((piece.text, .words, nil, piece.isWrong, nil))
                case .quiet: pieces.append((piece.text, .quiet, nil, piece.isWrong, nil))
                }
            }
        }
        var runs: [Run] = [], rects: [Range<Int>: [CGRect]] = [:], order: [Range<Int>] = []
        var x: CGFloat = 0, line = 0, widest: CGFloat = 0
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        for piece in pieces {
            let words = words(of: piece.text, within: room)
            for (index, word) in words.enumerated() {
                let width = (word as NSString).size(withAttributes: attributes).width
                if x > 0, x + trimmedWidth(of: word, width) > room { widest = max(widest, x); x = 0; line += 1 }
                let origin = CGPoint(x: FacesStyle.pillPaddingLeading + x, y: FacesStyle.pillTextInset + CGFloat(line) * FacesStyle.pillLineHeight)
                runs.append(Run(text: word, kind: piece.kind, origin: origin, width: width, name: piece.name, isWrong: piece.isWrong, tone: piece.tone,
                                continues: piece.name != nil && index < words.count - 1))
                if let name = piece.name {
                    if rects[name] == nil { order.append(name) }
                    rects[name, default: []].append(CGRect(x: origin.x, y: origin.y, width: trimmedWidth(of: word, width), height: FacesStyle.pillLineHeight))
                }
                x += width
            }
        }
        widest = max(widest, x)
        let lines = line + 1
        let size = CGSize(width: ceil(widest) + FacesStyle.pillPaddingLeading + FacesStyle.pillPaddingTrailing,
                          height: FacesStyle.pillHeight + CGFloat(lines - 1) * FacesStyle.pillLineHeight)
        return PillLayout(size: size, runs: runs, names: order.map { ($0, rects[$0] ?? []) })
    }

    /// Words with the space after each, so a line's runs join as the text reads; one wider than `room` is cut into as many as it takes.
    private static func words(of text: String, within room: CGFloat) -> [String] {
        var words: [String] = [], current = ""
        for character in text {
            current.append(character)
            if character == " " { words.append(current); current = "" }
        }
        if !current.isEmpty { words.append(current) }
        return words.flatMap { word -> [String] in
            guard trimmedWidth(of: word) > room else { return [word] }
            var cut: [String] = [], part = ""
            for character in word {
                if !part.isEmpty, trimmedWidth(of: part + String(character)) > room { cut.append(part); part = "" }
                part.append(character)
            }
            return cut + [part]
        }
    }

    /// The width a word takes at the end of a line, its trailing space not counted.
    private static func trimmedWidth(of word: String, _ width: CGFloat? = nil) -> CGFloat {
        let width = width ?? (word as NSString).size(withAttributes: [.font: font]).width
        return word.hasSuffix(" ") ? width - (" " as NSString).size(withAttributes: [.font: font]).width : width
    }
}
