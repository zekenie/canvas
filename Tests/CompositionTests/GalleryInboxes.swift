import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Colors
import CoreGraphics
import Frames
import Geometry
import Inboxes
import Keyboard
import Mentions
import Selection
import StickyNotes
import Subboards
import TestKit
import Titles

// An inbox, from the cold first minute on: put down with its tool and named, a note in it by ⌘↩, full, a note dragged over it; then beside
// the other shapes that hold shapes, in its colors, and zoomed out.

@MainActor extension GalleryStage {
    /// An inbox there, its notes put in it last first, so they read as they're written.
    @discardableResult fileprivate func inbox(_ title: String?, at origin: CGPoint, color: String? = nil, holding words: [(text: String, title: String?, color: String?)] = []) -> ShapeID {
        var record = AnyShapeRecord(ShapeRecord(Inbox(frame: CGRect(origin: origin, size: Inbox.emptySize))))
        record[TitleProperty.self] = title
        if let color { record[ColorProperty.self] = .named(color) }
        editor.transact { $0.insert(record) }
        for said in words.reversed() {
            let id = note(said.text, titled: said.title, color: said.color, at: CGRect(x: 0, y: 0, width: 260, height: 52))
            editor.transact { $0.setContainer(id, to: record.id) }
        }
        return record.id
    }

    @discardableResult fileprivate func note(_ words: String, titled title: String? = nil, color: String? = nil, at rect: CGRect) -> ShapeID {
        var record = AnyShapeRecord(ShapeRecord(StickyNote(frame: rect, text: MentionText(plain: words), givenHeight: rect.height)))
        record[TitleProperty.self] = title
        if let color { record[ColorProperty.self] = .named(color) }
        record = editor.registry.derived(record)
        editor.transact { $0.insert(record) }
        return record.id
    }

    /// Once what its lines moved has glided there.
    fileprivate func rested() -> GalleryStage {
        scheduler.advance(by: .seconds(1))
        return self
    }

    /// Picks the Inbox tool by its key, clicks, and names what it put down.
    fileprivate func putDown(at point: CGPoint, named name: String?) {
        _ = window.press(Chord("i"))
        press(at: point)
        release(at: point)
        if let name { window.type(name) }
    }
}

private let clear = CGSize(width: 900, height: 620)
@MainActor private let heard: [(text: String, title: String?, color: String?)] = [
    ("Refunds take a week, and nobody says why", nil, nil),
    ("Asked again for a dark theme", "Dark theme", nil),
    ("Search misses plurals", nil, "blue"),
    ("The invoice PDF has last year's address on it, and the tax line is in the wrong place", "Invoices", nil),
]

