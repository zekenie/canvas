import Foundation

/// A page as its folder has it now, with its pulls found in it again: Claude Code sees only text, so where a pull's lines are is told by what was
/// last agreed of the page (`WrittenFile`) and a diff. Lines still there, wherever they went, are the pull's; lines reworded, or with others among
/// them, are asked about; and where nothing of them is left the pull is gone.
public struct PulledBack {
    private struct Place {
        let pull: String
        /// Where its lines are in the folder's text, UTF-16; empty, where they would go, for a pull that came to nothing.
        let range: Range<Int>
        /// Whether its marker is on a line of its own.
        let isBlock: Bool
        /// What became of its lines; nil where nothing did.
        var change: PullChange?
        /// For a place with nothing in it, the spaces its marker had on each side, written back in place of `range`.
        var around: (before: String, after: String)? = nil
        /// The blanks before a block's marker on its line, put back before it.
        var indent = ""

        /// Where its lines are: nowhere, after the space before it, for one that has none.
        var span: Range<Int> {
            guard let around else { return range }
            let at = min(range.lowerBound + around.before.utf16.count, range.upperBound)
            return at..<at
        }
    }

    private let text: NSString
    private let ending: String
    /// Those still in the text, in order.
    private var places: [Place] = []
    /// The lines the folder has that weren't there before.
    private var newLines: Set<Int> = []
    /// The board's page's values in front matter, written and read quoted.
    private let front: FrontValues

    /// `text` is the folder's. `known` is what was agreed, its pulls at `spans`, and `page` the board's, with its markers.
    public init(_ text: String, known: String, spans: [PulledSpan], page: String) {
        let front = FrontValues(of: page), page = front.plain(page), text = front.plain(text)
        self.front = front
        let old = Lines(front.plain(known)), new = Lines(text)
        self.text = new.text
        ending = SourceLines.end(of: text)
        let match = LineMatch(from: old.words, to: new.words)
        // One that only moved was there before.
        var gone = Dictionary(old.words.indices.filter { match.new[$0] == nil }.map { (old.words[$0], 1) }, uniquingKeysWith: +)
        newLines = Set(new.words.indices.filter { line in
            guard match.old[line] == nil, !new.isBlank(line) else { return false }
            guard let left = gone[new.words[line]], left > 0 else { return true }
            gone[new.words[line]] = left - 1
            return false
        })
        guard !spans.isEmpty else { return }
        var finder = Finder(old: old, new: new, match: match)
        // Each is what the marker in its turn wrote; where the board's have changed since, the next of its own.
        var markers = PullMarker.all(in: page), found: [(span: PulledSpan, isBlock: Bool, indent: String)] = []
        for span in spans {
            guard let index = markers.firstIndex(where: { $0.id == span.pull }) else { continue }
            let marker = markers.remove(at: index)
            let indent = marker.line.map { (page as NSString).substring(with: NSRange($0.lowerBound..<marker.range.lowerBound)) }
            found.append((span, marker.line != nil, indent ?? ""))
        }
        // The surest first: what they are found in no other is.
        var places: [Int: Place] = [:]
        for step in Finder.Step.allCases {
            for (index, pull) in found.enumerated() where places[index] == nil {
                places[index] = finder.find(pull.span, isBlock: pull.isBlock, step).map {
                    Place(pull: pull.span.pull, range: $0.range, isBlock: pull.isBlock, change: $0.change, around: $0.around, indent: pull.indent)
                }
            }
        }
        // Two that came to nothing in one place are in the order the page has them.
        self.places = places.sorted { ($0.value.range.lowerBound, $0.value.range.upperBound, $0.key) < ($1.value.range.lowerBound, $1.value.range.upperBound, $1.key) }.map(\.value)
        newLines.subtract(finder.kept)
    }

    /// What was reworded, in order, each to be asked about.
    public var changes: [PullChange] { places.compactMap(\.change) }

    /// Where the pulls' lines are in the folder's text.
    public var spans: [PulledSpan] { places.map { PulledSpan(pull: $0.pull, range: $0.span) } }

