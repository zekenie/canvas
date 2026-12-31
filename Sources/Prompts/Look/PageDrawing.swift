import AppKit
import Canvas

extension PageSheet {
    /// Draws the sheet with its corner at `origin`: what's in `clip`, and every line but those of the slots left to text views.
    func draw(at origin: CGPoint, in cg: CGContext, clip: CGRect, leaving typed: (Slot) -> Bool = { _ in false }) {
        let visible = clip.offsetBy(dx: -origin.x, dy: -origin.y)
        for mark in marks {
            switch mark {
            case .fill(let rect, let color, let radius):
                guard rect.intersects(visible) else { continue }
                cg.setFillColor(color.cgColor)
                cg.addPath(PromptStyle.path(rect.offsetBy(dx: origin.x, dy: origin.y), radius: radius))
                cg.fillPath()
            case .dashed(let rect, let color, let radius):
                guard rect.intersects(visible) else { continue }
                cg.saveGState()
                cg.setStrokeColor(color.cgColor)
                cg.setLineWidth(1)
                cg.setLineDash(phase: 0, lengths: PageStyle.blankDash)
                cg.addPath(PromptStyle.path(rect.offsetBy(dx: origin.x, dy: origin.y), radius: radius))
                cg.strokePath()
                cg.restoreGState()
            case .text(let text, let rect):
                guard rect.intersects(visible) else { continue }
                text.draw(with: rect.offsetBy(dx: origin.x, dy: origin.y), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            case .chevron(let rect, let isOpen):
                guard rect.intersects(visible) else { continue }
                Self.chevron(rect.offsetBy(dx: origin.x, dy: origin.y), isOpen: isOpen, in: cg)
            case .picture(let image, let rect):
                guard rect.intersects(visible) else { continue }
                image.draw(in: rect.offsetBy(dx: origin.x, dy: origin.y), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
        }
        for line in lines[first(below: visible.minY)...] {
            guard line.origin.y < visible.maxY else { break }
            if let slot = line.slot, typed(slot) { continue }
            line.laid.draw(at: CGPoint(x: origin.x + line.origin.x, y: origin.y + line.origin.y), in: cg)
        }
        if let asked { asked.piece.draw(at: CGPoint(x: origin.x + asked.origin.x, y: origin.y + asked.origin.y)) }
    }

    /// What a card of one line says of a file no page names, after its name.
    func drawNotLinked(at origin: CGPoint, name: String) {
        guard let nameLine else { return }
        let x = PageStyle.side + PageStyle.nameIndent + PageSheet.size(of: name, PageStyle.name).width + PageStyle.keyGap
        let words = PageSheet.string(PageMarkWords.notLinked, PageStyle.quiet, PageStyle.italic)
        guard x + words.size().width < nameLine.width - PageStyle.countRoom else { return }
        words.draw(at: CGPoint(x: origin.x + x, y: origin.y + PageStyle.lineTop + 1))
    }

    /// The first line that ends below `y`: the lines are in order down the card.
    private func first(below y: CGFloat) -> Int {
        var low = 0, high = lines.count
        while low < high {
            let middle = (low + high) / 2
            if lines[middle].origin.y + lines[middle].height <= y { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private static func chevron(_ rect: CGRect, isOpen: Bool, in cg: CGContext) {
        let center = CGPoint(x: rect.minX + 7, y: rect.midY + PageStyle.low), reach: CGFloat = 3.5
        cg.saveGState()
        cg.setStrokeColor(PageStyle.quiet.cgColor)
        cg.setLineWidth(1.3)
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        if isOpen {
            cg.move(to: CGPoint(x: center.x - reach, y: center.y - reach / 2))
            cg.addLine(to: CGPoint(x: center.x, y: center.y + reach / 2))
            cg.addLine(to: CGPoint(x: center.x + reach, y: center.y - reach / 2))
        } else {
            cg.move(to: CGPoint(x: center.x - reach / 2, y: center.y - reach))
            cg.addLine(to: CGPoint(x: center.x + reach / 2, y: center.y))
            cg.addLine(to: CGPoint(x: center.x - reach / 2, y: center.y + reach))
        }
        cg.strokePath()
        cg.restoreGState()
    }
}

/// Each page's sheets as they were last composed: a card's height and its drawing read one, however many cards are in view, and a step
/// measures the page as it was and as it is, by turns.
@MainActor
final class PageSheetMemo {
    private var sheets: [ShapeID: [(source: PageSheet.Source, sheet: PageSheet)]] = [:]
    private static let most = 4

    func sheet(_ source: PageSheet.Source, make: () -> PageSheet) -> PageSheet {
        if let kept = sheets[source.page]?.last(where: { $0.source == source }) { return kept.sheet }
        let sheet = make()
        sheets[source.page] = (sheets[source.page] ?? []).suffix(Self.most - 1) + [(source, sheet)]
        return sheet
    }

    func clear() { sheets.removeAll() }
}

extension PageSheet {
    /// Where ranges of a file's text are on its card, UTF-16: its words where they're shown, the field or the heading that hides them
    /// where they aren't.
    func rects(of ranges: [Range<Int>], in file: SkillFile) -> [[CGRect]] {
        // A card of one line has only its name to mark.
        if fold == .line, let nameLine { return ranges.map { _ in [nameLine] } }
        if file.asset != nil { return ranges.map { _ in [] } }
        let page = PageSheet.read(file.text)
        var shown: [Int: Line] = [:]
        for line in lines { if let index = line.index { shown[index] = line } }
        return ranges.map { range in
            guard let index = page.paragraphs.lastIndex(where: { $0.range.lowerBound <= range.lowerBound }) else { return [] }
            let paragraph = page.paragraphs[index]
            if let line = shown[index] {
                let from = line.line.shown(range.lowerBound - paragraph.range.lowerBound), to = line.line.shown(min(range.upperBound, paragraph.range.upperBound) - paragraph.range.lowerBound)
                return line.laid.rects(from..<max(to, from + 1)).map { $0.offsetBy(dx: line.origin.x, dy: line.origin.y) }
            }
            if paragraph.kind == .frontMatter, !fields.isEmpty, let field = FrontMatter(file.text)?.fields.last(where: { $0.range.lowerBound <= range.lowerBound }) {
                let slot: Field = field.key == "name" ? .name : field.key == "description" ? .description : .other(field.key)
                return slots[.field(slot)].map { [$0.rect] } ?? []
            }
            return headings.last { page.headings.indices.contains($0.index) && page.headings[$0.index].line.lowerBound <= range.lowerBound }.map { [$0.rect] } ?? []
        }
    }
}
