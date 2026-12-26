@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import GitHub
import TestKit

private let commits = [PullName("acme/shop#447")!: "9c1d2ef", PullName("acme/shop#448")!: "1a2b3c4"]
private let yes = Answer.yes(LandYes(commits: commits, at: acmeNow))

private func permissions(_ path: String) -> Int {
    (try? FileManager.default.attributesOfItem(atPath: path))?[.posixPermissions] as? Int ?? 0
}

@MainActor let answersTests = Suite("Answers", [
    test("a yes, a no and a pause are read back, and taking one back deletes its file") {
        let folder = temporaryFolder(), answers = Answers(folder: folder)
        expectEqual(answers.landing(card: "acme/shop#447 stack", board: "B", account: "zed"), .never)
        for answer in [yes, .no, .paused] {
            expect(answers.set(answer, card: "acme/shop#447 stack", board: "B", account: "zed", at: acmeNow))
            expectEqual(answers.landing(card: "Acme/Shop#447 stack", board: "B", account: "Zed"), answer)
        }
        expectEqual(answers.landing(card: "acme/shop#447 stack", board: "B", account: "sam"), .never)
        expectEqual(answers.landing(card: "acme/shop#447 stack", board: "C", account: "zed"), .never)
        expectEqual(answers.landing(card: "acme/shop#447", board: "B", account: "zed"), .never)
        expectEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1)
        expect(answers.set(.never, card: "acme/shop#447 stack", board: "B", account: "zed", at: acmeNow))
        expectEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [])
    },
    test("a yes from before the branch was kept in it is still read") {
        let folder = temporaryFolder(), answers = Answers(folder: folder)
        let into = Answer.yes(LandYes(commits: commits, base: "main", at: acmeNow))
        answers.set(into, card: "acme/shop#447 stack", board: "B", account: "zed", at: acmeNow)
        expectEqual(answers.landing(card: "acme/shop#447 stack", board: "B", account: "zed"), into)
        let file = folder.appending(path: try require(FileManager.default.contentsOfDirectory(atPath: folder.path).first))
        let text = try String(contentsOf: file, encoding: .utf8), older = text.replacingOccurrences(of: #""base":"#, with: #""unread":"#)
        expect(older != text, text)
        try older.write(to: file, atomically: true, encoding: .utf8)
        expectEqual(answers.landing(card: "acme/shop#447 stack", board: "B", account: "zed"), yes)
    },
    test("each is a file of the user's alone, whose name holds nothing the names could") {
        let folder = temporaryFolder().appending(path: "allowed", directoryHint: .isDirectory), answers = Answers(folder: folder)
        expect(answers.set(yes, card: "../../$(rm)/x", board: "../..", account: "a/b", at: acmeNow))
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        expectEqual(names.count, 1)
        expect(names[0].range(of: "^[0-9a-f]{64}\\.json$", options: .regularExpression) != nil, names[0])
        expectEqual(permissions(folder.path), 0o700)
        expectEqual(permissions(folder.appending(path: names[0]).path), 0o600)
        expectEqual(answers.landing(card: "../../$(rm)/x", board: "../..", account: "a/b"), yes)
    },
    test("re-running is the board's, or one repository's, and an answer for the board is every repository's") {
        let answers = Answers(folder: temporaryFolder())
        let rerun = Answer.yes(RerunYes(at: acmeNow))
        answers.set(rerun, repository: nil, board: "B", account: "zed", at: acmeNow)
        expectEqual(answers.rerunning(repository: repo("acme/shop"), board: "B", account: "zed"), rerun)
        answers.set(Answer<RerunYes>.no, repository: repo("acme/web"), board: "B", account: "zed", at: acmeNow)
        expectEqual(answers.rerunning(repository: repo("acme/web"), board: "B", account: "zed"), .no)
        expectEqual(answers.rerunning(repository: repo("acme/shop"), board: "B", account: "zed"), rerun)
        expectEqual(answers.rerunning(repository: nil, board: "B", account: "zed"), rerun)
        answers.set(Answer<RerunYes>.paused, repository: nil, board: "B", account: "zed", at: acmeNow)
        expectEqual(answers.rerunning(repository: repo("acme/web"), board: "B", account: "zed"), .paused)
        answers.set(Answer<RerunYes>.never, repository: nil, board: "B", account: "zed", at: acmeNow)
        expectEqual(answers.all(), [])
    },
    test("all of them are listed, the newest first, and each can be taken back") {
        let answers = Answers(folder: temporaryFolder())
        answers.set(yes, card: "acme/shop#447 stack", board: "B", boardName: "Checkout", account: "zed", at: .ago(hours: 1))
        answers.set(Answer.yes(RerunYes(at: acmeNow)), repository: nil, board: "B", boardName: "Checkout", account: "zed", at: acmeNow)
        expectEqual(answers.all().map(\.about), [.rerunning(repository: nil), .landing(card: "acme/shop#447 stack")])
        expectEqual(answers.all().map(\.boardName), ["Checkout", "Checkout"])
        answers.takeBack(answers.all()[0])
        expectEqual(answers.all().map(\.about), [.landing(card: "acme/shop#447 stack")])
    },
    test("with no folder none is kept") {
        let answers = Answers(folder: nil)
        expect(!answers.set(yes, card: "acme/shop#447", board: "B", account: "zed", at: acmeNow))
        expectEqual(answers.landing(card: "acme/shop#447", board: "B", account: "zed"), .never)
    },
    test("a file has an identity from its first answer, and undoing that step takes the answer's hold on it") {
        let world = try World(folder: temporaryFolder())
        world.github.put(pull("acme/shop#447"))
        let board = world.open([pullCard("acme/shop#447")])
        world.pass(1)
        let gitHub = try require(board.editor.gitHub)
        expectEqual(gitHub.fileID, nil)
        expectEqual(gitHub.landing(card: "acme/shop#447"), .never)
        expect(gitHub.setLanding(.never, card: "acme/shop#447"))
        expectEqual(gitHub.fileID, nil, "nothing to take back writes nothing")

        expect(gitHub.setLanding(yes, card: "acme/shop#447"))
        let id = try require(gitHub.fileID)
        expectEqual(gitHub.landing(card: "acme/shop#447"), yes)
        let revision = board.editor.revision
        expect(gitHub.setRerunning(.yes(RerunYes(at: acmeNow)), repository: nil, byAgent: true))
        expectEqual(board.editor.revision, revision, "the identity is written once")
        expectEqual(gitHub.fileID, id)

        // The same file elsewhere on this Mac has the same answers.
        let again = world.open(board.editor.file)
        expectEqual(again.editor.gitHub?.landing(card: "acme/shop#447"), yes)

        board.editor.undo()
        expectEqual(gitHub.fileID, nil)
        expectEqual(gitHub.landing(card: "acme/shop#447"), .never)
        board.editor.redo()
        expectEqual(gitHub.landing(card: "acme/shop#447"), yes)
    },
    test("nothing is answered before it's known whose account this is") {
        let world = try World(folder: temporaryFolder())
        world.github.trouble = .signedOut
        let board = world.open([pullCard("acme/shop#447")])
        world.pass(1)
        expectEqual(board.editor.gitHub?.setLanding(yes, card: "acme/shop#447"), false)
        expectEqual(board.editor.gitHub?.fileID, nil)
    },
])
