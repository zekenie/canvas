import AppKit
import Canvas
import Geometry
import Palette
import Selection

/// Whose words a note's words are, said under them while the pointer is on them, or the keys are: the name, after its board's where that's
/// another.
struct NamePill: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        let editor = context.editor
        guard let (said, rect) = editor.namedWords() else { return }
        // Clear of the ring round words the keys are on.
        let corner = editor.camera.toView(CGPoint(x: rect.minX, y: rect.maxY)), gap = editor.focusedPart == nil ? NamePillStyle.gap : NamePillStyle.ringGap
        let size = said.size()
        let pill = CGRect(x: corner.x.rounded(), y: (corner.y + gap).rounded(), width: ceil(size.width) + NamePillStyle.inset * 2, height: NamePillStyle.height)
        NamePillStyle.fill.setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        said.draw(at: CGPoint(x: pill.minX + NamePillStyle.inset, y: pill.minY + ((pill.height - size.height) / 2).rounded()))
    }
}

extension CanvasEditor {
    /// What's said of the note's words the keys are on, or else the pointer, and where those words are on their card, in world units.
    func namedWords() -> (said: NSAttributedString, rect: CGRect)? {
        // Its name is already there to be typed over.
        guard editingShapeID == nil, session == nil, card?.id != AnyHashable(NoteNameFieldStyle.card) else { return nil }
        var found: (page: ShapeID, row: PulledRow)?
        if let row = focusedPart?.id.base as? PulledRow, let page = selection {
            found = (page, row)
        } else if let point = pointerOverCanvas.map(camera.toWorld), let page = shape(at: point), document[page]?.kind == SkillFile.kind {
            found = pulledRow(of: page, at: point).map { (page, $0) }
        }
        // Where the folder's words are asked about, the question is what's under them.
        guard let (page, row) = found, let record = document[page], shapeContext.layoutInput(PageReading.key, of: record)?.notice?.pull?.pull != row.pull,
              let entry = service(PullEntry.self), let use = entry.use(row.pull, of: page),
              let note = file.record(use.note), let rect = pulledRowRect(row, of: page) else { return nil }
        var name = noteName(note) ?? entry.noteName(of: use)
        if let field = use.field { name += ".\(field)" }
        let said = NSMutableAttributedString()
        if let board = file.board(containing: use.note), board != file.board(containing: page) {
            said.append(NSAttributedString(string: "\(boardName(board)) › ", attributes: NamePillStyle.board))
        }
        said.append(NSAttributedString(string: name, attributes: NamePillStyle.name))
        return (said, rect)
    }
}

@MainActor
enum NamePillStyle {
    static let height: CGFloat = 18
    static let inset: CGFloat = 8
    /// Under the words.
    static let gap: CGFloat = 3
    static let ringGap: CGFloat = 7
    static let fill = NSColor(name: nil) { NSColor(white: $0.isDark ? 0.42 : 0.3, alpha: 1) }
    static let name: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white]
    static let board: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor(white: 1, alpha: 0.65)]
}
