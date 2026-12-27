import AppKit
import Canvas

/// The few words beside a highlight, white on a small dark pill: on one line, or, where they are long, on as few as they take.
@MainActor
struct WordsPill {
    private let text: NSAttributedString
    private let lines: CGSize
    let size: CGSize

    init(_ words: String) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        text = NSAttributedString(string: words.split(whereSeparator: \.isWhitespace).joined(separator: " "),
                                  attributes: [.font: HighlightsStyle.wordsFont, .foregroundColor: NSColor.white, .paragraphStyle: paragraph])
        let padding = HighlightsStyle.wordsPadding, most = HighlightsStyle.mostWordsWidth - padding.width * 2, line = Self.set(text, in: .greatestFiniteMagnitude)
        var box = Self.set(text, in: most)
        if box.height > line.height * 1.5 {
            box.height = min(box.height, (line.height * CGFloat(HighlightsStyle.mostWordLines)).rounded(.up))
            // No wider than that many lines need, so none is a word alone.
            var narrow = most / 3, wide = most
            while wide - narrow > 2 {
                let middle = (narrow + wide) / 2
                if Self.set(text, in: middle).height <= box.height + 0.5 { wide = middle } else { narrow = middle }
            }
            if Self.set(text, in: wide).height <= box.height + 0.5 { box.width = wide }
        }
        lines = CGSize(width: ceil(min(box.width, most)), height: ceil(box.height))
        size = CGSize(width: lines.width + padding.width * 2, height: max(lines.height + padding.height * 2, HighlightsStyle.wordsHeight).rounded())
    }

    private static func set(_ text: NSAttributedString, in width: CGFloat) -> CGSize {
        text.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin]).size
    }

    func draw(centeredAt middle: CGPoint, opacity: CGFloat, in cg: CGContext) {
        guard opacity > 0 else { return }
        let rect = CGRect(x: (middle.x - size.width / 2).rounded(), y: (middle.y - size.height / 2).rounded(), width: size.width, height: size.height)
        let halo = HighlightsStyle.wordsHalo, round = HighlightsStyle.wordsHeight / 2
        cg.saveGState()
        defer { cg.restoreGState() }
        if opacity < 1 {
            cg.setAlpha(opacity)
            cg.beginTransparencyLayer(in: rect.insetBy(dx: -12, dy: -12), auxiliaryInfo: nil)
        }
        cg.saveGState()
        // Core Graphics takes a shadow's offset with y up, in a flipped view too.
        cg.setShadow(offset: CGSize(width: 0, height: -1), blur: 6, color: CGColor(gray: 0, alpha: 0.35))
        cg.addPath(CGPath(roundedRect: rect.insetBy(dx: -halo, dy: -halo), cornerWidth: round + halo, cornerHeight: round + halo, transform: nil))
        cg.setFillColor(HighlightsStyle.wordsHaloColor.cgColor)
        cg.fillPath()
        cg.restoreGState()
        cg.addPath(CGPath(roundedRect: rect, cornerWidth: round, cornerHeight: round, transform: nil))
        cg.setFillColor(HighlightsStyle.wordsFill.cgColor)
        cg.fillPath()
        text.draw(with: CGRect(x: rect.midX - lines.width / 2, y: rect.midY - lines.height / 2, width: lines.width, height: lines.height),
                  options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        if opacity < 1 { cg.endTransparencyLayer() }
    }
}
