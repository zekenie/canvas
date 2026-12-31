import Canvas
import Foundation
import Titles

/// A skill as its board has it at one moment: everything its folder is compared with.
public struct BoardSkill: Sendable, Equatable {
    /// The board file's path, empty for one never saved.
    public let board: String
    /// What the folder would hold, its pulled lines written out and none that runs a command among them.
    public let snapshot: SkillSnapshot
    /// Every file card of the skill, one with no name or a name taken among them: its file in the folder isn't given up for that.
    public let held: Set<ShapeID>
    /// The text of each page that has pulls, with their markers in it.
    public let pages: [ShapeID: String]
    /// Where each page's pulled lines are in what's written.
    public let pulled: [ShapeID: [PulledSpan]]
    /// The pulled lines left out of each page.
    public let leftOut: [ShapeID: [CommandGuard.LeftOut]]

    public var skill: ShapeID { snapshot.skill }

    /// Nil for a shape that isn't a skill of the file.
    public init?(of skill: ShapeID, in file: CanvasFile, kept: KeptPulls, board: URL?) {
        let pulls = GuardedPulls(kept)
        guard let contents = SkillContents(of: skill, in: file), let snapshot = SkillSnapshot(of: skill, in: file, pulls: pulls) else { return nil }
        self.board = board?.path ?? ""
        self.snapshot = snapshot
        held = Set(contents.files.map(\.id))
        let written = contents.files.map { ($0, pulls.page($0.props.text, of: $0.id)) }.filter { !$0.1.pulled.isEmpty }
        pages = Dictionary(uniqueKeysWithValues: written.map { ($0.0.id, $0.0.props.text) })
        pulled = Dictionary(uniqueKeysWithValues: written.map { ($0.0.id, $0.1.pulled) })
        leftOut = Dictionary(uniqueKeysWithValues: written.filter { !$0.1.leftOut.isEmpty }.map { ($0.0.id, $0.1.leftOut) })
    }
}

/// What the folder asks of the board.
public struct FolderEdit: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The card takes the folder's file; one the board has no card for gets one.
        case take
        /// The file left the folder: the card goes.
        case remove
        /// Which to keep is the person's to say (`FolderLink.keep`). Neither is touched until then.
        case ask
    }

    public let kind: Kind
    /// The card; nil for a file the board never had. One the board no longer has is the card it was.
    public let file: ShapeID?
    /// Where it is in the folder, and for one to take what the card is to be called.
    public let path: FilePath
    /// What the folder has; nil for one it hasn't.
    public let disk: FolderContents.File?
    /// What was last agreed: a page's text and where its pulled lines were, to tell new lines and changed pulls by.
    public let known: WrittenFile?

    /// Whether the folder has it as it was left, and only the board differs: what a link that asks first asks about.
    public var isOfBoardAlone: Bool { known.map { $0.diskHash == disk?.hash } ?? (disk == nil) }
}

/// What stopped one file from being written, moved or trashed.
public struct FolderProblem: Sendable, Equatable {
    public enum Why: Sendable, Equatable {
        /// It changed as it was about to be written: it's read again.
        case changed
        case blocked
        /// Too large for the board to hold, and not in the folder or the Trash.
        case notHeld
        case failed(String)
    }

    public let path: FilePath
    public let why: Why
}

/// How a skill's folder stands, after a comparison and what it wrote.
public struct FolderReport: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        /// The folder has all of the board that it's to have, but for what `edits` asks and `problems` says.
        case compared
        /// No folder, or no `SKILL.md` in it: nothing is changed on either side.
        case missing
        /// Another board keeps this folder, by its path: this one neither reads nor writes until it's claimed.
        case onAnotherBoard(String)
        /// More in it, or on the board, than a skill may have: nothing is written.
        case readOnly(FolderContents.Limit)
    }

    public let folder: URL
    public let state: State
    public var edits: [FolderEdit] = []
    public var problems: [FolderProblem] = []
    public var others: [FolderContents.Other] = []
    /// For a folder that's missing, whether this Mac has written there for this skill.
    public var isWritten = false
}

public enum SaveResult: Sendable, Equatable {
    case saved
    /// The folder already holds just this skill: it's the skill's now, and nothing was written.
    case adopted
    /// Something else is there under that name. Nothing was touched.
    case taken
    /// More than a skill may have, on the board or in the folder. Nothing was touched.
    case tooMuch(FolderContents.Limit)
    case failed(String)
}

