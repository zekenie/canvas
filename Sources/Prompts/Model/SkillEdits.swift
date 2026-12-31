import Adornments
import Canvas
import CoreGraphics
import Foundation
import Formulas
import Mentions
import Titles

// What's done to a skill's files, for whichever part does it: the skill as a card is dropped in it, a page as a file is split off it, a folder as
// one is taken from it. Each is on the transaction's own board, so a skill on another is changed by `editor.transact(on:)`, and each is part of the
// step whoever calls it names. None writes a link: the page that names a file follows its rename in the same step (Page). One that a lock refuses
// says so as any write does (`transaction.refusedShapes`) and is nil or false.
extension Transaction {
    /// Puts a file in a skill, at its path or the next free one (`notes-2.md`), in the frame its props have; the skill grows to hold it. With no
    /// path it has no name yet.
    @discardableResult
    public mutating func addFile(_ file: SkillFile, at path: FilePath?, to skill: ShapeID) -> ShapeID? {
        guard let files = SkillContents(of: skill, on: document) else { return nil }
        var record = ShapeRecord(file)
        record[TitleProperty.self] = path?.free(among: files.paths).text
        insert(record)
        guard join(record.id, to: skill) else {
            takeBack([record.id])
            return nil
        }
        return record.id
    }

    /// Makes a card on the board a file of a skill, of these words, where it is: the same shape, so its arrows stay on it. Its path is made free.
    /// Its words run nothing (`CommandGuard.defused`).
    @discardableResult
    public mutating func turnIntoFile(_ card: ShapeID, saying words: String, at path: FilePath, in skill: ShapeID) -> Bool {
        guard let files = SkillContents(of: skill, on: document), let frame = shapes.frame(of: card) else { return false }
        let old = document[card]?.container
        // In first: what a lock keeps out is left the card it was.
        setContainer(card, to: skill)
        guard document[card]?.container == skill else { return false }
        guard turn(card, into: SkillFile(frame: frame, text: CommandGuard.defused(words))) else {
            setContainer(card, to: old)
            return false
        }
        update(card) { $0[TitleProperty.self] = path.free(among: files.paths).text }
        return join(card, to: skill)
    }

    /// Takes a page out of its skill and puts down a note of its words, its pulls written out, in `frame`: another shape, so what linked the file
    /// says it's missing. `registry` is the editor's, which knows what a note is. Nil for `SKILL.md` and for a file that isn't a page, which stay.
    @discardableResult
    public mutating func turnIntoNote(_ file: ShapeID, in frame: CGRect, by registry: Registry) -> ShapeID? {
        guard let page = document[file]?.typed(as: SkillFile.self), page.props.isPage, page.path?.isMain != true else { return nil }
        let words = PulledLines(fileValue(PulledLinesProperty.self)).writtenOut(page.props.text, of: file)
        guard var note = registry.newTextCard(MentionText(plain: SourceLines.ended(words, by: "\n")), in: frame), removeFile(file) else { return nil }
        note[TitleProperty.self] = page.path?.stem
        insert(note)
        return note.id
    }

    /// Gives a file another path, or the next free one, which it answers. `SKILL.md` keeps its name.
    @discardableResult
    public mutating func renameFile(_ file: ShapeID, to path: FilePath) -> FilePath? {
        guard let record = document[file]?.typed(as: SkillFile.self), record.path?.isMain != true else { return nil }
        let others = skill(of: file).flatMap { SkillContents(of: $0, on: document) }?.files.filter { $0.id != file }.compactMap(\.path) ?? []
        let free = path.free(among: others)
        update(file) { $0[TitleProperty.self] = free.text }
        return document[file]?[TitleProperty.self] == free.text ? free : nil
    }

    /// Takes a file out of its skill and off the board. `SKILL.md` stays.
    @discardableResult
    public mutating func removeFile(_ file: ShapeID) -> Bool {
        guard let record = document[file]?.typed(as: SkillFile.self), record.path?.isMain != true else { return false }
        delete([file])
        return document[file] == nil
    }

    /// Adds words from the board at the end of a page, a blank line between: what was there stays as it is, and its lines end as they did. They
    /// run nothing there (`CommandGuard.defused`), nor as the front matter of a page that had no words.
    @discardableResult
    public mutating func append(_ words: String, toPage page: ShapeID) -> Bool {
        guard let file = document[page]?.typed(as: SkillFile.self), file.props.isPage else { return false }
        var text = PageEdits.appending(CommandGuard.defused(words), to: file.props.text)
        if file.props.text.isEmpty, let matter = FrontMatter(text), (text as NSString).substring(with: NSRange(matter.range)).contains("hooks") {
            text = SourceLines.end(of: text) + text
        }
        update(page, as: SkillFile.self) { $0.props.text = text }
        return document[page]?.typed(as: SkillFile.self)?.props.text == text
    }

