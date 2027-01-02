import AppKit
import Canvas
import FullPage
import LanguageModels
import Mentions
import Selection

// A prompt's turns as its card has them: what you said on a band, and under it what Claude loaded, read and answered. Each is laid out by itself
// and kept while nothing of it changes, so words that come lay the last one out and no other.

/// What a place on a prompt's card is: the words being written, one turn's words or its answer.
enum ThreadPlace: Hashable {
    case box
    case you(PartID)
    case claude(PartID)

    /// What the keys call a turn's two halves, and the line one is folded to.
    var press: String {
        switch self {
        case .box: "box"
        case .you(let turn): "you:\(turn)"
        case .claude(let turn): "claude:\(turn)"
        }
    }

    /// The row of one of a turn's runs, and the line that goes back to them all.
    static func run(_ index: Int, of turn: PartID) -> String { "run:\(turn):\(index)" }
    static let allRuns = "all"

    var turn: PartID? {
        switch self {
        case .box: nil
        case .you(let turn), .claude(let turn): turn
        }
    }
}

/// One turn laid out, from its own corner.
@MainActor
struct LaidTurn {
    /// The lines made of it so far, kept with it.
    @MainActor
    private final class FoldedLines {
        var made: [Int: CardPiece] = [:]
    }

    struct Spelled: Equatable {
        let words: String
        static func == (a: Spelled, b: Spelled) -> Bool { PageSheet.isSameBytes(a.words, b.words) }
    }

    struct Source: Equatable {
        let turn: PartID
        /// As it's drawn: a filled blank is its card's pill, but while it's asked anew, where it's as it was typed.
        let text: MentionText
        let names: [String]?
        let isFirst: Bool
        /// The names of its rows, which show while it's asked anew.
        let rows: [String]
        let isTyped: Bool
        /// The skills' names one of which may be put before the words, where a `/` is.
        let skills: [String]
        let runs: [PromptRun]
        /// The run read of several; nil for a row for each.
        let read: Int?
        /// The places of the runs that are from before a change, and the files that changed after it.
        let old: Set<Int>
        let changes: [PromptChange]
        /// Whether Before shows, where the talk parts at this turn; nil where it doesn't.
        let side: Bool?
        /// How many turns the thread at each place has, for one that's gone on by itself after this turn.
        let longer: [Int: Int]
        let isLast: Bool
        let open: [String]
        /// The part of its answer that's typed in.
        let typed: PageEditing?
        /// What its runs say, letter for letter: one word spelled two ways lays out as two.
        let spelled: [Spelled]
        /// The seconds each run that counts them has counted.
        let clock: [Int]
        let width: CGFloat
    }

    let source: Source
    let height: CGFloat
    private let folded = FoldedLines()
    /// Behind your words, across the card.
    let band: CGRect
    let words: CGRect
    let text: MentionText
    /// Where each `{{name}}` of them is.
    let blanks: [CGRect]
    let style: MentionTextStyle
    let rows: [(name: String, rect: CGRect)]
    /// The answer's words, and how far down they start.
    private(set) var sheet: PageSheet?
    private(set) var top: CGFloat = 0
    /// What's drawn under the band, and pressed.
    private(set) var pieces: [(CGPoint, CardPiece)] = []
    /// What Claude's half says, a line each.
    private(set) var said: [String] = []

    /// How many lines it is of the thread's.
    var lines: Int { Int((height / PromptStyle.lineHeight).rounded()) }
    /// Everything under your words: what Claude did with them.
    var claude: CGRect { CGRect(x: 0, y: band.maxY, width: source.width, height: height - band.maxY) }
    /// The words of the answer alone; nil with none.
    var answer: CGRect? { sheet.map { CGRect(x: 0, y: top, width: source.width, height: $0.height) } }
    /// The one run it says, and its place among its turn's; nil where it has a row for each.
    var run: PromptRun? { place.map { source.runs[$0] } }
    var place: Int? { source.runs.count == 1 ? 0 : source.read }

    /// `state` says which of an answer's words are in a text view just now, and are left to it.
    init(_ source: Source, of prompt: ShapeID, in state: PromptState?, named names: (PromptRun) -> String) {
        self.source = source
        let inner = max(0, source.width - PromptStyle.padding * 2), top = source.isFirst ? ThreadStyle.firstTop : ThreadStyle.bandTop
        let laid = PromptWords(PromptWords.Source(text: source.text, width: inner, names: source.names, isTyped: source.isTyped, skills: source.skills))
        words = CGRect(x: PromptStyle.padding, y: top, width: inner, height: laid.height)
        text = laid.shown
        style = laid.style
        blanks = laid.blanks.map { $0.offsetBy(dx: PromptStyle.padding, dy: top) }
        var y = words.maxY + (source.rows.isEmpty ? 0 : ThreadStyle.bandRowSpace)
        rows = source.rows.map { name in
            defer { y += PromptStyle.rowHeight }
            return (name, CGRect(x: 0, y: y, width: source.width, height: PromptStyle.rowHeight))
        }
        band = CGRect(x: 0, y: 0, width: source.width, height: y + (source.rows.isEmpty ? ThreadStyle.bandBottom : ThreadStyle.bandRowSpace))
        var under = Under(prompt: prompt, source: source, state: state, y: band.maxY + ThreadStyle.bandGap)
        if let showsBefore = source.side { under.sides(showsBefore) }
        if let index = source.runs.count == 1 ? 0 : source.read { under.one(index, named: names) } else { under.all(named: names) }
        for (place, change) in source.changes.enumerated() { under.changed(change, place) }
        if !source.changes.isEmpty { under.y += ThreadStyle.changedBottom }
        (pieces, sheet, self.top, said) = (under.pieces, under.sheet, under.top, under.said)
        height = under.y
    }

