import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import Formulas
import Prompts
import Selection
import TestKit
import Titles

private struct Dice: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
    mutating func pick<T>(_ from: [T]) -> T? { from.isEmpty ? nil : from[Int(next() >> 8) % from.count] }
    mutating func roll(_ sides: Int) -> Int { Int(next() >> 8) % sides }
}

private let words = ["one", "two", "- é", "# 🧵 three", "", "שלום", "- x", "`code`", "one"]

private func changed(_ text: String, _ dice: inout Dice) -> String {
    var lines = text.components(separatedBy: "\n")
    for _ in 0...dice.roll(2) {
        let at = dice.roll(lines.count + 1), word = dice.pick(words)!
        switch dice.roll(4) {
        case 0, 1: lines.insert(word, at: at)
        case 2: if at < lines.count { lines.remove(at: at) }
        default: if at < lines.count { lines[at] += word }
        }
    }
    return lines.joined(separator: "\n")
}

/// A skill typed in, undone, locked, opened again and answered for while its folder is written by somebody else, `steps` things in all; then what
/// each side has.
@MainActor private func play(_ seed: UInt64, _ steps: Int) throws {
    var dice = Dice(seed), log: [String] = []
    let mac = FakeMac(), folder = mac.skill()
    var board = try SavedBoard(mac), editor = board.editor
    let url = editor.fileURL
    board.save()
    editor.undoHistory.seal()
    var isAnswered = false
    func files() -> [ShapeID] { SkillContents(of: board.skill, in: editor.file)!.files.map(\.id) }
    func paths() -> [String] { everything(in: folder).keys.sorted() }
    func lock(_ shape: ShapeID, _ on: Bool) { editor.transact { $0.update(shape) { $0[Frozen.self] = on ? true : nil } } }
    func answer() -> Bool {
        for shape in [board.skill] + files() {
            guard let notice = board.notice(shape), let choice = dice.pick(notice.choices.filter { $0.title.hasPrefix("Keep") || $0.title == "Save Again" }) else { continue }
            log.append("answer \(choice.title)")
            isAnswered = true
            editor.promptBoard?.choose(choice.id, of: shape)
            board.rest()
            return true
        }
        return false
    }
    func mine() -> [ShapeID: String] {
        let side = BoardSkill(of: board.skill, in: editor.file, kept: editor.file[PulledLinesProperty.self], board: nil)!
        return Dictionary(uniqueKeysWithValues: side.snapshot.files.map { ($0.id, String(decoding: $0.content.bytes ?? Data(), as: UTF8.self)) })
    }
    func theirs() -> [String: String] { everything(in: folder).mapValues { String(decoding: $0, as: UTF8.self) } }
    var saidHere = Set(mine().values), saidThere = Set(theirs().values)
    func sample() {
        saidHere.formUnion(mine().values)
        saidThere.formUnion(theirs().values)
    }
    // Till something is answered, nothing goes that the other side never had.
    func quietly(_ body: () -> Void) {
        let (here, there) = (mine(), theirs())
        saidHere.formUnion(here.values)
        saidThere.formUnion(there.values)
        body()
        let (hereNow, thereNow) = (mine(), theirs())
        defer {
            saidHere.formUnion(hereNow.values)
            saidThere.formUnion(thereNow.values)
        }
        guard !isAnswered else { return }
        for (file, text) in here where hereNow[file] != text && !saidThere.contains(text) {
            expect(false, "seed \(seed): \(text.debugDescription) went from the board, now \(hereNow[file].debugDescription)\n\(log.joined(separator: ", "))")
        }
        for (path, text) in there where thereNow[path] != text && !thereNow.values.contains(text) && !saidHere.contains(text) && !hereNow.values.contains(text) {
            expect(false, "seed \(seed): \(text.debugDescription) went from \(path), now \(thereNow[path].debugDescription)\n\(log.joined(separator: ", "))")
        }
    }
    for step in 0..<steps {
        switch dice.roll(21) {
        case 0, 1, 2:
            if let file = dice.pick(files()), let text = board.text(file) { log.append("type"); board.type(changed(text, &dice), in: file) }
        case 3: log.append("add"); board.h.file("f\(step).md", "New \(step)\n", in: board.skill, at: CGPoint(x: 20, y: 300))
        case 4:
            if let file = dice.pick(files().filter { $0 != board.main }), editor.editingShapeID != file { log.append("delete"); editor.transact { $0.delete([file]) } }
        case 5: if let file = dice.pick(files().filter { $0 != board.main }) { log.append("rename"); board.title(file, "r\(step).md") }
        case 6: log.append("undo"); editor.endEditing(); if editor.undoHistory.undoName != "Save To Folder" { editor.undo() }
        case 7: log.append("redo"); editor.endEditing(); editor.redo()
        case 8, 9, 10:
            if let path = dice.pick(paths()), let text = read(path, in: folder) { log.append("disk write \(path)"); lay(path, changed(text, &dice), in: folder) }
        case 11: log.append("disk add"); lay("d\(step).md", "Disk \(step)\n", in: folder)
        case 12: if let path = dice.pick(paths().filter { $0 != "SKILL.md" }) { log.append("disk delete \(path)"); try FileManager.default.removeItem(at: folder.appending(path: path)) }
        case 13:
            if let path = dice.pick(paths().filter { $0 != "SKILL.md" }) {
                log.append("disk rename \(path)")
                try FileManager.default.moveItem(at: folder.appending(path: path), to: folder.appending(path: "m\(step).md"))
            }
        case 14: if let file = dice.pick(files()) { log.append("edit"); _ = editor.beginEditing(file) }
        case 15: log.append("end"); editor.endEditing()
        case 16: if let shape = dice.pick(files() + [board.skill]) { log.append("lock"); lock(shape, dice.roll(2) == 0) }
        case 17:
            if let file = dice.pick(files()) { log.append("pull"); board.pull("p\(step)", (0..<dice.roll(4)).map { "- pulled \(step) \($0)" }, in: file) }
        case 18: if seed % 2 == 0 { _ = answer() }
        case 19:
            log.append("reopen")
            let file = editor.file, wasLocked = editor.isReadOnly(board.skill)
            editor.fileLocationDidChange(to: nil)
            mac.folders.finish()
            sample()
            if !wasLocked, dice.roll(2) == 0, let path = dice.pick(paths()), let text = read(path, in: folder) { log.append("disk write \(path)"); lay(path, changed(text, &dice), in: folder) }
            board = try SavedBoard(mac, at: url, file: file)
            editor = board.editor
            sample()
        default: break
        }
        switch dice.roll(3) {
        case 0: log.append("hear"); quietly(board.hear)
        case 1: log.append("pause"); quietly(board.pause)
        default: break
        }
    }
    editor.endEditing()
    lock(board.skill, false)
    for file in files() { lock(file, false) }
    var rounds = 0
    repeat {
        rounds += 1
        quietly(board.pause)
        quietly(board.hear)
        quietly(board.pause)
    } while answer() && rounds < 60
    let here = Dictionary(uniqueKeysWithValues: mine().map { (editor.file.record($0.key)!.typed(as: SkillFile.self)!.path!.text, $0.value) }), there = theirs()
    expect(here == there, "seed \(seed), \(rounds) rounds, \(board.said())\nboard \(here)\nfolder \(there)\n\(log.joined(separator: ", "))")
}

@MainActor let savedFuzz = Suite("Skill folders: at random", [
    test("whatever is done on either side, once it's quiet and answered the two are the same") {
        let seeds = ProcessInfo.processInfo.environment["SKILL_SEEDS"].flatMap(UInt64.init) ?? 12
        for seed in 1...max(1, seeds) { try play(seed, 30) }
    },
])
