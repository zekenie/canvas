import AppKit
import Canvas
import Connections
import ContextMenus
import Keyboard
import Mentions
import Selection

// What's done to one turn of a prompt: the one the keys are on, or that a context menu was opened over.

extension CanvasCommand {
    static let runFromTurn: CanvasCommand = "runFromTurn"
    static let editTurn: CanvasCommand = "editTurn"
    static let deleteFromTurn: CanvasCommand = "deleteFromTurn"
    static let copyTurn: CanvasCommand = "copyTurn"
    static let continueTurn: CanvasCommand = "continueFromTurn"
    static let revertAnswer: CanvasCommand = "revertAnswer"
}

extension CommandSubject {
    /// Which half of which turn of its one prompt it's about; nil for the prompt as a whole.
    @MainActor var turn: (prompt: ShapeID, place: ThreadPlace)? {
        guard prompts.count == 1, let metrics = PromptMetrics.shown(of: prompts[0], in: editor), metrics.back == nil else { return nil }
        if let point {
            guard let record = editor.document[prompts[0]], let corner = editor.shapeContext.frame(of: record)?.origin,
                  let place = metrics.place(at: CGPoint(x: point.x - corner.x, y: point.y - corner.y)), place != .box else { return nil }
            return (prompts[0], place)
        }
        guard let part = editor.focusedPart?.id as? String else { return nil }
        for placed in metrics.thread.turns {
            let turn = placed.turn.source.turn
            for place in [ThreadPlace.you(turn), .claude(turn)] where place.press == part { return (prompts[0], place) }
        }
        return nil
    }
}

extension CommandSubject {
    /// The answer of its turn that the person wrote over, and that can say what came again; nil where a row shows for each of several.
    @MainActor fileprivate var edited: AnswerPlace? {
        guard let (prompt, place) = turn, let turn = place.turn, !editor.isReadOnly(prompt), let run = PromptMetrics.shown(of: prompt, in: editor)?.thread[turn]?.turn.place else { return nil }
        let answer = AnswerPlace(prompt: prompt, turn: turn, run: run)
        return editor.canRevert(answer) ? answer : nil
    }
}

extension PromptMetrics {
    /// Whether a menu opened there is a turn's.
    static func isOverTurn(_ prompt: ShapeID, at point: CGPoint, in editor: CanvasEditor) -> Bool {
        CommandSubject(editor: editor, shapes: [prompt], point: point).turn != nil
    }
}

extension PromptPicks {
    /// Takes a turn and what came after it off a prompt; what was answered to them is kept for ⌘Z.
    func delete(from turn: PartID, of prompt: ShapeID) {
        guard !editor.isReadOnly(prompt) else { return editor.refuseChanges(to: [prompt]) }
        let onBefore = editor.promptBoard?.aimed(at: prompt).showsBefore == true
        editor.transact(PromptCommandStyle.deleteFrom) { tx in
            tx.update(prompt, as: PromptCard.self) { $0.props.delete(from: turn, onBefore: onBefore) }
        }
        if editor.shape(inFile: prompt)?.typed(as: PromptCard.self)?.props.before == nil { editor.promptBoard?.look(at: prompt) { $0.showsBefore = false } }
    }

    /// Another card under this one with the thread up to a turn, on the same skills, to be taken another way: from your half of a turn what came
    /// before it, from Claude's what came with it. The first turn's words, with nothing before them, are what's written on the new card.
    @discardableResult
    func continueOnNewCard(from place: ThreadPlace, of prompt: ShapeID) -> ShapeID? {
        guard let turn = place.turn, let record = editor.document[prompt]?.typed(as: PromptCard.self), let card = editor.promptBoard?.shownCard(of: prompt),
              let index = card.turns.firstIndex(where: { $0.id == turn }), let placement = editor.registry.placement(for: PromptCard.kind) else { return nil }
        var made = card, kept = index
        if case .claude = place { kept += 1 }
        made.turns = Array(card.turns.prefix(kept))
        (made.text, made.blanks, made.edits, made.before) = ("", [], [], nil)
        if made.turns.isEmpty { (made.text, made.blanks) = (card.turns[index].text, card.turns[index].blanks) }
        // Under it, past what's there already; a frame it's in is round both.
        let bounds = editor.shapeContext.frame(of: record)
        let ends = editor.joinedSkills(of: prompt).map(\.end)
        let spot = PromptPlacing(editor: editor, ends: ends).place(bounds.size, under: bounds)
        var new: ShapeID?
        editor.undoHistory.group(PromptCommandStyle.continueOnNew) {
            let placed = placement.mapping { record in
                guard var shape = record.typed(as: PromptCard.self) else { return record }
                made.frame = shape.frame
                shape.props = made
                return AnyShapeRecord(shape)
            }
            new = editor.place(placed, in: spot)
            guard let id = new, !ends.isEmpty else { return }
            // Those of its board: one reached through a pill is joined by the same pill.
            editor.transact { transaction in ends.forEach { _ = transaction.join(id, toEnd: $0, by: editor.registry) } }
        }
        return new
    }

    /// The words of one half of a turn, as they're read.
    func words(of place: ThreadPlace, on prompt: ShapeID) -> String? {
        guard let turn = place.turn, let placed = PromptMetrics.shown(of: prompt, in: editor)?.thread[turn]?.turn else { return nil }
        let words = if case .you = place { placed.source.text.said(placed.source.names) } else { placed.run?.text ?? placed.source.runs.map(\.text).filter { !$0.isEmpty }.joined(separator: "\n\n") }
        return words.isEmpty ? nil : words
    }
}