    /// Puts what's under the band together. A press asks the editor for who does it: what's laid out is kept past the board.
    @MainActor
    private struct Under {
        let prompt: ShapeID
        let source: Source
        weak var state: PromptState?
        var y: CGFloat
        var pieces: [(CGPoint, CardPiece)] = []
        var sheet: PageSheet?
        var top: CGFloat = 0
        var said: [String] = []

        private var inner: CGFloat { max(0, source.width - PromptStyle.padding * 2) }

        init(prompt: ShapeID, source: Source, state: PromptState?, y: CGFloat) {
            self.prompt = prompt
            self.state = state
            self.source = source
            self.y = y
        }

        private mutating func add(_ piece: CardPiece, x: CGFloat = 0) {
            pieces.append((CGPoint(x: x, y: y), piece))
            y += piece.size.height
        }

        // MARK: Where it parts

        /// Before | Now, over what one of them says.
        mutating func sides(_ showsBefore: Bool) {
            y += ThreadStyle.sidesTop
            add(ThreadSides.piece(showsBefore, of: prompt).inset(NSEdgeInsets(top: 0, left: PromptStyle.padding, bottom: ThreadStyle.sidesBottom, right: 0)))
            said.append(showsBefore ? ThreadStyle.before : ThreadStyle.now)
        }

        /// "changed SKILL.md +1": pressed, it goes to the page, its new lines marked.
        mutating func changed(_ change: PromptChange, _ place: Int) {
            let counts = change.counts.map { CardPiece.words($0.words, font: PromptStyle.mono, color: ($0.isAdded ? PromptStyle.Tone.green : .red).ink) }
            let spoken = (["\(ThreadStyle.changed) \(change.path)"] + change.counts.map(\.spoken)).joined(separator: ", ")
            said.append(spoken)
            let label = CardPiece.words(ThreadStyle.changed, font: PromptStyle.mono, color: PromptStyle.Tone.amber.ink)
            let name = CardPiece.words(change.path, font: PromptStyle.mono, width: max(0, inner - label.size.width - PromptStyle.pieceGap * 4))
            let file = change.file, lines = change.lines
            add(CardPiece.row([label, name], end: counts, width: source.width).pressed(CardPress("changed:\(source.turn):\(place)", spoken, lights: file) { editor in
                // Only where it isn't to be seen: what's in sight is lit where it is.
                editor.revealIfOffscreen([file], zoomingIn: true)
                editor.promptBoard?.say(newLines: lines, of: file)
            }))
        }

        // MARK: One

        mutating func one(_ index: Int, named names: (PromptRun) -> String) {
            let run = source.runs[index], prompt = prompt, turn = source.turn
            for (place, read) in run.read.enumerated() { row(read, place) }
            if !run.text.isEmpty || source.typed != nil {
                let sheet = PageSheet(words: run.text, width: source.width, open: source.open, editing: source.typed)
                top = y + (run.read.isEmpty ? 0 : ThreadStyle.answerTop) - PageStyle.top + (run.read.isEmpty ? ThreadStyle.answerTop : 0)
                self.sheet = sheet
                said.append(run.text)
                let words = CardPiece.markdown(sheet, leaving: { [weak state] in state?.answerEditor?.isOver($0, of: turn, on: prompt) == true },
                                               more: { _ = $0.openPage(prompt, at: AnyHashable(RunPart.answer(turn, index))) }) { anchor, editor in
                    editor.promptBoard?.look(at: prompt) { look in
                        var open = look.open[turn] ?? []
                        if let at = open.firstIndex(of: anchor) { open.remove(at: at) } else { open.append(anchor) }
                        look.open[turn] = open
                    }
                }
                pieces.append((CGPoint(x: 0, y: top), words))
                if run.phase == .writing, let end = Self.end(of: sheet) {
                    let caret = CardPiece(size: ThreadStyle.caret) { rect in
                        PromptStyle.quiet.setFill()
                        rect.fill()
                    }
                    pieces.append((CGPoint(x: end.x + ThreadStyle.caretGap, y: top + end.y - caret.size.height / 2), caret))
                }
                y = top + sheet.height - PageStyle.bottom + ThreadStyle.answerBottom
            } else {
                y += run.read.isEmpty ? ThreadStyle.aloneSpace : ThreadStyle.answerTop
            }
            status(run, index)
        }

        /// Where the last word of an answer ends, and the middle of its line; nil where that isn't shown.
        private static func end(of sheet: PageSheet) -> CGPoint? {
            guard sheet.more == nil, let line = sheet.lines.last else { return nil }
            let length = line.line.shown(line.line.text.utf16.count), last = length > 0 ? line.laid.rects(length - 1..<length).last : nil
            return CGPoint(x: line.origin.x + (last?.maxX ?? 0), y: line.origin.y + (last?.midY ?? line.height / 2))
        }

        /// "read examples.md", and how many tokens went or why none did; "loaded" or "offered" for a skill. The file's card lights while the row
        /// is pointed at.
        private mutating func row(_ read: FileRead, _ place: Int) {
            let said_ = read.row, label = said_.label, name = said_.name, count = said_.count
            said.append("\(label) \(name) \(count)")
            let row = CardPiece.part(label, name, count, tone: said_.tone, isDim: said_.isDim, width: source.width, height: ThreadStyle.rowHeight), file = read.file
            add(row.pressed(CardPress("\(label):\(source.turn):\(place)", "\(label) \(name), \(count)", lights: file) { editor in
                if let file { editor.goTo([file]) }
            }))
        }

