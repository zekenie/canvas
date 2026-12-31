@_spi(Host) import Canvas
import CanvasTesting
import AppKit
import Prompts
import TestKit

@MainActor let pageLeftTests = Suite("What leaving a page keeps", [
    test("A field emptied and left goes from the file, in the typing's step; the description stays") {
        let h = try promptHarness()
        let (_, main) = h.skill(saying: "---\nname: a\ndescription: b\nmodel: opus\n---\nBody\n")
        h.editor.undoHistory.seal()
        let page = try TypedPage(h, main)
        for label in ["model", "description"] {
            let field = try page.text(label)
            page.window.makeFirstResponder(field)
            field.setSelectedRange(NSRange(location: 0, length: (field.string as NSString).length))
            field.insertText("", replacementRange: field.selectedRange())
        }
        expect(h.text(main).contains("model:"), h.text(main))
        h.editor.endEditing()
        expectEqual(h.text(main), "---\nname: a\ndescription:\n---\nBody\n")
        h.editor.undo()
        expectEqual(h.text(main), "---\nname: a\ndescription: b\nmodel: opus\n---\nBody\n")
    },
    test("Typing begun in a closed section and left leaves no step") {
        let h = try promptHarness()
        let (_, main) = h.skill(saying: "## One\n" + String(repeating: "x\n", count: 70) + "## Two\nlast\n")
        h.editor.undoHistory.seal()
        let before = h.editor.undoHistory.undoName
        _ = try TypedPage(h, main)
        h.editor.endEditing()
        expectEqual(h.editor.undoHistory.undoName, before)
        expectEqual(h.page(main)?.props.open, [])
        let page = try TypedPage(h, main)
        page.type("y")
        h.editor.endEditing()
        expectEqual(h.page(main)?.props.open, ["one"])
    },
])

@MainActor let pageLinkTimeTests = Suite("A line of many links", [
    test("A key on a line of a hundred links is a frame's work") {
        let h = try promptHarness()
        let (skill, main) = h.skill(saying: "")
        h.file("a.md", "x", in: skill, at: CGPoint(x: 500, y: 40))
        h.write(main, String(repeating: "[a](a.md) ", count: 100))
        let page = try TypedPage(h, main)
        let body = try page.body
        body.setSelectedRange(NSRange(location: (body.string as NSString).length, length: 0))
        page.type("x")
        let spent = threadCPUTime { for _ in 0..<10 { page.type("y") } } / 10
        // A debug build's: the release one's is several times less.
        expect(spent < .milliseconds(60), "\(spent)")
    },
])
