import Canvas
import CoreGraphics
import Foundation
import Selection
import SlashCommands
import Titles

extension PluginRegistrar {
    /// The ways a skill that's on disk comes onto the board: `/skill`, and a folder dropped from the Finder.
    mutating func skillOpening() {
        selectionSlashCommand(SelectionSlashCommand.choosing(
            "skill", argument: "name",
            when: { _, editor in
                editor.skillKeeper?.refreshList()
                return !editor.isBoardReadOnly
            },
            choices: { _, editor in editor.skillKeeper?.choices() ?? [] },
            perform: { _, choice, editor in editor.skillKeeper?.pick(choice.id) })
            .makingNew()
            .naming(everything: { $0.accessibleBoardName ?? "" }))
        fileDrop { editor, files, point in editor.skillKeeper?.fileDrop(files, at: point) }
    }
}

extension SkillKeeper {
    private static let new = "new", other = "other"

    /// Reads the skills there are to open, off the main thread.
    public func refreshList() {
        guard listing == nil, let folders = editor.service(FolderService.self)?.folders else { return }
        let board = editor.fileURL
        listing = Task { @MainActor [weak self] in
            let found = await Task.detached { folders.skills(near: board) }.value
            guard let self else { return }
            listing = nil
            guard found != listed else { return }
            // An open list was given what there was: it fills in.
            listed = found
            editor.slashCommands?.choicesDidChange()
        }
    }

    /// New Skill, then this project's, the person's and the plugins', then any other folder.
    func choices() -> [SlashChoice] {
        var new = SlashChoice(Self.new, title: SkillWords.newSkill, symbol: "plus")
        new.step = "Add \(SkillStyle.label)"
        return [new] + listed.map { skill in
            let (detail, group): (String, Int) = switch skill.scope {
            case .project: ("this project", 1)
            case .personal: ("yours", 2)
            case .synced: ("claude.ai", 3)
            case .plugin(let name): (name, 3)
            }
            var choice = SlashChoice(skill.folder.path, title: skill.name, symbol: SkillStyle.symbol, detail: detail)
            choice.group = group
            choice.step = "Open Skill"
            return choice
        } + [otherFolder]
    }

    private var otherFolder: SlashChoice {
        var other = SlashChoice(Self.other, title: SkillWords.openFolder, symbol: "folder")
        other.group = 4
        other.step = "Open Skill"
        return other
    }

    func pick(_ id: String) {
        if id == Self.new {
            editor.insert(ToolID(Skill.kind.rawValue), beside: [])
            return
        }
        if id == Self.other {
            editor.promptParts?.folder?.chooseToOpen()
            return
        }
        open(URL(filePath: id, directoryHint: .isDirectory))
    }

    public func open(_ folder: URL) { open(folder, at: nil) }

    /// The skill in a folder, on the board: gone to where it's on it already, else put down at `point`, or clear of what's there, as near the
    /// middle of the view as a new shape goes.
    func open(_ folder: URL, at point: CGPoint?) {
        if let there = editor.promptParts?.folder?.skill(at: folder) ?? skill(from: folder) {
            editor.goTo([there])
            editor.selection = there
            return
        }
        guard let folders = editor.service(FolderService.self)?.folders, let contents = FolderContents.read(folder), contents.isSkill,
              !editor.isBoardReadOnly else { return }
        let files = contents.props()
        let main = files.first { $0.path == .main }?.props.text ?? ""
        let name = FrontMatter(main)?.name.flatMap { $0.isEmpty ? nil : $0 } ?? folder.lastPathComponent
        let view = editor.unobscuredViewport
        let center = point ?? CGPoint(x: view.midX, y: view.midY)
        var record = ShapeRecord(Skill(frame: .zero))
        record.props.frame = CGRect(x: (center.x - SkillStyle.size.width / 2).rounded(), y: (center.y - SkillStyle.size.height / 2).rounded(),
                                    width: SkillStyle.minimumSize.width, height: SkillStyle.minimumSize.height)
        record[TitleProperty.self] = name
        if folders.isReplaceable(folder) {
            record.props.origin = folder.path
        } else {
            let project = editor.fileURL.flatMap { folders.projectRoot(of: $0) }
            record.props.folder = SkillTie(owner: record.id, place: folders.place(of: folder, project: project))
        }
        isOpening = true
        defer { isOpening = false }
        editor.undoHistory.group("Open Skill") {
            editor.transact { transaction in
                // Read-only is said once everything is in it.
                let origin = record.props.origin
                var skill = record
                skill.props.origin = nil
                transaction.insert(skill)
                lay(files, in: record.id, by: editor.registry, onlyRead: origin != nil, &transaction)
                // How big it is comes of what's in it, so where it's clear is asked once it's laid out.
                if point == nil, let laid = transaction.shapes.frame(of: record.id), let clear = editor.insertionFrame(of: laid.size, beside: []) {
                    transaction.translate([record.id], by: CGPoint(x: (clear.minX - laid.minX).rounded(), y: (clear.minY - laid.minY).rounded()))
                }
                if let origin { transaction.update(record.id, as: Skill.self) { $0.props.origin = origin } }
            }
        }
        guard editor.document[record.id] != nil else { return }
        editor.selection = record.id
        // The whole of it, near enough to read.
        editor.reveal([record.id])
    }