        // MARK: How it stands

        private mutating func status(_ run: PromptRun, _ index: Int) {
            let prompt = prompt, isOnly = source.runs.count == 1
            let words = run.standingWords(clock: source.clock[index])
            switch run.phase {
            // The keys are for the whole prompt, so the button of one of its runs names none.
            case .inLine, .thinking, .writing, .busy:
                line(words, end: CardPiece.button(ThreadStyle.stop, shortcut: isOnly ? ThreadStyle.stopKey : nil)
                    .pressed(CardPress("stop", ThreadStyle.stop) { $0.promptParts?.runs?.stop(prompt, at: isOnly ? nil : index) }.once()))
            case .ended(.finished) where source.old.contains(index): line([PromptRun.Word(ThreadStyle.fromBefore, .amber)] + (run.isEdited ? [.edited] : []))
            case .ended(.declined): line(words, end: source.isLast ? edit : nil)
            case .ended(.failed): line(words, end: source.isLast ? remedy(for: run.reason) : nil)
            case .ended(.finished), .ended(.stopped), .ended(.cutOff): line(words)
            }
        }

        private var edit: CardPiece {
            let prompt = prompt, turn = source.turn
            return link(ThreadStyle.edit) { $0.service(PromptState.self)?.open(.you(turn), of: prompt) }
        }

        private func link(_ title: String, _ press: @escaping @MainActor (CanvasEditor) -> Void) -> CardPiece {
            CardPiece.words(title, font: ThreadStyle.small, color: PromptStyle.quiet, underlined: true).pressed(CardPress("\(title):\(source.turn)", title, press: press))
        }

        /// What puts right what stopped a run, where that isn't trying again.
        private func remedy(for reason: String) -> CardPiece? {
            if PromptRun.isPutRightInSettings(reason) { return link(ThreadStyle.settings) { _ in _ = ModelSettingsView.showSettings() } }
            return [LanguageModelError.tooLong.message, LanguageModelError.modelUnavailable("").message].contains(reason) ? edit : nil
        }

        /// How it stands at the near side, and the one thing to do about it at the far; words too long for that on as many lines as they take.
        private mutating func line(_ words: [PromptRun.Word], end: CardPiece? = nil) {
            said.append(words.map(\.words).joined(separator: " "))
            let room = inner - (end.map { $0.size.width + PromptStyle.pieceGap } ?? 0)
            var x = PromptStyle.padding, height = ThreadStyle.statusHeight
            for (words, tone, isCount) in words.map({ ($0.words, $0.tone, $0.isCount) }) {
                var piece = CardPiece.words(words, font: isCount ? PromptStyle.mono : ThreadStyle.small, color: tone.ink)
                if piece.size.width > room {
                    piece = CardPiece.words(words, font: ThreadStyle.small, color: tone.ink, width: room, wraps: true)
                    height = max(height, piece.size.height + ThreadStyle.statusGap * 2)
                    pieces.append((CGPoint(x: x, y: y + ThreadStyle.statusGap), piece))
                } else {
                    pieces.append((CGPoint(x: x, y: y + (ThreadStyle.statusMiddle - piece.size.height / 2).rounded()), piece))
                }
                x += piece.size.width + PromptStyle.pieceGap
            }
            if let end { pieces.append((CGPoint(x: source.width - PromptStyle.padding - end.size.width, y: y + (ThreadStyle.statusMiddle - end.size.height / 2).rounded()), end)) }
            y += height + ThreadStyle.statusGap
        }

        // MARK: Several

        /// A row for each, then how many are done, with room under the rows and under that as under any part of a turn.
        mutating func all(named names: (PromptRun) -> String) {
            let prompt = prompt, turn = source.turn
            for (index, run) in source.runs.enumerated() {
                let turns = source.longer[index].map { "\($0) turns" }
                let name = names(run), (status, spoken, tone) = turns.map { ($0, $0, PromptStyle.Tone.quiet) } ?? Self.standing(run)
                let end = CardPiece.words(status, font: PromptStyle.mono, color: tone.ink, width: inner * 0.4)
                said.append("\(name) \(status)")
                let chevron = CardPiece.symbol("chevron.right", size: ThreadStyle.chevronSize)
                add(CardPiece.row([.words(name, width: max(0, inner - end.size.width - PromptStyle.pieceGap * 2 - chevron.size.width))], end: [end, chevron], width: source.width)
                    .pressed(CardPress(ThreadPlace.run(index, of: turn), "\(name), \(spoken)") { $0.service(PromptState.self)?.read(index, of: turn, on: prompt) }))
            }
            y += ThreadStyle.statusGap
            let done = source.runs.filter(\.isWhole).count
            let stop = CardPiece.button(ThreadStyle.stopAll, shortcut: ThreadStyle.stopKey).pressed(CardPress("stop", ThreadStyle.stopAll) { $0.promptParts?.runs?.stop(prompt, at: nil) }.once())
            let isOver = source.runs.allSatisfy(\.isOver)
            // All of them finished says nothing the rows don't.
            if isOver, !source.old.isEmpty { line([PromptRun.Word(ThreadStyle.fromBefore, .amber)]) }
            else if done < source.runs.count { line([PromptRun.Word("\(done) of \(source.runs.count) done")], end: isOver ? nil : stop) }
        }