    /// The page for the board, each pull's marker in place of its lines but for those of `typed`, whose lines stay as they are; and which of its
    /// lines are new.
    public func page(typed: Set<String> = []) -> (text: String, newLines: Set<Int>) {
        let written = NSMutableString()
        var at = 0, moved: [(from: Int, by: Int)] = [], hidden = Set<Int>()
        let starts = SourceLines.ranges(in: text).map(\.lowerBound)
        func line(at offset: Int) -> Int { (starts.firstIndex { $0 > offset } ?? starts.count) - 1 }
        for place in places {
            let lines = line(at: place.range.lowerBound)...line(at: place.range.upperBound)
            // What was asked about has been seen.
            if place.change != nil { hidden.formUnion(lines) }
            guard !typed.contains(place.pull), place.range.lowerBound >= at else { continue }
            written.append(text.substring(with: NSRange(at..<place.range.lowerBound)))
            written.append(place.indent + (place.around?.before ?? "") + PullMarker.text(place.pull) + (place.around?.after ?? ""))
            if place.isBlock, place.range.isEmpty, place.range.lowerBound < text.length {
                written.append(ending)
                moved.append((lines.lowerBound, 1))
            } else if place.isBlock {
                hidden.formUnion(lines)
                moved.append((lines.upperBound + 1, 1 - lines.count))
            }
            at = place.range.upperBound
        }
        written.append(text.substring(from: at))
        let marked = newLines.subtracting(hidden).map { line in moved.reduce(line) { $1.from <= line ? $0 + $1.by : $0 } }
        return (front.quoted(written as String), Set(marked))
    }

    /// A text's lines, without their ends.
    fileprivate struct Lines {
        let text: NSString
        let ranges: [Range<Int>]
        let words: [String]

        init(_ text: String) {
            self.text = text as NSString
            ranges = SourceLines.ranges(in: self.text)
            words = ranges.map { [text = self.text] in text.substring(with: NSRange($0)) }
        }

        func isBlank(_ line: Int) -> Bool { words[line].allSatisfy(\.isWhitespace) }
        func line(at offset: Int) -> Int { (ranges.firstIndex { $0.lowerBound > offset } ?? ranges.count) - 1 }
        /// From the start of the first of some lines to the end of the last.
        func range(of lines: Range<Int>) -> Range<Int> { ranges[lines.lowerBound].lowerBound..<ranges[lines.upperBound - 1].upperBound }
    }
}

/// Finds one pull's lines in the new text.
private struct Finder {
    /// How sure a find is: still in its place, whole somewhere else, or only partly there.
    enum Step: CaseIterable { case same, moved, changed }
    typealias Found = (range: Range<Int>, change: PullChange?, around: (before: String, after: String)?)

    let old: PulledBack.Lines
    let new: PulledBack.Lines
    let match: LineMatch
    /// Lines of the new text that are a pull's.
    private var taken: Set<Int> = []
    /// Those of them that are as they were.
    private(set) var kept: Set<Int> = []

    init(old: PulledBack.Lines, new: PulledBack.Lines, match: LineMatch) {
        (self.old, self.new, self.match) = (old, new, match)
    }

    mutating func find(_ span: PulledSpan, isBlock: Bool, _ step: Step) -> Found? {
        let first = old.line(at: span.range.lowerBound), lines = first..<old.line(at: span.range.upperBound) + 1
        if isBlock { return span.range.isEmpty ? empty(before: first, step) : block(lines, of: span.pull, step) }
        return inSentence(span, lines, step)
    }

    private func isFree(_ line: Int) -> Bool { match.old[line] == nil && !taken.contains(line) }

    private mutating func keep(_ lines: Range<Int>) {
        taken.formUnion(lines)
        kept.formUnion(lines)
    }

    /// A pull that came to nothing has only a place: after the line it was after.
    private func empty(before line: Int, _ step: Step) -> Found? {
        guard step == .same else { return nil }
        let gap = match.gap(around: line..<line)
        let at = match.new.indices.contains(line) && match.new[line] == gap.upperBound && (line == 0 || match.new[line - 1] == nil) ? gap.upperBound : gap.lowerBound
        let start = at < new.ranges.count ? new.ranges[at].lowerBound : new.text.length
        return (start..<start, nil, nil)
    }

    private mutating func block(_ lines: Range<Int>, of pull: String, _ step: Step) -> Found? {
        switch step {
        case .same:
            guard let found = match.whole(lines) else { return nil }
            keep(found)
            return (new.range(of: found), nil, nil)
        case .moved:
            guard let found = whole(lines) else { return nil }
            keep(found)
            return (new.range(of: found), nil, nil)
        case .changed:
            guard let found = remains(of: lines) else { return nil }
            taken.formUnion(found)
            let changed = found.filter { line in match.old[line].map { !lines.contains($0) } ?? true }
            return (new.range(of: found), PullChange(pull, lines: found.map { new.words[$0] }, changed: Set(changed.map { $0 - found.lowerBound })), nil)
        }
    }

