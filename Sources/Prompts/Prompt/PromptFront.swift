import AppKit
import Canvas
import LanguageModels
import Mentions

/// A row of a prompt, by what it sets: a blank of what's being written, or of a turn that's asked anew.
enum PromptRow: Hashable {
    case blank(String, of: PartID? = nil)
    case skill, model, effort

    /// What the pointer and the keys call it (`CardPress.id`, and so `editor.focusPart`'s part).
    var press: String {
        switch self {
        case .blank(let name, let turn): "blank:" + (turn.map { "\($0):" } ?? "") + name
        case .skill: "skill"
        case .model: "model"
        case .effort: "effort"
        }
    }

    /// Its part of the card, which a drag over it lights.
    var id: PartID {
        var high: UInt64 = 0xcbf29ce484222325, low: UInt64 = 0x84222325cbf29ce4
        for byte in press.utf8 {
            high = (high ^ UInt64(byte)) &* 0x100000001b3
            low = (low ^ high) &* 0x100000001b3
        }
        let bytes = withUnsafeBytes(of: (high, low)) { Array($0) }
        return PartID(UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                                  bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15])))
    }

    var label: String {
        switch self {
        case .blank(let name, _): name
        case .skill: "skill"
        case .model: "model"
        case .effort: "effort"
        }
    }
}

/// A prompt's words as they're laid out: how tall they are and where each `{{name}}` is.
@MainActor
struct PromptWords {
    struct Source: Equatable {
        let text: MentionText
        let width: CGFloat
        /// The names it shows for its mentions, where they aren't the ones its text holds.
        let names: [String]?
        /// It's as tall as it takes while it's typed in: only at rest is it cut (`PromptFront.mostLines`).
        let isTyped: Bool
        /// The skills' names one of which may be put before them, `/name`.
        var skills: [String] = []
    }

    /// What's drawn of them: all, but where they're far longer than the card shows.
    let shown: MentionText
    let height: CGFloat
    /// From the words' own corner: what's tinted.
    let blanks: [CGRect]
    /// What they're set in: a skill's name before them is in the card's own letters.
    let style: MentionTextStyle

    /// Where the words begin with `/` and the name of one of those skills.
    static func command(in string: String, naming skills: [String]) -> NSRange? {
        guard string.hasPrefix("/") else { return nil }
        let word = string.dropFirst().prefix { !$0.isWhitespace }
        return skills.contains(String(word)) ? NSRange(location: 0, length: word.utf16.count + 1) : nil
    }

