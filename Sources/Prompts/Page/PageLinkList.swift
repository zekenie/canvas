import AppKit
import Canvas
import Mentions
import TextEditing
import Titles

/// The list at an `@` typed in a page: the skill's other files, then the board's notes, whose words go in, then a new file by what's
/// typed. `@name#` lists a file's headings. Picking writes an ordinary markdown link where the `@` and the words after it were.
@MainActor
final class PageLinkList: PageList {
    /// What a row puts in.
    enum Row: Equatable {
        case file(ShapeID), note(ShapeID), heading(ShapeID, title: String, anchor: String), new(FilePath)
    }

    private unowned let editor: CanvasEditor
    private weak var text: PageTextView?
    /// Where the `@` is.
    private let location: Int
    private(set) var rows: [Row] = []
    let list = CaretList(metrics: PageLinkListStyle.metrics)
    private(set) var window: CaretListWindow?
    private var query: String?

    /// The kit whose a note's words in a page and a new file are: with it off, neither is offered.
    private let kit: KitID

    init(_ editor: CanvasEditor, at location: Int, in text: PageTextView, madeBy kit: KitID) {
        self.kit = kit
        self.editor = editor
        self.location = location
        self.text = text
        show("")
        window = CaretListWindow(list, accessibilityLabel: PageLinkListStyle.label, over: text, anchor: { [weak self] in
            self.map { NSRange(location: $0.location, length: 1) }
        }, pick: { [weak self] in self?.pick($0) }, close: { [weak self] in self?.shut() })
        list.onChange = { [weak self] in self?.window?.listDidChange() }
        window?.listDidChange()
    }

    func close() {
        list.onChange = nil
        window?.dismiss()
        window = nil
    }

    private func shut() {
        if text?.list === self { text?.list = nil }
    }

    func read(_ text: PageTextView) {
        let words = text.string as NSString, selection = text.selectedRange()
        guard location < words.length, words.character(at: location) == 0x40, selection.length == 0, selection.location > location else { return shut() }
        let typed = words.substring(with: NSRange(location: location + 1, length: selection.location - location - 1))
        guard !typed.contains(where: \.isNewline), !typed.contains("\u{FFFC}"), typed.count <= PageLinkListStyle.longest else { return shut() }
        if typed != query { show(typed) }
        // A name has no space at its end: with nothing found it was a sentence going on.
        if typed.last?.isWhitespace == true, rows.allSatisfy({ if case .new = $0 { true } else { false } }) { shut() }
    }

    // MARK: Rows

    private var page: SkillContents.File? { text.flatMap { text in contents?[text.page] } }

    private var contents: SkillContents? {
        guard let page = text?.page, let skill = editor.shape(inFile: page)?.container else { return nil }
        return SkillContents(of: skill, in: editor.file)
    }

    private func show(_ typed: String) {
        query = typed
        var found: [(Row, CaretListItem)] = []
        var empty = PageLinkListStyle.nothing
        let parts = typed.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        if parts.count > 1 {
            found = headings(of: parts[0], matching: parts[1])
            empty = PageLinkListStyle.noHeadings
        } else if let contents, let text {
            found = files(matching: typed, in: contents, but: text.page)
            // Making a file is the kit's to do: with it off, what's there is linked and nothing is made.
            if editor.isOn(kit) {
                found += notes(matching: typed)
                if let path = FilePath(typed: typed), contents[path] == nil, !typed.hasSuffix(" ") {
                    found.append((.new(path), CaretListItem(PageLinkListStyle.newFile(path.text), symbol: "plus", separated: false, isAction: true)))
                }
            }
        }
        rows = found.map(\.0)
        list.setRows(found.isEmpty ? [.empty(empty)] : found.map { .item($0.1) })
    }

    /// Those of some things whose words match, the best first; all of them, as they come, for no words.
    private func ranked<T>(_ things: [T], matching typed: String, by words: (T) -> String) -> [(T, [Range<Int>])] {
        guard !typed.isEmpty else { return things.map { ($0, []) } }
        return things.enumerated().compactMap { index, thing in MentionMatcher.match(typed, in: words(thing)).map { (index, thing, $0) } }
            .sorted { ($0.2.score, $1.0) > ($1.2.score, $0.0) }.map { ($0.1, $0.2.matched) }
    }

    private func files(matching typed: String, in contents: SkillContents, but page: ShapeID) -> [(Row, CaretListItem)] {
        let files = contents.files.filter { $0.id != page && $0.path != nil }
        return ranked(files, matching: typed) { $0.path?.text ?? "" }.map { file, matched in
            (.file(file.id), CaretListItem(file.path?.text ?? "", matched: matched, symbol: SkillFileStyle.symbol, detail: PageLinkListStyle.here))
        }
    }

