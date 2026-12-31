import Adornments
import AppKit
import Canvas
import Observation
import Selection

/// What's said of a file beside its own words: that no page names it, and how much of it there is to read.
public enum NotLinkedChip {}
extension NotLinkedChip: Adornment {
    public static var placement: AdornmentPlacement { .aboveTopLeft }
}

/// That a page has a `{{name}}` no note has filled.
public enum BlankChip {}
extension BlankChip: Adornment {
    public static var placement: AdornmentPlacement { .aboveTopLeft }
}

/// A folded page's tokens and a script's size, over its top-right corner.
public enum FileSizeChip {}
extension FileSizeChip: Adornment {
    public static var placement: AdornmentPlacement { .aboveTopRight }
}

/// A file of a skill, for what's said of one by what's round it: a capability, so it's asked with the editor at hand.
protocol SkillPage {}
extension SkillFileDefinition: SkillPage {}

/// Which files of a skill no page names, kept while nothing of the skill changes; and a card's new lines, green until it's clicked.
@MainActor
final class PageMarks {
    unowned let editor: CanvasEditor
    private var unlinked: [ShapeID: Set<ShapeID>] = [:]

    init(_ editor: CanvasEditor) {
        self.editor = editor
        watch()
    }

    func isUnlinked(_ file: ShapeID) -> Bool {
        guard let record = editor.document[file], record.kind == SkillFile.kind, let skill = record.container else { return false }
        if let kept = unlinked[skill] { return kept.contains(file) }
        let found = read(skill)
        unlinked[skill] = found
        return found.contains(file)
    }

    private func read(_ skill: ShapeID) -> Set<ShapeID> { Set(editor.skillLinks(in: skill)?.unlinked ?? []) }

    /// The names a page's blanks ask for, each once.
    static func blanks(of file: SkillFile) -> [String] {
        guard file.isPage, file.text.utf8.contains(UInt8(ascii: "{")) else { return [] }
        var names: [String] = []
        for blank in PageSheet.read(file.text).blanks where !names.contains(where: { NamedNote.key($0) == NamedNote.key(blank.name) }) { names.append(blank.name) }
        return names
    }

    // MARK: New lines

    private func watch() {
        let clicked = withObservationTracking {
            Set(editor.selectedShapeIDs).union(editor.editingShapeID.map { [$0] } ?? [])
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.watch() }
        }
        for id in clicked {
            editor.promptBoard?.say(newLines: [], of: id)
            editor.promptBoard?.say(joined: [], of: id)
        }
    }
}

extension PageMarks: EditorService {
    func documentDidSettle(_ changes: ChangeSet, in editor: CanvasEditor) {
        guard !changes.replacedDocument else { return unlinked = [:] }
        guard !changes.onlyMoves, !unlinked.isEmpty else { return }
        var touched: Set<ShapeID> = []
        for id in changes.shapeIDs {
            for record in [changes.before(id), editor.document[id]].compactMap({ $0 }) {
                if let skill = record.container { touched.insert(skill) }
                if record.kind == Skill.kind { touched.insert(id) }
            }
        }
        var other: Set<ShapeID> = []
        for skill in touched {
            guard let was = unlinked[skill] else { continue }
            let now = read(skill)
            unlinked[skill] = now
            other.formUnion(was.symmetricDifference(now))
        }
        if !other.isEmpty { editor.adornmentsDidChange(for: other) }
    }

    func boardDidChange(_: BoardChange, in _: CanvasEditor) { unlinked = [:] }
}

extension PluginRegistrar {
    mutating func pageMarks() {
        service { PageMarks($0) }
        forShapes(adopting: (any SkillPage).self) { files in
            files.adornment(NotLinkedChip.self) { record, context in
                // A card of one line says it beside its name.
                record.typed(as: SkillFile.self)?.props.fold == .card && context.service(PageMarks.self)?.isUnlinked(record.id) == true
                    ? AdornmentLabel(PageMarkStyle.notLinked).missing() : nil
            }
            files.adornment(BlankChip.self) { record, _ in
                record.typed(as: SkillFile.self).flatMap { PageMarkStyle.empty(PageMarks.blanks(of: $0.props)) }.map { AdornmentLabel($0).missing(in: PageStyle.blankInk) }
            }
            files.adornment(FileSizeChip.self) { record, context in
                guard let file = record.typed(as: SkillFile.self), file.props.fold == .card else { return nil }
                return PageMarkStyle.size(of: file, reading: context.layoutInput(PageReading.key, of: record)).map { AdornmentLabel.line($0, ink: .secondary) }
            }
            files.accessibility { record, editor in
                guard let file = record.typed(as: SkillFile.self) else { return nil }
                return AccessibleTraits(kind: PageMarkStyle.kind(of: file.props),
                                        states: PageMarks.blanks(of: file.props).map(PageMarkStyle.blank)
                                            + (editor.service(PageMarks.self)?.isUnlinked(record.id) == true ? [PageMarkStyle.notLinked] : []))
            }
        }
    }
}

@MainActor
enum PageMarkStyle {
    static let notLinked = PageMarkWords.notLinked
    static func empty(_ blanks: [String]) -> String? {
        blanks.isEmpty ? nil : blanks.count == 1 ? "\(blanks[0]) is empty" : "\(blanks.count) blanks are empty"
    }
    /// What VoiceOver says of a blank.
    static func blank(_ name: String) -> String { "\(name), blank, empty" }

    static func kind(of file: SkillFile) -> String {
        guard let asset = file.asset else { return "page" }
        if isPicture(asset) { return "picture" }
        return asset.firstLines.isEmpty ? "file" : "script"
    }

    /// By the hash of what's in it: which is asked of every file in view, and reading a picture's bytes to know takes milliseconds.
    private static var pictures: [String: Bool] = [:]

    private static func isPicture(_ asset: FileAsset) -> Bool {
        guard asset.base64 != nil else { return false }
        if let known = pictures[asset.hash] { return known }
        let found = asset.data.flatMap(NSImage.init(data:)) != nil
        pictures[asset.hash] = found
        return found
    }

    /// A script's size.
    static func size(of file: SkillFile) -> String? {
        guard let asset = file.asset, kind(of: file) == "script" else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(asset.size), countStyle: .file)
    }

    /// A script's size, and the tokens of a page long enough to be folded.
    static func size(of file: ShapeRecord<SkillFile>, reading: PageReading?) -> String? {
        guard file.props.isPage else { return size(of: file.props) }
        guard file.props.text.utf8.lazy.filter({ $0 == UInt8(ascii: "\n") }).count >= PageEditing.foldsPast else { return nil }
        let source = PageSheet.Source(file, reading: reading)
        return PageSheet.tokenText(PageCost.tokens(of: source.text, isMain: source.isMain, pulls: source.reading.pulls))
    }
}
