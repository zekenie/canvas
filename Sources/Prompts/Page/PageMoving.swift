import AppKit
import Canvas
import Formulas

/// Move to New File: the lines selected in a page become a page of their own beside it, a link left where they were.
extension PageTextView {
    /// The whole lines the selection is in, without empty ones round them or the end of the last; nil with nothing selected, or in a field.
    var selectedLines: NSRange? {
        let selected = selectedRange(), words = string as NSString
        guard !isField, selected.length > 0 else { return nil }
        var lines = words.lineRange(for: selected)
        func isEnd(_ at: Int) -> Bool { UnicodeScalar(words.character(at: at)).map(CharacterSet.newlines.contains) == true }
        while lines.length > 0, isEnd(NSMaxRange(lines) - 1) { lines.length -= 1 }
        while lines.length > 0, isEnd(lines.location) { lines = NSRange(location: lines.location + 1, length: lines.length - 1) }
        return source(in: lines).contains { !$0.isWhitespace } ? lines : nil
    }
}

extension CanvasEditor {
    /// Whether the lines selected in the page typed in can be moved out, with the kit that makes files on.
    func canMoveToNewFile(from text: PageTextView?, madeBy kit: KitID) -> Bool {
        guard let text, service(PageHooks.self)?.isTypedIn(text.page) == true, isOn(kit), !isReadOnly(inFile: text.page) else { return false }
        return text.selectedLines != nil
    }

    /// One step: the new file, named by its first heading or words, and the link in the lines' place. What the lines pull goes with them.
    func moveToNewFile(from text: PageTextView) {
        let page = text.page
        guard let range = text.selectedLines, let record = document[page]?.typed(as: SkillFile.self), let skill = document[page]?.container,
              let contents = SkillContents(of: skill, on: document) else { return }
        let words = text.source(in: range), end = SourceLines.end(of: record.props.text)
        let from = record.path ?? .main, name = FilePath(pageFor: PageMoving.title(of: words))
        guard let path = from.following(name.written(from: .main))?.free(among: contents.files.compactMap(\.path)) else { return }
        let written = path.written(from: from)
        let formulas = PullMarker.all(in: words).compactMap { marker in
            let slot = PullMarker.slot(marker.id)
            return record[FormulasProperty.self]?[slot].map { (slot, $0) }
        }
        // What each said goes too: a note that's gone can't say it again.
        let said = asCopied(AnyShapeRecord(record))[LastWordsProperty.self]?.pulls.filter { pull in formulas.contains { $0.0 == PullMarker.slot(pull.id) } } ?? []
        undoHistory.group(PageMoving.step) {
            let made: Bool = transact { transaction in
                let size = CGSize(width: SkillFileStyle.width, height: PromptStyle.lineHeight * 3)
                guard let spot = transaction.freeSpot(for: size, in: skill, beside: page),
                      let file = transaction.addFile(SkillFile(frame: spot, text: words + end), at: path, to: skill) else { return false }
                if !formulas.isEmpty {
                    transaction.update(file) { record in
                        var moved = record[FormulasProperty.self] ?? ShapeFormulas()
                        for (slot, formula) in formulas { moved[slot] = formula }
                        record[FormulasProperty.self] = moved
                    }
                    transaction.update(page) { record in
                        var left = record[FormulasProperty.self] ?? ShapeFormulas()
                        for (slot, _) in formulas { left[slot] = nil }
                        record[FormulasProperty.self] = left.bySlot.isEmpty ? nil : left
                    }
                    transaction.keep(Dictionary(said.map { ($0.id, Optional($0)) }) { first, _ in first }, on: file)
                    transaction.keep(Dictionary(said.map { ($0.id, LastPull?.none) }) { first, _ in first }, on: page)
                }
                return true
            }
            if made { text.replace(range, withSource: PageLinkEdits.link(to: written)) }
        }
    }
}

enum PageMoving {
    static let step = "Move to New File"
    /// The most words of a first line a file is named by.
    static let nameWords = 5

    /// What the lines are about: their first heading, else the first words of the first line, its list mark aside.
    static func title(of words: String) -> String {
        if let heading = PageText(words).headings.first?.typed, !heading.isEmpty { return heading }
        // What's pulled has no words of its own here, and its marker is nobody's to read.
        let line = PullMarker.replaced(in: words) { _ in [] }.split(whereSeparator: \.isNewline).lazy.map { String($0.drop { !$0.isLetter && !$0.isNumber }) }.first { !$0.isEmpty } ?? ""
        return line.split(whereSeparator: \.isWhitespace).prefix(nameWords).joined(separator: " ")
    }
}

extension CanvasCommand {
    static let moveToNewFile = CanvasCommand("move-to-new-file")
}

extension PluginRegistrar {
    mutating func pageMoves(madeBy kit: KitID) {
        service { editor in PageMovingMenu(editor, madeBy: kit) }
        command(.moveToNewFile, title: PageMoving.step, in: EditMenu.CutCopyPaste.self, runs: .betweenPresses,
                isEnabled: { $0.editor.canMoveToNewFile(from: $0.editor.service(PageHooks.self)?.typing?.body, madeBy: kit) }) { subject in
            if let text = subject.editor.service(PageHooks.self)?.typing?.body { subject.editor.moveToNewFile(from: text) }
        }
    }
}

/// Puts Move to New File first in the menu of lines selected in a page.
@MainActor
private final class PageMovingMenu {
    init(_ editor: CanvasEditor, madeBy kit: KitID) {
        editor.service(PageHooks.self)?.menuItems.append { [weak editor] text in
            guard let editor, editor.canMoveToNewFile(from: text, madeBy: kit) else { return [] }
            return [NSMenuItem(title: PageMoving.step) { [weak editor, weak text] in if let text { editor?.moveToNewFile(from: text) } }]
        }
    }
}

extension PageMovingMenu: EditorService {}
