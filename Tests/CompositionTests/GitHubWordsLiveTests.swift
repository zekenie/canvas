import AppKit
@_spi(Host) import Canvas
import Foundation
import GitHub
import LanguageModels
import Mentions
import Selection
import ShippedTesting
import StickyNotes
import TestKit

// Words typed in the GitHub field against the real model (GITHUB_LIVE=1 only: test.sh never sets it, and nothing else here reaches the network, nor does
// this one reach GitHub): each case of scripts/github-prompts/cases.tsv typed in the field of an editor of the shipped plugins, on a board of its own, with
// a made-up GitHub to look in (MadeUpGitHub), and the card it comes to, or the line under the words, held to what the case says.
// scripts/github-prompts/README.md says how to run it. Without GITHUB_LIVE, only the cases' own check runs.

private let casesPath = "scripts/github-prompts/cases.tsv"

private struct WordsCase {
    let id: String, words: String
    /// What the `@` in the words stands for: a card of GitHub's by its name, or a note's text; nil for no mention.
    let mentioned: String?
    /// The card's link by its name, `stack`, `SEARCH` and what it has to list (nothing after it: nothing yet), `ASK` or `NONE`.
    let expected: String
    let category: String
}

@MainActor private func wordsCases() throws -> [WordsCase] {
    let lines = try String(contentsOfFile: casesPath, encoding: .utf8).split(separator: "\n").map(String.init)
    _ = try require(lines.first == "id\twords\tmentioned\texpected\tcategory" ? true : nil, "\(casesPath)'s header")
    return try lines.dropFirst().map { line in
        let cells = line.components(separatedBy: "\t")
        _ = try require(cells.count == 5 ? true : nil, "five columns: \(line)")
        return WordsCase(id: cells[0], words: cells[1], mentioned: cells[2] == "-" ? nil : cells[2], expected: cells[3], category: cells[4])
    }
}

private struct WordsRun {
    let id: String, category: String, came: String, passed: Bool, answers: [String], milliseconds: Int, tokensIn: Int, tokensOut: Int
}

/// What the field came to: a card's name, or `NONE`, `ASK …`, or another line's words.
@MainActor private func came(_ id: ShapeID, in editor: CanvasEditor) -> String {
    guard let record = editor.document[id] else { return "gone" }
    if record.kind == AskCard.kind {
        let said = editor.accessibleDescription(of: id)?.value ?? "", note = said.split(separator: ". ").last.map(String.init) ?? ""
        return note == "Nothing found" ? "NONE" : note.hasSuffix("?") ? "ASK \(note)" : note
    }
    if record.kind == StackCard.kind { return "stack" }
    if let search = record.typed(as: SearchCard.self)?.props.query { return "SEARCH \(search.text)" }
    return record.typed(as: PullRequestCard.self)?.props.pull?.text ?? record.typed(as: RepositoryCard.self)?.props.repo?.text
        ?? record.typed(as: ItemCard.self)?.props.link?.text ?? "a card of nothing"
}

@MainActor private func isRight(_ came: String, _ expected: String) -> Bool {
    if expected == "ASK" { return came.hasPrefix("ASK ") }
    // A set with nothing in it now.
    if expected == "SEARCH" { return came.hasPrefix("SEARCH ") && MadeUpGitHub.search(String(came.dropFirst(7))).isEmpty }
    guard expected.hasPrefix("SEARCH ") else { return came.caseInsensitiveCompare(expected) == .orderedSame }
    guard came.hasPrefix("SEARCH ") else { return false }
    return Set(MadeUpGitHub.search(String(came.dropFirst(7))).map(\.text)) == Set(expected.split(separator: " ").dropFirst().map(String.init))
}

@MainActor private func ask(_ one: WordsCase, model: any LanguageModel) async throws -> WordsRun {
    let recorder = RecordingModel(model)
    let editor = ShippedPlugins.makeEditor(document: CanvasDocument(), scheduler: TaskScheduler(), model: recorder, gitHub: MadeUpGitHub.client())
    editor.viewportDidResize(to: CGSize(width: 1200, height: 800))
    editor.turn(GitHubKit.self, on: true)
    var words = MentionText(stringLiteral: one.words)
    if let mentioned = one.mentioned {
        let other = ShapeID(), box = CGRect(x: 40, y: 40, width: 360, height: 97)
        editor.transact { transaction in
            if mentioned.hasPrefix("acme/") {
                transaction.insert(ShapeRecord(id: other, ItemCard(frame: box, link: ItemName(mentioned))))
            } else {
                transaction.insert(ShapeRecord(id: other, StickyNote(frame: box, text: MentionText(stringLiteral: mentioned))))
            }
        }
        words = MentionText([.text(String(one.words.dropLast())), .mention(PartAddress(other), label: "it")])
    }
    let id = ShapeID()
    editor.transact { $0.insert(ShapeRecord(id: id, AskCard(frame: CGRect(x: 500, y: 300, width: 360, height: 44), text: words))) }
    editor.selectedShapeIDs = [id]
    editor.beginEditing(id)
    let view = try require(editor.makeEditingView())
    let start = ContinuousClock.now
    view.firstResponder.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    while editor.accessibleDescription(of: id)?.value?.hasSuffix("Looking") == true { try await Task.sleep(for: .milliseconds(50)) }
    let elapsed = ContinuousClock.now - start, result = came(id, in: editor)
    let responses = recorder.calls.compactMap { try? $0.get() }
    let answers = recorder.calls.map { call in
        switch call {
        case .success(let response): response.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ⏎ ")
        case .failure(let error): "(\(error.message))"
        }
    }
    return WordsRun(id: one.id, category: one.category, came: result, passed: isRight(result, one.expected), answers: answers, milliseconds: Int(elapsed / .milliseconds(1)),
                    tokensIn: responses.reduce(0) { $0 + $1.inputTokens }, tokensOut: responses.reduce(0) { $0 + $1.outputTokens })
}

