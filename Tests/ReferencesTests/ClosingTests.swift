import AppKit
import CanvasTesting
import LanguageModels
import Queries
import QueryTranslation
import References
import TestKit

// A file closed while references are asking: the editor goes, and what it had out stops with it. A
// model call in flight is cancelled (it would otherwise run on, up to a minute, spending the
// person's tokens on an answer nothing lands), and so are the batch, the waits and the draft's
// request. A scripted model holds the call, never the network; the editor is held only here, so
// letting go of it is the file closing.

/// The shipped Reference over boxes, with a translator whose model is `model`.
@MainActor private func closingHarness(_ model: ScriptedLanguageModel) throws -> EditorHarness {
    let h = try referenceHarness([LanguageModelsPlugin(model: model), QueryTranslationPlugin(prompt: "You write one query.", referenceRule: "Stored.")])
    h.addBox("Plan B", at: CGRect(x: 100, y: 2_000, width: 100, height: 60))
    h.addBox("Cellar", at: CGRect(x: 300, y: 2_000, width: 100, height: 60))
    return h
}

@MainActor private func spin(_ done: @autoclosure () -> Bool, file: StaticString = #fileID, line: UInt = #line) {
    _ = spinRunLoop(until: { done() }, file: file, line: line)
}

@MainActor let closingTests = Suite("A file closed while references ask", [
    test("a model call holding a translation is cancelled when the editor goes: its answer is never taken, and no timer is left") {
        let model = ScriptedLanguageModel(answers: ["box"])
        model.holdsAnswers = true
        var h: EditorHarness? = try closingHarness(model)
        let scheduler = try require(h?.scheduler)
        weak var closing = h?.editor
        let id = try require(h?.addReference(words: "blocked work"))
        try require(h?.editor.references).interpret(id)
        spin(model.waiting == 1)
        expect(scheduler.pendingCount > 0, "the call's deadline is armed")
        h = nil
        spin(model.waiting == 0 && model.answered == 1 && scheduler.pendingCount == 0)
        expect(closing == nil, "the editor went as its file closed")
        expectEqual(model.waiting, 0, "the call isn't left holding")
        expectEqual(model.answered, 1, "the call ended: cancelled")
        expectEqual(model.queued.count, 1, "and took no answer")
        expectEqual(scheduler.pendingCount, 0, "its deadline went with it")
    },
    test("closing the editor with a batch out and a wait armed leaves nothing running: no timer, and the engine is let go of") {
        var h: EditorHarness? = try referenceHarness()
        let scheduler = try require(h?.scheduler)
        weak var closing = h?.editor
        weak var engine = h?.editor.queries
        h?.addBox("Alpha", at: CGRect(x: 100, y: 100, width: 100, height: 60))
        _ = try require(h?.addReference(query: "box"))
        h?.wait(0)                                                                       // the hop: asked, the batch is out
        expectEqual(try require(h?.editor.references).batchesAsked, 1)
        expect(try require(h?.editor.references).isFinding, "a batch is out")
        h?.addBox("Beta", at: CGRect(x: 250, y: 100, width: 100, height: 60))           // a commit: the wait for quiet, beside it
        expect(scheduler.pendingCount >= 2, "the wait and the finding timer are armed: \(scheduler.pendingCount)")
        h = nil
        expect(closing == nil, "the editor went as its file closed")
        expectEqual(scheduler.pendingCount, 0, "nothing left to fire")
        spin(engine == nil)
        expect(engine == nil, "the batch ended and let go of the engine")
    },
    // Should anything hold the service past its editor (a batch doesn't: the next test), what runs after a wait, a batch's next
    // step and the waits the scheduler fires, asks first whether the editor is there, since reading it then is fatal (a test
    // whose editor went as it ended crashed the run so). Here the test holds the service, from before the batch's answers come.
    test("a service held past its editor reads nothing of it: a batch asked before the editor went lands nothing, and the wait for quiet asks nothing") {
        var h: EditorHarness? = try referenceHarness()
        let scheduler = try require(h?.scheduler)
        weak var closing = h?.editor
        weak var engine = h?.editor.queries
        h?.addBox("Alpha", at: CGRect(x: 100, y: 100, width: 100, height: 60))
        _ = try require(h?.addReference(query: "box"))
        h?.wait(0)                                                                       // the hop: asked, the batch is out
        let state = try require(h?.editor.references)
        expectEqual(state.batchesAsked, 1)
        h?.addBox("Beta", at: CGRect(x: 250, y: 100, width: 100, height: 60))           // a commit: the wait for quiet armed
        h = nil
        expect(closing == nil, "the editor went, the service held on")
        spin(engine == nil)
        expect(engine == nil, "the batch's answers came and it ended")
        expectEqual(state.batchesLanded, 0, "landing nothing")
        scheduler.advance(by: .seconds(1))                                               // the wait for quiet and the finding timer
        expectEqual(state.batchesAsked, 1, "the wait for quiet asked nothing")
    },
    test("closing the editor while a batch's answers are worked out for Topology takes the references' state with it: nothing is left to fire, and nothing lands") {
        var h: EditorHarness? = try referenceHarness()
        let scheduler = try require(h?.scheduler)
        weak var closing = h?.editor
        weak var state = h?.editor.references
        weak var engine = h?.editor.queries
        let gate = Gate()
        state?.preparingGate = { await gate.passed() }
        h?.addBox("Alpha", at: CGRect(x: 100, y: 100, width: 100, height: 60))
        _ = try require(h?.addReference(query: "box", all: true))
        h?.wait(0)                                                                       // the hop: asked
        spin(gate.isReached)                                                             // answered: what Topology takes waits at the gate
        expectEqual(state?.batchesLanded, 0, "the batch is out, past the engine")
        h?.addBox("Beta", at: CGRect(x: 250, y: 100, width: 100, height: 60))           // a commit: the wait for quiet, beside it
        h = nil
        expect(closing == nil, "the editor went as its file closed")
        expect(state == nil, "and the references' state with it, though their batch is out")
        expectEqual(scheduler.pendingCount, 0, "nothing left to fire")
        // Held by the batch, the state outlived its editor, and its landing read the editor gone: the gate stays shut then,
        // so the batch never lands.
        guard state == nil else { return }
        gate.open()
        spin(engine == nil)
        expect(engine == nil, "the batch ended, landing nothing, and let go of the engine")
    },
])

/// Shut until opened: what a batch's working out waits at (`preparingGate`), and whether it has come to it.
private final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var opened = false, reached = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    var isReached: Bool { lock.withLock { reached } }

    func passed() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let through = lock.withLock {
                reached = true
                if !opened { waiting.append(continuation) }
                return opened
            }
            if through { continuation.resume() }
        }
    }

    func open() {
        let held = lock.withLock {
            opened = true
            defer { waiting = [] }
            return waiting
        }
        for continuation in held { continuation.resume() }
    }
}
