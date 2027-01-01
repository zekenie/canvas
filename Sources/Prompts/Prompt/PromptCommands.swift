import AppKit
import Canvas
import Geometry
import Connections
import ContextMenus
import DetailPanel
import Keyboard
import Mentions
import Selection
import SwiftUI

// A prompt's keys, what it takes when a card is let go on it, its menu and its panel.

extension CanvasCommand {
    /// Runs the prompts selected, where nothing else is.
    static let runPrompts: CanvasCommand = "runPrompts"
    static let nextPromptRow: CanvasCommand = "nextPromptRow"
    static let previousPromptRow: CanvasCommand = "previousPromptRow"
    /// Opens the list of the empty row the keys are on.
    static let fillPromptRow: CanvasCommand = "fillPromptRow"
    /// Back from one of several runs to them all.
    static let allPromptRuns: CanvasCommand = "allPromptRuns"
    static let newPromptBeside: CanvasCommand = "newPromptBeside"
}

@MainActor
enum PromptCommandStyle {
    static let allRuns = "All Runs"
    static let run = "Run"
    static let skill = "Skill…"
    static let model = "Model…"
    static let effort = "Effort…"
    static let deleteFrom = "Delete from Here"
    static let continueOnNew = "Continue on New Card"
    static let beside = "New Prompt Beside"
    static let refused = "Can’t go in a prompt"
    static let step = "Put in Prompt"
    static let join = "Add Skill"
    static let letGo = "let go to use it"
    static func letGoToAdd(_ skill: String) -> String { "let go to add \(skill)" }
    /// The key, and what it does, are a text's "@": the help lists them once, together.
    static let fill = "Mention a Shape"
}

extension CommandSubject {
    /// The subject's shapes where every one is a prompt; none otherwise.
    @MainActor var prompts: [ShapeID] {
        !shapes.isEmpty && shapes.allSatisfy { editor.document[$0]?.kind == PromptCard.kind } ? shapes : []
    }
}

extension CanvasEditor {
    /// Where the keys are among the only selected prompt's rows.
    var promptRowFocus: (prompt: ShapeID, rows: [PromptRow], at: Int)? {
        guard selectedShapeIDs.count == 1, let id = selectedShapeIDs.first, let part = focusedPart?.id as? String,
              let metrics = PromptMetrics.shown(of: id, in: self), metrics.back == nil else { return nil }
        let rows = metrics.rows.map(\.row)
        return rows.firstIndex { $0.press == part }.map { (id, rows, $0) }
    }

    /// The words ⇧Tab from the row the keys are on goes back into: those Tab left it for, else, before the first row, a turn's or those
    /// being written. Nil where it goes to another row.
    var wordsBeforePromptRow: (prompt: ShapeID, place: ThreadPlace)? {
        guard let focus = promptRowFocus, !isReadOnly(focus.prompt) else { return nil }
        if let left = service(PromptState.self)?.walkedOutOf, left.prompt == focus.prompt, left.row == focus.rows[focus.at].press {
            return (focus.prompt, left.place)
        }
        guard focus.at == 0 else { return nil }
        if case .blank(_, let turn?) = focus.rows[0] { return (focus.prompt, .you(turn)) }
        return (focus.prompt, .box)
    }
}

extension CanvasEditor {
    /// The row for cards, with none, that the keys are on.
    var emptyPromptRow: (prompt: ShapeID, row: PromptRow)? {
        guard let focus = promptRowFocus, case .blank(let name, let turn) = focus.rows[focus.at],
              document[focus.prompt]?.typed(as: PromptCard.self)?.props.asked(at: turn)?.values(of: name).isEmpty == true else { return nil }
        return (focus.prompt, focus.rows[focus.at])
    }
}

