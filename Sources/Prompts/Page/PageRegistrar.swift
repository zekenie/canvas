import Canvas
import Connections
import CoreGraphics
import Foundation
import Geometry
import Keyboard
import Selection

extension PluginRegistrar {
    /// What holds of a skill's links whatever kits are on: each page's kept true, an arrow from the line to the file, and taking one out.
    mutating func pageLinks(madeBy kit: KitID) {
        service { PageLinks(editor: $0) }
        service { editor in PageLinking(editor, madeBy: kit) }
        service { PageArrows(editor: $0) }
        // The page's words are the only way to link one file to another, so the board and the file never disagree: no arrow is drawn
        // between two of them, and the picker lists no file for one.
        func isFile(_ end: ConnectEnd, _ editor: CanvasEditor) -> Bool { editor.shape(inFile: end.shape)?.kind == SkillFile.kind }
        connectPicks(SkillFile.self, admitting: { pick, editor in !isFile(pick.to, editor) }) { pick, editor in
            isFile(pick.to, editor) ? nil : ConnectPlan(from: pick.from, to: pick.to)
        }
        // ⌘L on two that are selected asks no picker.
        connectionMade { connection, editor in
            guard let ends = editor.document[connection].flatMap(editor.registry.connectionEnds),
                  isFile(ConnectEnd(ends.from), editor), isFile(ConnectEnd(ends.to), editor) else { return .nothing }
            editor.transact { $0.takeBack([connection]) }
            editor.refuseChanges(to: [ends.from, ends.to])
            return .settled
        }
        overlay(PageArrowOverlay())
        overlay(PageRowOverlay())
        // An arrow is pressed as a button is, and is a part of its page for the keys.
        canvasButtons(at: { editor, point in editor.service(PageArrows.self)?.arrow(at: editor.camera.toWorld(point))?.id },
                      click: { id, editor in
                          editor.endEditing()
                          // The press is over: the keys go nowhere while it's still under way.
                          editor.session = nil
                          editor.focusPart(AnyHashable(id), of: id.page)
                      })
        shapeParts(on: SkillFile.self, order: 1, named: "link arrows") { editor, page in
            (editor.service(PageArrows.self)?.arrows(from: page.id) ?? []).map { arrow in
                let head = arrow.route.head
                return ShapePart(id: arrow.id, title: PageArrowStyle.arrow(to: arrow.path), role: .connection,
                                 rect: head, lights: [arrow.id.target]) {
                    $0.goTo([arrow.id.target])
                }
            }
        }
        command(.removeLink, title: PageArrowStyle.removeLink, runs: .whenIdle, isEnabled: { subject in
            subject.editor.hasFocusedPart(for: subject) && subject.editor.focusedPart?.id.base is PageArrow.ID
        }) { subject in
            let editor = subject.editor
            guard let id = editor.focusedPart?.id.base as? PageArrow.ID else { return }
            editor.removeLinks(of: id)
        }
        shortcut(.delete, PageArrowStyle.removeLink, joining: [.removeLink])
        shortcut(.deleteForward, PageArrowStyle.removeLink, joining: [.removeLink])
    }
}

/// What `@` opens in a page, set as it's made: the list of files and notes to link.
@MainActor
private final class PageLinking {
    init(_ editor: CanvasEditor, madeBy kit: KitID) {
        editor.service(PageHooks.self)?.pressPill = { [weak editor] pill, page in editor?.offerChoices(for: pill, on: page) ?? false }
        editor.service(PageHooks.self)?.lists[.link] = { [weak editor] text, location in
            editor.map { PageLinkList($0, at: location, in: text, madeBy: kit) }
        }
    }
}

extension PageLinking: EditorService {}

extension CanvasEditor {
    /// Takes an arrow's links out of its page, leaving their words.
    func removeLinks(of arrow: PageArrow.ID) {
        guard let links = service(PageArrows.self)?.arrows(from: arrow.page).first(where: { $0.id == arrow })?.links,
              let text = document[arrow.page]?.typed(as: SkillFile.self)?.props.text else { return }
        let removed = PageLinkEdits.removing(links.map(\.range), from: text)
        transact(PageArrowStyle.removeLink) { $0.update(arrow.page, as: SkillFile.self) { $0.props.text = removed } }
    }
}

/// A link written in a page's words, and one taken out of them.
enum PageLinkEdits {
    /// A link to a path as it's written from its page, called what's given or else the path. A bracket would end its words, so it's a round one.
    static func link(_ label: String? = nil, to path: String, anchor: String? = nil) -> String {
        let label = (label ?? path.removingPercentEncoding ?? path).replacing("[", with: "(").replacing("]", with: ")")
        return "[\(label)](\(path)\(anchor.map { "#\($0)" } ?? ""))"
    }

    /// What a link to a heading is called: its file and its own words, or the file alone where it has none.
    static func label(_ path: FilePath, heading typed: String) -> String { typed.isEmpty ? path.name : "\(path.name) › \(typed)" }

    /// The text without the links at `ranges`: a label of their own stays as words, and one that's only the file's path goes with the link,
    /// which as a path would link again. A space left double, or hanging at a line's end, goes too.
    static func removing(_ ranges: [Range<Int>], from text: String) -> String {
        let page = PageText(text), words = NSMutableString(string: text)
        for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            var kept = ""
            if let link = page.links.first(where: { $0.range == range }), PageText(link.label).paths.isEmpty, link.label != link.path { kept = link.label }
            var from = range.lowerBound, to = range.upperBound
            if kept.isEmpty {
                let isSpace = { (at: Int) in at >= 0 && at < words.length && words.character(at: at) == 32 }
                let endsHere = to == words.length || "\n\r.,;:!?)".utf16.contains(words.character(at: to))
                if isSpace(from - 1), isSpace(to) || endsHere { from -= 1 } else if from == 0 || words.character(at: from - 1) == 10, isSpace(to) { to += 1 }
            }
            words.replaceCharacters(in: NSRange(location: from, length: to - from), with: kept)
        }
        return words as String
    }
}