/// The reading and writing of every folder, and the record of it, on one queue: everything here is called on it.
final class FolderDesk: @unchecked Sendable {
    let queue = DispatchQueue(label: "infinite-canvas.prompts.folders", qos: .utility)
    private let trash: any Trashing
    private var records: FolderRecords
    /// What was last tried in a folder and didn't all go, and what came of it.
    private var stuck: [String: (plan: FolderPlan, report: FolderReport)] = [:]

    init(support: URL?, trash: any Trashing) {
        self.trash = trash
        records = FolderRecords(folder: support)
    }

    /// `asksFirst` writes nothing the person hasn't said to. `isEcho` is for having only heard from the folder: a try that failed is heard too,
    /// so the same one isn't made again for it.
    func compare(_ folder: URL, _ side: BoardSkill, isOpening: Bool = false, settled: Set<ShapeID> = [], asksFirst: Bool = false,
                 keeps: [String: FolderPlan.Keep] = [:], isEcho: Bool = false) -> FolderReport {
        let root = SkillFolders.resolved(folder)
        var record = records[root.path]
        if let found = record, found.board != side.board || found.skill != side.skill {
            if found.board != side.board, isThere(found.board) { return FolderReport(folder: folder, state: .onAnotherBoard(found.board)) }
            // A board moved or renamed keeps its ids. Another skill has no claim to what that one wrote.
            if found.skill != side.skill { record = nil }
        }
        // Looked for first: a board may name any folder, and one with no `SKILL.md` isn't walked.
        guard FolderWriter.info(root.appending(path: FilePath.main.text)) != nil, let contents = FolderContents.read(root), contents.isSkill else {
            return FolderReport(folder: folder, state: .missing, isWritten: record != nil)
        }
        if let limit = contents.limit ?? FolderContents.limit(of: side.snapshot.files) {
            return FolderReport(folder: folder, state: .readOnly(limit), others: contents.others)
        }
        let made = FolderPlan.make(board: side.snapshot.files, held: side.held, disk: contents, known: record?.files, isOpening: isOpening, settled: settled)
        let plan = (asksFirst ? made.asking() : made).keeping(keeps)
        if isEcho, let last = stuck[root.path], last.plan == plan { return last.report }
        var report = carryOut(plan, side, record, at: root, folder: folder)
        report.others = contents.others
        stuck[root.path] = report.problems.isEmpty ? nil : (plan, report)
        return report
    }

    private func isThere(_ path: String) -> Bool { !path.isEmpty && FileManager.default.fileExists(atPath: path) }