        /// A row's word at its far side, what VoiceOver says of it, and its ink.
        private static func standing(_ run: PromptRun) -> (String, String, PromptStyle.Tone) {
            let (word, spoken, tone): (String, String, PromptStyle.Tone) = switch run.phase {
            case .inLine: ("waiting", "waiting", .quiet)
            case .thinking: ("thinking…", "thinking", .quiet)
            case .writing: (ThreadStyle.writing, "writing", .quiet)
            case .busy: ("busy", "busy", .amber)
            case .ended(.finished): (PromptRun.seconds(run.seconds), "finished", .green)
            case .ended(.stopped): (ThreadStyle.stopped, ThreadStyle.stopped, .amber)
            case .ended(.cutOff): ("cut off", "cut off", .amber)
            case .ended(.declined): ("declined", "declined", .red)
            case .ended(.failed): (run.reason.lowercased(), run.reason, .red)
            }
            guard run.isEdited else { return (word, spoken, tone) }
            return run.isAllTheirs ? (ThreadStyle.edited, ThreadStyle.edited, .quiet) : ("\(word) · \(ThreadStyle.edited)", "\(spoken), \(ThreadStyle.edited)", tone)
        }
    }

    /// Its line when it's folded, made once for each way it's shown.
    fileprivate func folded(isTop: Bool, isOpen: Bool, of prompt: ShapeID) -> CardPiece {
        let place = (isTop ? 2 : 0) + (isOpen ? 1 : 0)
        if let made = folded.made[place] { return made }
        let made = foldedLine(isTop: isTop, isOpen: isOpen, of: prompt)
        folded.made[place] = made
        return made
    }

    /// How it starts, and how it stands.
    private func foldedLine(isTop: Bool, isOpen: Bool, of prompt: ShapeID) -> CardPiece {
        let turn = source.turn, first = source.text.said(source.names).split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let (stands, tone): (String, PromptStyle.Tone) = switch run?.phase {
        case _ where run?.isAllTheirs == true: ("", .quiet)
        case .ended(.finished): (PromptRun.seconds(run?.seconds ?? 0), .quiet)
        case .ended(.stopped): (ThreadStyle.stopped, .amber)
        case .ended(.cutOff): ("cut off", .amber)
        case .ended(.declined): ("declined", .red)
        case .ended(.failed): ("failed", .red)
        case nil: ("\(source.runs.count) runs", .quiet)
        default: ("", .quiet)
        }
        let trail = ([stands] + (run?.isEdited == true ? [ThreadStyle.edited] : [])).filter { !$0.isEmpty }.joined(separator: " · ")
        return Self.fold(first, trail, tone, width: source.width, isTop: isTop, isOpen: isOpen)
            .pressed(CardPress("fold:\(turn)", "\(isOpen ? "Close" : "Open") “\(first)”") { $0.promptBoard?.look(at: prompt) { look in
                if look.unfolded.remove(turn) == nil { look.unfolded.insert(turn) }
            } })
    }

    private static let openChevron = CardPiece.symbol("chevron.down", size: ThreadStyle.chevronSize)
    private static let shutChevron = CardPiece.symbol("chevron.right", size: ThreadStyle.chevronSize)

    /// One line on a band of its own, for what's folded into it.
    static func fold(_ words: String, _ trail: String = "", _ tone: PromptStyle.Tone = .quiet, width: CGFloat, isTop: Bool, isOpen: Bool) -> CardPiece {
        let height = isTop ? ThreadStyle.firstFoldHeight : ThreadStyle.foldHeight, corner = isTop ? ThreadStyle.foldCorner : 0
        let end = CardPiece.words(trail, font: tone == .quiet ? PromptStyle.mono : ThreadStyle.small, color: tone.ink)
        let said = CardPiece.words(words, width: max(0, width - PromptStyle.padding * 2 - ThreadStyle.foldIndent - 12 - end.size.width - corner))
        let chevron = isOpen ? openChevron : shutChevron
        return CardPiece(size: CGSize(width: width, height: height)) { rect in
            let middle = rect.maxY - ThreadStyle.foldHeight / 2
            @MainActor func draw(_ piece: CardPiece, x: CGFloat) { piece.draw(at: CGPoint(x: rect.minX + x, y: (middle - piece.size.height / 2).rounded())) }
            draw(chevron, x: PromptStyle.padding + 3 - chevron.size.width / 2)
            draw(said, x: PromptStyle.padding + ThreadStyle.foldIndent)
            draw(end, x: width - PromptStyle.padding - corner - end.size.width)
        }
    }
}

/// A prompt's turns where they are on its card, from its corner.
@MainActor
struct PromptThread {
    struct Placed {
        let turn: LaidTurn
        let y: CGFloat
        /// Its words are about to be asked, or what's under them is what they'll replace.
        let isAskedAnew: Bool
        /// It comes after a turn that is.
        let isAfter: Bool