@MainActor let gitHubWordsLiveTests = Suite("GitHub from words, live", [
    test("the cases: each is of something the made-up GitHub has, and a search of it finds what GitHub's would") {
        let cases = try wordsCases()
        expectEqual(Set(cases.map(\.id)).count, cases.count)
        let links = Set(MadeUpGitHub.things.map(\.text) + MadeUpGitHub.repositories.map(\.name) + MadeUpGitHub.people.map(\.0)
            + MadeUpGitHub.releases.flatMap { repo, all in all.map { "\(repo) \($0.0)" } } + MadeUpGitHub.branches.flatMap { repo, all in all.map { "\(repo):\($0)" } })
        for one in cases where !["ASK", "NONE", "stack", "SEARCH"].contains(one.expected) {
            for name in one.expected.hasPrefix("SEARCH ") ? one.expected.split(separator: " ").dropFirst().map(String.init) : [one.expected] {
                expect(links.contains(name), "\(one.id): \(name)")
            }
        }
        @MainActor func found(_ search: String) -> [String] { MadeUpGitHub.search(search).map(\.text) }
        expectEqual(found("is:pr author:sam-okafor repo:acme/web is:open"), ["acme/web#428"])
        expectEqual(Set(found("is:open label:incident")), ["acme/shop#463", "acme/shop#464", "acme/infra#93"])
        expectEqual(found("is:pr refund partial order"), ["acme/shop#470"])
        expectEqual(Set(found("repo:acme/web repo:acme/infra is:merged")), ["acme/web#436", "acme/web#420", "acme/infra#91"])
        expectEqual(found("the postgres upgrade PR"), [], "every word has to be there")
    },

    test("with GITHUB_LIVE=1: each case typed in the field, and what it came to") {
        let environment = ProcessInfo.processInfo.environment
        guard environment["GITHUB_LIVE"] == "1" else { return }
        let via = environment["GITHUB_VIA"]
        if let missing = missingModel(via: via) { return expect(false, missing) }
        let only = environment["GITHUB_CASES"].map { Set($0.split(separator: ",").map(String.init)) }, runs = max(Int(environment["GITHUB_RUNS"] ?? "") ?? 1, 1)
        let cases = try wordsCases().filter { only?.contains($0.id) ?? true }
        var waiting = (0..<runs).flatMap { _ in cases }[...], done: [WordsRun] = []
        let jobs = max(Int(environment["GITHUB_JOBS"] ?? "") ?? 6, 1)
        try awaitResult(timeout: Double(cases.count * runs) * 30 + 60) {
            let workers = (0..<jobs).map { _ in
                Task { @MainActor in
                    while let next = waiting.popFirst() { done.append(try await ask(next, model: evaluatedModel(via: via))) }
                }
            }
            for worker in workers { try await worker.value }
        }
        for one in cases {
            for run in done where run.id == one.id {
                print("\(run.passed ? "  " : "✗ ")\(run.id) \(one.words) → \(run.came)\(run.passed ? "" : "  (\(one.expected))")  \(run.answers.joined(separator: " | "))  \(run.milliseconds) ms")
            }
        }
        for category in Set(cases.map(\.category)).sorted() {
            let own = done.filter { $0.category == category }
            print("── \(category): \(own.filter(\.passed).count) of \(own.count)")
        }
        let right = done.filter(\.passed).count, times = done.map(\.milliseconds), count = max(done.count, 1)
        print("── all: \(right) of \(done.count); p50 \(percentile(times, 0.5)) ms, p90 \(percentile(times, 0.9)) ms; "
            + "mean tokens \(done.reduce(0) { $0 + $1.tokensIn } / count) in, \(done.reduce(0) { $0 + $1.tokensOut } / count) out; "
            + "\(String(format: "%.1f", Double(done.reduce(0) { $0 + $1.answers.count }) / Double(count))) answers each")
        if only == nil { expect(atLeast(90, right, of: done.count), "nine in ten come to what they mean: \(right) of \(done.count)") }
    },
])
