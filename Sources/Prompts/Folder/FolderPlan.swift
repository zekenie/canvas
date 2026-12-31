import Canvas
import Foundation

/// What to do about each file of a skill, from three things: what the board would write, what the folder has, and what was last written
/// here (`WrittenFile`, on this Mac alone). Made of values, so it's the same wherever it's made; nothing is read or written by it.
///
/// Without a record nothing is ever written: the record is what says this Mac may.
public struct FolderPlan: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        /// The board and the folder agree, or each still has what was last written of it.
        case same
        /// The board's goes into the folder.
        case write
        /// The folder's goes onto the board.
        case take
        /// It left the folder: its card goes.
        case remove
        /// Both changed, or nothing says which is the newer: neither is touched until the person says.
        case ask
        /// Its card left the board: the file goes to the Trash.
        case trash
        /// Gone from both.
        case forget
        /// Not to be touched: a link, a file with no name on the board.
        case leave
    }

    public struct Step: Sendable, Equatable {
        public var action: Action
        /// The card: the board's, or the one a file the board has no more was written from. Nil for a file the board never had.
        public let file: ShapeID?
        /// Where it is, or is to be: for one to take, what its card is to be called.
        public var path: FilePath
        /// Where it was, for one the board renamed: the folder's is renamed first.
        public var movedFrom: FilePath?
        public let board: SkillSnapshot.File?
        public let disk: FolderContents.File?
        /// What was last written of it here.
        public let known: WrittenFile?
    }

    /// Which to keep, where the person was asked.
    public enum Keeping: Sendable, Equatable { case board, folder }

    public struct Keep: Sendable, Equatable {
        public let keeping: Keeping
        /// What the folder had when the person was asked, by its hash: one changed since is asked about again.
        public let saw: String?

        public init(_ keeping: Keeping, saw: String?) {
            self.keeping = keeping
            self.saw = saw
        }
    }

    public var steps: [Step]
    /// Whether what agrees is to be recorded: the folder was written from here before, or the whole skill matches it, or the person has said.
    public var records: Bool

    public subscript(path: FilePath) -> Step? { steps.first { $0.path.key == path.key } }

    /// `held` is every card of the skill on the board, a name or none. `known` is nil where this Mac never wrote the folder. `isOpening` is
    /// the first comparison after the board is opened: then the board may be the older one, so nothing of the folder's is trashed, and a file
    /// the board has as it was written before is taken from the folder; but for those of `settled`, which the board has taken since.
    public static func make(board: [SkillSnapshot.File], held: Set<ShapeID>, disk: FolderContents, known: [WrittenFile]?, isOpening: Bool,
                            settled: Set<ShapeID> = []) -> FolderPlan {
        guard let known else { return unknown(board: board, disk: disk) }
        return Comparison(board: board, held: held, disk: disk, known: known, isOpening: isOpening, settled: settled).plan()
    }

    /// With no record: all of it matches and is adopted, or nothing is touched and every difference is asked about.
    private static func unknown(board: [SkillSnapshot.File], disk: FolderContents) -> FolderPlan {
        var steps = board.map { file in
            let found = disk[file.path]
            let action: Action = disk.covers(file.path) ? .leave : found.map { matches(file, $0) } == true ? .same : .ask
            return Step(action: action, file: file.id, path: file.path, board: file, disk: found, known: nil)
        }
        let taken = Set(board.map(\.path.key))
        steps += disk.files.filter { !taken.contains($0.path.key) }.map { Step(action: .ask, file: nil, path: $0.path, board: nil, disk: $0, known: nil) }
        return FolderPlan(steps: steps, records: steps.allSatisfy { $0.action == .same || $0.action == .leave })
    }

    /// The plan with everything it would do in the folder asked about instead: the board came to be as it is while nobody here was changing it.
    public func asking() -> FolderPlan {
        var plan = self
        for index in plan.steps.indices where [.write, .trash].contains(plan.steps[index].action) || plan.steps[index].movedFrom != nil {
            plan.steps[index].action = .ask
        }
        return plan
    }

    /// The plan with the person's answers in it, by path's key. The board's may be kept too where the folder's was to be taken.
    public func keeping(_ keeps: [String: Keep]) -> FolderPlan {
        var plan = self
        for index in plan.steps.indices {
            let step = plan.steps[index]
            guard let keep = keeps[step.path.key], keep.saw == step.disk?.hash,
                  step.action == .ask || keep.keeping == .board && step.board != nil && [.take, .remove].contains(step.action) else { continue }
            switch keep.keeping {
            case .board: plan.steps[index].action = step.board != nil ? .write : step.known == nil ? .take : .trash
            case .folder:
                plan.steps[index].action = step.disk == nil ? .remove : .take
                // The folder's as it was left, its name too.
                if let disk = step.disk, disk.hash == step.known?.diskHash {
                    plan.steps[index].path = disk.path
                    plan.steps[index].movedFrom = nil
                }
            }
            plan.records = true
        }
        return plan
    }

    static func hash(of file: SkillSnapshot.File) -> String {
        switch file.content {
        case .bytes(let data): FileAsset.hash(of: data)
        case .inFolder(_, let hash): hash
        }
    }

    private static func matches(_ board: SkillSnapshot.File, _ disk: FolderContents.File) -> Bool {
        board.path.text == disk.path.text && hash(of: board) == disk.hash
    }
}