        func moved(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: 0, dy: y) }
        var band: CGRect { moved(turn.band) }
    }

    let turns: [Placed]
    /// "‹ name" over an opened thread, which goes back to them all.
    let header: (rect: CGRect, piece: CardPiece)?
    /// The lines of what's folded, and which turn each is; nil for the one that stands for the oldest.
    let folds: [(turn: PartID?, rect: CGRect, piece: CardPiece)]
    /// How many of the oldest are.
    let folded: Int
    /// The mentions its words have, of those the card's names are for.
    let mentions: Int
    let height: CGFloat

    /// `anew` are the turns that show as they'd be asked (`PromptState.anew`); `names` what the card's mentions are called, in the order of `everyPill`.
    init(of shape: ShapeRecord<PromptCard>, names: [String]?, reading: PromptReading, anew: [PartID], kept: KeptAnswers, in state: PromptState?, mentions: MentionState?) {
        let card = shape.props.sided(reading.look.showsBefore), width = shape.frame.width, look = reading.look, prompt = shape.id
        var at = 0
        func take(_ text: MentionText) -> [String]? {
            defer { at += text.pills }
            return names.map { Array($0[min(at, $0.count)..<min(at + text.pills, $0.count)]) }
        }
        // Named in the record's order, whichever side shows. A turn that was asked says what went with it, by the names its cards had then; the
        // board's are for what isn't asked yet.
        var said: [PartID: (text: MentionText, names: [String]?)] = [:]
        for turn in shape.props.turns + (shape.props.before?.turns ?? []) {
            guard turn.heard.isEmpty else {
                said[turn.id] = state?.sent(turn) ?? (turn.said, turn.said.labels)
                continue
            }
            // The names are taken in the pills' order, those a note's words stand for too.
            let plain = turn.said, held = take(plain), text = state?.said(turn) ?? plain
            let names = text == plain ? held : text.pillNames(mentions)
            said[turn.id] = (text, names)
            if plain != turn.text { _ = take(turn.text) }
        }
        let edited = Dictionary(shape.props.edits.map { ($0.id, (edit: $0, names: take($0.text))) }) { first, _ in first }
        let anew = Set(anew)
        let thread = ThreadRuns(card.turns.map { turn -> [PromptRun] in
            var runs = turn.edited(over: reading.live.flatMap { $0.turn == turn.id ? $0.runs : nil } ?? kept[turn.id].map(PromptRun.init))
            // What's typed in says what's typed, if that's nothing.
            if let typed = state?.answering(turn.id, on: prompt)?.run, runs.indices.contains(typed), runs[typed].isOver, let words = turn.edited.first(where: { $0.run == typed })?.text { runs[typed].text = words }
            // Nothing came of it that was kept.
            return runs.isEmpty ? [PromptRun(.ended(.stopped))] : runs
        }, picked: look.picked)
        let since = state?.since(prompt) ?? PromptSince()
        let parting = card.before.flatMap { before in thread.visible.first { $0 >= before.from } }
        let header = thread.picked.map { picked -> String in
            let last = thread.runs[thread.runs.count - 1]
            return PromptRun.name(of: last[picked], among: last, by: mentions, heard: card.turns.last?.heard ?? [])
        }
        let laid = thread.visible.map { index -> LaidTurn in
            let turn = card.turns[index], runs = thread.runs[index], read = thread.reads[index], isAsked = anew.contains(turn.id)
            let isTyped = isAsked && state?.typed == prompt && state?.typedTurn == turn.id
            var asked = !isAsked ? (said[turn.id]!.text, said[turn.id]!.names, [])
                : edited[turn.id].map { ($0.edit.text, $0.names, $0.edit.names) } ?? (turn.text, turn.text.pillNames(mentions), turn.names)
            // An opened thread's words have its own cards in them.
            if !isAsked, thread.picked != nil, let read {
                let own = state?.said(turn, filled: runs[read].filled) ?? turn.said(filled: runs[read].filled)
                if own != said[turn.id]!.text { asked = (own, turn.heard.isEmpty ? own.pillNames(mentions) : own.labels, []) }
            }
            var shown = runs
            if let read, let before = thread.before(index, read) { shown[read] = shown[read].shown(after: before) }
            let typed = state?.answering(turn.id, on: prompt).flatMap { $0.run == (runs.count == 1 ? 0 : read) ? $0.editing : nil }
            let source = LaidTurn.Source(turn: turn.id, text: asked.0, names: asked.1, isFirst: index == 0 && header == nil, rows: asked.2, isTyped: isTyped,
                                         skills: asked.0.plainText().hasPrefix("/") ? state?.skillNames(of: prompt) ?? [] : [], runs: shown, read: read,
                                         old: since.old[turn.id] ?? [], changes: since.changed[turn.id] ?? [], side: index == parting ? look.showsBefore : nil,
                                         longer: thread.longer(after: index), isLast: index == thread.visible.last, open: look.open[turn.id] ?? [], typed: typed,
                                         spelled: shown.map { LaidTurn.Spelled(words: $0.text) }, clock: shown.map(\.clock), width: width)
            let make = { LaidTurn(source, of: prompt, in: state) { PromptRun.name(of: $0, among: runs, by: mentions, heard: turn.heard) } }
            return state?.turn(source, of: prompt, make: make) ?? make()
        }
        self.init(laid, folded: state?.folded(on: prompt), header: header, mentions: at, anew: anew, parting: parting.map { card.turns[$0].id }, look: look, width: width, of: prompt)
    }

    private init(_ laid: [LaidTurn], folded kept: Int?, header name: String?, mentions: Int, anew: Set<PartID>, parting: PartID?, look: ThreadLook, width: CGFloat, of prompt: ShapeID) {
        var folded = 0, lines = laid.reduce(0) { $0 + $1.lines }
        while folded < min(kept ?? .max, laid.count - 1), kept != nil || lines > ThreadStyle.mostLines {
            lines -= laid[folded].lines
            folded += 1
        }
        let earlier = look.showsEarlier ? 0 : max(0, folded - ThreadStyle.mostFolds)
        var turns: [Placed] = [], folds: [(PartID?, CGRect, CardPiece)] = [], y: CGFloat = 0
        let header = name.map { name -> (rect: CGRect, piece: CardPiece) in
            let words = CardPiece.words("‹ " + name, color: PromptStyle.quiet, width: max(0, width - PromptStyle.padding * 2 - ThreadStyle.foldCorner))
            let piece = CardPiece.row([words], width: width).inset(NSEdgeInsets(top: ThreadStyle.headerTop, left: 0, bottom: 0, right: 0))
                .pressed(CardPress(ThreadPlace.allRuns, "\(name), all runs") { $0.service(PromptState.self)?.readAll(on: prompt) })
            return (CGRect(origin: .zero, size: piece.size), piece)
        }
        y = header?.rect.maxY ?? 0
        func fold(_ turn: PartID?, _ piece: CardPiece) {
            folds.append((turn, CGRect(x: 0, y: y, width: width, height: piece.size.height), piece))
            y += piece.size.height + ThreadStyle.foldGap
        }
        if folded > ThreadStyle.mostFolds {
            let title = ThreadStyle.earlier(folded - ThreadStyle.mostFolds)
            fold(nil, LaidTurn.fold(title, width: width, isTop: true, isOpen: look.showsEarlier).pressed(CardPress("earlier", title) {
                $0.promptBoard?.look(at: prompt) { $0.showsEarlier.toggle() }
            }))
        }
        let asked = laid.firstIndex { anew.contains($0.source.turn) }
        for (index, one) in laid.enumerated() where index >= earlier || one.source.turn == parting {
            // Where the talk parts stays open, so the other side is a press away, and so does a turn asked anew: neither has a line to fold it by.
            let isAnew = anew.contains(one.source.turn), isKept = isAnew || one.source.turn == parting
            let isOpen = index >= folded || look.unfolded.contains(one.source.turn) || isKept
            if index < folded, !isKept { fold(one.source.turn, one.folded(isTop: y == 0, isOpen: isOpen, of: prompt)) }
            guard isOpen else { continue }
            turns.append(Placed(turn: one, y: y, isAskedAnew: isAnew, isAfter: asked.map { index > $0 } ?? false))
            y += one.height
        }
        (self.turns, self.header, self.folds, self.folded, self.mentions, height) = (turns, header, folds, folded, mentions, y)
    }

    subscript(turn: PartID) -> Placed? { turns.first { $0.turn.source.turn == turn } }

    /// Where each answer that has all come is, a folded one's on the line it's folded into; the last says whether it's any of what shows.
    func answers(of card: PromptCard) -> [(turn: PartID, rect: CGRect, isShown: Bool)] {
        let earlier = folds.first { $0.turn == nil }?.rect, top = turns.first?.band
        return card.everyTurn.compactMap { turn in
            if let placed = self[turn.id] {
                guard let answer = placed.turn.answer, let run = placed.turn.run, run.isOver, !run.text.isEmpty else { return nil }
                return (turn.id, placed.moved(answer), true)
            }
            // One that doesn't show, of the other side say, keeps a place for what's bound to it.
            return (folds.first { $0.turn == turn.id }?.rect).map { (turn.id, $0, true) } ?? (earlier ?? top).map { (turn.id, $0, false) }
        }
    }

    /// The half of a turn at a height of the card; nil for the lines of what's folded, and below them all.
    func place(at y: CGFloat) -> ThreadPlace? {
        guard let placed = turns.last(where: { $0.y <= y && y < $0.y + $0.turn.height }) else { return nil }
        let turn = placed.turn.source.turn
        return y < placed.band.maxY ? .you(turn) : .claude(turn)
    }
}