    private func notes(matching typed: String) -> [(Row, CaretListItem)] {
        let notes = editor.document.shapes.compactMap { record -> (id: ShapeID, name: String)? in
            guard editor.registry.isTextCard(record.kind), let name = editor.noteName(record) else { return nil }
            return (record.id, name)
        }
        let same = Dictionary(grouping: notes, by: \.name)
        return ranked(notes, matching: typed) { $0.name }.prefix(PageLinkListStyle.notesShown).map { note, matched in
            // Two called the same are told apart by where each is.
            let place = same[note.name].map { $0.count > 1 } == true ? editor.document[note.id]?.container.flatMap { editor.shape(inFile: $0)?[TitleProperty.self] } : nil
            return (.note(note.id), CaretListItem(note.name, matched: matched, symbol: "note.text",
                                                  detail: place.map { PageLinkListStyle.aNote(in: $0) } ?? PageLinkListStyle.aNote))
        }
    }

    /// The file a name means, before its `#`: by its path, or its name without an ending, or else the best match.
    private func headings(of name: String, matching typed: String) -> [(Row, CaretListItem)] {
        guard let contents else { return [] }
        let files = contents.files.filter { $0.props.isPage && $0.path != nil }
        let exact = files.first { $0.path?.text.caseInsensitiveCompare(name) == .orderedSame } ?? FilePath(typed: name).flatMap { contents[$0] }
        guard let file = exact ?? ranked(files, matching: name, by: { $0.path?.text ?? "" }).first?.0, let path = file.path else { return [] }
        let headings = PageSheet.read(file.props.text).headings.filter { !$0.anchor.isEmpty }
            .map { (heading: $0, said: editor.shownPulls.said($0.title, of: file.id)) }
        return ranked(headings, matching: typed) { $0.said }.map { found, matched in
            (.heading(file.id, title: found.heading.typed, anchor: found.heading.anchor), CaretListItem(found.said, matched: matched, symbol: "number", detail: path.text))
        }
    }

    // MARK: Picking

    func pick(_ index: Int) {
        guard rows.indices.contains(index), let text, let contents, let page, let skill = editor.shape(inFile: text.page)?.container else { return shut() }
        let row = rows[index], range = NSRange(location: location, length: max(1, text.selectedRange().location - location))
        let from = page.path ?? .main
        shut()
        // A note is its words, put where the `@` was: it stays the note it is.
        if case .note(let note) = row {
            guard let record = editor.document[note], let name = editor.noteName(record) else { return }
            editor.service(PageHooks.self)?.useNote?(note, name, range, text)
            return
        }
        editor.undoHistory.group(PageLinkListStyle.step) {
            var file: ShapeID?, heading: (title: String, anchor: String)?
            switch row {
            case .file(let id): file = id
            case .heading(let id, let title, let anchor): (file, heading) = (id, (title, anchor))
            case .note: return
            case .new(let path):
                file = editor.transact { transaction in
                    let size = CGSize(width: SkillFileStyle.width, height: PromptStyle.lineHeight * 3)
                    guard let spot = transaction.freeSpot(for: size, in: skill, beside: text.page) else { return nil }
                    return transaction.addFile(SkillFile(frame: spot), at: path.free(among: contents.paths), to: skill)
                }
            }
            guard let file, let path = editor.shape(inFile: file)?.typed(as: SkillFile.self)?.path else { return }
            let written = path.written(from: from)
            let link = PageLinkEdits.link(heading.map { PageLinkEdits.label(path, heading: $0.title) }, to: written, anchor: heading?.anchor)
            let words = text.string as NSString, end = NSMaxRange(range)
            let next = end < words.length ? words.character(at: end) : nil
            text.replace(range, withSource: link + (MentionPicker.spaceAfterPick(before: next) ? " " : ""))
        }
    }
}

@MainActor
enum PageLinkListStyle {
    static let metrics = CaretListMetrics(width: 280, rowHeight: 24, rowsShown: 8, offset: 4)
    static let label = "Links"
    static let here = "in this skill"
    static let aNote = "a note"
    static func aNote(in place: String) -> String { "a note in \(place)" }
    static func newFile(_ name: String) -> String { "New file “\(name)”" }
    static let nothing = "No files"
    static let noHeadings = "No headings"
    static let step = "Link File"
    static let notesShown = 20
    /// The most typed after an `@` while it still names something.
    static let longest = 80
}
