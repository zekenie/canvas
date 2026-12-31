import AppKit
import Canvas
import FullPage
import LanguageModels

/// Everything a press of a prompt's button would send, a part at a time and in order: the skill, each turn before with what was read for it and
/// what was answered, and what's asked now; then the files it may still read, and a line for what Claude Code adds where that's how the app is
/// signed in. The card's back lists them, and a full page has them whole.
@MainActor
enum PromptSent {
    struct Part: Equatable {
        /// "loaded", "offered", "you", "read", "claude"; "unread" and "added" for what goes only if it's asked for, or isn't the board's.
        let label: String
        /// Where the runs differ in it, the models or cards of those it goes with.
        var whose = ""
        /// What it's called, or the first of its words.
        let name: String
        let count: String
        /// Nil for what has none to show.
        var words: String?

        /// Its name, after whose it is.
        var titled: String { whose.isEmpty ? name : "\(whose) · \(name)" }
    }

    static let title = "What’s sent"
    static let you = "you", claude = "claude", unread = "unread", added = "added"
    static let howToLoad = "how to load a skill"

    /// The parts that go, and those that don't yet.
    static func parts(of request: PromptRequest, method: SignInMethod?) -> (sent: [Part], rest: [Part]) {
        guard let first = request.runs.first else { return ([], []) }
        func said(_ label: String, _ words: String) -> Part {
            Part(label: label, name: Self.starts(words), count: count(words), words: words)
        }
        var sent: [Part] = []
        let skills = first.skills
        func loaded(_ skill: PromptRequest.Skill) -> Part {
            let words = skills.words(of: skill)
            return Part(label: ThreadStyle.loaded, name: skill.name, count: count(words), words: words)
        }
        if skills.picks, !skills.offered.isEmpty {
            sent.append(Part(label: added, name: howToLoad, count: count(skills.how), words: skills.how))
            sent += skills.offered.map { Part(label: ThreadStyle.offered, name: $0.name, count: count($0.listing), words: $0.listing) }
        }
        sent += skills.loaded.map(loaded)
        // Each run goes on from its own answer, with what was said and read on the way to it, so each part is listed for every way it goes.
        let runs = request.runs
        func each(_ parts: (PromptRequest.Run) -> [Part]) {
            var found: [(part: Part, runs: [Int])] = []
            for (index, run) in runs.enumerated() {
                for part in parts(run) {
                    if let same = found.firstIndex(where: { $0.part == part }) { found[same].runs.append(index) } else { found.append((part, [index])) }
                }
            }
            sent += found.map { found in
                var part = found.part
                if found.runs.count < runs.count {
                    var seen: Set<String> = []
                    part.whose = found.runs.map { name(of: runs[$0], among: runs) }.filter { seen.insert($0).inserted }.joined(separator: ", ")
                }
                return part
            }
        }
        // The talk's turns in order, each run's being some of them.
        var turns: [PartID] = []
        for run in runs {
            var after = 0
            for exchange in run.earlier {
                if let had = turns.firstIndex(of: exchange.turn) { after = had + 1 } else {
                    turns.insert(exchange.turn, at: after)
                    after += 1
                }
            }
        }
        for id in turns {
            func turn(_ run: PromptRequest.Run) -> PromptRequest.Exchange? { run.earlier.first { $0.turn == id } }
            each { turn($0).map { [said(you, $0.you)] } ?? [] }
            each { run in
                (turn(run)?.read ?? []).map { read in
                    let skill = skills.offered.first { skills.path(FilePath.main.text, of: $0) == read.path }
                    return Part(label: skill == nil ? ThreadStyle.read : ThreadStyle.loaded, name: skill?.name ?? read.path, count: count(read.text), words: read.text)
                }
            }
            each { turn($0).map { $0.claude.isEmpty ? [] : [said(claude, $0.claude)] } ?? [] }
        }
        if let forced = skills.forced { sent.append(loaded(forced)) }
        each { [said(you, $0.message)] }
        // A skill that may be chosen is listed already.
        let listed = Set(skills.picks ? skills.offered.map { skills.path(FilePath.main.text, of: $0) } : [])
        var rest = first.unread.filter { !listed.contains($0.path.text) }.map { Part(label: unread, name: Self.listed($0), count: "0 until it asks") }
        if method == .claudeCode {
            rest.append(Part(label: added, name: "by Claude Code", count: "about " + PromptFront.count(ClaudeCodeModel.addedTokens(reading: !first.files.isEmpty))))
        }
        return (sent, rest)
    }

    /// What a run is called here, as its row is: what was put in it that isn't in them all, and its model where they differ.
    private static func name(of run: PromptRequest.Run, among runs: [PromptRequest.Run]) -> String {
        var parts = run.filled.sorted { $0.key < $1.key }.filter { name, value in runs.contains { $0.filled[name]?.card != value.card } }.map(\.value.label)
        if parts.isEmpty || Set(runs.map(\.model)).count > 1 { parts.append(ModelCatalog.shipped[run.model]?.name ?? run.model) }
        return parts.joined(separator: " · ")
    }