/// The runs of a talk's turns, and which of them show: every thread's, or one that's opened. Of several, each thread keeps its place from turn
/// to turn, and a turn one was asked alone has the others passed over (`PromptRun.isPassed`): those are in the opened thread's talk and no other's.
struct ThreadRuns {
    let runs: [[PromptRun]]
    /// The one of the last turn's that's opened, of several; nil for them all.
    let picked: Int?
    /// Of each turn's runs the one that's read; nil where they all show.
    let reads: [Int?]
    /// The turns that show, by their places.
    let visible: [Int]

    init(_ runs: [[PromptRun]], picked: Int?) {
        let last = runs.last ?? []
        let picked = last.count > 1 ? picked.flatMap { last.indices.contains($0) ? $0 : nil } : nil
        // Of several runs of a turn the one that's read, and before it the one it went on from.
        var read = picked, reads: [Int?] = []
        for turn in runs.reversed() {
            let one = turn.count == 1 ? 0 : read.flatMap { turn.indices.contains($0) ? $0 : nil }
            reads.append(one)
            read = one.map { turn[$0].from }
        }
        reads.reverse()
        (self.runs, self.picked, self.reads) = (runs, picked, reads)
        visible = runs.indices.filter { index in
            guard picked != nil else { return !runs[index].contains(where: \.isPassed) }
            return reads[index].map { !runs[index][$0].isPassed } ?? true
        }
    }

    /// The runs of a turn that are looked at: the one read, else all that were asked.
    func shown(at index: Int) -> [PromptRun] {
        guard picked != nil, let read = reads[index] else { return runs[index].filter { !$0.isPassed } }
        return [runs[index][read]]
    }

    /// The run that one of a turn went on from, past the turns its thread wasn't asked.
    func before(_ index: Int, _ place: Int) -> PromptRun? {
        var from = runs[index][place].from
        for turn in runs[..<index].reversed() {
            guard turn.indices.contains(from) else { return nil }
            if !turn[from].isPassed { return turn[from] }
            from = turn[from].from
        }
        return nil
    }

    /// Of a turn that shows a row for each: how many turns each thread has that went on by itself after it, up to the next that shows.
    func longer(after index: Int) -> [Int: Int] {
        guard picked == nil, runs[index].count > 1 else { return [:] }
        let alone = runs[(index + 1)...].prefix { $0.contains(where: \.isPassed) }
        guard !alone.isEmpty else { return [:] }
        var longer: [Int: Int] = [:]
        for place in runs[index].indices {
            var at = place, more = 0
            for turn in alone {
                guard let next = turn.indices.first(where: { turn[$0].from == at }) else { break }
                if !turn[next].isPassed { more += 1 }
                at = next
            }
            guard more > 0 else { continue }
            var back = place, turns = more
            for turn in runs[...index].reversed() {
                guard turn.indices.contains(back) else { break }
                if !turn[back].isPassed { turns += 1 }
                back = turn[back].from
            }
            longer[place] = turns
        }
        return longer
    }
}

