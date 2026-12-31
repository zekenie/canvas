import Canvas
import Titles
import Foundation

/// A skill's links, kept true. Every page's `links` says what its text's links go to now, and a rename of a file or a heading rewrites the links
/// to it, both in the step of whatever changed them: typing, the folder, an agent. Undo puts back what was kept, so it rewrites nothing.
@MainActor
final class PageLinks: SkillLinking {
    private unowned let editor: CanvasEditor
    private var read: [ShapeID: SkillLinks] = [:]
    /// The skills whose files changed since they were read.
    private var stale: Set<ShapeID> = []
    /// Each file the step open now has changed, as the step found it, and the skills they're in.
    private var found: [ShapeID: (path: FilePath?, text: String)] = [:]
    private var skills: Set<ShapeID> = []
    /// The files that step made, or put in the skill they're in.
    private var arrived: Set<ShapeID> = []
    private var isAgents = true
    private var isWriting = false

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.promptParts?.links = self
    }

    func links(in skill: ShapeID) -> SkillLinks? {
        if let kept = read[skill], !stale.contains(skill) { return kept }
        let links = SkillContents(of: skill, in: editor.file).map { SkillLinks($0, since: read[skill]) }
        read[skill] = links
        stale.remove(skill)
        return links
    }

    private func forget() {
        found = [:]
        skills = []
        arrived = []
        isAgents = true
    }

    private struct Following: Hashable {}

    /// What the step changed, followed, in the step: names that can't be put right, links rewritten after what was renamed, then each page's
    /// `links` as its words say.
    private func follow() {
        let found = found, skills = skills, arrived = arrived, byAgent = isAgents
        forget()
        guard editor.canTransact else { return }
        isWriting = true
        defer { isWriting = false }
        func write(_ edit: (inout Transaction) -> Void) {
            editor.transact(on: editor.undoHistory.openBoard ?? editor.board) { transaction in
                transaction.byAgent = byAgent
                edit(&transaction)
            }
        }
        for skill in skills {
            guard let contents = SkillContents(of: skill, in: editor.file) else { continue }
            let names = Self.names(in: contents, since: found, arrived: arrived).filter { !editor.isReadOnly($0.file) }
            if !names.isEmpty { write { for name in names { $0.update(inFile: name.file) { $0[TitleProperty.self] = name.path.text } } } }
            guard let contents = names.isEmpty ? contents : SkillContents(of: skill, in: editor.file) else { continue }
            let renames = Renames(contents, since: found)
            let texts = contents.files.filter { $0.props.isPage && !editor.isReadOnly($0.id) }.compactMap { file in
                let text = renames.rewritten(file)
                return text == file.props.text ? nil : (file.id, text)
            }
            if !texts.isEmpty { write { for (file, text) in texts { $0.update(inFile: file, as: SkillFile.self) { $0.props.text = text } } } }
            guard let links = links(in: skill) else { continue }
            let named = contents.files.filter { !editor.isReadOnly($0.id) }.compactMap { file in
                let named = Self.named(by: links.links(from: file.id), of: file)
                return named == file.props.links ? nil : (file.id, named)
            }
            if !named.isEmpty { write { for (file, links) in named { $0.update(inFile: file, as: SkillFile.self) { $0.props.links = links } } } }
        }
    }

    /// The files whose names can't be as the step left them, and what each is called instead: `SKILL.md` keeps its name, one that's no path
    /// has the path it had, a page named without an ending is a page still, and one called as another is, capitals aside, takes the next number.
    private static func names(in contents: SkillContents, since found: [ShapeID: (path: FilePath?, text: String)],
                              arrived: Set<ShapeID>) -> [(file: ShapeID, path: FilePath)] {
        var paths = Dictionary(uniqueKeysWithValues: contents.files.compactMap { file in file.path.map { (file.id, $0) } })
        return contents.files.compactMap { file in
            // A new file had no path, which is a change of one too.
            let before = found[file.id], was = before?.path, isRenamed = before != nil && was?.text != file.path?.text
            guard isRenamed || arrived.contains(file.id), var path = file.path ?? was else { return nil }
            if isRenamed {
                if was?.isMain == true, contents.main == nil { path = .main } else if was?.isPage ?? file.props.isPage { path = FilePath(typed: path.text) ?? path }
            }
            path = path.free(among: paths.filter { $0.key != file.id }.values)
            paths[file.id] = path
            return path.text == file.path?.text ? nil : (file.id, path)
        }
    }

    /// The `links` a page has: each path and heading its words name once, those that leave the skill's folder left out.
    private static func named(by links: [SkillLinks.Link], of page: SkillContents.File) -> [PageLink] {
        let from = page.path ?? .main
        var seen: Set<[String]> = []
        return links.compactMap { link in
            guard link.path.isEmpty || from.following(link.path) != nil, seen.insert([link.path, link.anchor ?? ""]).inserted else { return nil }
            return PageLink(path: link.path, anchor: link.anchor, target: link.target)
        }
    }
}

