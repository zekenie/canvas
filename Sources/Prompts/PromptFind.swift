import Canvas
import CoreGraphics
import Foundation
import Find
import Mentions
import Observation

/// Find over a skill's files and a prompt's thread. A file's words are marked on the line of the card they're on, the part they're folded
/// into opened while Find holds them; a folded turn opens, and a card turned over turns back. The words of yours a card shows are mention text,
/// which Mentions' Find reads.
@MainActor
enum PromptFind {
    /// What a turn's half is found as while it isn't words on the card: yours while it's folded or turned over, an answer by its place always.
    static func you(_ turn: PartID) -> String { "you \(turn)" }
    static func answer(_ turn: PartID, _ row: Int) -> String { "answer \(turn) \(row)" }

    static func register(into registrar: inout PluginRegistrar) {
        registrar.service { PromptFound(editor: $0) }
        registrar.findableTexts("file text", of: SkillFile.self, texts: { shape, context in
            context.service(PromptFound.self)?.noteFile(shape.id)
            if let asset = shape.props.asset { return asset.firstLines.isEmpty ? [] : [FindableText(field: "text", text: asset.firstLines)] }
            // A pull's words are the note's they came from, which has them to be found.
            let page = context.editor.shownPulls.written(shape.props.text, of: shape.id)
            return page.text.isEmpty ? [] : [FindableText(field: "text", text: page.text, borrowed: page.spans.map(\.range))]
        }, rects: { shape, _, ranges, context in
            let page = context.editor.shownPulls.written(shape.props.text, of: shape.id)
            return PageSheet.of(shape, reading: context.editor.shapeContext.layoutInput(PageReading.key, of: shape), looks: context.service(PageLooks.self))
                .rects(of: ranges.map(page.source), in: shape.props)
        })
        registrar.findableTexts("answer text", of: PromptCard.self, texts: { shape, context in
            context.service(PromptFound.self)?.texts(of: shape) ?? []
        }, rects: { shape, field, ranges, context in
            context.service(PromptFound.self)?.rects(of: ranges, in: field, of: shape.id) ?? ranges.map { _ in [] }
        })
    }

    /// The parts of a page to open for hits at these places: each section round one, and the lines before the first heading.
    static func parts(of text: String, holding offsets: [Int]) -> Set<String> {
        let page = PageSheet.read(text)
        var parts: Set<String> = []
        for offset in offsets {
            for heading in page.headings where heading.section.contains(offset) && !heading.line.contains(offset) { parts.insert(heading.anchor) }
            if page.headings.first.map({ offset < $0.line.lowerBound }) ?? false { parts.insert("") }
        }
        return parts
    }
}

/// What Find has open and turned over while it's on: all of it is put back as it was, but what the person has since changed themselves.
@MainActor
final class PromptFound {
    private unowned let editor: CanvasEditor
    /// The files and prompts Find has read, anywhere in the file: what's gone through for hits, so results cost the kit's own shapes and
    /// not every shape Find is in.
    private var files: Set<ShapeID> = [], prompts: Set<ShapeID> = []
    private var pages: Set<ShapeID> = []
    private var turned: [ShapeID: (was: ThreadLook, set: ThreadLook)] = [:]
    /// The prompts already turned for what's typed, so one the person turns back stays.
    private var seen: Set<ShapeID> = []
    private var query = ""
    private var at: (shape: ShapeID, ordinal: Int)?
    private var isApplying = false

    init(editor: CanvasEditor) {
        self.editor = editor
        editor.find?.whenResultsChange { [weak self] in self?.apply() }
        // The index reads a card as it was: what turned or was answered with no commit to its shape is read again.
        editor.promptBoard?.whenSaid { [weak editor] shape, said in
            if said == .look || said == .answers || said == .words { editor?.find?.textsDidChange(of: [shape]) }
        }
        watch()
    }