/// Before | Now, the one that shows marked.
@MainActor
enum ThreadSides {
    static func piece(_ showsBefore: Bool, of prompt: ShapeID) -> CardPiece {
        let sides = [(ThreadStyle.before, true), (ThreadStyle.now, false)].map { title, isBefore in
            (title: title, isBefore: isBefore, words: CardPiece.words(title, font: ThreadStyle.sidesFont, color: isBefore == showsBefore ? PromptStyle.ink : PromptStyle.quiet))
        }
        let width = sides.map { $0.words.size.width }.max().map { $0 + ThreadStyle.sidesPadding * 2 } ?? 0
        let size = CGSize(width: width * 2 + ThreadStyle.sidesInset * 2, height: ThreadStyle.sidesHeight)
        let rects = sides.indices.map { CGRect(x: ThreadStyle.sidesInset + width * CGFloat($0), y: ThreadStyle.sidesInset, width: width, height: size.height - ThreadStyle.sidesInset * 2) }
        let presses = zip(sides, rects).map { side, rect in
            CardPress("side:\(side.title)", side.isBefore == showsBefore ? "\(side.title), shown" : side.title, rect: rect) { editor in
                editor.service(PromptState.self)?.show(before: side.isBefore, of: prompt)
            }
        }
        return CardPiece(size: size, presses: presses) { frame in
            ThreadStyle.sidesTrough.setFill()
            NSBezierPath(roundedRect: frame, xRadius: ThreadStyle.sidesRadius, yRadius: ThreadStyle.sidesRadius).fill()
            for (side, rect) in zip(sides, rects) {
                let rect = rect.offsetBy(dx: frame.minX, dy: frame.minY)
                if side.isBefore == showsBefore {
                    ThreadStyle.sidesShown.setFill()
                    NSBezierPath(roundedRect: rect, xRadius: ThreadStyle.sidesRadius - ThreadStyle.sidesInset, yRadius: ThreadStyle.sidesRadius - ThreadStyle.sidesInset).fill()
                }
                side.words.draw(at: CGPoint(x: rect.midX - side.words.size.width / 2, y: rect.minY + ((rect.height - side.words.size.height) / 2).rounded()))
            }
        }
    }
}

extension MentionText {
    /// What each of its pills is called now, in their order.
    @MainActor
    func pillNames(_ mentions: MentionState?) -> [String] {
        runs.compactMap { run in
            guard case .mention(let target, let label) = run else { return nil }
            return mentions?.resolve(target.shape).appearance?.promptName ?? label
        }
    }
}

extension PromptCard {
    /// Every pill its card names by the board, in the order its names are asked for: each turn that says nothing of how it was asked, as it
    /// reads and as it was typed where that's another thing, then the words over turns, then what's being written.
    var everyPill: MentionText {
        let unheard = (turns + (before?.turns ?? [])).filter(\.heard.isEmpty).flatMap { $0.said == $0.text ? [$0.text] : [$0.said, $0.text] }
        return MentionText((unheard + edits.map(\.text) + [text]).flatMap(\.runs).filter { if case .mention = $0 { true } else { false } })
    }
}

extension MentionText {
    /// Its words with what each pill says in its place.
    func said(_ names: [String]?) -> String {
        var place = 0
        return runs.map { run in
            switch run {
            case .text(let words): return words
            case .mention(_, let label):
                defer { place += 1 }
                return names.flatMap { $0.indices.contains(place) ? $0[place] : nil } ?? label
            }
        }.joined()
    }

    /// The names its mentions hold, in their order.
    var labels: [String] { runs.compactMap { if case .mention(_, let label) = $0 { label } else { nil } } }

    /// How many pills it has.
    var pills: Int { runs.count { if case .mention = $0 { true } else { false } } }
}

extension FileRead {
    /// What a run's row of it says: what was done with it, what it's called, and the tokens that went or why none did.
    @MainActor var row: (label: String, name: String, count: String, tone: PromptStyle.Tone, isDim: Bool) {
        let label = skill == nil ? ThreadStyle.read : hidden ? ThreadStyle.hidden : wasGiven ? ThreadStyle.loaded : ThreadStyle.offered
        let (count, tone): (String, PromptStyle.Tone) = hidden ? (ThreadStyle.sameName, .amber)
            : wasGiven || skill != nil ? (PromptFront.count(tokens), .quiet)
            : file == nil ? (ThreadStyle.noFile, .red) : (ThreadStyle.cantRun, .amber)
        // What wasn't loaded is dim.
        return (label, skill ?? path, count, tone, skill != nil && !wasGiven)
    }
}

extension PromptRun {
    /// A word of how a run stands, its ink, and whether it's a count.
    struct Word {
        var words: String
        var tone: PromptStyle.Tone = .quiet
        var isCount = false

        init(_ words: String, _ tone: PromptStyle.Tone = .quiet, isCount: Bool = false) { (self.words, self.tone, self.isCount) = (words, tone, isCount) }

        /// The person wrote over it.
        @MainActor static var edited: Word { Word(ThreadStyle.edited) }
    }

    /// The person's words, with nothing kept of what they're over: pasted from another file.
    var isAllTheirs: Bool { isEdited && model.isEmpty }