    init(_ source: Source) {
        // More letters than fit however narrow they are, so a file pasted in costs what's seen of it.
        let most = Int(min(source.width / 2, 100_000)) * PromptFront.mostLines
        shown = source.isTyped ? source.text : source.text.prefix(most)
        let command = source.skills.isEmpty ? nil : Self.command(in: shown.plainText(), naming: source.skills)
        style = PromptFront.style(naming: command)
        let text = style.measuredString(shown, width: source.width, names: source.names)
        // A new line at the end is a line too, though string drawing gives it none.
        let ends = text.string.hasSuffix("\n") ? PromptStyle.lineHeight : 0
        let tall = text.boundingRect(with: CGSize(width: source.width, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height.rounded(.up) + ends
        height = min(max(PromptStyle.lineHeight, tall), source.isTyped ? .greatestFiniteMagnitude : PromptStyle.lineHeight * CGFloat(PromptFront.mostLines))
        let ranges = PageText.blanks(in: text.foldingPills).map { NSRange($0.range) } + (command.map { [$0] } ?? [])
        var rects = ranges.isEmpty ? [] : style.lineRects(of: ranges, in: text, size: CGSize(width: source.width, height: height))
        // The room after the name is a part of its last letter here: the tint reaches as far into it as it does out of the words before them.
        if command != nil, let last = rects.popLast() { rects.append(last.enumerated().map { $0 == 0 ? CGRect(x: $1.minX - PromptStyle.nameRoom, y: $1.minY, width: $1.width + PromptStyle.nameRoom, height: $1.height) : $1 }) }
        blanks = rects.flatMap { $0 }
    }
}

extension MentionText {
    /// Its first letters, a pill being one; the whole where it's no longer.
    func prefix(_ most: Int) -> MentionText {
        var left = most, cut: [MentionRun] = []
        for run in runs {
            guard left > 0 else { return MentionText(cut) }
            switch run {
            case .text(let words) where words.utf16.count > left:
                return MentionText(cut + [.text(String(words.prefix(left)))])
            case .text(let words): left -= words.utf16.count
            case .mention: left -= 1
            }
            cut.append(run)
        }
        return self
    }
}

/// Where everything on a prompt's card is: what it's drawn by, pointed at and dropped on, all from one place.
@MainActor
struct PromptMetrics {
    let width: CGFloat
    let height: CGFloat
    /// Its turns, over what's being written.
    let thread: PromptThread
    /// Where the words being written are, from the card's corner.
    let words: CGRect
    /// What's drawn of them.
    let text: MentionText
    /// Where each `{{name}}` of them is, from the card's corner too.
    let blanks: [CGRect]
    let style: MentionTextStyle
    /// What its mentions are called now, for the words being written alone, and for them all.
    let names: [String]?
    let everyName: [String]?
    /// In the order the keys go through them: those of a turn that's asked anew, then what's written's, then the settings.
    let rows: [(row: PromptRow, rect: CGRect)]
    /// The settings' line, once it was asked something: before that each is a row.
    let settingsLine: CGRect?
    /// Where the foot starts.
    let foot: CGFloat
    let settings: PromptSettings
    let notice: CardNotice?
    /// Turned over: what's sent, and nothing of the above shows.
    let back: SentSide?

    init(_ shape: ShapeRecord<PromptCard>, in context: ShapeContext) {
        let width = shape.frame.width, inner = max(0, width - PromptStyle.padding * 2)
        let state = context.service(PromptState.self), reading = context.layoutInput(PromptReading.key, of: shape) ?? PromptReading()
        let card = shape.props.sided(reading.look.showsBefore)
        let settings = context.layoutInput(PromptSettings.key, of: shape) ?? PromptSettings(card, catalog: .shipped)
        self.width = width
        self.settings = settings
        notice = reading.notice
        everyName = context.mentionNames(of: shape.id)
        let anew = state?.anew(of: shape.id, card) ?? card.edits.map(\.id)
        let thread = PromptThread(of: shape, names: everyName, reading: reading, anew: anew, kept: reading.kept, in: state, mentions: context.service(MentionState.self))
        self.thread = thread
        names = everyName.map { Array($0.dropFirst(thread.mentions)) }
        let isAsked = !card.turns.isEmpty
        let top = isAsked ? thread.height + ThreadStyle.boxRule.over + 1 + ThreadStyle.boxRule.under : PromptStyle.padding
        let source = PromptWords.Source(text: card.text, width: inner, names: names, isTyped: state?.typed == shape.id && state?.typedTurn == nil,
                                        skills: card.text.plainText().hasPrefix("/") ? state?.skillNames(of: shape.id) ?? [] : [])
        let laid = state?.words(source, of: shape.id) ?? PromptWords(source)
        words = CGRect(x: PromptStyle.padding, y: top, width: inner, height: laid.height)
        text = laid.shown
        style = laid.style
        blanks = laid.blanks.map { $0.offsetBy(dx: PromptStyle.padding, dy: top) }
        var rows = thread.turns.flatMap { placed in
            placed.turn.rows.map { (PromptRow.blank($0.name, of: placed.turn.source.turn), placed.moved($0.rect)) }
        }
        var y = words.maxY + (isAsked ? ThreadStyle.boxGap : PromptFront.wordsGap + PromptFront.ruleSpace)
        for name in card.names {
            rows.append((.blank(name), CGRect(x: 0, y: y, width: width, height: PromptStyle.rowHeight)))
            y += PromptStyle.rowHeight
        }
        if isAsked {
            let line = CGRect(x: 0, y: y, width: width, height: ThreadStyle.settingsHeight), space = PromptFront.width(of: " ", in: PromptStyle.mono)
            // The skill has what's left of the model and its effort, whose words these are.
            let effort = settings.effort.map { PromptFront.width(of: $0, in: PromptStyle.mono) + space / 2 + PromptStyle.padding } ?? 0
            let model = PromptFront.width(of: PromptFront.model(settings), in: PromptStyle.mono) + space / 2 + (effort > 0 ? 0 : PromptStyle.padding)
            let far = max(width / 3, width - effort - model)
            rows.append((.skill, CGRect(x: 0, y: y, width: far - space, height: line.height)))
            rows.append((.model, CGRect(x: far, y: y, width: width - effort - far, height: line.height)))
            if effort > 0 { rows.append((.effort, CGRect(x: width - effort, y: y, width: effort, height: line.height))) }
            settingsLine = line
            foot = line.maxY + ThreadStyle.footRule.over + 1 + ThreadStyle.footRule.under
        } else {
            for row in [.skill, .model] + (settings.effort == nil ? [] : [PromptRow.effort]) {
                rows.append((row, CGRect(x: 0, y: y, width: width, height: PromptStyle.rowHeight)))
                y += PromptStyle.rowHeight
            }
            settingsLine = nil
            foot = y + PromptFront.ruleSpace
        }
        self.rows = rows
        back = reading.look.isTurned ? state?.back(of: shape.id, width: width, opened: reading.look.opened) : nil
        let under = notice.flatMap { $0.isSignedOut ? nil : $0 }.map { PromptFront.notice(of: $0, width: width, of: nil).size.height + PromptStyle.pieceGap } ?? 0
        height = back?.height ?? foot + PromptFront.footHeight + under + PromptFront.bottomPadding
    }

    /// Those of a prompt on the board that shows.
    static func shown(of prompt: ShapeID, in editor: CanvasEditor) -> PromptMetrics? {
        editor.document[prompt]?.typed(as: PromptCard.self).map { PromptMetrics($0, in: editor.shapeContext) }
    }

    /// Whether what shows has a Stop of its own for what's running, by how a run stands or under several of them.
    var showsStop: Bool { back == nil && thread.turns.contains { $0.turn.pieces.contains { $0.1.presses.contains { $0.id as? String == "stop" } } } }

    func rect(of row: PromptRow) -> CGRect? { rows.first { $0.row == row }?.rect }

    /// Where the words typed in are: what's being written, or a turn's.
    func words(of turn: PartID?) -> CGRect? {
        guard let turn else { return words }
        return thread[turn].map { $0.moved($0.turn.words) }
    }

    /// What's at a point of the card's front.
    func place(at point: CGPoint) -> ThreadPlace? { point.y < thread.height ? thread.place(at: point.y) : .box }
}

/// What a prompt's card shows round its words: its rows, its settings and its foot.
@MainActor
enum PromptFront {
    static let style = MentionTextStyle(font: PromptStyle.font, color: PromptStyle.ink, lineHeight: PromptStyle.lineHeight, surface: .capsule, naming: .headline)
    /// Its words that begin with a skill's name, `/name`.
    static func style(naming command: NSRange?) -> MentionTextStyle { style.opening(with: command.map { MentionOpening(letters: $0.length, font: PromptStyle.mono, room: PromptStyle.nameRoom) }) }
    static let mostLines = 40
    /// Between the words and the rule under them, as there's over them.
    static let wordsGap: CGFloat = 5
    static let ruleSpace: CGFloat = 13
    static let footHeight: CGFloat = 22
    static let bottomPadding: CGFloat = 12
    /// On the line its words will be on, there and in the editor.
    static func placeholder(asked: Bool) -> NSAttributedString {
        NSAttributedString(string: asked ? ThreadStyle.reply : "What would you ask?", attributes: style.attributes.merging([.foregroundColor: PromptStyle.quiet]) { $1 })
    }
    static let empty = "drop a card, or @"
    static let run = "Run"
    static let shortcut = "⌘↩"
    /// Of a card that's gone, whose kind isn't known any more.
    static let cardSymbol = "doc.text"
    static let sentPress = "sent"

    /// How many tokens, said short: "141", "3.3k", "1.4M".
    static func count(_ tokens: Int) -> String {
        func short(_ value: Double, _ unit: String) -> String {
            let said = String(format: "%.1f", value)
            return (said.hasSuffix(".0") ? String(said.dropLast(2)) : said) + unit
        }
        if tokens < 1_000 { return "\(tokens)" }
        if tokens < 999_950 { return short(Double(tokens) / 1_000, "k") }
        return short(Double(tokens) / 1_000_000, "M")
    }

    fileprivate static func notice(of notice: CardNotice, width: CGFloat, of prompt: ShapeID?) -> CardPiece {
        CardPiece.notice(notice, width: width - PromptStyle.padding * 2) { choice, editor in
            if let prompt { editor.promptBoard?.choose(choice, of: prompt) }
        }.inset(NSEdgeInsets(top: 0, left: PromptStyle.padding, bottom: 0, right: PromptStyle.padding))
    }

    /// What the rows and the foot are laid out from, besides the shape's own words.
    struct Source: Equatable {
        /// Its corner at zero: where the card is changes nothing of them.
        let prompt: PromptCard
        let names: [String]?
        let settings: PromptSettings
        let notice: CardNotice?
        let needed: Set<PromptRow>
        /// The blank being typed.
        let typed: PromptRow?
        /// The row what's carried over it would go in.
        let landing: PromptRow?
        /// The one whose list is open.
        let open: PromptRow?
        /// The skill that would be joined if the drag under way were let go.
        let joining: String?
        let version: Int
        let isBusy: Bool
        let isStop: Bool
        /// How tall its turns are, and where the rows of the one that's asked anew are.
        let thread: CGFloat
        let anew: CGFloat?
    }

    /// The rows and the foot, from the card's corner: drawn there, and pressed where they're drawn.
    static func pieces(_ shape: ShapeRecord<PromptCard>, _ metrics: PromptMetrics, in context: ShapeContext) -> [(CGPoint, CardPiece)] {
        guard let state = context.service(PromptState.self), let front = state.front(of: shape.id) else { return [] }
        var prompt = shape.props
        prompt.frame.origin = .zero
        let source = Source(prompt: prompt, names: metrics.everyName, settings: metrics.settings, notice: metrics.notice, needed: state.needed(of: shape.id),
                            typed: state.typed == shape.id ? state.typedBlank.map { .blank($0, of: state.typedTurn) } : nil,
                            landing: state.landing(on: shape.id, among: metrics.rows.map(\.row)), open: state.listed(on: shape.id),
                            joining: state.joining(shape.id), version: front.version, isBusy: state.isBusy(shape.id),
                            isStop: state.isBusy(shape.id) && !metrics.showsStop,
                            thread: metrics.thread.height, anew: metrics.thread.turns.first(where: \.isAskedAnew)?.y)
        return state.pieces(source, of: shape.id) { pieces(shape.id, metrics, front, source) }
    }

    private static func pieces(_ id: ShapeID, _ metrics: PromptMetrics, _ front: PromptState.Front, _ source: Source) -> [(CGPoint, CardPiece)] {
        let width = metrics.width, inner = width - PromptStyle.padding * 2
        var pieces: [(CGPoint, CardPiece)] = []
        if let line = metrics.settingsLine {
            for y in [metrics.thread.height + ThreadStyle.boxRule.over, line.maxY + ThreadStyle.footRule.over] {
                pieces.append((CGPoint(x: PromptStyle.padding, y: y), .hairline(width: inner)))
            }
        } else {
            for y in [metrics.rows.first?.rect.minY, metrics.foot] { y.map { pieces.append((CGPoint(x: PromptStyle.padding, y: $0 - ruleSpace), .rule(width: inner))) } }
        }
        for (row, rect) in metrics.rows {
            let label = row == .skill && front.skills.count > 1 ? skillsLabel : row.label
            var said = says(row, front, metrics.settings, needed: source.needed, room: inner - Self.width(of: label, in: PromptStyle.mono) - PromptStyle.pieceGap)
            // On the settings' line there's room for one name, and how many more.
            if row == .skill, metrics.settingsLine != nil, front.skills.count > 1 {
                let one = "\(front.skills[0]) +\(front.skills.count - 1)"
                said.words = Self.width(of: one, in: PromptStyle.mono) <= rect.width - PromptStyle.padding ? one : "\(skillsLabel) \(front.skills.count)"
            }
            let spoken = spoken(row, front, said: said.words)
            let press = CardPress(row.press, "\(label): \(spoken)") { editor in editor.promptPicks?.pick(row, of: id) }
            guard case .blank = row else {
                let joining = row == .skill ? source.joining : nil
                if let joining { (said.value, said.words, said.tone) = (.text(PromptCommandStyle.letGoToAdd(joining), .plain), PromptCommandStyle.letGoToAdd(joining), .plain) }
                // Carried over it a skill lights it as any row under what's carried is; by its arrow, nothing else does.
                let look = row == source.open || (joining != nil && row != source.landing) ? CardPiece.RowLook.lit : .plain
                pieces.append((rect.origin, metrics.settingsLine == nil ? CardPiece.row(label, said.value, width: width, look: look).pressed(press)
                    : setting(row, said.words, said.tone, in: rect, card: width).looking(look).pressed(press)))
                continue
            }
            var look = CardPiece.RowLook.plain, value = said.value
            look = row == source.open || row == source.typed ? .lit : said.isEmpty && source.needed.contains(row) ? .needed : .plain
            if row == source.landing { (look, value) = (.plain, .text(PromptCommandStyle.letGo, .plain)) }
            pieces.append((rect.origin, CardPiece.row(row.label, value, width: width, look: look).pressed(press)))
        }
        pieces.append((CGPoint(x: PromptStyle.padding, y: metrics.foot), foot(of: id, front, metrics.notice, isBusy: source.isBusy, isStop: source.isStop, width: inner)))
        if let said = metrics.notice, !said.isSignedOut {
            pieces.append((CGPoint(x: 0, y: metrics.foot + footHeight + PromptStyle.pieceGap), notice(of: said, width: width, of: id)))
        }
        return pieces
    }

    /// One of the settings on their line: the skill at its near end, the model and its effort at the far one.
    private static func setting(_ row: PromptRow, _ words: String, _ tone: PromptStyle.Tone, in rect: CGRect, card width: CGFloat) -> CardPiece {
        let isNear = row == .skill
        let said = CardPiece.words(words, font: PromptStyle.mono, color: tone.ink, width: isNear ? rect.width - PromptStyle.padding : rect.width)
        // As wide as its letters are, so one space is between the two.
        let letters = min(said.size.width, (words as NSString).size(withAttributes: [.font: PromptStyle.mono]).width)
        let far = rect.maxX == width ? PromptStyle.padding : Self.width(of: " ", in: PromptStyle.mono) / 2
        return CardPiece(size: rect.size) { rect in
            said.draw(at: CGPoint(x: isNear ? rect.minX + PromptStyle.padding : rect.maxX - far - letters, y: rect.minY + ((rect.height - said.size.height) / 2).rounded()))
        }
    }

    /// The foot of either side: what the button would send, and the button. `sent` is what the count does, where it doesn't turn the card.
    static func foot(of id: ShapeID, _ front: PromptState.Front, _ notice: CardNotice?, isBusy: Bool, isStop: Bool = false, width: CGFloat,
                     sent: (@MainActor (CanvasEditor) -> Void)? = nil) -> CardPiece {
        let request = front.request
        let tooLong = request.obstacles.contains { if case .tooLong = $0 { true } else { false } }
        let tooMany = request.count > PromptRequest.mostRuns
        // An empty row's press says so; anything else in the way leaves nothing to run, so it says no number but how many are too many.
        let cannot = request.obstacles.contains { if case .needed = $0 { false } else { true } }
        let title = front.press.title(isBusy: isBusy), many = request.count > 1 && (!cannot || tooMany) ? "\(title) \(request.count)" : title
        let isNext = if case .again(isNext: false) = front.press.kind { isBusy } else { true }
        func button(_ shortcut: String?) -> CardPiece {
            // What runs with no Stop of its own on this face, as on the other side of the talk, is stopped here.
            if isStop {
                return CardPiece.button(ThreadStyle.stop, shortcut: shortcut.map { _ in ThreadStyle.stopKey })
                    .pressed(CardPress("run", ThreadStyle.stop) { $0.promptParts?.runs?.stop(id, at: nil) })
            }
            return CardPiece.button(many, shortcut: shortcut, isNext ? .go : .plain, isOn: !cannot && !isBusy)
                .pressed(CardPress("run", many) { editor in editor.promptParts?.runs?.run([id]) })
        }
        // Signed out, the foot says so, and what the button would do can't be: Settings stands there, as the notice it replaces had it.
        if let said = notice, said.isSignedOut, let choice = said.choices.first {
            func settings(_ press: String) -> CardPress {
                CardPress(press, "\(said.words): \(choice.title)") { editor in editor.promptBoard?.choose(choice.id, of: id) }
            }
            return .line([CardPiece.words(said.words, font: PromptStyle.mono, color: PromptStyle.Tone.red.ink)],
                         end: [CardPiece.button(choice.title, .go, isOn: true).pressed(settings(choice.id))], width: width, height: footHeight)
        }
        let sum = request.runs.reduce(0) { $0 + $1.tokens }, noun = sum == 1 ? "token" : "tokens"
        // Past the limit, what keeps it from running stands where the count of what's sent does.
        let tokens = tooMany ? "at most \(PromptRequest.mostRuns) runs" : "about \(count(sum))"
        func link(_ words: String) -> CardPiece { .link(words, tone: tooLong || tooMany ? .red : .quiet) }
        // As much of it as there's room for beside the button, whose key goes first on a narrow card.
        let least = link(tokens), wide = button(shortcut), isNarrow = least.size.width + PromptStyle.pieceGap + wide.size.width > width
        let button = isNarrow ? button(nil) : wide, room = width - button.size.width - PromptStyle.pieceGap
        let limit = tooLong ? request.most.map { ["\(tokens) \(noun) in, \(count($0)) is most", "\(tokens) in, \(count($0)) is most"] } ?? [] : []
        let link = (tooMany ? [] : limit + ["\(tokens) \(noun) in", "\(tokens) \(noun)", tokens]).map(link).first { $0.size.width <= room } ?? least
        return .line([link.pressed(CardPress(sentPress, tokens + (tooMany ? "" : " \(noun) in") + ", what’s sent", press: sent ?? { $0.promptParts?.runs?.turn(id) }))],
                     end: [button], width: width, height: footHeight)
    }

    /// The model a prompt runs on, or how many.
    static func model(_ settings: PromptSettings) -> String {
        let isRetired = !settings.retired.isEmpty, several = settings.models.count > 1
        return (several ? "\(settings.models.count) models" : settings.models[0]) + (isRetired ? " · " + (several ? "\(settings.retired.count) retired" : "retired") : "")
    }

    /// What a row holds: as its card draws it with `room` across, and in words, for its panel and VoiceOver.
    static func says(_ row: PromptRow, _ front: PromptState.Front, _ settings: PromptSettings, needed: Set<PromptRow>, room: CGFloat = .greatestFiniteMagnitude)
        -> (value: CardPiece.RowValue, words: String, tone: PromptStyle.Tone, isEmpty: Bool) {
        func text(_ words: String, _ tone: PromptStyle.Tone = .plain, isEmpty: Bool = false) -> (CardPiece.RowValue, String, PromptStyle.Tone, Bool) { (.text(words, tone), words, tone, isEmpty) }
        let isAsked = !front.card.turns.isEmpty
        switch row {
        case .blank:
            let held = front.held[row] ?? []
            guard let first = held.first else { return needed.contains(row) ? text("needed", .amber, isEmpty: true) : text(empty, .quiet, isEmpty: true) }
            let count = held.reduce(0) { $0 + ($1.notes ?? 1) }
            guard held.count == 1, count == 1 else {
                let problems = Dictionary(grouping: held.compactMap(\.problem)) { $0 }
                let words = (["\(count) \(held.allSatisfy { $0.notes != nil } ? "notes" : "cards")"] + [PromptCardProblem.gone, .noWords, .noAnswer].compactMap { problem in problems[problem].map { "\($0.count) \(problem.said)" } }).joined(separator: " · ")
                let tone: PromptStyle.Tone = problems.isEmpty ? .plain : problems.keys.allSatisfy { $0 == .noAnswer } ? .amber : .red
                return (.text(words + " ›", tone), words, tone, false)
            }
            // A note's row shows its words, not what it's called.
            if let words = first.words, first.problem == nil {
                return (.chip(words, .note), words, .plain, false)
            }
            guard let problem = first.problem else { return (.chip(first.name, symbol: first.symbol), first.name, .plain, false) }
            return (.problem(first.name, said: problem.said, symbol: first.symbol, problem == .noAnswer ? .dashed : .missing), "\(first.name) · \(problem.said)", .plain, false)
        // Once it's asked these are how the next turn is, and not what's to be set.
        case .skill:
            guard !front.skills.isEmpty else { return text(isAsked ? "no skill" : "none", .quiet) }
            var said = text(names(front.skills, room: room), isAsked ? .quiet : .plain)
            // VoiceOver and the panel have them all.
            said.1 = front.skills.joined(separator: ", ")
            return said
        case .model:
            let words = model(settings), tone: PromptStyle.Tone = settings.retired.isEmpty ? isAsked ? .quiet : .plain : .amber
            return (.text(words + (settings.models.count > 1 ? " ›" : ""), tone), words, tone, false)
        case .effort: return text(settings.effort ?? "", isAsked ? .quiet : .plain)
        }
    }

    /// What VoiceOver hears a row holds: all its skills, and where a note's words came from.
    static func spoken(_ row: PromptRow, _ front: PromptState.Front, said: String) -> String {
        if row == .skill { return front.skills.isEmpty ? said : JoinedSkill.said(front.skills) }
        guard let held = front.held[row], held.count == 1, held[0].words == said else { return said }
        return "\(said), from \(held[0].name), note"
    }

    static let skillsLabel = "skills"

    /// As many names as fit, then how many more; how many there are where not one does.
    static func names(_ names: [String], room: CGFloat) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        for shown in stride(from: names.count, to: 0, by: -1) {
            let words = names.prefix(shown).joined(separator: ", ") + (shown < names.count ? ", +\(names.count - shown)" : "")
            if width(of: words, in: PromptStyle.mono) <= room { return words }
        }
        return "\(names.count)"
    }

    static func width(of words: String, in font: NSFont) -> CGFloat { (words as NSString).size(withAttributes: [.font: font]).width.rounded(.up) }
}

extension PromptPress {
    /// What the button says.
    @MainActor
    func title(isBusy: Bool) -> String {
        if isBusy { return ThreadStyle.reply }
        return switch kind {
        case .run: PromptFront.run
        case .reply: ThreadStyle.reply
        case .again: PromptStyle.runAgain
        case .retry: ThreadStyle.retry
        }
    }
}
