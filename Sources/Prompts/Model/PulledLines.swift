import Canvas

/// A file's pulls, written out as what each last came to: a line each where a marker is on its own, commas between in a sentence. A pull
/// that never came to anything leaves nothing.
public struct PulledLines: PulledText {
    public let kept: KeptPulls

    public init(_ kept: KeptPulls) { self.kept = kept }

    public func writtenOut(_ text: String, of page: ShapeID) -> String {
        let front = FrontValues(of: text), written = WrittenPulls(front.plain(text)) { kept[$0.id, on: page]?.map(\.text) ?? [] }
        return front.quoted(written.text, spans: written.spans)
    }
}

extension PullAnswer? {
    /// What a page says in place of a pull's lines, where it has none: a note's name in braces, that there are none, or that they're being
    /// read; nil where it has lines, or only its mistake to say. `name` is what the pull's note is called, nil for any other formula.
    func quiet(name: String?) -> String? {
        switch self {
        case .nothing(let words)?: words
        case .mistake(_, let last)?: last.allSatisfy(\.text.isEmpty) ? name.map(PullWords.named) : nil
        case .waiting(let lines)?: lines.isEmpty ? PullWords.reading : nil
        case .lines?: nil
        case nil: PullWords.reading
        }
    }
}

/// What's said of a pull that has no lines.
enum PullWords {
    static let reading = "reading…"
    /// A value in a sentence that has a mistake, and never had another.
    static let none = "…"
    /// What's shown for a note with nothing to say, and what's typed for one.
    static func named(_ name: String) -> String { "{{\(name)}}" }
}

/// Pages' pulls as the pages show them: what everything that shows a page's words, or says them, turns them into words by. What's written to
/// disk and what Claude is sent have only lines (`GuardedPulls`), and nothing of a pull that has none.
public struct ShownPulls: PulledText, Equatable {
    /// What each page's pulls came to, and what the notes they take their words from are called, by the pulls' ids.
    var answers: [ShapeID: [String: PullAnswer]] = [:]
    var names: [ShapeID: [String: String]] = [:]

    /// A line each.
    private func lines(of pull: String, on page: ShapeID) -> [String] {
        let answer = answers[page]?[pull]
        if let quiet = answer.quiet(name: names[page]?[pull]) { return [quiet] }
        return answer.map(\.lines).flatMap { $0.isEmpty ? nil : $0.map(\.text) } ?? [PullWords.none]
    }

    func written(_ text: String, of page: ShapeID) -> WrittenPulls { WrittenPulls(text) { lines(of: $0.id, on: page) } }

    public func writtenOut(_ text: String, of page: ShapeID) -> String { written(text, of: page).text }

    /// The same of words out of one of its lines, a heading's or a field's.
    public func said(_ words: String, of page: ShapeID) -> String { saying(words, of: page).text }

    func saying(_ words: String, of page: ShapeID) -> WrittenPulls { WrittenPulls(saying: words) { lines(of: $0.id, on: page) } }
}
