import Foundation
import Prompts
import TestKit

/// The markers of a page, short enough to read in a table: `<a>`.
private func page(_ short: String) -> String { short.replacing(/<([a-z])>/) { PullMarker.text(String($0.1)) } }
private func short(_ page: String) -> String { page.replacing(#/<!--pull:([a-z])-->/#) { "<" + String($0.1) + ">" } }

/// A page whose pulls come to `pulls`, as its folder has it once it has been changed to `to`.
private func back(_ text: String, _ pulls: [String: [String]], to: String) -> PulledBack {
    let known = CommandGuard.write(page(text)) { pulls[$0.id] ?? [] }
    return PulledBack(to, known: known.text, spans: known.pulled, page: page(text))
}

@MainActor private func expectBack(_ text: String, _ pulls: [String: [String]], to: String, is expected: String, new: Set<Int> = [], changes: [PullChange] = [],
                                   file: StaticString = #fileID, line: UInt = #line) {
    let found = back(text, pulls, to: to), made = found.page()
    expectEqual(short(made.text), expected, "\(to.debugDescription)", file: file, line: line)
    expectEqual(made.newLines, new, "new lines of \(to.debugDescription)", file: file, line: line)
    expectEqual(found.changes, changes, "\(to.debugDescription)", file: file, line: line)
    // What stays as text is the folder's, to the byte.
    let pulled = Set(PullMarker.all(in: page(text)).map(\.id))
    expectEqual(found.page(typed: pulled).text, to, file: file, line: line)
    guard changes.isEmpty else { return }
    expectEqual(CommandGuard.write(made.text) { pulls[$0.id] ?? [] }.text, to, "written out again", file: file, line: line)
}

private let list = "# Good\n\n- typed\n<a>\n\nEnd\n", three = ["a": ["- one", "- two", "- three"]]

@MainActor let pulledBackTests = Suite("Skill folders: pulled lines found again", [
    test("lines left as they were are the pull's, whatever is changed round them") {
        expectBack(list, three, to: "# Good\n\n- typed\n- one\n- two\n- three\n\nEnd\n", is: list)
        expectBack(list, three, to: "# Better\n\nNew.\n\n- typed\n- one\n- two\n- three\n- four\n\nEnd\n", is: "# Better\n\nNew.\n\n- typed\n<a>\n- four\n\nEnd\n", new: [0, 2, 6])
        expectBack(list, three, to: "- one\n- two\n- three", is: "<a>")
        expectBack("<a>", three, to: "Top\n- one\n- two\n- three\nEnd", is: "Top\n<a>\nEnd", new: [0, 2])
    },
    test("lines moved take their pull with them") {
        expectBack(list, three, to: "- one\n- two\n- three\n\n# Good\n\n- typed\n\nEnd\n", is: "<a>\n\n# Good\n\n- typed\n\nEnd\n")
        expectBack("# A\n<a>\n# B\n<b>\n", ["a": ["x"], "b": ["y", "z"]], to: "# A\ny\nz\n# B\nx\n", is: "# A\n<b>\n# B\n<a>\n")
    },
    test("of lines written twice the ones in their place are the pull's, and the others are typed") {
        expectBack(list, three, to: "# Good\n\n- typed\n- one\n- two\n- three\n\nEnd\n- one\n- two\n- three\n", is: "# Good\n\n- typed\n<a>\n\nEnd\n- one\n- two\n- three\n", new: [6, 7, 8])
    },
    test("two pulls of the same lines are told apart by where they are") {
        let twice = "<a>\n--\n<b>\n"
        expectBack(twice, ["a": ["x"], "b": ["x"]], to: "x\n--\nx\n", is: twice)
        expectBack(twice, ["a": ["x"], "b": ["x"]], to: "New\nx\n--\nx\n", is: "New\n" + twice, new: [0])
    },
    test("a line reworded is asked about, and only it is said to be changed") {
        expectBack(list, three, to: "# Good\n\n- typed\n- one\n- 2\n- three\n\nEnd\n", is: list, changes: [PullChange("a", lines: ["- one", "- 2", "- three"], changed: [1])])
        expectBack(list, three, to: "# Good\n\n- typed\n- one!\n- two\n- three\n\nEnd\n", is: list, changes: [PullChange("a", lines: ["- one!", "- two", "- three"], changed: [0])])
        expectBack(list, three, to: "# Good\n\n- typed\n- one\n- two\n- three!\n- four\n\nEnd\n", is: "# Good\n\n- typed\n<a>\n- four\n\nEnd\n", new: [4],
                   changes: [PullChange("a", lines: ["- one", "- two", "- three!"], changed: [2])])
        expectBack("- typed\n<a>\n", ["a": ["- one of"]], to: "- typed too\n- one or\n", is: "- typed too\n<a>\n", new: [0], changes: [PullChange("a", lines: ["- one or"], changed: [0])])
    },
    test("lines split by others, taken from, or put in another order are asked about") {
        expectBack(list, three, to: "# Good\n\n- typed\n- one\n- and\n- two\n- three\n\nEnd\n", is: list,
                   changes: [PullChange("a", lines: ["- one", "- and", "- two", "- three"], changed: [1])])
        expectBack(list, three, to: "# Good\n\n- typed\n- one\n\nThen\n\n- two\n- three\n\nEnd\n", is: list,
                   changes: [PullChange("a", lines: ["- one", "", "Then", "", "- two", "- three"], changed: [1, 2, 3])])
        expectBack(list, three, to: "# Good\n\n- typed\n- one\n- three\n\nEnd\n", is: list, changes: [PullChange("a", lines: ["- one", "- three"], changed: [])])
        expectBack(list, three, to: "# Good\n\n- typed\n- three\n- one\n- two\n\nEnd\n", is: list, changes: [PullChange("a", lines: ["- three", "- one", "- two"], changed: [0])])
    },
    test("with none of its lines left the pull is gone") {
        expectBack(list, three, to: "# Good\n\n- typed\n\nEnd\n", is: "# Good\n\n- typed\n\nEnd\n")
        expectBack(list, three, to: "", is: "")
        expectEqual(back(list, three, to: "").spans, [])
        // What's there in their place, with nothing of them in it, is somebody's own.
        expectBack("<a>\nEnd\n", three, to: "Read this.\n\nAnd this.\n\nEnd\n", is: "Read this.\n\nAnd this.\n\nEnd\n", new: [0, 2])
    },
    test("lines ended another way are the same lines") {
        expectBack(list, three, to: "# Good\r\n\r\n- typed\r\n- one\r\n- two\r\n- three\r\n\r\nEnd\r\n", is: "# Good\r\n\r\n- typed\r\n<a>\r\n\r\nEnd\r\n")
        expectBack("One\r\n<a>\r\n", ["a": ["x", "y"]], to: "One\r\nx\r\nY y\r\n", is: "One\r\n<a>\r\n", changes: [PullChange("a", lines: ["x", "Y y"], changed: [1])])
    },
    test("a pull that came to nothing in a sentence is found by the words on each side of it") {
        let page = "Be <a> and brief.\n"
        expectBack(page, [:], to: "Be  and short.\n", is: "Be <a> and short.\n", new: [0])
        expectBack(page, [:], to: "Stay  and brief.\n", is: "Stay <a> and brief.\n", new: [0])
        expectBack(page, [:], to: "Be very and brief.\n", is: "Be <a> and brief.\n", changes: [PullChange("a", lines: ["very"], changed: [0])])
        // However the spaces went, it has its own again, so what fills it later reads right.
        expectEqual(short(back(page, [:], to: "Be and short.\n").page().text), "Be <a> and short.\n")
        // With nothing of the line left it's gone.
        expectBack(page, [:], to: "Read this\n", is: "Read this\n", new: [0])
    },
    test("a pull that came to nothing keeps its place") {
        expectBack("One\n<a>\nTwo\n", [:], to: "One\nTwo\n", is: "One\n<a>\nTwo\n")
        expectBack("One\n<a>\nTwo\n", [:], to: "One\nThen\nTwo\n", is: "One\n<a>\nThen\nTwo\n", new: [2])
        expectBack("<a>\nTwo\n", [:], to: "New\nTwo\n", is: "New\n<a>\nTwo\n", new: [0])
        expectBack("One\n<a>", [:], to: "One\n", is: "One\n<a>")
        expectBack("One <a>.\n", [:], to: "One .\nTwo\n", is: "One <a>.\nTwo\n", new: [1])
    },
    test("a value in a sentence is found by the words round it") {
        let line = "Look at <a> commits, of <b>.\n", values = ["a": ["3"], "b": ["May 5"]]
        expectBack(line, values, to: "Look at 3 commits, of May 5.\n", is: line)
        expectBack(line, values, to: "Top\nLook hard at 3 of the commits, all of May 5!\n", is: "Top\nLook hard at <a> of the commits, all of <b>!\n", new: [0, 1])
        expectBack(line, values, to: "Look at four commits, of May 5.\n", is: line, new: [], changes: [PullChange("a", lines: ["four"], changed: [0])])
        expectBack(line, values, to: "Look at commits, of May 5.\n", is: "Look at commits, of <b>.\n", new: [0])
        expectBack("One\n\n" + line, values, to: "Look at 3 commits, of May 5.\n\nOne\n", is: line + "\nOne\n", new: [])
        expectBack(line, values, to: "Nothing like it\n", is: "Nothing like it\n", new: [0])
    },
    test("a page of thousands of lines, all of them changed but a pull's, still has its pull") {
        let old = (0..<5000).map { "old \($0)\n" }.joined(), new = (0..<5000).map { "new \($0)\n" }.joined()
        let found = back(old + "<a>\n" + old, three, to: new + "- one\n- two\n- three\n" + new)
        expect(short(found.page().text) == new + "<a>\n" + new)
        expectEqual(found.changes, [])
    },
])
