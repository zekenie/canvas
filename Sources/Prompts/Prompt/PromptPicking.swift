import AppKit
import Canvas
import Connections
import Geometry
import LanguageModels
import Mentions
import Selection
import TextEditing
import Titles

// What a press on a row of a prompt opens: a list of cards for a blank, a menu for its skill, its model and its effort. Each pick is a step of
// its own, so ⌘Z takes back one.

/// The last model and effort picked in this file, which a new prompt takes. Kept on this Mac, never in the file.
enum PromptLastUsed {
    static let models = ViewValueKey<[String]>("prompts.models")
    static let effort = ViewValueKey<String>("prompts.effort")
}

@MainActor
final class PromptPicks {
    unowned let editor: CanvasEditor

    init(editor: CanvasEditor) { self.editor = editor }

    /// What the menu or list hangs from where that isn't the card: a row of a full page.
    private weak var from: NSView?
    private var popover: NSPopover?
    /// The row whose list is open, which is lit while it is.
    private(set) var open: (row: PromptRow, prompt: ShapeID)? { didSet { editor.setNeedsDisplay() } }
#if DEBUG
    /// The list last asked for from a page, for tests: an unshown window shows none.
    private(set) var offeredList: PromptPickView?
#endif

    func pick(_ row: PromptRow, of prompt: ShapeID, from view: NSView? = nil) {
        from = view
        switch row {
        case .blank(let name, let turn): pickCards(name, of: prompt, at: turn)
        case .skill: pickSkill(of: prompt)
        case .model: pickModel(of: prompt)
        case .effort: pickEffort(of: prompt)
        }
    }

    /// As the card's button says it.
    func runTitle(of prompt: ShapeID) -> String {
        state?.follow()
        if state?.buttonStops(prompt) == true { return ThreadStyle.stop }
        return state?.press(of: prompt)?.title(isBusy: state?.isBusy(prompt) == true) ?? PromptFront.run
    }

    /// A press of the panel's button, which is the card's.
    func run(_ prompt: ShapeID) {
        if state?.buttonStops(prompt) == true { editor.promptParts?.runs?.stop(prompt, at: nil) } else { editor.promptParts?.runs?.run([prompt]) }
    }

    /// The keys go to the first row under its words, a turn's or those being written: what Tab out of them reaches.
    func focusFirstRow(of prompt: ShapeID, at turn: PartID? = nil) {
        let rows = PromptMetrics.shown(of: prompt, in: editor)?.rows.map(\.row) ?? []
        let first = rows.first { row in if case .blank(_, let of) = row { of == turn } else { true } }
        guard let first, editor.focusPart(first.press, of: prompt) else { return }
        editor.service(PromptState.self)?.walkedOutOf = (prompt, first.press, turn.map { .you($0) } ?? .box)
    }

    /// Another prompt beside it, of the same skill, ready to type in. False where none can be made: the kit is off.
    @discardableResult
    func addBeside(_ prompt: ShapeID) -> Bool {
        // The skill it tries is given to the new one as it's put down (`SkillKeeper.didPlace`), from here or from Insert.
        editor.insert(ToolID(placing: PromptCard.kind), beside: [prompt])
    }

    private func props(_ prompt: ShapeID) -> PromptCard? { editor.shape(inFile: prompt)?.typed(as: PromptCard.self)?.props }

    private var state: PromptState? { editor.service(PromptState.self) }

    private func write(_ prompt: ShapeID, step: String, _ change: (inout PromptCard) -> Void) {
        guard !editor.isReadOnly(prompt) else { return editor.refuseChanges(to: [prompt]) }
        editor.transact(step) { tx in tx.update(prompt, as: PromptCard.self) { change(&$0.props) } }
    }

    /// What each row of a prompt says, for its panel.
    func said(of prompt: ShapeID) -> [(row: PromptRow, value: String)] {
        state?.follow()
        guard let metrics = PromptMetrics.shown(of: prompt, in: editor), let state, let front = state.front(of: prompt) else { return [] }
        return metrics.rows.map { row, _ in (row, PromptFront.says(row, front, metrics.settings, needed: state.needed(of: prompt)).words) }
    }