@MainActor let inboxStates: [GalleryState] = [
    GalleryState("inbox-1-placed", "a new board, I and a click: an inbox, its name being typed", size: clear) { stage in
        stage.window.makeFirstResponder(stage.canvas)
        stage.putDown(at: CGPoint(x: 400, y: 160), named: "Unsorted")
        return .image(stage.rested().picture())
    },
    GalleryState("inbox-2-named", "Return: it is named, selected, empty", size: clear) { stage in
        stage.window.makeFirstResponder(stage.canvas)
        stage.putDown(at: CGPoint(x: 400, y: 160), named: "Unsorted")
        stage.window.pressReturn()
        return .image(stage.rested().picture())
    },
    GalleryState("inbox-3-first", "⌘↩: a note in it, being typed", size: clear) { stage in
        stage.window.makeFirstResponder(stage.canvas)
        stage.putDown(at: CGPoint(x: 400, y: 160), named: "Unsorted")
        stage.window.pressReturn()
        _ = stage.window.press(Chord(.return, .command))
        stage.window.type("Refunds take a week")
        return .image(stage.rested().picture())
    },
    GalleryState("inbox-4-next", "⌘↩ twice more: that one is done, and the next is over it", size: clear) { stage in
        stage.window.makeFirstResponder(stage.canvas)
        stage.putDown(at: CGPoint(x: 400, y: 160), named: "Unsorted")
        stage.window.pressReturn()
        _ = stage.window.press(Chord(.return, .command))
        stage.window.type("Refunds take a week")
        _ = stage.window.press(Chord(.return, .command))
        _ = stage.window.press(Chord(.return, .command))
        stage.window.type("Asked again for a dark theme")
        return .image(stage.rested().picture())
    },
    GalleryState("inbox-5-dragging", "a note dragged over a full one: where it would go", size: clear) { stage in
        stage.inbox("Unsorted", at: CGPoint(x: 80, y: 70), holding: heard)
        stage.note("Two people want CSV", at: CGRect(x: 560, y: 200, width: 220, height: 90))
        stage.rested().look(at: .zero)
        stage.press(at: CGPoint(x: 580, y: 220))
        for point in [CGPoint(x: 420, y: 240), CGPoint(x: 200, y: 262)] { stage.editor.pointerDragged(PointerEvent(location: point, timestamp: 2.1, clickCount: 1)) }
        return .image(stage.rested().picture())
    },
    GalleryState("inbox-5-let-go", "stickies as a person puts them down and as a program makes them, dragged in, one of them resized first", size: clear) { stage in
        let inbox = stage.inbox("Unsorted", at: CGPoint(x: 80, y: 70), holding: Array(heard.prefix(2)))
        let made = [("Two people want CSV", StickyNote.placedSize, StickyNote.placedSize.height), ("The export drops the last row when a name has a comma in it", StickyNote.defaultSize, nil),
                    ("Made this big on purpose", CGSize(width: 180, height: 120), 120)] as [(String, CGSize, CGFloat?)]
        for (words, size, height) in made {
            let note = AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(origin: CGPoint(x: 520, y: 200), size: size), text: MentionText(plain: words), givenHeight: height)))
            stage.editor.transact { $0.insert(note) }
            stage.editor.transact { _ = $0.stand([note.id], at: LineSpot(in: inbox)) }
        }
        stage.note("As big as any, out here", at: CGRect(origin: CGPoint(x: 520, y: 70), size: StickyNote.placedSize))
        return .image(stage.rested().render(at: .zero))
    },
    GalleryState("inbox-6-holders", "a full inbox beside a frame and a subboard", size: CGSize(width: 1180, height: 560)) { stage in
        stage.inbox("Unsorted", at: CGPoint(x: 60, y: 70), holding: heard)
        var frame = AnyShapeRecord(ShapeRecord(Frame(frame: CGRect(x: 420, y: 70, width: 400, height: 380))))
        frame[TitleProperty.self] = "This week"
        stage.editor.transact { $0.insert(frame) }
        for (index, words) in ["Ship refunds", "Fix search"].enumerated() {
            let id = stage.note(words, at: CGRect(x: 460, y: 110 + CGFloat(index) * 150, width: 220, height: 120))
            stage.editor.transact { $0.setContainer(id, to: frame.id) }
        }
        var card = AnyShapeRecord(ShapeRecord(Subboard(frame: CGRect(x: 880, y: 70, width: 240, height: 160))))
        card[TitleProperty.self] = "Later"
        stage.editor.transact { $0.insert(card) }
        return .image(stage.rested().render(at: .zero))
    },
    GalleryState("inbox-7-colors", "its colors, a note in each", size: CGSize(width: 1080, height: 420)) { stage in
        for (index, color) in ["red", "green", "blue"].enumerated() {
            stage.inbox(color.capitalized, at: CGPoint(x: 40 + CGFloat(index) * 345, y: 60), color: color, holding: [("Refunds take a week", nil, nil), ("Search misses plurals", nil, color)])
        }
        return .image(stage.rested().render(at: .zero))
    },
    GalleryState("inbox-8-far", "zoomed out, where shapes are drawn simply, beside a frame", size: CGSize(width: 480, height: 300)) { stage in
        stage.inbox("Unsorted", at: CGPoint(x: 200, y: 200), holding: heard + heard.map { ($0.text, nil, $0.color) })
        var frame = AnyShapeRecord(ShapeRecord(Frame(frame: CGRect(x: 800, y: 200, width: 900, height: 700))))
        frame[TitleProperty.self] = "This week"
        stage.editor.transact { $0.insert(frame) }
        return .image(stage.rested().render(at: .zero, zoom: 0.2))
    },
]