extension PluginRegistrar {
    mutating func turnKeys() {
        command(.runFromTurn, title: PromptStyle.runAgain, runs: .whenIdle,
                isEnabled: { subject in subject.turn.map { subject.editor.service(PromptState.self)?.isRunning($0.prompt) == false } ?? false }) { subject in
            guard let (prompt, place) = subject.turn, let turn = place.turn else { return }
            subject.editor.promptParts?.runs?.run(prompt, from: turn)
        }
        shortcut(KeyChord(KeyChord.return.key, .command), PromptStyle.runAgain, joining: [.runFromTurn])
        command(.editTurn, title: ThreadStyle.edit, runs: .whenIdle, isEnabled: { subject in
            guard let (prompt, place) = subject.turn, !subject.editor.isReadOnly(prompt) else { return false }
            return if case .you = place { true } else { subject.point != nil }
        }) { subject in
            guard let (prompt, place) = subject.turn, let turn = place.turn else { return }
            subject.editor.service(PromptState.self)?.open(.you(turn), of: prompt)
        }
        shortcut(.return, ThreadStyle.edit, joining: [.editTurn])
        command(.revertAnswer, title: ThreadStyle.revert, runs: .whenIdle, isEnabled: { $0.edited != nil }) { subject in subject.edited.map(subject.editor.revert) }
        command(.deleteFromTurn, title: PromptCommandStyle.deleteFrom, runs: .whenIdle,
                isEnabled: { subject in subject.turn.map { !subject.editor.isReadOnly($0.prompt) } ?? false }) { subject in
            guard let (prompt, place) = subject.turn, let turn = place.turn else { return }
            subject.editor.promptPicks?.delete(from: turn, of: prompt)
        }
        for key in [KeyChord.delete, .deleteForward] { shortcut(key, PromptCommandStyle.deleteFrom, joining: [.deleteFromTurn]) }
        // The keys on a turn, ⌘C copies its words and not the card.
        command(.copyTurn, title: "Copy", isEnabled: { subject in
            guard subject.editor.pasteboard != nil, subject.point == nil, let (prompt, place) = subject.turn else { return false }
            return subject.editor.promptPicks?.words(of: place, on: prompt) != nil
        }) { subject in
            guard let pasteboard = subject.editor.pasteboard, let (prompt, place) = subject.turn, let words = subject.editor.promptPicks?.words(of: place, on: prompt) else { return }
            pasteboard.clearContents()
            pasteboard.setString(words, forType: .string)
        }
        shortcut(KeyChord("c", .command), "Copy Turn", joining: [.copyTurn])
        command(.continueTurn, title: PromptCommandStyle.continueOnNew, runs: .whenIdle,
                isEnabled: { subject in subject.turn != nil && subject.editor.canInsert(ToolID(placing: PromptCard.kind)) }) { subject in
            guard let (prompt, place) = subject.turn else { return }
            subject.editor.promptPicks?.continueOnNewCard(from: place, of: prompt)
        }
        // On a turn it takes the thread along.
        shortcut(KeyChord(KeyChord.return.key, .shift), PromptCommandStyle.continueOnNew, joining: [.continueTurn])
        contextMenu(PromptCard.self, overPart: PromptMetrics.isOverTurn) {
            MenuItem(command: .runFromTurn, in: TurnMenuGroup.self)
            MenuItem(command: .editTurn, in: TurnMenuGroup.self)
            MenuItem(command: .revertAnswer, in: TurnMenuGroup.self)
            MenuItem(command: .continueTurn, in: TurnMenuGroup.self)
            MenuItem(command: .deleteFromTurn, in: TurnDeleteMenuGroup.self)
        }
        // Each half of a turn, with what it says: what ⌥Tab walks and VoiceOver reads. The pointer goes by the card.
        shapeParts(on: PromptCard.self, order: -2, named: "turns") { editor, shape in
            let metrics = PromptMetrics(shape, in: editor.shapeContext), corner = editor.shapeContext.frame(of: shape).origin
            guard metrics.back == nil else { return [] }
            func part(_ place: ThreadPlace, _ title: String, _ rect: CGRect) -> ShapePart {
                ShapePart(id: place.press, title: title, rect: rect.offsetBy(dx: corner.x, dy: corner.y), isStretch: true, press: { $0.service(PromptState.self)?.open(place, of: shape.id) })
            }
            return metrics.thread.turns.flatMap { placed -> [ShapePart] in
                let turn = placed.turn, id = turn.source.turn
                let you = part(.you(id), "\(ThreadStyle.you): \(turn.source.text.said(turn.source.names))", placed.band)
                // One run's half says its words, and how it ended where that isn't as it should, words or none.
                guard let run = turn.run else { return [you] }
                let ended: [String] = if case .ended(let outcome) = run.phase, outcome != .finished { run.standingWords(clock: 0).map(\.words) } else { run.isEdited ? [ThreadStyle.edited] : [] }
                var said = (run.text.isEmpty ? [] : [run.text]) + ended
                guard !said.isEmpty else { return [you] }
                if turn.source.old.contains(turn.source.read ?? 0) { said.append(ThreadStyle.fromBefore) }
                return [you, part(.claude(id), "\(ThreadStyle.claude): \(said.joined(separator: ", "))", placed.moved(turn.answer ?? turn.claude))]
            }
        }
    }
}