    /// The whole list for VoiceOver, with what's only said and can't be pressed.
    static func spoken(_ request: PromptRequest, method: SignInMethod?) -> String {
        let (sent, rest) = parts(of: request, method: method)
        return ([title] + (sent + rest).map { "\($0.label) \($0.titled), \($0.count)" }).joined(separator: "\n")
    }

    /// The first of its lines with any words, and a sign of more after it.
    private static func starts(_ words: String) -> String {
        let lines = words.split(whereSeparator: \.isNewline)
        return lines.first.map { lines.count > 1 ? "\($0)…" : String($0) } ?? ""
    }

    private static func count(_ words: String) -> String { PromptFront.count(ModelTokens.estimate(words)) }

    /// A file it may read, and how much of the board is in it.
    private static func listed(_ file: PromptRequest.File) -> String {
        guard file.pulled > 0 else { return file.path.text }
        let card = file.pulledAreNotes ? "note" : "card"
        return "\(file.path.text), with \(file.pulled) \(card)\(file.pulled == 1 ? "" : "s") from the board"
    }

    /// A heading's line, its count at `end`. The same one for the same width: a text puts in again only the paragraphs that differ, and two
    /// styles made alike don't compare as alike.
    private static var tabbed: (end: CGFloat, style: NSParagraphStyle)?

    private static func style(endingAt end: CGFloat) -> NSParagraphStyle {
        if let tabbed, tabbed.end == end { return tabbed.style }
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: end)]
        tabbed = (end, style)
        return style
    }

    /// All of it whole, for a full page: `width` is its column's, for the counts to end at.
    static func words(of request: PromptRequest, method: SignInMethod?, width: CGFloat) -> NSAttributedString {
        let said = NSMutableAttributedString(), (sent, rest) = parts(of: request, method: method)
        let line = style(endingAt: width - PromptStyle.sentPageEnd)
        func heading(_ part: Part) {
            if said.length > 0 { said.append(NSAttributedString(string: "\n\n", attributes: [.font: PromptStyle.mono])) }
            let name = part.label == you || part.label == claude ? [part.label, part.whose].filter { !$0.isEmpty }.joined(separator: " · ") : "\(part.label) \(part.titled)"
            said.append(NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .bold), .foregroundColor: NSColor.controlAccentColor, .paragraphStyle: line]))
            said.append(NSAttributedString(string: "\t" + part.count, attributes: [.font: PromptStyle.mono, .foregroundColor: PromptStyle.quiet, .paragraphStyle: line]))
        }
        for part in sent {
            heading(part)
            said.append(NSAttributedString(string: "\n" + (part.words ?? "").trimmingCharacters(in: .newlines), attributes: [.font: PromptStyle.mono, .foregroundColor: PromptStyle.ink]))
        }
        rest.forEach(heading)
        return said
    }
}

/// A prompt's card turned over: what the button would send, a row for each part, and the same foot.
@MainActor
struct SentSide {
    let height: CGFloat
    private(set) var pieces: [(CGPoint, CardPiece)] = []

    init(of prompt: ShapeID, _ front: PromptState.Front, method: SignInMethod?, notice: CardNotice?, isBusy: Bool, opened: Set<Int>, width: CGFloat) {
        let inner = max(0, width - PromptStyle.padding * 2), (sent, rest) = PromptSent.parts(of: front.request, method: method)
        var y: CGFloat = 15, pieces: [(CGPoint, CardPiece)] = []
        func rule(_ over: CGFloat, _ under: CGFloat) {
            pieces.append((CGPoint(x: PromptStyle.padding, y: y + over), .hairline(width: inner)))
            y += over + 1 + under
        }
        let title = CardPiece.words(PromptSent.title, font: ThreadStyle.sentTitle)
        pieces.append((CGPoint(x: PromptStyle.padding, y: y + ((PromptStyle.lineHeight - title.size.height) / 2).rounded()), title))
        y += PromptStyle.lineHeight
        rule(5, 4)
        for (index, part) in sent.enumerated() {
            let isOpen = opened.contains(index)
            let row = CardPiece.part(part.label, part.titled, part.count, isOpen: isOpen, width: width, height: ThreadStyle.sentRow)
            pieces.append((CGPoint(x: 0, y: y), row.pressed(CardPress("part:\(index)", "\(part.label) \(part.titled), \(part.count)") { editor in
                editor.promptBoard?.look(at: prompt) { look in
                    if look.opened.remove(index) == nil { look.opened.insert(index) }
                }
            })))
            y += row.size.height
            if isOpen, let words = part.words {
                let box = CardPiece.sentWords(words, width: inner - ThreadStyle.labelWidth + ThreadStyle.sentOut)
                // Cut, the rest is on the full page.
                pieces.append((CGPoint(x: PromptStyle.padding + ThreadStyle.labelWidth - ThreadStyle.sentOut, y: y), box.isCut ? box.piece.pressed(
                    CardPress("whole:\(index)", "All of \(part.titled)") { _ = $0.openPage(prompt, at: AnyHashable(RunPart.sent)) }) : box.piece))
                y += box.piece.size.height + 4
            }
        }
        if !rest.isEmpty {
            rule(5, 4)
            for part in rest {
                let row = CardPiece.part(part.label, part.name, part.count, width: width, height: ThreadStyle.sentRow)
                pieces.append((CGPoint(x: 0, y: y), row))
                y += row.size.height
            }
        }
        rule(5, 7)
        pieces.append((CGPoint(x: PromptStyle.padding, y: y), PromptFront.foot(of: prompt, front, notice, isBusy: isBusy, isStop: isBusy, width: inner)))
        height = y + PromptFront.footHeight + PromptFront.bottomPadding
        self.pieces = pieces
    }
}