private struct Comparison {
    let board: [SkillSnapshot.File]
    let held: Set<ShapeID>
    let disk: FolderContents
    let known: [WrittenFile]
    let isOpening: Bool
    let settled: Set<ShapeID>

    private func isOpening(_ file: ShapeID) -> Bool { isOpening && !settled.contains(file) }

    typealias Step = FolderPlan.Step

    func plan() -> FolderPlan {
        // Each board file with what was written of it: by its card, else (a card made again) by its path.
        var unpaired = known
        var pairs = board.map { file in (file, unpaired.firstIndex { $0.file == file.id }.map { unpaired.remove(at: $0) }) }
        for index in pairs.indices where pairs[index].1 == nil {
            let key = pairs[index].0.path.key
            pairs[index].1 = unpaired.firstIndex { $0.key == key }.map { unpaired.remove(at: $0) }
        }
        // The paths about to be vacated, by a rename or the Trash: what's there is no obstacle.
        var leaving = Set<String>()
        for case (let file, let written?) in pairs where written.path != file.path.text && written.key != file.path.key {
            if let from = FilePath(written.path), disk[from]?.hash == written.diskHash { leaving.insert(from.key) }
        }
        for written in unpaired where !held.contains(written.file) && !isOpening(written.file) && written.path != FilePath.main.text {
            if let from = FilePath(written.path), disk[from]?.hash == written.diskHash { leaving.insert(from.key) }
        }

        var steps: [Step] = []
        var spoken = Set<String>()
        for (file, written) in pairs {
            let step = step(file, written, leaving: leaving)
            spoken.insert(step.path.key)
            if let from = step.movedFrom { spoken.insert(from.key) }
            if step.action == .ask, let written, let from = FilePath(written.path) { spoken.insert(from.key) }
            steps.append(step)
        }
        for written in unpaired {
            guard let path = FilePath(written.path) else { continue }
            let taken = spoken.contains(path.key), found = taken ? nil : disk[path]
            let action: FolderPlan.Action =
                // `SKILL.md` is never given up, whatever the board has: without it the folder is no skill.
                if held.contains(written.file) || disk.covers(path) || path.isMain { .leave }
                else if let found { found.hash == written.diskHash && !isOpening(written.file) ? .trash : .take }
                else { .forget }
            steps.append(Step(action: action, file: written.file, path: found?.path ?? path, board: nil, disk: found, known: written))
            if found != nil || action == .leave { spoken.insert(path.key) }
        }
        for found in disk.files where !spoken.contains(found.path.key) {
            // One that left and one that came with the same bytes, and no other like either, is a file renamed there: its card is called that.
            let gone = steps.indices.filter { steps[$0].action == .remove && steps[$0].known?.diskHash == found.hash }
            if found.size > 0, gone.count == 1, disk.files.count(where: { $0.hash == found.hash }) == 1 {
                let step = steps[gone[0]]
                steps[gone[0]] = Step(action: .take, file: step.file, path: found.path, board: step.board, disk: found, known: step.known)
            } else {
                steps.append(Step(action: .take, file: nil, path: found.path, board: nil, disk: found, known: nil))
            }
        }
        return FolderPlan(steps: steps, records: true)
    }

    private func step(_ file: SkillSnapshot.File, _ written: WrittenFile?, leaving: Set<String>) -> Step {
        let path = file.path, hash = FolderPlan.hash(of: file)
        func made(_ action: FolderPlan.Action, _ found: FolderContents.File?, from: FilePath? = nil) -> Step {
            Step(action: action, file: file.id, path: path, movedFrom: from, board: file, disk: found, known: written)
        }
        if disk.covers(path) { return made(.leave, nil) }
        // Never written from here: new on the board.
        guard let written, let from = FilePath(written.path) else {
            guard !leaving.contains(path.key), let found = disk[path] else { return made(.write, nil) }
            return made(found.hash == hash ? .same : .ask, found)
        }

        var source = disk[from], movedFrom: FilePath?
        // Renamed on the board, where the folder still has it by the name it was written with.
        if written.path != path.text, source?.path.text != path.text {
            let target = from.key == path.key || leaving.contains(path.key) ? nil : disk[path]
            if let target {
                return source == nil && target.hash == hash ? made(.same, target) : made(.ask, target)
            }
            if disk.covers(from) { return made(.leave, nil) }
            guard source != nil else { return made(.ask, nil) }
            movedFrom = from
        } else if written.path != path.text {
            source = disk[path]
        }

        let isStale = isOpening(file.id) && written.earlier.contains(hash) && hash != written.renderHash
        guard let found = source else {
            return made(hash == written.renderHash || isStale ? .remove : .ask, nil)
        }
        // Renamed in the folder, by its capitals alone: the card is to be called as the folder has it.
        let isRetitled = movedFrom == nil && found.path.text != path.text && written.path == path.text
        let action: FolderPlan.Action =
            if hash == found.hash { isRetitled ? .take : .same }
            else if found.hash == written.diskHash { hash == written.renderHash ? .same : isStale ? .take : .write }
            else if hash == written.renderHash { .take }
            else { .ask }
        var step = made(action, found, from: movedFrom)
        if isRetitled { step.path = found.path }
        return step
    }
}