    /// The skill opened from a folder that's only read, on whichever board.
    private func skill(from folder: URL) -> ShapeID? {
        let file = editor.file
        return file.everyBoard.lazy.compactMap { file[$0].shapes.first { $0.typed(as: Skill.self)?.props.origin == folder.path }?.id }.first
    }

    /// `SKILL.md` on the left and every other file a line beside it, in a column: those it names in the order it names them, then those
    /// they name, then the ones no page does. Past `linesInAColumn`, another column. A plugin's skill, only read, can't open a line or
    /// make room for one: its files are whole cards, a column about as tall as `SKILL.md`.
    private func lay(_ files: [(path: FilePath, props: SkillFile)], in skill: ShapeID, by registry: Registry, onlyRead: Bool, _ transaction: inout Transaction) {
        guard let box = transaction.document[skill]?.box else { return }
        let corner = CGPoint(x: box.minX + SkillSpace.inset, y: box.minY + SkillSpace.top)
        var paths: [ShapeID: FilePath] = [:]
        var main: ShapeID?
        for (path, props) in files.sorted(by: { $0.path.text < $1.path.text }) {
            var file = props
            file.fold = path == .main || onlyRead ? .card : .line
            file.frame = CGRect(origin: corner, size: file.fold == .card ? SkillStyle.fileSize : SkillSpace.line)
            guard let id = transaction.addFile(file, at: path, to: skill) else { continue }
            paths[id] = path
            if path == .main { main = id }
        }
        var order: [ShapeID] = [], seen: Set<ShapeID> = []
        if let main, let contents = SkillContents(of: skill, on: transaction.document) {
            let links = SkillLinks(contents)
            var reading = [main]
            seen = [main]
            while !reading.isEmpty {
                let page = reading.removeFirst()
                for target in links.links(from: page).compactMap(\.target) where seen.insert(target).inserted {
                    order.append(target)
                    reading.append(target)
                }
            }
        }
        order += paths.keys.filter { !seen.contains($0) && $0 != main }.sorted { paths[$0]!.text < paths[$1]!.text }
        let width = main.flatMap { transaction.shapes.frame(of: $0)?.width } ?? 0
        var next = CGPoint(x: main == nil ? corner.x : corner.x + width + SkillSpace.across, y: corner.y)
        let gap = onlyRead ? SkillSpace.gap : SkillStyle.lineGap
        let tallest = max(main.flatMap { transaction.shapes.frame(of: $0)?.height } ?? 0, SkillStyle.cardColumn)
        var inColumn = 0
        for id in order {
            guard var size = transaction.shapes.frame(of: id)?.size else { continue }
            if inColumn > 0, onlyRead ? next.y + size.height > corner.y + tallest : inColumn == SkillStyle.linesInAColumn {
                next = CGPoint(x: next.x + size.width + gap, y: corner.y)
                inColumn = 0
            }
            transaction.update(id) { $0.box?.origin = next }
            guard let frame = transaction.shapes.frame(of: id) else { continue }
            size = frame.size
            transaction.grow(skill, toHoldCard: frame)
            next.y += size.height + gap
            inColumn += 1
        }
    }