    /// The lines one after another among what's new, nearest to where they were.
    private func whole(_ lines: Range<Int>) -> Range<Int>? {
        let words = old.words[lines], near = match.gap(around: lines).lowerBound
        guard new.words.count >= words.count, lines.contains(where: { !old.isBlank($0) }) else { return nil }
        let starts = (0...new.words.count - words.count).filter { start in
            new.words[start] == words.first && new.words[start..<start + words.count] == words
                && (start..<start + words.count).allSatisfy { isFree($0) || match.old[$0].map(lines.contains) == true }
        }
        return starts.min { abs($0 - near) < abs($1 - near) }.map { $0..<$0 + words.count }
    }

    /// What is left of lines that were reworded, or had others put among them.
    private func remains(of lines: Range<Int>) -> Range<Int>? {
        let gap = match.gap(around: lines), own = lines.compactMap { match.new[$0] }, hasBlank = lines.contains(where: old.isBlank)
        func isOpen(_ line: Int) -> Bool { gap.contains(line) && isFree(line) && (hasBlank || !new.isBlank(line)) }
        if let first = own.first, let last = own.last {
            // As many more at each end as were reworded there, and any of its own that moved.
            let words = Set(old.words[lines])
            var found = first..<last + 1
            var spare = lines.prefix { match.new[$0] == nil }.count
            while isOpen(found.lowerBound - 1), spare > 0 || words.contains(new.words[found.lowerBound - 1]) {
                found = found.lowerBound - 1..<found.upperBound
                spare -= 1
            }
            spare = lines.reversed().prefix { match.new[$0] == nil }.count
            while isOpen(found.upperBound), spare > 0 || words.contains(new.words[found.upperBound]) {
                found = found.lowerBound..<found.upperBound + 1
                spare -= 1
            }
            return found
        }
        // None of them is there: the lines in their place that are most like them, if any is.
        var runs: [Range<Int>] = []
        for line in gap where isOpen(line) {
            if let last = runs.last, last.upperBound == line { runs[runs.count - 1] = last.lowerBound..<line + 1 } else { runs.append(line..<line + 1) }
        }
        let said = Self.words(old.words[lines])
        let likely = runs.map { (run: $0, score: said.intersection(Self.words(new.words[$0])).count) }.max { $0.score < $1.score }
        guard let likely, likely.score > 0 || runs.count == 1 else { return nil }
        // The typed lines right before them and after them that were reworded too aren't theirs.
        func typed(_ line: Int) -> Bool { old.words.indices.contains(line) && match.new[line] == nil && !old.isBlank(line) }
        var found = likely.run, line = lines.lowerBound - 1
        while typed(line), found.count > lines.count {
            found = found.lowerBound + 1..<found.upperBound
            line -= 1
        }
        line = lines.upperBound
        while typed(line), found.count > lines.count {
            found = found.lowerBound..<found.upperBound - 1
            line += 1
        }
        return found
    }

    private static func words(_ lines: ArraySlice<String>) -> Set<String> {
        Set(lines.flatMap { $0.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) })
    }

    // MARK: In a sentence

    private mutating func inSentence(_ span: PulledSpan, _ lines: Range<Int>, _ step: Step) -> Found? {
        let start = old.ranges[lines.lowerBound].lowerBound
        func found(_ line: Int) -> Found {
            (span.range.lowerBound - start + new.ranges[line].lowerBound..<span.range.upperBound - start + new.ranges[line].lowerBound, nil, nil)
        }
        switch step {
        case .same: return match.whole(lines).map { found($0.lowerBound) }
        case .moved:
            guard let whole = whole(lines) else { return nil }
            keep(whole)
            return found(whole.lowerBound)
        case .changed:
            // A value of several lines is told only whole.
            guard lines.count == 1 else { return nil }
            let words = Words(old.words[lines.lowerBound], around: span.range.lowerBound - start..<span.range.upperBound - start)
            let line = match.gap(around: lines).filter(isFree).map { ($0, words.match(new.words[$0])) }.max { $0.1.score < $1.1.score }
            guard let (line, found) = line, let place = found.place else { return nil }
            let from = new.ranges[line].lowerBound, range = place.lowerBound + from..<place.upperBound + from
            return (range, found.isChanged ? PullChange(span.pull, lines: [new.text.substring(with: NSRange(range))], changed: [0]) : nil, found.around)
        }
    }
}

/// A line with a pulled value in it, word by word.
private struct Words {
    typealias Match = (score: Int, place: Range<Int>?, isChanged: Bool, around: (before: String, after: String)?)