    /// Find says of its results, never of the step from one hit to the next.
    private func watch() {
        guard let find = editor.find else { return }
        withObservationTracking {
            _ = find.current
        } onChange: { [weak self] in
            MainActor.assumeIsolated {
                _ = self?.editor.scheduler.schedule(after: .zero) { [weak self] in
                    self?.apply()
                    self?.watch()
                }
            }
        }
    }

    // MARK: What's read

    /// The words of a prompt's turns that its card doesn't have as its own: each run's, and yours where they don't show. In reading order,
    /// and then those of the turns that stand before.
    private func fields(of prompt: ShapeID) -> [(name: String, turn: PartID, row: Int?, text: String)] {
        guard let runner = editor.promptRunner, let card = runner.card(prompt) else { return [] }
        let shown = PromptMetrics.shown(of: prompt, in: editor).map { $0.back == nil ? Set($0.thread.turns.map(\.turn.source.turn)) : [] } ?? []
        let before = card.before?.turns.filter { old in !card.turns.contains { $0.id == old.id } } ?? []
        return (card.turns + before).flatMap { turn in
            (shown.contains(turn.id) ? [] : [(PromptFind.you(turn.id), turn.id, nil, spoken(turn))])
                + runner.runs(of: turn.id, on: prompt).enumerated().filter { !$1.text.isEmpty }.map { (PromptFind.answer(turn.id, $0), turn.id, $0, $1.text) }
        }
    }

    /// What you said, each pill as its turn has it: by the name its card had when it was asked, else as it's called now.
    private func spoken(_ turn: PromptTurn) -> String {
        let said = editor.said(turn)
        return said.said(turn.heard.isEmpty ? said.pillNames(editor.mentions) : nil)
    }

    func noteFile(_ id: ShapeID) { files.insert(id) }

    func texts(of prompt: ShapeRecord<PromptCard>) -> [FindableText] {
        prompts.insert(prompt.id)
        // What's being written isn't on a card turned over either.
        let isTurned = editor.promptBoard?.look(of: prompt.id).isTurned == true, text = prompt.props.text
        return fields(of: prompt.id).map { FindableText(field: $0.name, text: $0.text) } + (isTurned && !text.isBlank ? [FindableText(field: "box", text: text.said(text.pillNames(editor.mentions)))] : [])
    }

    func rects(of ranges: [Range<Int>], in field: String, of prompt: ShapeID) -> [[CGRect]] {
        let none = ranges.map { _ in [CGRect]() }
        guard let found = fields(of: prompt).first(where: { $0.name == field }), let row = found.row, editor.promptRunner?.read(of: found.turn, on: prompt) == row,
              let (sheet, top, _, _) = editor.service(PromptState.self)?.answer(of: found.turn, on: prompt) else { return none }
        return sheet.rects(of: ranges, in: SkillFile(frame: .zero, text: found.text)).map { $0.map { $0.offsetBy(dx: 0, dy: top) } }
    }

    // MARK: What's opened