extension CardPiece {
    static func hairline(width: CGFloat) -> CardPiece {
        CardPiece(size: CGSize(width: width, height: 1)) { rect in
            PromptStyle.border.setFill()
            rect.fill(using: .sourceOver)
        }
    }

    /// "read  examples.md   136": what was done, with what, and what came of it at the far side, its names level with every other row's. One that
    /// opens has a chevron after it.
    static func part(_ label: String, _ name: String, _ count: String, tone: PromptStyle.Tone = .quiet, isDim: Bool = false, isOpen: Bool? = nil, width: CGFloat,
                     height: CGFloat) -> CardPiece {
        let inner = max(0, width - PromptStyle.padding * 2), chevron = isOpen.map { symbol($0 ? "chevron.down" : "chevron.right", size: ThreadStyle.chevronSize) }
        let far = chevron == nil ? 0 : ThreadStyle.foldIndent
        let label = words(label, font: PromptStyle.mono, color: PromptStyle.quiet), end = words(count, font: PromptStyle.mono, color: tone.ink)
        let named = words(name, font: PromptStyle.mono, color: isDim ? PromptStyle.quiet : PromptStyle.ink, width: max(0, inner - ThreadStyle.labelWidth - end.size.width - far - PromptStyle.pieceGap))
        return CardPiece(size: CGSize(width: width, height: height)) { rect in
            @MainActor func draw(_ piece: CardPiece, x: CGFloat) { piece.draw(at: CGPoint(x: rect.minX + x, y: rect.minY + ((height - piece.size.height) / 2).rounded())) }
            draw(label, x: PromptStyle.padding)
            draw(named, x: PromptStyle.padding + ThreadStyle.labelWidth)
            draw(end, x: width - PromptStyle.padding - far - end.size.width)
            if let chevron { draw(chevron, x: width - PromptStyle.padding - 4 - chevron.size.width / 2) }
        }
    }

    /// The first lines of a part's words, small, in a box; cut, a line says there's more.
    static func sentWords(_ words: String, width: CGFloat) -> (piece: CardPiece, isCut: Bool) {
        let style = NSMutableParagraphStyle(), room = max(1, width - ThreadStyle.sentOut * 2)
        (style.minimumLineHeight, style.maximumLineHeight) = (ThreadStyle.sentLineHeight, ThreadStyle.sentLineHeight)
        // No more letters than its lines hold, however long it is.
        let most = ThreadStyle.sentLines * (Int(min(room / 6, 100_000)) + 1), start = words.trimmingCharacters(in: .newlines).prefix(most * 2)
        let text = NSAttributedString(string: String(start), attributes: [.font: ThreadStyle.sentFont, .foregroundColor: PromptStyle.ink, .paragraphStyle: style])
        let tall = text.boundingRect(with: CGSize(width: room, height: .greatestFiniteMagnitude), options: .usesLineFragmentOrigin).height
        let lines = Int((tall / ThreadStyle.sentLineHeight).rounded()), isCut = lines > ThreadStyle.sentLines || start.count < words.trimmingCharacters(in: .newlines).count
        let shown = CGFloat(min(lines, ThreadStyle.sentLines)) * ThreadStyle.sentLineHeight
        let more = NSAttributedString(string: "…", attributes: [.font: ThreadStyle.sentFont, .foregroundColor: PromptStyle.ink, .paragraphStyle: style])
        return (CardPiece(size: CGSize(width: width, height: shown + (isCut ? ThreadStyle.sentLineHeight : 0) + 6)) { rect in
            ThreadStyle.sentFill.setFill()
            NSBezierPath(roundedRect: rect, xRadius: ThreadStyle.sentRadius, yRadius: ThreadStyle.sentRadius).fill()
            text.draw(with: CGRect(x: rect.minX + ThreadStyle.sentOut, y: rect.minY + 3, width: room, height: shown), options: [.usesLineFragmentOrigin])
            if isCut { more.draw(with: CGRect(x: rect.minX + ThreadStyle.sentOut, y: rect.minY + 3 + shown, width: room, height: ThreadStyle.sentLineHeight), options: .usesLineFragmentOrigin) }
        }, isCut)
    }
}