    /// How it stands, under its words, for its card and its page: `clock` is the seconds it has thought, or has yet to wait.
    @MainActor
    func standingWords(clock: Int) -> [Word] {
        let words: [Word] = switch phase {
        case .inLine(let count): [Word("waiting for \(count) other \(count == 1 ? "run" : "runs")")]
        case .thinking: [Word("thinking… \(clock) s")]
        case .writing: [Word(ThreadStyle.writing)]
        case .busy: [Word("busy, trying again in \(clock) s", .amber)]
        case .ended(.finished): [Word(ThreadStyle.finished, .green), Word(Self.seconds(seconds), isCount: true)]
        case .ended(.stopped): [Word(ThreadStyle.stopped, .amber)]
        case .ended(.cutOff): [Word(ThreadStyle.cutOff, .amber)]
        case .ended(.declined): [Word(ThreadStyle.declined, .red)]
        case .ended(.failed): [Word(reason, .red)]
        }
        return (isAllTheirs ? [] : words) + (isEdited ? [.edited] : [])
    }

    /// The seconds it has thought, or has yet to wait.
    var clock: Int {
        switch phase {
        case .thinking(let since): Int(max(0, Date().timeIntervalSince(since)))
        case .busy(let until): Int(max(0, until.timeIntervalSinceNow).rounded(.up))
        default: 0
        }
    }

    static func seconds(_ seconds: Double) -> String { String(format: seconds < 100 ? "%.1f s" : "%.0f s", seconds) }

    /// Whether what stopped a run is put right in Settings, and not by trying again.
    static func isPutRightInSettings(_ reason: String) -> Bool {
        [LanguageModelError.noKey, .notSignedIn, .unauthorized, .outOfCredit].map(\.message).contains(reason)
            || reason.localizedCaseInsensitiveContains("limit") && reason != LanguageModelError.rateLimited.message
    }

    /// Each of `runs` as it shows after the turn before, going on from the one of `before` it names.
    static func shown(_ runs: [PromptRun], after before: [PromptRun]?) -> [PromptRun] {
        runs.map { run in before.flatMap { $0.indices.contains(run.from) ? run.shown(after: $0[run.from]) : nil } ?? run }
    }

    /// It without the skills that are loaded by themselves and that `before` had: they aren't loaded again, and a change to one is said by itself.
    /// Where Claude picks, or the words name one, each turn says how it stands.
    func shown(after before: PromptRun) -> PromptRun {
        let had = Set(before.read.compactMap { $0.isLoaded ? $0.skill : nil })
        var run = self
        run.read.removeAll { $0.isLoaded && $0.listing == nil && !$0.forced && $0.skill.map(had.contains) == true }
        return run
    }

    /// What a run is called among others: what was put in for it, and its model where they differ.
    @MainActor
    static func name(of run: PromptRun, among rows: [PromptRun], in editor: CanvasEditor, heard: [PromptHeard] = []) -> String {
        name(of: run, among: rows, by: editor.mentions, heard: heard)
    }

    @MainActor
    static func name(of run: PromptRun, among rows: [PromptRun], by mentions: MentionState?, heard: [PromptHeard] = []) -> String {
        var parts: [String] = []
        // As each card was called when the turn was asked, else as it is now. One that's in them all tells none from another.
        let put = run.filled.sorted { $0.key < $1.key }.filter { name, value in rows.count < 2 || rows.contains { $0.filled[name]?.card != value.card } }
            .map { _, value in heard.first { $0.card == value.card }?.name ?? mentions?.resolve(value.card).appearance?.promptName ?? value.label }.joined(separator: ", ")
        if !put.isEmpty { parts.append(put) }
        if parts.isEmpty || Set(rows.map(\.model)).count > 1 { parts.append(ModelCatalog.shipped[run.model]?.name ?? run.model) }
        // Pasted from another file, nothing says what a run was: it goes by its place.
        if parts == [""] { parts = ["Answer \((rows.firstIndex(of: run) ?? 0) + 1)"] }
        return parts.joined(separator: " · ")
    }
}

#if DEBUG
/// A prompt's card in words: what tests hold it to.
@MainActor
public struct PromptInWords {
    /// The turns whose halves show, and what's under each of yours: what was read, the answer and how it stands.
    public let turns: [(id: PartID, you: String, claude: [String])]
    /// The lines of what's folded.
    public let folds: [String]
    /// Over an opened thread, what goes back to them all.
    public let header: String?
    /// The turns whose answers are faint while one is asked anew.
    public let dimmed: [PartID]
    /// What its foot can be pressed for, while it's typed in too: the count of what it would send, then its button.
    public let foot: [String]
    public let height: CGFloat
    /// What a card carried over it would do to its words.
    public let aim: NoteAimInWords?

    public init?(_ prompt: ShapeID, in editor: CanvasEditor) {
        guard let metrics = PromptMetrics.shown(of: prompt, in: editor) else { return nil }
        turns = metrics.thread.turns.map { ($0.turn.source.turn, $0.turn.source.text.said($0.turn.source.names), $0.turn.said) }
        folds = metrics.thread.folds.flatMap { $0.piece.presses(at: .zero).map(\.title) }
        header = metrics.thread.header?.piece.presses(at: .zero).first?.title
        dimmed = metrics.thread.turns.filter { $0.isAfter || $0.isAskedAnew }.map(\.turn.source.turn)
        foot = editor.document[prompt]?.typed(as: PromptCard.self).map { PromptFront.pieces($0, metrics, in: editor.shapeContext) }?
            .last { $0.0.y == metrics.foot }?.1.presses(at: .zero).map(\.title) ?? []
        height = metrics.height
        aim = editor.service(PromptState.self)?.aim.flatMap { $0.card == prompt ? NoteAimInWords($0) : nil }
    }
}
#endif
