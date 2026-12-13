import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Frames
import Geometry
import LanguageModels
import Mentions
import ShippedTesting
import StickyNotes
import TestKit
import Titles

// A titled shape at its container's top-left keeps its pill over its own shape at every zoom, and the container's tab gives way: at
// 60% a note's "n1" pill would sit under its frame's "f1" tab, since the tab keeps its size on screen and the inset doesn't. Two notes
// side by side under a frame's tab have each its pill over its own note, at every zoom, none covering the other. Any kind's pill, in
// any container with a tab: the tab gives way (Adornments), never by naming a kind.

@MainActor private func shipped(_ body: (EditorHarness, ShapeID, [ShapeID]) throws -> Void) throws {
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    let h = EditorHarness { ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: $0, pasteboard: pasteboard, model: ScriptedLanguageModel()) }
    h.editor.viewportDidResize(to: CGSize(width: 800, height: 600))
    var frame = ShapeRecord(Frame(frame: CGRect(x: 100, y: 100, width: 700, height: 300)))
    frame[TitleProperty.self] = "Last spring: 40 agents, one GitHub org"
    var notes: [ShapeRecord<StickyNote>] = []
    for (index, title) in ["Duplicate work", "Self-review"].enumerated() {
        var note = ShapeRecord(StickyNote(frame: CGRect(x: 140 + CGFloat(index) * 300, y: 140, width: 260, height: 120), text: MentionText(plain: "")))
        note[TitleProperty.self] = title
        notes.append(note)
    }
    h.editor.transact { $0.insert(frame); for note in notes { $0.insert(note) } }
    h.editor.put(notes.map(\.id), in: frame.id)
    try body(h, frame.id, notes.map(\.id))
}

@MainActor let tabGiveWayShippedTests = Suite("Tabs clear of the pills in a container, as shipped", [
    test("at 100% a frame's tab is on its edge; at 60%, 45% and 36% it has risen clear of both notes' pills, each over its own note, none covering another, light and dark") {
        try shipped { h, frame, notes in
            h.editor.camera = Camera(origin: .zero, zoom: 1)
            _ = renderBitmap(h.editor, size: CGSize(width: 800, height: 600))
            let flat = try require(h.editor.adornmentFrames(of: frame).first { $0.adornment.placement == .onTopEdge }?.rect)
            expect(flat.minY < 100 && flat.maxY > 100, "at 100% on its edge: \(flat)")
            for zoom in [0.6, 0.45, 0.36] as [CGFloat] {
                h.editor.camera = Camera(origin: .zero, zoom: zoom)
                for dark in [false, true] {
                    let size = CGSize(width: 800, height: 600)
                    var drawn: NSBitmapImageRep?
                    if dark {
                        NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance { drawn = renderBitmap(h.editor, size: size) }
                    } else {
                        drawn = renderBitmap(h.editor, size: size)
                    }
                    let bitmap = try require(drawn)
                    let tab = try require(h.editor.adornmentFrames(of: frame).first { $0.adornment.placement == .onTopEdge }?.rect, "the frame's tab")
                    let pills = try notes.map { try require(h.editor.adornmentFrames(of: $0).first { $0.adornment.placement == .aboveTopLeft }?.rect, "a pill") }
                    let name = "\(dark ? "dark" : "light") at \(zoom)"
                    for (index, pill) in pills.enumerated() {
                        expectEqual(pill.minX, 140 + CGFloat(index) * 300, "\(name): pill \(index) starts at its note's edge")
                        expect(!pill.intersects(tab), "\(name): pill \(pill) clear of the tab \(tab)")
                    }
                    expect(!pills[0].intersects(pills[1]), "\(name): the pills apart")
                    var ground = [Int](repeating: 0, count: 4)
                    bitmap.getPixel(&ground, atX: 795, y: 595)
                    for rect in [tab] + pills {
                        var value = [Int](repeating: 0, count: 4)
                        let point = h.editor.camera.toView(CGPoint(x: rect.midX, y: rect.midY))
                        bitmap.getPixel(&value, atX: Int(point.x), y: Int(point.y))
                        expect(zip(value, ground).prefix(3).contains { abs($0 - $1) > 8 }, "\(name): \(rect) is drawn: \(value) on \(ground)")
                    }
                }
            }
        }
    },
])