    /// Puts a pull's lines in its page as typed text in place of its marker, and drops its formula: they keep up with nothing any more.
    @discardableResult
    public mutating func keepAsText(_ pull: String, of page: ShapeID, saying lines: [String]) -> Bool {
        guard let file = document[page]?.typed(as: SkillFile.self), PullMarker.all(in: file.props.text).contains(where: { $0.id == pull }) else { return false }
        let text = PullMarker.replacing(pull, in: file.props.text, by: lines)
        update(page) { record in
            record.modify(as: SkillFile.self) { $0.props.text = text }
            record[FormulasProperty.self]?[PullMarker.slot(pull)] = nil
            if record[FormulasProperty.self]?.isEmpty == true { record[FormulasProperty.self] = nil }
        }
        return document[page]?.typed(as: SkillFile.self)?.props.text == text
    }

    /// Where a file of `size` goes in a skill: right of `neighbor`, a file of it, level with its top, or under what's there already. With none, or
    /// one that isn't there, right of `SKILL.md`; in a skill with no files, its top left corner.
    public func freeSpot(for size: CGSize, in skill: ShapeID, beside neighbor: ShapeID? = nil) -> CGRect? {
        guard let box = document[skill]?.box, let files = SkillContents(of: skill, on: document) else { return nil }
        // Whatever the skill holds that takes room: its files, and the notes and frames in it.
        let shapes = shapes, taken = document.contents(of: skill, containingKinds: [Skill.kind]).compactMap { shapes.frame(of: $0) }
        guard let beside = (neighbor.flatMap { files[$0] } ?? files.main ?? files.files.first).flatMap({ shapes.frame(of: $0.id) }) else {
            return CGRect(origin: CGPoint(x: box.minX + SkillSpace.inset, y: box.minY + SkillSpace.top), size: size)
        }
        var spot = CGRect(origin: CGPoint(x: beside.maxX + SkillSpace.across, y: beside.minY), size: size)
        while let lowest = taken.filter({ $0.insetBy(dx: 1 - SkillSpace.gap, dy: 1 - SkillSpace.gap).intersects(spot) }).map(\.maxY).max() {
            spot.origin.y = lowest + SkillSpace.gap
        }
        return spot
    }

    /// The skill a file is in.
    public func skill(of file: ShapeID) -> ShapeID? {
        document[file].flatMap { document.container(of: $0, containingKinds: [Skill.kind]) }
    }

    /// Puts a file in a skill, which grows to hold it; false where a lock keeps it out.
    private mutating func join(_ file: ShapeID, to skill: ShapeID) -> Bool {
        setContainer(file, to: skill)
        guard document[file]?.container == skill, let frame = shapes.frame(of: file) else { return false }
        grow(skill, toHoldCard: frame)
        return true
    }

    /// Grows a skill to hold a card: as much clear under it as typing in it leaves.
    @discardableResult
    public mutating func grow(_ skill: ShapeID, toHoldCard frame: CGRect) -> Bool {
        let held = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: max(0, frame.height - SkillSpace.shortUnder))
        return grow(skill, toHold: held, inset: SkillSpace.inset)
    }
}

/// The room a skill's files have about them, in world units.
public enum SkillSpace {
    /// Between two one over the other: the row over the lower one, its title's pill in it, which is as large on screen at any zoom, down to a half.
    public static let gap = AdornmentLayout.rowReach / 0.5
    /// Between a page and the files beside it, its arrows in it.
    public static let across: CGFloat = 72
    /// Between one and the skill's top edge, where its own name and tokens stand: their pill is clear of them.
    public static let top: CGFloat = 56
    /// Between one and the skill's other edges.
    public static let inset: CGFloat = 24
    /// How much less than that is between one and the skill's foot: what's left of it is what a card that grows keeps under it.
    public static let shortUnder: CGFloat = 8
    /// Round what's put down where it, or its name's pill, would cover another.
    public static let kept = ContentSpacing(beside: inset, below: gap, over: AdornmentLayout.rowReach,
                                            edges: ContentInsets(top: top, left: inset, bottom: inset - shortUnder, right: inset))
    /// A file's card of one line.
    public static let line = CGSize(width: 280, height: 36)
}

extension ShapeRecord where Props == SkillFile {
    /// Its path in the folder; nil for one with no name yet, or a title that's no path.
    public var path: FilePath? { self[TitleProperty.self].flatMap { FilePath($0) } }
}