extension PluginRegistrar {
    /// What a prompt that's on a board does, the kit on or off.
    mutating func promptKeys() {
        // Over a turn, the menu's is that turn's.
        command(.runPrompts, title: PromptCommandStyle.run, runs: .whenIdle,
                isEnabled: { subject in !subject.prompts.isEmpty && subject.turn == nil }) { subject in
            subject.editor.promptParts?.runs?.run(subject.prompts)
        }
        // ⌘↩ is the core's New Shape Inside: on a prompt, whatever it's in, it runs it.
        shortcut(KeyChord(KeyChord.return.key, .command), PromptCommandStyle.run, joining: [.runPrompts])
        // Tab goes on from a row to the next, and past the last to the next shape; ⇧Tab before the first goes back into the words.
        for (command, chord, step, title) in [(CanvasCommand.nextPromptRow, KeyChord.tab, 1, "Next Row"),
                                              (.previousPromptRow, KeyChord(KeyChord.tab.key, .shift), -1, "Previous Row")] {
            self.command(command, title: title, runs: .whenIdle, isEnabled: { subject in
                step < 0 && subject.editor.wordsBeforePromptRow != nil || subject.editor.promptRowFocus.map { $0.rows.indices.contains($0.at + step) } ?? false
            }) { subject in
                if step < 0, let words = subject.editor.wordsBeforePromptRow {
                    subject.editor.service(PromptState.self)?.open(words.place, of: words.prompt)
                } else if let focus = subject.editor.promptRowFocus, focus.rows.indices.contains(focus.at + step) {
                    subject.editor.focusPart(focus.rows[focus.at + step].press, of: focus.prompt)
                }
            }
            shortcut(chord, title, joining: [command])
        }
        // One of several runs, opened, is a level of its own: Escape goes back from it before it lets the card go.
        command(.allPromptRuns, title: PromptCommandStyle.allRuns, runs: .whenIdle, isEnabled: { subject in
            guard subject.editor.selectedShapeIDs.count == 1, let id = subject.editor.selectedShapeIDs.first else { return false }
            return subject.editor.promptBoard?.look(of: id).picked != nil
        }) { subject in
            subject.editor.selectedShapeIDs.first.map { id in subject.editor.service(PromptState.self)?.readAll(on: id) }
        }
        shortcut(.escape, PromptCommandStyle.allRuns, joining: [.allPromptRuns])
        // `@` is how a card is named anywhere else: on a row with none, it opens the row's list.
        command(.fillPromptRow, title: PromptCommandStyle.fill, shortcut: KeyChord("@"), runs: .whenIdle, isEnabled: { $0.editor.emptyPromptRow != nil }) { subject in
            guard let empty = subject.editor.emptyPromptRow else { return }
            subject.editor.promptPicks?.pick(empty.row, of: empty.prompt)
        }
        dropTarget { editor, ids, pointer in PromptDrop.target(in: editor, dragging: ids, at: pointer) }
        raisesShapes(CarriedCards(carried: { $0.service(PromptState.self)?.carried }, drop: { $0.service(PromptState.self)?.aim?.said == nil ? 0 : NoteAiming.captionRoom }))
        overlay(NoteAimOverlay { $0.service(PromptState.self)?.aim })
        contextMenuForCanvas {
            // What opens at a row of the one prompt the menu is for.
            MenuItems(in: ShapeMenuGroup.self, id: "prompt-rows") { subject in
                if subject.shapes.count == 1, let id = subject.shapes.first, let metrics = PromptMetrics.shown(of: id, in: subject.editor) {
                    for row in metrics.rows.map(\.row) {
                        if case .blank(let name, _) = row {
                            MenuItem("Fill \(name)…", in: ShapeMenuGroup.self, id: "fill-\(row.press)") { _, editor in editor.promptPicks?.pick(row, of: id) }
                        }
                    }
                    MenuItem(PromptCommandStyle.skill, in: ShapeMenuGroup.self) { _, editor in editor.promptPicks?.pick(.skill, of: id) }
                    MenuItem(PromptCommandStyle.model, in: ShapeMenuGroup.self) { _, editor in editor.promptPicks?.pick(.model, of: id) }
                    if metrics.rect(of: .effort) != nil {
                        MenuItem(PromptCommandStyle.effort, in: ShapeMenuGroup.self) { _, editor in editor.promptPicks?.pick(.effort, of: id) }
                    }
                    MenuItem(command: .newPromptBeside, in: ShapeMenuGroup.self)
                }
            }
        }
    }

    /// ⇧↩ on a prompt, another on the same skill: part of making one by hand, so the kit's.
    mutating func promptBesideKey() {
        command(.newPromptBeside, title: PromptCommandStyle.beside, runs: .whenIdle,
                isEnabled: { $0.prompts.count == 1 && $0.turn == nil }) { subject in
            guard let id = subject.prompts.first else { return }
            subject.editor.promptPicks?.addBeside(id)
        }
        // Before what ⇧↩ does for any shape, which would leave the new one with no skill.
        shortcut(KeyChord(KeyChord.return.key, .shift), PromptCommandStyle.beside, joining: [.newPromptBeside])
    }
}

// MARK: The panel

enum PromptTab {}

extension PromptTab: DetailTab {
    static var title: String { "Prompt" }
}

/// A prompt's rows, in its panel: each pressed opens what a press of it on the card does.
struct PromptPanel: View {
    let id: ShapeID
    /// Read again as its words are typed; what else its rows say, `PromptState` tells.
    let prompt: PromptCard
    let picks: PromptPicks?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows, id: \.row) { row in
                LabeledContent(picks?.label(row.row, of: id) ?? row.row.label) {
                    Button(row.value) { picks?.pick(row.row, of: id) }
                        .accessibilityLabel("\(picks?.label(row.row, of: id) ?? row.row.label): \(row.value)")
                }
            }
            HStack {
                Spacer()
                Button(picks?.runTitle(of: id) ?? PromptCommandStyle.run) { picks?.run(id) }
            }
        }
    }

    private var rows: [(row: PromptRow, value: String)] { picks?.said(of: id) ?? [] }
}