    /// A row's name, as the card has it: the skill's says it's of several.
    func label(_ row: PromptRow, of prompt: ShapeID) -> String {
        row == .skill && editor.skills(triedBy: prompt).count > 1 ? PromptFront.skillsLabel : row.label
    }

    // MARK: The last picked

    /// What a new prompt takes: the models and the effort last picked in this file.
    var lastModels: [String] { editor.viewValue(PromptLastUsed.models) ?? [] }
    var lastEffort: String { editor.viewValue(PromptLastUsed.effort) ?? "" }

    // MARK: Cards

    /// The cards put in `name`, and those that could be: `@`'s own list, picked from and taken out of without closing.
    private func pickCards(_ name: String, of prompt: ShapeID, at turn: PartID?) {
        // Read as the list opens: a letter typed in it costs the names and never the file.
        let notes = NoteChoices(editor, from: prompt)
        show(prompt, row: .blank(name, of: turn), title: "Cards for \(name)", placeholder: "Find a card", rowsShown: PromptPickStyle.cards) { [weak self] query in
            guard let self, let props = props(prompt)?.asked(at: turn), let mentions = editor.mentions else { return [] }
            // `@` is how a card is named anywhere else, so one typed here is no part of its name.
            let query = query.hasPrefix("@") ? String(query.dropFirst()) : query
            let values = props.values(of: name), held = Set(values.map(\.card))
            var items = values.compactMap { self.state?.held($0) }.filter { card in
                query.isEmpty || [card.name, mentions.resolve(card.id).appearance?.label].contains { $0?.localizedCaseInsensitiveContains(query) == true }
            }.map { card in
                // A note with its first words, as it's listed before it's picked.
                let note = notes.notes.first { $0.id == card.id }.map { notes.item($0).item }
                return PromptPickItem(card.name + (card.problem.map { " · " + $0.said } ?? ""), symbol: note?.symbol ?? card.symbol, detail: note?.detail, isOn: true) { [weak self] in
                    self?.take(card.id, outOf: name, of: prompt, at: turn)
                }
            }
            // The notes by name come first, then whatever else a card can be.
            var listed = held
            items += notes.rows(for: query).compactMap { row, item in
                guard case .note(let note, let called) = row, note != prompt, !held.contains(note), editor.rowNotes(note) != nil else { return nil }
                listed.insert(note)
                return PromptPickItem(item.title, symbol: item.symbol, detail: item.detail) { [weak self] in self?.put(note, called: called, in: prompt, at: name, of: turn) }
            }
            let candidates = mentions.candidates(matching: query, in: AnyMentionable.self, for: prompt, admitting: { [weak self] card in
                guard let self, card != prompt, !listed.contains(card) else { return false }
                if case .failure(.notText) = editor.cardWords(of: card) { return false }
                return true
            }).matches
            items += candidates.map { candidate in
                PromptPickItem(candidate.appearance.label, symbol: candidate.appearance.systemImage, detail: candidate.appearance.detail) { [weak self] in
                    self?.put(candidate.id, called: candidate.appearance.label, in: prompt, at: name, of: turn)
                }
            }
            return items
        }
    }

    private func put(_ card: ShapeID, called label: String, in prompt: ShapeID, at name: String, of turn: PartID?) {
        guard !editor.isReadOnly(prompt) else { return editor.refuseChanges(to: [prompt]) }
        editor.transact("Fill \(name)") { tx in _ = tx.put(card, called: label, in: prompt, at: name, of: turn) }
    }

    private func take(_ card: ShapeID, outOf name: String, of prompt: ShapeID, at turn: PartID?) {
        write(prompt, step: "Remove Card") { props in
            props.ask(at: turn) { asked in
                guard let index = asked.blanks.firstIndex(where: { $0.name == name }) else { return }
                // The row stays, emptied, so no note fills it again by its name.
                asked.blanks[index].values.removeAll { $0.card == card }
            }
        }
    }

    // MARK: Menus