    /// Writes, moves and trashes what the plan says, records what's then so, and reports what's left for the board.
    private func carryOut(_ plan: FolderPlan, _ side: BoardSkill, _ record: FolderRecord?, at root: URL, folder: URL) -> FolderReport {
        let writer = FolderWriter(root: root, trash: trash)
        var problems: [FolderProblem] = [], done = Set<Int>(), moved = Set<Int>(), trashed: [TrashedFile] = []
        func note(_ outcome: FolderWriter.Outcome, _ index: Int) {
            switch outcome {
            case .done: done.insert(index)
            case .changed: problems.append(FolderProblem(path: plan.steps[index].path, why: .changed))
            case .blocked: problems.append(FolderProblem(path: plan.steps[index].path, why: .blocked))
            case .failed(let message): problems.append(FolderProblem(path: plan.steps[index].path, why: .failed(message)))
            }
        }
        func remove(_ index: Int) {
            let step = plan.steps[index]
            guard let found = step.disk else { return }
            let (outcome, url) = writer.remove(step.path, expecting: found.hash)
            note(outcome, index)
            if let url, step.known?.isHeld == false { trashed.append(TrashedFile(hash: found.hash, url: url)) }
        }

        let moves = plan.steps.indices.filter { plan.steps[$0].movedFrom != nil && [.same, .write, .take].contains(plan.steps[$0].action) }
        let taken = Set(plan.steps.filter { $0.action == .write || $0.movedFrom != nil }.map(\.path.key))
        let trashes = plan.steps.indices.filter { plan.steps[$0].action == .trash }
        // What's in the way of a write or a rename goes first; the rest last, once everything new is there.
        for index in trashes where taken.contains(plan.steps[index].path.key) { remove(index) }
        let outcomes = writer.move(moves.map { index in
            let step = plan.steps[index]
            return (step.movedFrom!, step.path, step.disk?.hash ?? "")
        })
        for (index, outcome) in zip(moves, outcomes) {
            if outcome == .done { moved.insert(index) } else { note(outcome, index) }
        }
        // `SKILL.md` last, so what it links to is there when it's read.
        let writes = plan.steps.indices.filter { plan.steps[$0].action == .write }
            .sorted { !plan.steps[$0].path.isMain && plan.steps[$1].path.isMain }
        for index in writes {
            let step = plan.steps[index]
            guard step.movedFrom == nil || moved.contains(index), let file = step.board else { continue }
            let expecting = step.disk.flatMap { $0.path.key == (step.movedFrom ?? step.path).key ? $0.hash : nil }
            switch file.content {
            case .bytes(let data):
                note(writer.write(data, to: step.path, mode: file.mode, expecting: expecting), index)
            case .inFolder(_, let hash):
                if expecting == nil, let kept = record?.trashed.last(where: { $0.hash == hash }) {
                    note(writer.restore(kept.url, hash: hash, to: step.path), index)
                } else {
                    problems.append(FolderProblem(path: step.path, why: .notHeld))
                }
            }
        }
        for index in trashes where !taken.contains(plan.steps[index].path.key) { remove(index) }

        if plan.records {
            var next = record ?? FolderRecord(board: side.board, skill: side.skill)
            next.board = side.board
            next.skill = side.skill
            for (index, step) in plan.steps.enumerated() {
                switch step.action {
                case .same, .write:
                    guard let file = step.board, step.movedFrom == nil || moved.contains(index) else { continue }
                    let hash = FolderPlan.hash(of: file)
                    if step.action == .same, let known = step.known, step.disk?.hash != hash {
                        // Each still has what was last written of it: only its name may be new.
                        put(renamed(known, to: step), in: &next)
                    } else if step.action == .same || done.contains(index) {
                        put(written(file, side, disk: hash, known: step.known), in: &next)
                    } else if moved.contains(index), let known = step.known {
                        put(renamed(known, to: step), in: &next)
                    }
                case .trash where done.contains(index), .forget:
                    next.files.removeAll { $0.file == step.known?.file }
                case .take, .ask, .leave, .remove, .trash:
                    if moved.contains(index), let known = step.known { put(renamed(known, to: step), in: &next) }
                }
            }
            next.trashed = Array((next.trashed + trashed).suffix(FolderRecord.mostTrashed))
            records[root.path] = next
        }

        let edits = plan.steps.enumerated().compactMap { index, step -> FolderEdit? in
            let kind: FolderEdit.Kind
            switch step.action {
            case .take where step.movedFrom == nil || moved.contains(index): kind = .take
            case .remove: kind = .remove
            case .ask: kind = .ask
            default: return nil
            }
            return FolderEdit(kind: kind, file: step.file, path: step.path, disk: step.disk, known: step.known)
        }
        return FolderReport(folder: folder, state: .compared, edits: edits, problems: problems)
    }

    private func put(_ file: WrittenFile, in record: inout FolderRecord) {
        record.files.removeAll { $0.file == file.file || $0.key == file.key }
        record.files.append(file)
    }

    private func renamed(_ known: WrittenFile, to step: FolderPlan.Step) -> WrittenFile {
        var file = known
        file.file = step.file ?? known.file
        file.path = step.path.text
        return file
    }

    /// What's recorded of a board's file, the folder having `disk`.
    private func written(_ file: SkillSnapshot.File, _ side: BoardSkill, disk: String, known: WrittenFile?) -> WrittenFile {
        let render = FolderPlan.hash(of: file)
        var earlier = known?.earlier ?? []
        if let before = known?.renderHash, before != render { earlier.append(before) }
        earlier.removeAll { $0 == render }
        var next = WrittenFile(file: file.id, path: file.path.text, diskHash: disk, renderHash: render, earlier: Array(earlier.suffix(WrittenFile.mostEarlier)))
        next.pulled = side.pulled[file.id] ?? []
        if let data = file.content.bytes {
            next.text = file.path.isPage ? String(decoding: data, as: UTF8.self) : nil
        } else {
            next.isHeld = false
        }
        return next
    }

