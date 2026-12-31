import Canvas
import Foundation

/// A skill on an open board and the folder it's saved in, held together. The board's side is given to it whenever it may have changed, and
/// the folder is written `SkillFolders.writeDelay` after the last change; a change in the folder is heard and read, and what it asks of the
/// board is told to `heard`. It keeps the board's side, so what's waiting is written when its board is closed.
///
/// It never touches the board. Whoever holds it makes the edits and says so (`took`).
@MainActor
public final class FolderLink {
    public private(set) var folder: URL
    /// The board's side, read as it's first wanted.
    public private(set) var side: BoardSkill {
        get {
            if let read = unread {
                unread = nil
                if let side = read() { lastRead = side }
            }
            return lastRead
        }
        set {
            unread = nil
            lastRead = newValue
        }
    }
    /// The last one told, unless it's no longer so.
    public private(set) var report: FolderReport?

    private var lastRead: BoardSkill
    private var unread: (@MainActor () -> BoardSkill?)?
    private let folders: SkillFolders
    private let scheduler: any Scheduler
    private let heard: @MainActor (FolderReport) -> Void
    private var pending: ScheduledTask?
    /// Whether what's waiting is the board's to be written, which hearing from the folder doesn't bring forward.
    private var isWriting = false
    /// Whether what's waiting is for hearing from the folder, which a try of ours that failed is heard as too.
    private var isEcho = false
    /// Which of the board's sides a report is of: one of an older side is dropped, as another is on its way.
    private var generation = 0
    private var reported: Int?
    /// Till the folder's side of the opening is all taken, the board may be the older one.
    private var isOpening = true
    /// The files that are: what's made of those from here on is the person's.
    private var settled: Set<ShapeID> = []
    /// Whether nothing is written that the person hasn't said to, since the board came to be as it is with nobody here changing it; and how many
    /// times it has.
    private var asksFirst: Bool
    private var arrivals = 0
    private var keeps: [String: FolderPlan.Keep] = [:]
    private var watch: (any FolderWatch)?
    private var isThere = true
    private var isClosed = false

    init(folder: URL, side: BoardSkill, asksFirst: Bool, folders: SkillFolders, scheduler: any Scheduler, heard: @escaping @MainActor (FolderReport) -> Void) {
        self.folder = folder
        self.asksFirst = asksFirst
        lastRead = side
        self.folders = folders
        self.scheduler = scheduler
        self.heard = heard
    }

    func start() {
        startWatching()
        run()
    }

    private func startWatching() {
        watch?.stop()
        watch = folders.watcher.watch(SkillFolders.resolved(folder)) { [weak self] in self?.look(isEcho: true) }
    }

    /// The board's side now. The same as before changes nothing, so this may be said after any commit.
    public func board(_ side: BoardSkill) {
        guard side != self.side else { return }
        self.side = side
        generation += 1
        wait(SkillFolders.writeDelay, isWriting: true)
    }

    /// The same, after a change to it that needn't be read before it's written: so a key typed costs nothing of the skill's other pages.
    func boardChanged(_ read: @escaping @MainActor () -> BoardSkill?) {
        unread = read
        generation += 1
        wait(SkillFolders.writeDelay, isWriting: true)
    }

    /// Whether the last report is of the board as it is now. If not another is on its way, and what this one asks may no longer be so.
    var isCurrent: Bool { reported == generation }

    /// The board's side now, its file having been put in place of the one that was open. With `askingFirst` what's different is asked about before
    /// any of it is written.
    public func arrived(_ side: BoardSkill, askingFirst: Bool) {
        guard side != self.side else { return }
        arrivals += 1
        asksFirst = askingFirst
        board(side)
    }

    /// The folder may have changed, or let be written what it didn't.
    public func look() { look(isEcho: false) }

    /// The same, the person waiting for it.
    func lookNow() { run() }

    private func look(isEcho: Bool) {
        guard !isClosed, !isWriting else { return }
        wait(SkillFolders.lookDelay, isEcho: isEcho && (pending == nil || self.isEcho))
    }

