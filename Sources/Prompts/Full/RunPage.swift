import AppKit
import Canvas
import FullPage

/// A prompt filling the window: its turns down the side, then the files their answers read and what its button would send, the thread whole
/// beside them and the box at its foot.
@MainActor
struct RunPage: DetailPage {
    func parts(of prompt: ShapeRecord<PromptCard>, in editor: CanvasEditor) -> [PagePart] {
        guard let reading = RunReading(prompt.id, in: editor) else { return [] }
        var parts: [PagePart] = []
        func lines(_ words: String) -> [String] { words.components(separatedBy: "\n").filter { !$0.isEmpty } }
        func add(_ turns: [RunReading.Turn], group: String?) {
            for turn in turns {
                let answers = turn.runNames.isEmpty ? turn.runs.map(\.text).joined(separator: "\n") : ""
                parts.append(PagePart(id: RunPart.you(turn.id), label: PageLabel(turn.firstLine), group: group, searchText: lines(turn.said + "\n" + answers)))
                for (index, name) in turn.runNames.enumerated() where !turn.runs[index].isPassed {
                    parts.append(PagePart(id: RunPart.answer(turn.id, index), label: PageLabel(name), group: group, depth: 1, searchText: lines(turn.runs[index].text)))
                }
            }
        }
        add(reading.shared, group: nil)
        add(reading.now, group: reading.before.isEmpty ? nil : FullStyle.now)
        add(reading.before, group: FullStyle.before)
        for change in reading.changed {
            parts.append(PagePart(id: RunPart.changed(change.path), label: Self.path(change.path, change.counts.map(\.words).joined(separator: " ")),
                                  group: FullStyle.changed, searchText: change.shown.map(\.words)))
        }
        for file in reading.files {
            parts.append(PagePart(id: RunPart.file(file.name), label: Self.path(file.name, PromptFront.count(file.tokens)), group: FullStyle.filesRead,
                                  searchText: lines(file.text ?? "")))
        }
        if let request = reading.request {
            let method = editor.service(PromptState.self)?.method
            parts.append(PagePart(id: RunPart.sent, label: PageLabel(PromptSent.title, trailing: PromptFront.count(reading.tokens)),
                                  searchText: lines(PromptSent.words(of: request, method: method, width: FullPage.PageStyle.contentsWidth).string)))
        }
        return parts
    }

    private static func path(_ path: String, _ count: String) -> PageLabel {
        PageLabel(words: NSAttributedString(string: path, attributes: [.font: FullStyle.mono, .foregroundColor: PageStyle.ink]), trailing: count)
    }

    /// "commit-message thread", once it was asked something; "commit-message +1 thread" of several.
    func title(of shape: ShapeRecord<PromptCard>, in editor: CanvasEditor) -> String? {
        let skills = editor.skills(triedBy: shape.id)
        guard !shape.props.turns.isEmpty, let first = skills.first, let name = editor.accessibleName(of: PartAddress(first)) else { return nil }
        return skills.count > 1 ? "\(name) +\(skills.count - 1) thread" : "\(name) thread"
    }

    func makeBody(of prompt: ShapeRecord<PromptCard>, in editor: CanvasEditor) -> any PageBody { RunBody(prompt.id, editor: editor) }

    /// How it stands: "finished", "writing".
    func summary(of prompt: ShapeRecord<PromptCard>, in editor: CanvasEditor) -> String? {
        let standing = editor.promptBoard?.standing(of: prompt.id) ?? .notRun
        return standing == .notRun ? "not run" : standing.rawValue
    }
}
