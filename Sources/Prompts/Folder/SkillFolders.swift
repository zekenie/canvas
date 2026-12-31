import AppKit
import Canvas
import Foundation

/// The folders skills are saved in, for the whole app: every open board's editor reads and writes them through this one, on one queue. A
/// board's skill and its folder are held together by a `FolderLink`. Making it reads and writes nothing, and it touches only what it was
/// made with: with no Trash nothing is removed, with no watcher nothing is heard, with no folder for them the records stay in memory, and with no
/// hands no window is opened.
@MainActor
public final class SkillFolders {
    /// The person's home folder, which their own skills are under.
    public nonisolated let home: URL
    /// Where Claude Code keeps plugins.
    public nonisolated let plugins: URL
    nonisolated let desk: FolderDesk
    nonisolated let watcher: any FolderWatching
    nonisolated let hands: FolderHands

    /// How long after the last change to the board its folder is written, so Claude Code never reads half a sentence.
    public nonisolated static let writeDelay: Duration = .seconds(2)
    /// How long after the folder was last heard from it's read.
    public nonisolated static let lookDelay: Duration = .milliseconds(500)

    private(set) var links: [FolderLink] = []
    private nonisolated let mailbox = Mailbox()
    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []

    public nonisolated init(home: URL, support: URL? = nil, plugins: URL? = nil, trash: any Trashing = NoTrash(),
                            watcher: any FolderWatching = NoWatcher(), hands: FolderHands = FolderHands()) {
        self.home = home
        self.hands = hands
        self.plugins = plugins ?? home.appending(path: ".claude/plugins", directoryHint: .isDirectory)
        self.watcher = watcher
        desk = FolderDesk(support: support, trash: trash)
    }

    isolated deinit {
        for (center, observer) in observers { center.removeObserver(observer) }
    }

    /// The app's: the person's home folder, records in `Application Support/InfiniteCanvas/skills`, the Mac's Trash and its file events.
    /// `CANVAS_SKILLS_HOME` names another home, the records under it too, and `CANVAS_SKILLS_FOLDER` another folder for the records: for a
    /// second app, or an agent's.
    public nonisolated static func standard(environment: [String: String] = ProcessInfo.processInfo.environment) -> SkillFolders {
        func named(_ key: String) -> URL? {
            environment[key].flatMap { $0.isEmpty ? nil : URL(filePath: $0, directoryHint: .isDirectory) }
        }
        let home = named("CANVAS_SKILLS_HOME") ?? URL(filePath: NSHomeDirectory(), directoryHint: .isDirectory)
        let support = named("CANVAS_SKILLS_FOLDER")
            ?? home.appending(path: "Library/Application Support/InfiniteCanvas/skills", directoryHint: .isDirectory)
        return SkillFolders(home: home, support: support, plugins: named("CLAUDE_CODE_PLUGIN_CACHE_DIR"), trash: MacTrash(), watcher: FSEventsWatcher(), hands: .mac)
    }

    /// Holds a skill and its folder together until the link is closed. They're compared at once, as at a board's opening: what's different
    /// that this Mac may write is written, and `heard` is told what's left for the board. With `askingFirst` what the board has that the folder
    /// hasn't is asked about too, till the person has answered. Its timers are `scheduler`'s.
    public func link(_ folder: URL, holding side: BoardSkill, askingFirst: Bool = false, on scheduler: any Scheduler,
                     heard: @escaping @MainActor (FolderReport) -> Void) -> FolderLink {
        watchTheApp()
        let link = FolderLink(folder: folder, side: side, asksFirst: askingFirst, folders: self, scheduler: scheduler, heard: heard)
        links.append(link)
        link.start()
        return link
    }

    /// Saves a skill in a folder for the first time (Save To…), or one whose folder is gone (Save Again). Then link it: what's too large for
    /// the board to hold isn't there, and is for the link's report to say.
    public func save(_ side: BoardSkill, to folder: URL) -> SaveResult {
        let path = Self.resolved(folder).path
        if links.contains(where: { $0.side.skill != side.skill && Self.resolved($0.folder).path == path }) { return .taken }
        return desk.queue.sync { desk.save(side, to: folder) }
    }

    /// Writes what's waiting and tells what was found, and returns once all of it is done.
    public func flush() {
        for link in links { link.runIfPending() }
        finish()
    }

    /// Returns once what has been asked of the queue already is done and told, leaving what's still waiting for its time.
    public func finish() {
        desk.queue.sync {}
        deliver()
    }

    /// Whether the board of `side` is open already, and the folder held to it there.
    func isHeld(_ folder: URL, by side: BoardSkill, besides link: FolderLink?) -> Bool {
        let path = Self.resolved(folder).path
        return links.contains { $0 !== link && $0.side.board == side.board && !side.board.isEmpty && $0.side.skill == side.skill && Self.resolved($0.folder).path == path }
    }

    func remove(_ link: FolderLink) { links.removeAll { $0 === link } }

    /// Runs `body` on the queue, then hands what it gives to `then` on the main thread, at the next turn or the next `flush`.
    func onQueue<T: Sendable>(_ body: @escaping @Sendable (FolderDesk) -> T, then: @escaping @MainActor @Sendable (T) -> Void) {
        desk.queue.async { [desk, mailbox, weak self] in
            let result = body(desk)
            mailbox.put { then(result) }
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.deliver() } }
        }
    }

    private func deliver() {
        for letter in mailbox.take() { letter() }
    }

    private func watchTheApp() {
        guard observers.isEmpty else { return }
        func hear(_ name: Notification.Name, in center: NotificationCenter, _ body: @escaping @MainActor (SkillFolders) -> Void) {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { body(self) } }
            }))
        }
        hear(NSApplication.didBecomeActiveNotification, in: .default) { folders in folders.links.forEach { $0.look() } }
        hear(NSWorkspace.didWakeNotification, in: NSWorkspace.shared.notificationCenter) { folders in folders.links.forEach { $0.look() } }
        hear(NSApplication.willTerminateNotification, in: .default) { $0.flush() }
    }

    /// What the queue has finished and the main thread has yet to hear.
    private final class Mailbox: @unchecked Sendable {
        private let lock = NSLock()
        private var letters: [@MainActor @Sendable () -> Void] = []

        func put(_ letter: @escaping @MainActor @Sendable () -> Void) {
            lock.withLock { letters.append(letter) }
        }

        func take() -> [@MainActor @Sendable () -> Void] {
            lock.withLock {
                defer { letters = [] }
                return letters
            }
        }
    }
}
