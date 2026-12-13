import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import DecisionModels
import Draw
import FormulaWords
import Formulas
import Foundation
import LanguageModels
import LanguageRules
import Mentions
import ShippedTesting
import StickyNotes
import TestKit
import Titles
import Types
import Validation

// Rules with a formula as shipped: an agent writes one by its sentence and reads whom it flags, with nothing asked of a model; a person's
// cars are flagged and let go as a year is typed; a frame and a subboard of a type are checked as its notes are; and a sentence typed
// in the panel is asked about in the product's words.

/// Vintage and its four cars, one of them from 2005.
let vintageBoard = #"""
sticky-note "Vintage" text: "A vintage car: its model, its year and its miles." schema: "{\"type\": \"object\", \"properties\": {\"model\": {\"type\": \"string\"}, \"year\": {\"type\": \"number\"}, \"miles\": {\"type\": \"number\"}}}"
sticky-note "Mercedes 300D" right of "Vintage" is: "Vintage" fieldValues: {"model": "Mercedes 300D", "year": 1990, "miles": 290000}
sticky-note "Ford Bronco" right of "Mercedes 300D" is: "Vintage" fieldValues: {"model": "Ford Bronco", "year": 1977, "miles": 88000}
sticky-note "BMW Z4" below "Mercedes 300D" is: "Vintage" fieldValues: {"model": "BMW Z4", "year": 2005, "miles": 61000}
sticky-note "Ford Mustang" right of "BMW Z4" is: "Vintage" fieldValues: {"model": "Ford Mustang", "year": 1967, "miles": 120500}
"""#

private let old = "At least 25 years old."

/// The warnings a shape has once every formula is worked out.
@MainActor
private func warnings(of title: String, in editor: CanvasEditor) throws -> [String] {
    spinRunLoop(until: { editor.formulas?.isBusy == false })
    let shape = try require(editor.document.shapes.first { $0[TitleProperty.self] == title }, title)
    return editor.validation?.result(for: shape.id)?.issues.map(\.message) ?? []
}

@MainActor let ruleFormulasShippedTests = Suite("Rules with a formula, shipped", [
    test("an agent writes a rule by its sentence, hears whom it flags, and `:warned` finds the car from 2005, with no model asked") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(vintageBoard)
        let drawn = try desk.draw(#"sticky-note "Vintage" rules: {"At least 25 years old.": "year(today) - year >= 25"}"#)
        expectEqual(drawn["changes"]?.arrayValue?.first?["rules"], [old: ["shapes": 4, "flags": 1, "blank": 0, "first": [["title": "BMW Z4"]]]])
        let found = try desk.query(":warned")
        expectEqual(found["count"], 1)
        expectEqual(found["rows"]?.arrayValue?.first?["title"], "BMW Z4")
        expectEqual(found["rows"]?.arrayValue?.first?["problems"], [["class": "warning", "message": .string(old)]])
        expectEqual((desk.editor.decisionModel as? ScriptedDecisionModel)?.requests.count, 0)
    },
    test("a flagged arrow is named in its type's row by what it joins, as its answers are") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        let drawn = try desk.draw(#"""
        sticky-note "Member" schema: "{\"type\": \"object\", \"properties\": {}}"
        sticky-note "Vote" right of "Member" relationship: true schema: "{\"type\": \"object\", \"properties\": {\"weight\": {\"type\": \"number\"}}}" rules: {"Light.": "weight < 3"}
        sticky-note "Bill" right of "Vote" schema: "{\"type\": \"object\", \"properties\": {}}"
        edge "Member" -> "Vote" text: "votes"
        edge "Vote" -> "Bill" text: "voted on by"
        sticky-note "Lloyd" below "Member" is: "Member"
        sticky-note "Growth" below "Bill" is: "Bill"
        edge "Lloyd" -> "Growth" is: "Vote" fieldValues: {"weight": 5}
        """#)
        expectEqual(drawn["changes"]?.arrayValue?.first { $0["title"] == "Vote" }?["rules"], ["Light.": ["shapes": 1, "flags": 1, "blank": 0, "first": [["from": "Lloyd", "to": "Growth"]]]])
    },
    test("two types' rules of one sentence: what is wrong with either's formula is found, on its type, and on a shape of both") {
        let desk = try CustomerDesk()
        defer { desk.close() }
        _ = try desk.draw(vintageBoard + "\n" + #"sticky-note "Classic" below "Vintage" is: "Vintage" schema: "{\"type\": \"object\", \"properties\": {}}""#)
        _ = try desk.draw(#"sticky-note "Jag" below "Classic" is: "Classic" fieldValues: {"model": "E-Type", "year": 1967}"#)
        _ = try desk.draw(#"sticky-note "Vintage" rules: {"Old.": "year < 1980"}"#)
        _ = try desk.draw(#"sticky-note "Classic" rules: {"Old.": "year"}"#)
        @MainActor func problems(_ title: String) throws -> [JSONValue] {
            (try desk.query(":invalid")["rows"]?.arrayValue ?? []).filter { $0["title"]?.stringValue == title }.flatMap { $0["problems"]?.arrayValue ?? [] }.compactMap { $0["message"] }
        }
        expectEqual(try problems("Classic"), ["A rule is yes or no."])
        expectEqual(try problems("Jag"), [])
        for (type, formula) in [("Vintage", "model > 3"), ("Classic", "model > 4")] { _ = try desk.draw("sticky-note \"\(type)\" rules: {\"Old.\": \"\(formula)\"}") }
        expectEqual(Set(try problems("Jag")), ["“E-Type” and 3 don’t compare.", "“E-Type” and 4 don’t compare."])
        _ = try desk.draw(#"sticky-note "Classic" rules: {"Old.": "year < 1950"}"#)
        expectEqual(try problems("Classic"), [])
    },
    test("a car is flagged and let go as its year is typed, in the same step, where no model answers") {
        let decisions = ScriptedDecisionModel()
        decisions.fallback = { _ in .failure(DecisionModelError(.noKey, provider: "TypeSafe")) }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel(), decisionModel: decisions)
        for script in [vintageBoard, #"sticky-note "Vintage" rules: {"At least 25 years old.": "year(today) - year >= 25"}"#] {
            _ = try draw(script: script, dryRun: false, reveal: false, program: "test", in: editor)
        }
        expectEqual(try warnings(of: "BMW Z4", in: editor), [old])
        expectEqual(try warnings(of: "Ford Mustang", in: editor), [])
        let car = try require(editor.document.shapes.first { $0[TitleProperty.self] == "BMW Z4" })
        editor.transact("Change year") { $0.update(car.id) { $0[FieldValuesProperty.self] = FieldValues(["model": "BMW 635", "year": 1985, "miles": 61000]) } }
        expectEqual(try warnings(of: "BMW Z4", in: editor), [])
        editor.undo()
        expectEqual(try warnings(of: "BMW Z4", in: editor), [old])
        expectEqual(decisions.requests.count, 0)
    },
    test("a frame and a subboard of a type are checked by its rules: a fourth thing put in breaks one") {
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: ScriptedLanguageModel())
        @MainActor func run(_ script: String) throws { _ = try draw(script: script, dryRun: false, reveal: false, program: "test", in: editor) }
        try run(#"""
        sticky-note "Sprint" schema: "{\"type\": \"object\", \"properties\": {\"goal\": {\"type\": \"string\"}}}" rules: {"No more than three things.": "count(inside) <= 3"}
        frame "Sprint 12" below "Sprint" size: 2400x1600 is: "Sprint"
        subboard "Sprint 13" right of "Sprint 12" is: "Sprint"
        """#)
        try run(#"""
        sticky-note "One" in "Sprint 12"
        sticky-note "Two" in "Sprint 12"
        sticky-note "Three" in "Sprint 12"
        """#)
        expectEqual(try warnings(of: "Sprint 12", in: editor), [])
        try run(#"sticky-note "Four" in "Sprint 12""#)
        expectEqual(try warnings(of: "Sprint 12", in: editor), ["No more than three things."])
        expectEqual(try warnings(of: "Sprint 13", in: editor), [])
        try run((1...4).map { #"sticky-note "Job \#($0)" in "Sprint 13""# + ($0 == 1 ? "" : #" right of "Job \#($0 - 1)""#) }.joined(separator: "\n"))
        expectEqual(try warnings(of: "Sprint 13", in: editor), ["No more than three things."])
    },
    test("what a frame's rule sees is what's inside it, in full, and it's asked again as something is put in") {
        let decisions = ScriptedDecisionModel(), scheduler = ManualScheduler()
        decisions.fallback = { _ in .success(DecisionAnswers(model: "scripted", yes: ["all": 0.1, "r0": 0.1])) }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, model: ScriptedLanguageModel(), decisionModel: decisions)
        @MainActor func run(_ script: String) throws {
            _ = try draw(script: script, dryRun: false, reveal: false, program: "test", in: editor)
            spinRunLoop(until: {
                scheduler.advance(by: .milliseconds(100))
                return editor.ruleChecks?.isBusy == false
            }, timeout: 20)
        }
        try run(#"""
        sticky-note "Sprint" schema: "{\"type\": \"object\", \"properties\": {}}" rules: {"The work in it serves one goal.": true}
        frame "Sprint 12" below "Sprint" size: 2400x1600 is: "Sprint"
        """#)
        try run(#"sticky-note "Fix login" in "Sprint 12" text: "Nobody can sign in.""#)
        let sent = try require(decisions.requests.last { $0.state["shape"]?["title"] == "Sprint 12" }?.state)
        expectEqual(sent["inside it"], [["kind": "note", "title": "Fix login", "words": "Nobody can sign in."]])
    },
    test("a sentence typed in the panel is asked about in the product's words, and its formula stands under it") {
        let model = ScriptedLanguageModel()
        model.fallback = { request in
            request.system?.contains("This time <words> is a rule") == true ? .success(ModelResponse(text: "year(today) - year >= 25")) : .failure(.malformedResponse)
        }
        let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: ManualScheduler(), model: model)
        _ = try draw(script: vintageBoard, dryRun: false, reveal: false, program: "test", in: editor)
        let type = try require(editor.document.shapes.first { $0[TitleProperty.self] == "Vintage" }).id
        let chips = try require(editor.ruleChips), writer = try require(editor.ruleFormulaWriter), box = RuleBox(type: type, index: nil)
        chips.typed(old, in: box, stored: nil)
        chips.commit(box)
        spinRunLoop(until: { !writer.isAsking })
        let request = try require(model.requests.first { $0.system?.contains("This time <words> is a rule") == true })
        let own = try require(ShippedText.named(FormulaWordsPlugin.promptFile))
        expect(request.system?.hasPrefix(own) == true, "after the words every formula is asked for in")
        expectEqual(RuleBook.rules(of: type, in: editor).map(\.formula), [FormulaText("year(today) - year >= 25")])
        expectEqual(try warnings(of: "BMW Z4", in: editor), [old])
    },
    test("a rule that counts what is inside a frame costs a note put in or taken out of a thousand little, and counts each") {
        /// The main thread's time for each of sixty changes, the rules answered, with these rules on the frame's type.
        @MainActor func each(_ rules: String) throws -> Duration {
            let scheduler = ManualScheduler(), decisions = ScriptedDecisionModel()
            decisions.fallback = { request in .success(DecisionAnswers(model: "scripted", yes: Dictionary(uniqueKeysWithValues: request.questions.map { ($0.id, $0.id == "all" ? 0.9 : 0.1) }))) }
            let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: scheduler, model: ScriptedLanguageModel(), decisionModel: decisions)
            _ = try draw(script: #"""
            sticky-note "Sprint" schema: "{\"type\": \"object\", \"properties\": {}}" \#(rules)
            frame "Sprint 12" below "Sprint" size: 9000x9000 is: "Sprint"
            """#, dryRun: false, reveal: false, program: "test", in: editor)
            let frame = try require(editor.document.shapes.first { $0[TitleProperty.self] == "Sprint 12" })
            @MainActor func note(_ n: Int) -> AnyShapeRecord {
                AnyShapeRecord(ShapeRecord(StickyNote(frame: CGRect(x: 40 + (n % 40) * 210, y: 40 + (n / 40) * 210, width: 200, height: 200), text: MentionText(plain: "\(n)"))))
            }
            @MainActor func rest() {
                spinRunLoop(until: {
                    scheduler.advance(by: .milliseconds(20))
                    return editor.formulas?.isBusy == false
                }, timeout: 20)
                scheduler.advance(by: .zero)
            }
            let first = (0 ..< 1000).map(note)
            editor.transact("Add") { for note in first { $0.insert(note) }; $0.setContainer(first.map(\.id), to: frame.id) }
            rest()
            let counts = rules.contains("count(inside)"), over = "No more than a thousand things."
            expectEqual(try warnings(of: "Sprint 12", in: editor).contains(over), false)
            var spent: [Duration] = []
            for n in 0 ..< 30 {
                let more = note(1000 + n)
                spent.append(threadCPUTime {
                    editor.transact("Add") {
                        $0.insert(more)
                        $0.setContainer(more.id, to: frame.id)
                    }
                    rest()
                })
                expectEqual(try warnings(of: "Sprint 12", in: editor).contains(over), counts, "\(n)")
                spent.append(threadCPUTime {
                    editor.transact("Delete") { $0.delete([more.id]) }
                    rest()
                })
                expectEqual(try warnings(of: "Sprint 12", in: editor).contains(over), false, "\(n)")
            }
            return spent.sorted()[spent.count / 2]
        }
        let none = try each(""), counted = try each(#"rules: {"No more than a thousand things.": "count(inside) <= 1000"}"#)
        let both = try each(#"rules: {"No more than a thousand things.": "count(inside) <= 1000", "It has one goal.": true}"#)
        expect(counted < none + .milliseconds(3), "\(counted) with it, \(none) without")
        expect(both < none + .milliseconds(4), "\(both) beside one a model judges, \(none) without")
    },
])