extension PageLinks: EditorService {
    func documentDidChange(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !changes.replacedDocument else {
            read = [:]
            stale = []
            return
        }
        guard !changes.onlyMoves else { return }
        for id in changes.shapeIDs.union(changes.elsewhere) {
            for record in [changes.before(id), editor.shape(inFile: id)].compactMap({ $0 }) {
                if record.kind == Skill.kind { stale.insert(id) }
                if record.kind == SkillFile.kind, let skill = record.container { stale.insert(skill) }
            }
        }
    }

    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !changes.replacedDocument, !changes.restoredStep else { return forget() }
        guard !isWriting, !changes.onlyMoves else { return }
        var any = false
        for id in changes.edited.union(changes.removed).union(changes.elsewhere) {
            let then = changes.before(id), now = editor.shape(inFile: id)
            for record in [then, now].compactMap({ $0 }) {
                guard record.kind == SkillFile.kind, let skill = record.container else { continue }
                skills.insert(skill)
                any = true
            }
            if let now, now.kind == SkillFile.kind, now.container != nil, then?.kind != SkillFile.kind || then?.container != now.container { arrived.insert(id) }
            if found[id] == nil, let file = then?.typed(as: SkillFile.self) { found[id] = (file.path, file.props.text) }
        }
        guard any else { return }
        isAgents = isAgents && changes.byAgent
        if !editor.undoHistory.finishing(Following(), { [weak self] in self?.follow() }) { forget() }
    }
}

/// What a step renamed in one skill, files and headings, and a page's words and links after it.
private struct Renames {
    let contents: SkillContents
    let found: [ShapeID: (path: FilePath?, text: String)]
    /// The files that left a path, by the path's key: none that another file has now.
    private var moved: [String: ShapeID] = [:]
    /// Each page's renamed headings, by the anchor each had.
    private var headings: [ShapeID: [String: (was: String, now: PageText.Heading)]] = [:]

    init(_ contents: SkillContents, since found: [ShapeID: (path: FilePath?, text: String)]) {
        self.contents = contents
        self.found = found
        for file in contents.files {
            guard let was = found[file.id] else { continue }
            if let old = was.path, old.text != file.path?.text, contents[old].map({ $0.id == file.id }) ?? true { moved[old.key] = file.id }
            guard file.props.isPage, was.text != file.props.text else { continue }
            let before = PageText(was.text).headings, after = PageText(file.props.text).headings
            // Renamed where they stand: with one more or one fewer, which is which isn't known.
            guard before.count == after.count else { continue }
            let titles = Set(before.map(\.title)), left = Set(after.map(\.title))
            for (old, new) in zip(before, after) where old.anchor != new.anchor && old.level == new.level && !new.anchor.isEmpty {
                // One that has another's old words, while its own are elsewhere now, has changed places with it. One with the words it had is
                // only numbered otherwise, as what's called the same was renamed.
                guard old.title == new.title || !titles.contains(new.title) || !left.contains(old.title) else { continue }
                headings[file.id, default: [:]][old.anchor] = (old.typed, new)
            }
        }
    }

    /// The file a path from `page` went to as the step found things, and where it is now.
    private func followed(_ path: String, from page: SkillContents.File) -> (was: FilePath, id: ShapeID, now: FilePath)? {
        let from = found[page.id]?.path ?? page.path ?? .main
        guard let was = from.following(path), let id = moved[was.key] ?? contents[was]?.id, let now = contents[id]?.path else { return nil }
        return (was, id, now)
    }

    /// A page's words with its links to what was renamed rewritten.
    func rewritten(_ page: SkillContents.File) -> String {
        let from = page.path ?? .main, isMoved = found[page.id].map { $0.path?.folder != page.path?.folder } ?? false
        guard !moved.isEmpty || !headings.isEmpty || isMoved else { return page.props.text }
        let text = PageText(page.props.text)
        var edits: [(range: Range<Int>, words: String)] = []
        for link in text.links {
            guard !link.path.isEmpty else {
                if let anchor = link.anchor, let renamed = headings[page.id]?[anchor] {
                    edits.append((link.range, PageLinkEdits.link(link.label, to: "", anchor: renamed.now.anchor)))
                }
                continue
            }
            guard let file = followed(link.path, from: page) else { continue }
            let isRenamed = file.was.text != file.now.text || from.following(link.path)?.key != file.now.key
            let path = isRenamed ? file.now.written(from: from) : nil
            let heading = link.anchor.flatMap { headings[file.id]?[$0] }
            guard path != nil || heading != nil else { continue }
            let written = path ?? Self.linkPath(of: link, in: text)
            var label = link.label
            if label == link.path { label = written.removingPercentEncoding ?? written }
            else if label == file.was.text { label = file.now.text }
            else if label == file.was.name { label = file.now.name }
            else if label.hasPrefix("\(file.was.name) › ") {
                let title = String(label.dropFirst(file.was.name.count + 3))
                label = PageLinkEdits.label(file.now, heading: title == heading?.was ? heading?.now.typed ?? title : title)
            }
            edits.append((link.range, PageLinkEdits.link(label, to: written, anchor: heading?.now.anchor ?? link.anchor)))
        }
        for mention in text.paths {
            guard let file = followed(mention.path, from: page), file.was.text != file.now.text || from.following(mention.path)?.key != file.now.key else { continue }
            let within = (text[mention.range] as NSString).range(of: mention.path)
            let start = mention.range.lowerBound + within.location, path = file.now.written(from: from)
            // A name a path typed by hand can't have (a space in it) is linked in full.
            if PageText("\(path)").paths.first?.path == path {
                edits.append((start..<start + within.length, path))
            } else {
                edits.append((mention.range, PageLinkEdits.link(file.now.name, to: path)))
            }
        }
        let words = NSMutableString(string: page.props.text)
        for edit in edits.sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) { words.replaceCharacters(in: NSRange(edit.range), with: edit.words) }
        return words as String
    }

    /// A link's path as it's written, before its anchor.
    private static func linkPath(of link: PageText.Link, in text: PageText) -> String {
        String(text[link.target].prefix { $0 != "#" })
    }
}