    /// A folder with a `SKILL.md` dropped on the board opens it; files and folders dropped into a skill join it.
    func fileDrop(_ files: [URL], at point: CGPoint) -> FileDrop? {
        let target = editor.paintOrder(in: CGRect(origin: point, size: .zero).insetBy(dx: -1, dy: -1))
            .last { $0.kind == Skill.kind && $0.box?.contains(point) == true }?.id
        var isFolder: ObjCBool = false
        if let target {
            guard !editor.isReadOnly(target) else { return nil }
            // What's too large for the board is left out, and named as the drag says what the others become.
            let read = hovering(files, over: target), paths = read.files.map(\.path)
            let left = read.left.isEmpty ? nil : SkillWords.tooLarge(read.left)
            guard !paths.isEmpty else {
                return left.map { left in FileDrop(left, step: "Add Files") { editor in editor.skillKeeper?.say(left, at: point, for: SkillStyle.leftOutTime) } }
            }
            _ = FileManager.default.fileExists(atPath: read.from[0].path, isDirectory: &isFolder)
            let becomes = read.from.count > 1 || isFolder.boolValue && paths.count > 1 ? "Becomes \(paths.count) files"
                : isFolder.boolValue ? "Becomes \(read.from[0].lastPathComponent)/" : SkillWords.becomes(paths)
            return FileDrop([becomes, left].compactMap { $0 }.joined(separator: " · "), step: "Add Files", shape: target) { editor in
                editor.skillKeeper?.drop(files, to: target, at: point)
            }
        }
        guard files.count == 1, FileManager.default.fileExists(atPath: files[0].path, isDirectory: &isFolder), isFolder.boolValue,
              FileManager.default.fileExists(atPath: files[0].appending(path: FilePath.main.text).path) else { return nil }
        let folder = files[0]
        return FileDrop("Open \(folder.lastPathComponent)", step: "Open Skill") { editor in editor.skillKeeper?.open(folder, at: point) }
    }

    private func hovering(_ urls: [URL], over skill: ShapeID) -> DroppedFiles {
        if let hovered, hovered.urls == urls, hovered.skill == skill, hovered.drag == editor.fileDrag { return hovered.read }
        let read = reading(urls, into: skill)
        hovered = (urls, skill, editor.fileDrag, read)
        return read
    }

    /// Dropped files as a skill takes them, a folder's by their paths in it; what isn't a file is passed over. One whose bytes the board wouldn't
    /// hold is left out, by name: its card would be the only trace of it.
    private func reading(_ urls: [URL], into skill: ShapeID) -> DroppedFiles {
        var read = DroppedFiles()
        var held = SkillContents(of: skill, on: editor.document)?.files.reduce(0) { $0 + ($1.props.asset?.data?.count ?? 0) } ?? 0
        for url in urls {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else { continue }
            var found: [(path: FilePath, name: String, data: Data?, mode: Int)] = []
            if isFolder.boolValue {
                for file in FolderContents.read(url)?.files ?? [] {
                    let name = url.lastPathComponent + "/" + file.path.text
                    if let path = FilePath(name) { found.append((path, name, file.data, file.mode)) }
                }
            } else if let path = FilePath(url.lastPathComponent) {
                // One too large to be read at all isn't.
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
                let data = size > FolderContents.mostRead ? nil : try? Data(contentsOf: url)
                guard data != nil || size > FolderContents.mostRead else { continue }
                let mode = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.posixPermissions] as? Int ?? 0o644
                found.append((path, url.lastPathComponent, data, mode))
            }
            var isTaken = false
            for file in found {
                let props = file.data.map { SkillFile(bytes: $0, at: file.path, mode: file.mode, holding: true) }
                let bytes = props?.asset?.data?.count ?? 0
                guard let props, props.asset.map({ $0.base64 != nil }) ?? true, props.asset == nil || held + bytes <= FolderContents.mostHeld else {
                    read.left.append(file.name)
                    continue
                }
                held += bytes
                read.files.append((file.path, props))
                isTaken = true
            }
            if isTaken { read.from.append(url) }
        }
        return read
    }

    /// Reads dropped files into a skill as they are now, and names by the pointer what was left out.
    private func drop(_ urls: [URL], to skill: ShapeID, at point: CGPoint) {
        hovered = nil
        let read = reading(urls, into: skill)
        editor.transact { transaction in
            for (path, props) in read.files {
                guard let spot = transaction.freeSpot(for: SkillStyle.fileSize, in: skill) else { return }
                var file = props
                file.frame = spot
                transaction.addFile(file, at: path, to: skill)
            }
        }
        if !read.left.isEmpty { say(SkillWords.tooLarge(read.left), at: point, for: SkillStyle.leftOutTime) }
    }
}

/// What a skill takes of files dropped on it.
struct DroppedFiles {
    var files: [(path: FilePath, props: SkillFile)] = []
    /// Those of the dropped files and folders that something is taken of.
    var from: [URL] = []
    /// The names of what's too large for the board.
    var left: [String] = []
}