    /// The board made these edits of the last report's, and is now `side`: they're recorded as agreed. An edit left out is told again by
    /// the next comparison.
    public func took(_ edits: [FolderEdit], leaving side: BoardSkill) {
        self.side = side
        generation += 1
        // The board is still the older one until it has all of them.
        if report?.edits.allSatisfy({ edit in edit.kind == .ask || edits.contains { $0.path.key == edit.path.key } }) != false { isOpening = false }
        for edit in edits {
            keeps[edit.path.key] = nil
            settled.formUnion([edit.file, side.snapshot[edit.path]?.id].compactMap { $0 })
        }
        let folder = folder
        folders.onQueue({ $0.took(edits, side, at: folder) }, then: { _ in })
        wait(SkillFolders.writeDelay, isWriting: true)
    }

    /// The person's answer to what the last report asks, of one file or, with no path, of all of them. One file's may be given to an edit that
    /// wasn't made yet, too.
    public func keep(_ keeping: FolderPlan.Keeping, at path: FilePath? = nil) {
        for edit in report?.edits ?? [] where path.map({ $0.key == edit.path.key }) ?? (edit.kind == .ask) {
            keeps[edit.path.key] = FolderPlan.Keep(keeping, saw: edit.disk?.hash)
        }
        generation += 1
        run()
    }

    /// Use This Board: this one keeps the folder from now on.
    public func claim() {
        let folder = folder, side = side
        folders.onQueue({ $0.claim(folder, side) }, then: { _ in })
        report = nil
        run()
    }

    /// Disconnect from Folder: the record goes, and nothing more is written.
    public func disconnect() {
        let folder = folder, side = side
        folders.onQueue({ $0.forget(folder, side) }, then: { _ in })
        stop()
    }

    /// Renames the folder, for a skill renamed on the board. False when the name is taken, or the folder isn't this skill's.
    public func rename(to new: URL) -> Bool {
        let folder = folder, side = side
        guard folders.desk.queue.sync(execute: { folders.desk.rename(folder, to: new, side) }) else { return false }
        self.folder = new
        startWatching()
        generation += 1
        run()
        return true
    }

    /// Writes what's waiting and lets the folder go.
    public func close() {
        guard !isClosed else { return }
        runIfPending()
        stop()
    }

    private func stop() {
        isClosed = true
        pending?.cancel()
        pending = nil
        watch?.stop()
        watch = nil
        folders.remove(self)
    }

    private func wait(_ delay: Duration, isWriting: Bool = false, isEcho: Bool = false) {
        guard !isClosed else { return }
        pending?.cancel()
        self.isWriting = isWriting
        self.isEcho = isEcho
        pending = scheduler.schedule(after: delay) { [weak self] in self?.run(isEcho: isEcho) }
    }

    func runIfPending() {
        if pending != nil { run() }
    }

    private func run(isEcho: Bool = false) {
        guard !isClosed else { return }
        pending?.cancel()
        pending = nil
        isWriting = false
        self.isEcho = false
        let folder = folder, side = side, isOpening = isOpening, settled = settled, asksFirst = asksFirst, keeps = keeps
        let generation = generation, arrivals = arrivals
        folders.onQueue({
            $0.compare(folder, side, isOpening: isOpening, settled: settled, asksFirst: asksFirst, keeps: keeps, isEcho: isEcho)
        }, then: { [weak self] report in
            guard let self else { return }
            // What it had to ask first is said: from here on the board is changed by those who are here.
            if arrivals == self.arrivals, report.state == .compared, !report.edits.contains(where: { $0.kind == .ask && $0.isOfBoardAlone }) { self.asksFirst = false }
            hear(report, generation)
        })
    }

    private func hear(_ report: FolderReport, _ generation: Int) {
        guard !isClosed, generation == self.generation else { return }
        reported = generation
        if report.state == .compared, report.edits.allSatisfy({ $0.kind == .ask }) { isOpening = false }
        // One that came or went is watched from where it is now.
        if isThere != (report.state != .missing) {
            isThere.toggle()
            startWatching()
        }
        // An answer is for one difference: once it's been acted on, or no longer fits, the next is asked about.
        keeps = keeps.filter { key, _ in report.edits.contains { $0.kind != .ask && $0.path.key == key } }
        // What had changed is read again, till reading it says nothing new.
        if report != self.report, report.problems.contains(where: { $0.why == .changed }) { look(isEcho: true) }
        self.report = report
        heard(report)
    }
}