    /// The board has made these of the folder's edits, and is now `side`.
    func took(_ edits: [FolderEdit], _ side: BoardSkill, at folder: URL) {
        let path = SkillFolders.resolved(folder).path
        // Only into a record there is: one disconnected meanwhile isn't made again.
        guard var record = records[path], record.skill == side.skill else { return }
        for edit in edits {
            switch edit.kind {
            case .take:
                guard let disk = edit.disk, let file = side.snapshot[edit.path] else { continue }
                var next = written(file, side, disk: disk.hash, known: edit.known)
                if next.renderHash != disk.hash, let mine = next.text, let theirs = disk.text, let page = side.pages[file.id] {
                    // Its pulls say otherwise, as they were asked to: agreed is the folder's, so the board's is written next.
                    next.pulled = PulledBack(theirs, known: mine, spans: next.pulled, page: page).spans
                    next.text = theirs
                    next.renderHash = disk.hash
                }
                put(next, in: &record)
            case .remove:
                record.files.removeAll { $0.file == edit.file }
            case .ask:
                continue
            }
        }
        records[path] = record
    }

    /// Saves a skill in a folder: one that's new or empty, one that already holds exactly it, or its own, where what's gone is written again.
    func save(_ side: BoardSkill, to folder: URL) -> SaveResult {
        let root = SkillFolders.resolved(folder), files = FileManager.default
        if let limit = FolderContents.limit(of: side.snapshot.files) { return .tooMuch(limit) }
        var record = records[root.path]
        if let record, record.board != side.board, isThere(record.board), files.fileExists(atPath: root.path) { return .taken }
        if record?.skill != side.skill { record = nil }
        var contents = FolderContents(files: [])
        var isFolder: ObjCBool = false
        if files.fileExists(atPath: root.path, isDirectory: &isFolder) {
            guard isFolder.boolValue, let found = FolderContents.read(root) else { return .taken }
            if let limit = found.limit { return .tooMuch(limit) }
            contents = found
            if record != nil, contents.isSkill { return Self.result(compare(folder, side).problems) }
            if record == nil, !contents.files.isEmpty || !contents.others.isEmpty {
                let plan = FolderPlan.make(board: side.snapshot.files, held: side.held, disk: contents, known: nil, isOpening: false)
                guard plan.records, plan.steps.allSatisfy({ $0.action == .same }) else { return .taken }
                _ = carryOut(plan, side, nil, at: root, folder: folder)
                return .adopted
            }
        } else {
            do {
                try files.createDirectory(at: root.deletingLastPathComponent(), withIntermediateDirectories: true)
                try files.createDirectory(at: root, withIntermediateDirectories: false)
            } catch CocoaError.fileWriteFileExists {
                return .taken
            } catch {
                return .failed(FolderWriter.why(error))
            }
        }
        // With nothing said to have been written there, what's gone is new.
        record?.files.removeAll { file in FilePath(file.path).map { contents[$0] == nil } ?? true }
        let plan = FolderPlan.make(board: side.snapshot.files, held: side.held, disk: contents, known: record?.files ?? [], isOpening: false)
        return Self.result(carryOut(plan, side, record, at: root, folder: folder).problems)
    }

    private static func result(_ problems: [FolderProblem]) -> SaveResult {
        for problem in problems {
            switch problem.why {
            case .failed(let message): return .failed(message)
            case .changed, .blocked: return .failed("something else is at \(problem.path)")
            case .notHeld: continue
            }
        }
        return .saved
    }

    /// The person says this board is the one that keeps the folder. What's different is then asked about, as nothing of it was written for
    /// this board.
    func claim(_ folder: URL, _ side: BoardSkill) {
        records[SkillFolders.resolved(folder).path] = FolderRecord(board: side.board, skill: side.skill)
    }

    func forget(_ folder: URL, _ side: BoardSkill) {
        let path = SkillFolders.resolved(folder).path
        if isKept(records[path], by: side) { records[path] = nil }
    }

    /// Whether a folder is this skill's of this board, or was when the board was somewhere else. A copy of a board has skills of the same ids.
    private func isKept(_ record: FolderRecord?, by side: BoardSkill) -> Bool {
        record.map { $0.skill == side.skill && ($0.board == side.board || !isThere($0.board)) } == true
    }

    /// Renames a skill's folder, and its record with it. Never onto something that's there. A folder that's a link is renamed as one: what it
    /// goes to stays where it is.
    func rename(_ folder: URL, to new: URL, _ side: BoardSkill) -> Bool {
        let old = SkillFolders.resolved(folder)
        guard isKept(records[old.path], by: side), FolderWriter.take(SkillFolders.named(new), from: SkillFolders.named(folder)) == .done else { return false }
        let next = SkillFolders.resolved(new)
        if next.path != old.path {
            records[next.path] = records[old.path]
            records[old.path] = nil
        }
        return true
    }
}