    private func apply() {
        guard !isApplying, let find = editor.find else { return }
        isApplying = true
        defer { isApplying = false }
        guard find.isActive, !find.results.isEmpty else { return putBack() }
        if query != find.query { (query, seen, at) = (find.query, [], nil) }
        var opened: Set<ShapeID> = [], found: Set<ShapeID> = []
        // A shape with no hits answers nothing, at once.
        for id in files {
            let ranges = find.rangesHit(of: id)
            guard !ranges.isEmpty, let file = editor.shape(inFile: id)?.typed(as: SkillFile.self), file.props.asset == nil else { continue }
            let page = editor.shownPulls.written(file.props.text, of: id), offsets = ranges["text"]?.map { page.source(of: $0).lowerBound } ?? []
            var parts = PromptFind.parts(of: file.props.text, holding: offsets)
            if file.props.fold == .line, !offsets.isEmpty { parts.insert(PageSheet.lineKey) }
            editor.promptBoard?.say(found: parts, of: id)
            if !parts.isEmpty { opened.insert(id) }
        }
        for id in prompts where !find.rangesHit(of: id).isEmpty && editor.shape(inFile: id)?.kind == PromptCard.kind { found.insert(id) }
        for page in pages.subtracting(opened) { editor.promptBoard?.say(found: [], of: page) }
        pages = opened
        for prompt in turned.keys where !found.contains(prompt) { putBack(prompt) }
        // Each card once as it's first found, so it shows what was found where it can; then the one stepped to.
        for prompt in found.subtracting(seen) { turn(to: prompt, current: nil) }
        seen.formUnion(found)
        let current = find.current.flatMap { position in
            find.results.indices.contains(position.result) ? (shape: find.results[position.result].id, ordinal: position.ordinal) : nil
        }
        if let current, at?.shape != current.shape || at?.ordinal != current.ordinal, found.contains(current.shape) { turn(to: current.shape, current: current.ordinal) }
        at = current
        editor.promptBoard?.say(foundAt: current.flatMap { editor.shape(inFile: $0.shape)?.kind == SkillFile.kind ? $0.shape : nil })
    }

    /// Has a card show what was found on it: the hit stepped to, or, with none, the first where its card shows none of them.
    private func turn(to prompt: ShapeID, current: Int?) {
        guard let find = editor.find, let board = editor.promptBoard else { return }
        let ranges = find.rangesHit(of: prompt), fields = fields(of: prompt), look = board.look(of: prompt)
        // In the order Find counts their hits: the card's own words, under Mentions' name, then each of these.
        let own = ranges.filter { name, _ in !fields.contains { $0.name == name } }.map(\.value.count).reduce(0, +)
        var target = fields.first { ranges[$0.name] != nil }
        if var left = current {
            left -= own
            target = left < 0 ? nil : fields.first { field in
                defer { left -= ranges[field.name]?.count ?? 0 }
                return left < ranges[field.name]?.count ?? 0
            }
        } else if own > 0, !look.isTurned {
            return
        }
        var new = look
        new.isTurned = false
        if let target {
            // The side it's on is shown first: which run is read goes by the side.
            if let card = editor.promptRunner?.card(prompt), let before = card.before {
                if before.turns.contains(where: { $0.id == target.turn }) { new.showsBefore = true }
                else if card.turns.dropFirst(before.parting(among: card.turns.count)).contains(where: { $0.id == target.turn }) { new.showsBefore = false }
                if new.showsBefore != look.showsBefore { board.say(new, of: prompt) }
            }
            new.unfolded.insert(target.turn)
            if let row = target.row {
                if editor.promptRunner?.read(of: target.turn, on: prompt) != row { new.picked = editor.service(PromptState.self)?.picked(for: row, of: target.turn, on: prompt) }
                let parts = PromptFind.parts(of: target.text, holding: ranges[target.name]?.map(\.lowerBound) ?? [])
                for part in parts.sorted() where !part.isEmpty && new.open[target.turn]?.contains(part) != true { new.open[target.turn, default: []].append(part) }
            }
        }
        guard new != look else { return }
        let was = turned[prompt].flatMap { $0.set == look ? $0.was : nil } ?? look
        turned[prompt] = (was, new)
        board.say(new, of: prompt)
    }

    /// As it was before Find turned it, unless the person has since turned it themselves.
    private func putBack(_ prompt: ShapeID) {
        guard let kept = turned.removeValue(forKey: prompt), let board = editor.promptBoard, board.look(of: prompt) == kept.set else { return }
        board.say(kept.was, of: prompt)
    }

    private func putBack() {
        for page in pages { editor.promptBoard?.say(found: [], of: page) }
        pages = []
        editor.promptBoard?.say(foundAt: nil)
        for prompt in Array(turned.keys) { putBack(prompt) }
        (query, seen, at) = ("", [], nil)
    }
}

extension PromptFound: EditorService {}
