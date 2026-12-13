import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import Foundation
import TestKit

// A run says, in one warning, the lines it drew that run over a shape that isn't one of their ends, and bends nothing. Over
// fixtures: tiles are 120 × 80 boxes and a link's line is its outline, one from the middle of a tile to the middle of the other.

@MainActor private func linesEditor() throws -> CanvasEditor {
    try makeEditor([namesPlugin(), edgesPlugin(lines: true)])
}

private let row = """
tile "A"
tile "B" right of "A"
tile "C" right of "B"
"""

private func said(_ arrows: String, over shapes: String, count: Int = 1) -> String {
    "\(count) \(count == 1 ? "arrow runs" : "arrows run") over \(count == 1 ? "a shape that isn't its end" : "shapes that aren't their ends"): \(arrows) over \(shapes) — move a shape, write bend:, or delete the edge and draw it via: reference"
}

@MainActor let drawLinesTests = Suite("draw: lines over shapes", [
    test("a line that runs over a shape that is neither of its ends is one warning, naming the arrow and the shape") {
        let editor = try linesEditor()
        let result = try drawn(row + "\nedge \"A\" -> \"C\"", on: editor)
        expectEqual(messages(result), [said(#""A" -> "C""#, over: #""B""#)])
        expectEqual(result["warnings"]?.arrayValue?.first?["line"], nil, "it is about the run, not a line of it")
    },
    test("a line between neighbours says nothing, nor does one the run only restates") {
        let editor = try linesEditor()
        expectEqual(messages(try drawn(row + "\nedge \"A\" -> \"B\"", on: editor)), [])
        _ = try drawn(#"edge "A" -> "C""#, on: editor)
        expectEqual(messages(try drawn(#"edge "A" -> "C""#, on: editor)), [], "it ran over B before, and the run did not change it")
    },
    test("several arrows are one warning, each named with what it runs over") {
        let editor = try linesEditor()
        let result = try drawn(row + "\ntile \"D\" right of \"C\"\ntile \"E\" right of \"D\"\nedge \"A\" -> \"C\"\nedge \"B\" -> \"D\"\nedge \"C\" -> \"E\"", on: editor)
        expectEqual(messages(result), [said(#""A" -> "C" over "B"; "B" -> "D" over "C"; "C" -> "E""#, over: #""D""#, count: 3)])
    },
    test("past five arrows, and past five shapes under one, the rest are counted") {
        let editor = try linesEditor()
        let names = ["P", "Q", "R", "S", "T", "U", "V", "W"]
        let tiles = names.enumerated().map { $0.offset == 0 ? "tile \"\($0.element)\"" : "tile \"\($0.element)\" below \"\(names[$0.offset - 1])\"" }.joined(separator: "\n")
        let links = names.dropFirst(2).map { "edge \"P\" -> \"\($0)\"" }.joined(separator: "\n")
        let says = messages(try drawn(tiles + "\n" + links, on: editor))
        expectEqual(says.count, 1)
        expect(says[0].hasPrefix("6 arrows run over shapes"), says[0])
        expect(says[0].contains("; and 1 more — "), says[0])
        expect(says[0].contains(#""P" -> "V" over "Q", "R", "S", "T" and "U"; "#), says[0])
        _ = try drawn("delete edge \"P\" -> \"W\"", on: editor)
        expectEqual(messages(try drawn("tile \"X\" below \"W\"\nedge \"P\" -> \"X\"", on: editor)), [said(#""P" -> "X""#, over: #""Q", "R", "S", "T", "U" and 2 more"#)])
    },
    test("a shape put on an old arrow is said once, and the arrow is not bent") {
        let editor = try linesEditor()
        _ = try drawn("tile \"A\"\ntile \"C\" right of \"A\" (gap: 300)\nedge \"A\" -> \"C\"", on: editor)
        let before = editor.document.shapes.first { $0.kind == Link.kind }
        expectEqual(messages(try drawn(#"tile "B" right of "A""#, on: editor)), [said(#""A" -> "C""#, over: #""B""#)])
        expectEqual(editor.document.shapes.first { $0.kind == Link.kind }, before)
        expectEqual(messages(try drawn(#"tile "B" right of "A""#, on: editor)), [], "said once")
    },
    test("an arrow whose end the run moves is asked of every shape on its way, and a shape moved but not clear is said again") {
        let editor = try linesEditor()
        _ = try drawn("tile \"A\"\ntile \"B\" right of \"A\"\ntile \"C\" below \"A\"\nedge \"A\" -> \"C\"", on: editor)
        expectEqual(messages(try drawn(#"tile "C" right of "B""#, on: editor)), [said(#""A" -> "C""#, over: #""B""#)], "B stayed, and the line came over it")
        expectEqual(messages(try drawn(#"tile "B" right of "A" (gap: 30)"#, on: editor)), [said(#""A" -> "C""#, over: #""B""#)], "B moved, and is under it still")
        expectEqual(messages(try drawn(#"tile "B" below "A""#, on: editor)), [], "clear of it")
    },
    test("a line over a shape before the run is not said again when the shape only grows, and one the growth brings under it is") {
        let editor = try linesEditor()
        _ = try drawn(row + "\nedge \"A\" -> \"C\"\ntile \"D\" below \"B\" (gap: 120)", on: editor)
        expectEqual(messages(try drawn(#"tile "B" size: 120x100"#, on: editor)), [], "over B already, and the run did not put B there")
        _ = try drawn("tile \"E\" above-right of \"D\"\ntile \"F\" below-right of \"D\"\nedge \"E\" -> \"F\"", on: editor)
        expectEqual(messages(try drawn(#"tile "D" size: 320x80"#, on: editor)), [said(#""E" -> "F""#, over: #""D""#)])
    },
    test("the shape that holds an end, and one lying on an end, are not in a line's way") {
        let editor = try makeEditor([namesPlugin(), edgesPlugin(lines: true), pens])
        _ = try drawn("pen \"P\" size: 400x300\ntile \"C\" right of \"P\"", on: editor)
        expectEqual(messages(try drawn("tile \"A\" in \"P\"\nedge \"A\" -> \"C\"", on: editor)), [])
        expectEqual(messages(try drawn("tile \"N\" on \"C\" size: 40x40 overlap: allow", on: editor)), [])
    },
    test("a shape the run renames is said by its new title") {
        let editor = try linesEditor()
        _ = try drawn(row, on: editor)
        expectEqual(messages(try drawn("tile \"B\" title: \"Between\"\nedge \"A\" -> \"C\"", on: editor)), [said(#""A" -> "C""#, over: #""Between""#)])
    },
    test("a dry run says it too, and changes nothing") {
        let editor = try linesEditor()
        let dry = try drawn(row + "\nedge \"A\" -> \"C\"", on: editor, ["--dry-run"])
        expectEqual(messages(dry), [said(#""A" -> "C""#, over: #""B""#)])
        expectEqual(editor.document.shapes.count, 0)
    },
])