    private let words: [String]
    /// Which of them are the value.
    private let value: Range<Int>
    /// What's on each side of it.
    private let sides: (before: String, after: String)

    init(_ line: String, around value: Range<Int>) {
        let line = line as NSString
        sides = (line.substring(to: value.lowerBound), line.substring(from: value.upperBound))
        let before = Self.split(line.substring(to: value.lowerBound)), own = Self.split(line.substring(with: NSRange(value)))
        words = before + own + Self.split(line.substring(from: value.upperBound))
        self.value = before.count..<before.count + own.count
    }

    /// How much of it another line has, and where the value is in that, UTF-16: nil where it's gone.
    func match(_ line: String) -> Match {
        if value.isEmpty { return emptyPlace(in: line) }
        let new = Self.split(line), match = LineMatch(from: words, to: new), score = match.new.count { $0 != nil }
        var ends = [0]
        for word in new { ends.append(ends.last! + word.utf16.count) }
        func place(_ range: Range<Int>) -> Range<Int> { ends[range.lowerBound]..<ends[range.upperBound] }
        if let whole = match.whole(value) { return (score, place(whole), false, nil) }
        let gap = match.gap(around: value)
        // Only where what was on each side of it still is, or it's anyone's guess.
        let isHeld = (value.lowerBound == 0 || match.new[value.lowerBound - 1] != nil) && (value.upperBound == words.count || match.new[value.upperBound] != nil)
        let own = Array(words[value])
        if new.count >= own.count, let start = (0...new.count - own.count).first(where: { start in
            Array(new[start..<start + own.count]) == own && (start..<start + own.count).allSatisfy { match.old[$0] == nil }
        }) { return (score, place(start..<start + own.count), false, nil) }
        return (score, isHeld && !gap.isEmpty ? place(gap) : nil, true, nil)
    }

    /// Where a value of nothing is in another line: found by the words on each side of it, however the spaces went. It stays between them,
    /// or beside the one that's left; words written there are asked about, as are those between the nearest that are left.
    private func emptyPlace(in line: String) -> Match {
        func solid(_ text: String) -> [(word: String, at: Range<Int>)] {
            var at = 0
            return Self.split(text).compactMap { word in
                defer { at += word.utf16.count }
                return word.allSatisfy(\.isWhitespace) ? nil : (word, at..<at + word.utf16.count)
            }
        }
        let before = solid(sides.before), after = solid(sides.after), new = solid(line)
        let match = LineMatch(from: (before + after).map(\.word), to: new.map(\.word))
        let score = match.new.count { $0 != nil }
        // A line with only the value on it has nothing to be found by.
        guard score > 0 else { return (0, nil, false, nil) }
        let left = before.indices.last { match.new[$0] != nil }, right = after.indices.first { match.new[before.count + $0] != nil }
        let lower = left.flatMap { match.new[$0] } ?? -1, upper = right.flatMap { match.new[before.count + $0] } ?? new.count
        let isBesideLeft = before.isEmpty || left == before.count - 1, isBesideRight = after.isEmpty || right == 0
        let written = lower + 1..<max(lower + 1, upper)
        if !written.isEmpty, isBesideLeft == isBesideRight { return (score, new[written.lowerBound].at.lowerBound..<new[written.upperBound - 1].at.upperBound, true, nil) }
        // The spaces between the two words it goes between, the side that's left where only one is.
        let onLeft = isBesideLeft || !isBesideRight && left != nil
        let from = onLeft ? (lower < 0 ? 0 : new[lower].at.upperBound) : (upper == 0 ? 0 : new[upper - 1].at.upperBound)
        let next = onLeft ? lower + 1 : upper
        let to = next < new.count ? new[next].at.lowerBound : line.utf16.count
        let spaces = (before: String(sides.before.reversed().prefix(while: \.isWhitespace).reversed()), after: String(sides.after.prefix(while: \.isWhitespace)))
        return (score, from..<max(from, to), false, spaces)
    }

    /// Letters together, digits together, spaces together, and anything else by itself.
    private static func split(_ text: String) -> [String] {
        func kind(_ character: Character) -> Int { character.isLetter ? 0 : character.isNumber ? 1 : character.isWhitespace ? 2 : 3 }
        var words: [String] = [], last = 3
        for character in text {
            let next = kind(character)
            if next == last, next != 3 { words[words.count - 1].append(character) } else { words.append(String(character)) }
            last = next
        }
        return words
    }
}
