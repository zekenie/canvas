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
    "\(count) \(count == 1 ? "arrow runs" : "arrows run") over \(count == 1 ? "a shape that isn't its end" : "shapes that aren't their ends"): \(arrows) over \(shapes) — move a shape, or write bend: or via: reference"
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
    test("past five arrows the rest are counted") {
        let editor = try linesEditor()
        let names = ["P", "Q", "R", "S", "T", "U", "V", "W"]
        let tiles = names.enumerated().map { $0.offset == 0 ? "tile \"\($0.element)\"" : "tile \"\($0.element)\" below \"\(names[$0.offset - 1])\"" }.joined(separator: "\n")
        let links = names.dropFirst(2).map { "edge \"P\" -> \"\($0)\"" }.joined(separator: "\n")
        let says = messages(try drawn(tiles + "\n" + links, on: editor))
        expectEqual(says.count, 1)
        expect(says[0].hasPrefix("6 arrows run over shapes"), says[0])
        expect(says[0].contains("; and 1 more — "), says[0])
    },
    test("a shape put on an old arrow is said once, and the arrow is not bent") {
        let editor = try linesEditor()
        _ = try drawn("tile \"A\"\ntile \"C\" right of \"A\" (gap: 300)\nedge \"A\" -> \"C\"", on: editor)
        let before = editor.document.shapes.first { $0.kind == Link.kind }
        expectEqual(messages(try drawn(#"tile "B" right of "A""#, on: editor)), [said(#""A" -> "C""#, over: #""B""#)])
        expectEqual(editor.document.shapes.first { $0.kind == Link.kind }, before)
        expectEqual(messages(try drawn(#"tile "B" right of "A""#, on: editor)), [], "said once")
    },
    test("a dry run says it too, and changes nothing") {
        let editor = try linesEditor()
        let dry = try drawn(row + "\nedge \"A\" -> \"C\"", on: editor, ["--dry-run"])
        expectEqual(messages(dry), [said(#""A" -> "C""#, over: #""B""#)])
        expectEqual(editor.document.shapes.count, 0)
    },
])
