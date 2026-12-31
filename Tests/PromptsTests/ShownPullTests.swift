import Foundation
import Prompts
import TestKit

/// A page's text with `<a>` for a pull's marker, and its pulls' words in it.
private func page(_ short: String) -> String { short.replacing(/<([a-z])>/) { PullMarker.text(String($0.1)) } }
private let lines = ["a": ["one", "two"], "b": ["plainly"], "n": []]
private func written(_ short: String) -> WrittenPulls { WrittenPulls(page(short)) { lines[$0.id] ?? [] } }
private func said(_ short: String) -> WrittenPulls { WrittenPulls(saying: page(short)) { lines[$0.id] ?? [] } }

/// Where some words are.
private func range(of words: String, in text: String) -> Range<Int> {
    let range = (text as NSString).range(of: words)
    return range.location..<range.upperBound
}

@MainActor let shownPullTests = Suite("A page's text with its pulls' words in it", [
    test("a marker on a line of its own is its lines, one in a sentence is them with commas, and each says where") {
        let page = written("Say it <b>.\n<a>\nThen <a>, <n>.\n<n>\nEnd")
        expectEqual(page.text, "Say it plainly.\none\ntwo\nThen one, two, .\nEnd")
        expectEqual(page.spans.map { "\($0.pull) " + (page.text as NSString).substring(with: NSRange($0.range)) }, ["b plainly", "a one\ntwo", "a one, two", "n ", "n "])
        expectEqual(written("no pulls").text, "no pulls")
    },
    test("words out of a line have one in a sentence, though it's all there is of them, and a value's lines are run together") {
        expectEqual(said("<a>").text, "one, two")
        expectEqual(WrittenPulls(saying: page("As <b>")) { _ in ["x\ny"] }.text, "As x y")
    },
    test("a range of the words shown is where it is in the source: a pull's words, however few, are their marker") {
        let short = "Say it <b>.\n<a>\nThen go.\n", source = page(short), shown = written(short)
        for (words, marked) in [("Say it", "Say it"), ("it plain", "it <b>"), ("lain", "<b>"), ("ly.", "<b>."), ("two", "<a>"), ("one\ntwo\nThen", "<a>\nThen"), ("Then go", "Then go"), (".\none", ".\n<a>")] {
            let at = shown.source(of: range(of: words, in: shown.text))
            expectEqual((source as NSString).substring(with: NSRange(at)), page(marked), words)
        }
    },
    test("words typed over it in one change keep the pulls it left alone") {
        let words = said("Write <b>, or <a>"), text = words.text
        expectEqual(text, "Write plainly, or one, two")
        for (typed, source) in [(text, "Write <b>, or <a>"), ("Rewrite plainly, or one, two", "Rewrite <b>, or <a>"), ("Write plainly, and then one, two", "Write <b>, and then <a>"),
                                ("Write plainly, or one, two.", "Write <b>, or <a>."), ("Write plain, or one, two", "Write plain, or <a>"), ("Write one, two", "Write <a>"), ("", "")] {
            expectEqual(words.source(typed: typed), page(source), typed)
        }
    },
])
