import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Prompts
import TestKit
import TextEditing
import Titles

// A page's card and its editing view are both TextKit 2 line fragments, laid out apart: the same source falls on the same pixels, so
// nothing moves when typing starts or ends.

/// The most a pixel may differ, in any channel (0...255): anti-aliasing. A line a point off differs by more than 200.
private let antiAliasing = 16
/// Where pills are drawn by one path and the editor's by another.
private let pillAntiAliasing = 64

let pageSample = """
# Reviewing a pull request

Read the **whole** diff before saying anything about it, and then read it again.

## Steps

- Fetch the branch with `gh pr checkout`
- Run the tests in scripts/test.sh
10. Say what’s wrong, [the checklist](references/checklist.md) first
\tindented with a tab, 日本語 and 🎉

```sh
./test.sh PromptsTests
echo "a long line of code that goes on past the right side of the card and so has to wrap somewhere"
```

Today’s branch: !`git branch --show-current`

<!--pull:q1-->

Say <!--pull:q2--> reviews are open.
### Last
"""

/// A page in a skill, on the board.
@MainActor private func pageOnBoard(_ h: EditorHarness, _ path: String, _ text: String) -> ShapeID {
    let skill = h.skill("review", at: CGRect(x: 0, y: 0, width: 900, height: 900))
    return h.file(path, text, in: skill, at: CGPoint(x: 20, y: 40))
}

/// The card as drawn against the card as typed in, at a scale and a zoom. Where a world unit is a whole number of pixels the two are one
/// picture. At 2× and 60% a line is 21.6 pixels, and a text view and a canvas don't round the same way: a row may be up to a point off.
@MainActor private func compare(_ path: String, _ text: String, _ label: String, open: [String] = []) throws {
    for (scale, zoom) in [(1, 1), (2, 1), (1, 2), (2, 0.6)] as [(CGFloat, CGFloat)] {
        let h = try promptHarness()
        let page = pageOnBoard(h, path, text)
        if !open.isEmpty { h.editor.transact { $0.update(page, as: SkillFile.self) { $0.props.open = open } } }
        h.editor.camera.setZoom(zoom, around: .zero)
        let frame = try require(h.editor.shapeContext.frame(of: page))
        let size = CGSize(width: 480 * zoom, height: (frame.maxY + 20) * zoom), inView = h.editor.camera.toView(frame)
        let drawn = renderBitmap(h.editor, size: size, scale: scale)
        expect(h.editor.beginEditing(page))
        // As the canvas view does, before it draws again.
        let editing = try require(h.editor.makeEditingView())
        let under = renderBitmap(h.editor, size: size, scale: scale)
        let edited = renderBitmap(h.editor, size: size, scale: scale, editing: editing)
        let tops = lineTops(drawn, over: under, in: inView, scale: scale), typed = lineTops(edited, over: under, in: inView, scale: scale)
        let at = "\(label) at \(scale)×, zoom \(zoom)"
        expect(tops.count >= 2, "\(at): the card's words are left to the editor")
        if zoom == zoom.rounded() {
            expectEqual(typed, tops, "\(at): the editor's lines")
            let difference = largestDifference(drawn, edited, in: inView, scale: scale)
            expect(difference <= (text.contains("](") ? pillAntiAliasing : antiAliasing), "\(at): a pixel differs by \(difference)")
        } else {
            expectEqual(typed.count, tops.count, "\(at): as many lines")
            expect(zip(typed, tops).allSatisfy { abs($0 - $1) <= 1 }, "\(at): the editor's lines \(typed) against \(tops)")
        }
        h.editor.endEditing()
    }
}

@MainActor let pageParityTests = Suite("A page's editor against its card", [
    test("a short page's headings, lists, code, pills, commands and pulls fall where the card draws them") {
        try compare("references/steps.md", pageSample, "a supporting file")
    },
    test("the boxes round blanks: at a line's start, after a pill, beside a comma and each other, and on two rows") {
        try compare("a.md", "{{limit}}, and {{tone}}{{limit}}.\n- say {{how long it may be}} and in what voice, or {{the reason it was changed at all}}\n### ({{limit}})\n", "blanks")
    },
    test("the fields above SKILL.md, and the page under them") {
        try compare("SKILL.md", "---\nname: review\ndescription: Reviews a pull request the way this team does it, with the checklist and the tests run first.\nmodel: opus\n---\n\n# Review\n\nRead the diff.\n", "SKILL.md")
    },
    test("a page whose last line is empty, after a heading and after words") {
        try compare("a.md", "# A\n\nwords\n\n## B\n", "ending at a heading")
        try compare("a.md", "one\ntwo\n\n", "ending in blank lines")
        try compare("a.md", "# A\r\n  <!--pull:q1-->\r\nwords\r\n- one\r\n\r\n```\r\ncode\r\n```\r\n", "lines ending as Windows ends them")
    },
])