    /// Every skill of the file, this board's first and each other's under its name, those joined ticked, and `Claude picks`. A pick joins or
    /// parts one and leaves the list open.
    private func pickSkill(of prompt: ShapeID) {
        show(prompt, row: .skill, title: PromptStyle.skillList, placeholder: PromptStyle.skillList, rowsShown: PromptPickStyle.skills) { [weak self] query in
            self?.skillItems(for: prompt, matching: query) ?? []
        }
    }

    private func skillItems(for prompt: ShapeID, matching query: String) -> [PromptPickItem] {
        guard let props = props(prompt) else { return [] }
        let joined = editor.skills(triedBy: prompt)
        var items: [PromptPickItem] = []
        for board in boardsForSkills {
            let skills = skills(on: board).map { (id: $0, name: editor.skillName($0)) }
                .filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }
            guard !skills.isEmpty else { continue }
            items.append(PromptPickItem(.header(board == editor.board ? PromptStyle.thisBoard : boardName(board))))
            for skill in skills {
                let isOn = joined.contains(skill.id), tokens = PromptFront.count(ModelTokens.estimate(editor.listing(of: skill.id)))
                let row = CaretListItem(skill.name, font: PromptStyle.mono, detail: tokens, spoken: "\(skill.name), \(tokens) tokens" + (isOn ? ", chosen" : ""),
                                        isTicked: isOn)
                items.append(PromptPickItem(.item(row)) { [weak self] in isOn ? self?.part(prompt, from: skill.id) : self?.join(prompt, to: skill.id) })
            }
        }
        if items.isEmpty { items.append(PromptPickItem(.empty(PromptStyle.noSkills))) }
        let picks = props.claudePicks(among: joined.count)
        let row = CaretListItem(PromptStyle.claudePicks, separated: true, spoken: "\(PromptStyle.claudePicks), \(picks ? "on" : "off")", isSwitchOn: picks)
        items.append(PromptPickItem(.item(row)) { [weak self] in
            self?.write(prompt, step: PromptStyle.claudePicks) { $0.picks = !picks }
        })
        return items
    }

    /// The names of the file's skills that begin with some letters, this board's first, each once: what's offered after `/`.
    func skillNames(matching typed: String) -> [String] {
        var seen: Set<String> = []
        return skillsInFile.map { editor.skillName($0) }.filter { $0.lowercased().hasPrefix(typed.lowercased()) && seen.insert($0).inserted }
    }

    /// Joins the skill of a name, where none of that name is joined.
    func join(_ prompt: ShapeID, named name: String) {
        guard !editor.skills(triedBy: prompt).contains(where: { editor.skillName($0) == name }),
              let skill = skillsInFile.first(where: { editor.skillName($0) == name }) else { return }
        join(prompt, to: skill)
    }

    /// Every skill of the file: this board's as they stand, then each other board's, by its name.
    private var skillsInFile: [ShapeID] { boardsForSkills.flatMap { skills(on: $0) } }

    private var boardsForSkills: [BoardID] {
        [editor.board] + editor.file.everyBoard.filter { $0 != editor.board }.sorted { boardName($0).localizedStandardCompare(boardName($1)) == .orderedAscending }
    }

    private func skills(on board: BoardID) -> [ShapeID] {
        editor.file[board].shapes.filter { $0.kind == Skill.kind }
            .sorted { ($0.box?.minY ?? 0, $0.box?.minX ?? 0) < ($1.box?.minY ?? 0, $1.box?.minX ?? 0) }.map(\.id)
    }

    /// Joins a skill of whichever board: one of another board by a pill for it beside the card.
    func join(_ prompt: ShapeID, to skill: ShapeID) {
        guard !editor.isReadOnly(prompt) else { return editor.refuseChanges(to: [prompt]) }
        let registry = editor.registry
        _ = try? editor.transact(PromptCommandStyle.join) { transaction in
            if transaction.join(prompt, to: skill, by: registry) { return }
            // Of another board: a connector joins what's on the board, so the arrow is made from a skill put down and taken up again in the step,
            // and pointed at this one, which a pill then stands for.
            let beside = ShapeRecord(Skill(frame: .zero))
            guard transaction.document[skill] == nil else { throw Transaction.Refused() }
            transaction.insert(beside)
            let made = registry.connection(ConnectionRequest(from: beside.id, to: prompt, channel: SkillTry.id), in: transaction.shapes)
            let arrow = made?.remappingReferences({ $0 == beside.id ? skill : $0 }, in: transaction.shapes)
            transaction.delete([beside.id])
            var avoiding: [CGRect] = []
            guard let arrow, let reaching = editor.reachingFarEnds(of: arrow, beside: prompt, avoiding: &avoiding, in: &transaction) else { throw Transaction.Refused() }
            transaction.insert(reaching)
        }
    }

    private func boardName(_ board: BoardID) -> String { editor.mentions?.boardName(of: board) ?? "" }

    private func part(_ prompt: ShapeID, from skill: ShapeID) {
        guard !editor.isReadOnly(prompt) else { return editor.refuseChanges(to: [prompt]) }
        let arrows = Set(editor.joinedSkills(of: prompt).first { $0.skill == skill }?.arrows ?? [])
        if !arrows.isEmpty { editor.transact("Remove Skill") { $0.delete(arrows) } }
    }

    private func pickModel(of prompt: ShapeID) {
        guard let props = props(prompt), let state else { return }
        state.list()
        let settings = PromptSettings(props, catalog: state.catalog)
        let menu = NSMenu()
        var current: NSMenuItem?
        // As the list has them, which may add a date the prompt leaves off.
        let chosen = settings.models.compactMap { state.catalog[$0]?.id }
        for model in state.catalog.models where !model.isDeprecated || chosen.contains(model.id) {
            let item = NSMenuItem(title: model.id) { [weak self] in self?.choose(models: [model.id], of: prompt) }
            if chosen.contains(model.id) { item.state = settings.models.count == 1 ? .on : .mixed }
            if item.state == .on { current = item }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Run on Several…") { [weak self] in self?.pickSeveral(of: prompt) })
        pop(menu, under: .model, of: prompt, highlighting: current)
    }

    private func pickSeveral(of prompt: ShapeID) {
        show(prompt, row: .model, title: "Models", placeholder: "Find a model", rowsShown: PromptPickStyle.cards) { [weak self] query in
            guard let self, let props = props(prompt), let state else { return [] }
            let chosen = PromptSettings(props, catalog: state.catalog).models.map { state.catalog[$0]?.id ?? $0 }
            // One that's gone stays listed until it's taken out.
            let all = chosen.filter { state.catalog[$0] == nil } + state.catalog.models.map(\.id)
            return all.filter { query.isEmpty || $0.localizedCaseInsensitiveContains(query) }.map { id in
                PromptPickItem(id, isOn: chosen.contains(id)) { [weak self] in
                    var next = chosen.contains(id) ? chosen.filter { $0 != id } : chosen + [id]
                    if next.isEmpty { next = chosen }
                    self?.choose(models: next, of: prompt)
                }
            }
        }
    }

    private func choose(models: [String], of prompt: ShapeID) {
        write(prompt, step: "Change Model") { $0.models = models }
        editor.setViewValue(PromptLastUsed.models, models)
    }

    private func pickEffort(of prompt: ShapeID) {
        guard let props = props(prompt), let state else { return }
        let settings = PromptSettings(props, catalog: state.catalog)
        let menu = NSMenu()
        var current: NSMenuItem?
        for effort in settings.efforts {
            let item = NSMenuItem(title: effort) { [weak self] in
                self?.write(prompt, step: "Change Effort") { $0.effort = effort }
                self?.editor.setViewValue(PromptLastUsed.effort, effort)
            }
            if effort == settings.effort {
                item.state = .on
                current = item
            }
            menu.addItem(item)
        }
        pop(menu, under: .effort, of: prompt, highlighting: current)
    }

    private func pop(_ menu: NSMenu, under row: PromptRow, of prompt: ShapeID, highlighting item: NSMenuItem? = nil) {
        guard !editor.isReadOnly(prompt) else { return editor.refuseChanges(to: [prompt]) }
        guard !menu.items.isEmpty else { return }
        if let from {
            if from.window?.isVisible == true { menu.popUp(positioning: item, at: CGPoint(x: 0, y: from.isFlipped ? from.bounds.maxY : 0), in: from) }
        } else if let rect = rect(ofValue: row, of: prompt) {
            editor.popUpMenu(menu, below: rect, highlighting: item)
        }
    }

    /// Where a row is on the board, and whether it's one of several on the settings' line.
    private func place(of row: PromptRow, of prompt: ShapeID) -> (rect: CGRect, card: CGRect, isShared: Bool)? {
        guard let record = editor.document[prompt]?.typed(as: PromptCard.self) else { return nil }
        let context = editor.shapeContext, frame = context.frame(of: record), metrics = PromptMetrics(record, in: context)
        let rect = metrics.rect(of: row) ?? CGRect(origin: .zero, size: frame.size)
        return (rect.offsetBy(dx: frame.minX, dy: frame.minY), frame, metrics.settingsLine?.minY == rect.minY)
    }

    /// A row's value's half, or a setting by itself: what a menu hangs from.
    private func rect(ofValue row: PromptRow, of prompt: ShapeID) -> CGRect? {
        guard let (rect, card, isShared) = place(of: row, of: prompt) else { return nil }
        return isShared ? rect : CGRect(x: card.midX, y: rect.minY, width: card.width / 2, height: rect.height)
    }

    // MARK: The list's card

    private func show(_ prompt: ShapeID, row: PromptRow, title: String, placeholder: String, rowsShown: Int,
                      items: @escaping @MainActor (String) -> [PromptPickItem]) {
        guard !editor.isReadOnly(prompt) else { return editor.refuseChanges(to: [prompt]) }
        let view = PromptPickView(placeholder: placeholder, label: title, rowsShown: rowsShown, items: items)
        if let from { return show(view, from: from) }
        guard let (rect, card, _) = place(of: row, of: prompt) else { return }
        // Under the whole of its row, and as wide as the card.
        let anchor = CGRect(x: card.minX, y: rect.minY, width: card.width, height: rect.height)
        view.onClose = { [weak editor] in editor?.closeCard() }
        view.onResize = { [weak editor] in editor?.cardDidResize() }
        let shown = editor.showCard(CanvasCard(id: "prompts.pick", about: prompt, anchor: anchor, view: view, firstResponder: view.field, accessibilityLabel: title,
                                               size: { [weak view, weak editor] room in view?.wanted(under: card.width * (editor?.camera.zoom ?? 1), in: room) ?? .zero },
                                               didClose: { [weak self, weak view] _ in
                                                   self?.open = nil
                                                   view?.pane.closeList()
                                               }))
        if shown { open = (row, prompt) }
    }

    /// The same list on a page, which has no card of the canvas's over it.
    private func show(_ view: PromptPickView, from: NSView) {
        popover?.close()
#if DEBUG
        offeredList = view
#endif
        let popover = NSPopover(), content = NSViewController()
        let wanted = { [weak view, weak from] in
            view?.wanted(under: min(from?.bounds.width ?? 0, PromptPickStyle.most), in: CGSize(width: CGFloat.infinity, height: .infinity)) ?? .zero
        }
        view.frame.size = wanted()
        content.view = view
        popover.contentViewController = content
        popover.contentSize = view.frame.size
        popover.behavior = .transient
        view.onClose = { [weak popover] in popover?.close() }
        view.onResize = { [weak popover] in popover?.contentSize = wanted() }
        popover.show(relativeTo: from.bounds, of: from, preferredEdge: .maxY)
        view.window?.makeFirstResponder(view.field)
        self.popover = popover
    }
}

extension PromptPicks: EditorService {}

extension CanvasEditor {
    var promptPicks: PromptPicks? { service(PromptPicks.self) }
#if DEBUG
    /// The field of the list a full page last asked for, for tests.
    public var promptPageList: NSTextView? { promptPicks?.offeredList?.field }
#endif
}
