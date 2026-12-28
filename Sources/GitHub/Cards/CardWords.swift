// What a card says, in words alone: what VoiceOver hears and the panel lists, made from the same face the card is drawn from, so none says what
// another doesn't.

extension CardFace.Line {
    /// "Waiting on priya, 2 days"; "lena #431, 3 comments, +836 −41".
    var spoken: String {
        let said = comments.map { $0 == 1 ? "1 comment" : "\($0) comments" }
        let words = words.split(separator: " ").joined(separator: " ")
        return [words, said, trailing].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

extension CardFace.Row {
    /// "Switch accounts to the new login, #451, Approved, migrations failed, next to merge". One with no title yet goes by its number.
    var spoken: String {
        [title, title == name.short ? "" : name.short, words, checks?.spoken ?? "", place == .next ? CardWords.next : ""].filter { !$0.isEmpty }
            .joined(separator: ", ")
    }
}

extension CardFace.Found {
    /// "Refunds fail on partial orders, shop#431, open pull request".
    var spoken: String { [title, title == name.short ? "" : name.short, words].filter { !$0.isEmpty }.joined(separator: ", ") }
}

extension CardFace {
    /// Everything the card says, in the order it's read: its title, its lines, the last behind an agent's where there is one, and what that says.
    /// A stack's rows, and what a search found, are heard one by one.
    var spoken: [String] {
        let shown = says == nil || lines.count < CardWords.mostLines ? lines : Array(lines.dropLast())
        return [title, note].compactMap { $0 } + shown.map(\.spoken) + (says.map { [$0] } ?? []) + (isWaiting && lines.isEmpty ? [CardWords.waiting] : [])
    }

    /// What it is besides: whether it's the person's turn, which only its paper says.
    var spokenState: String? { tone == .bright ? CardWords.yourTurn : nil }
}

enum CardWords {
    /// To VoiceOver, after what the card is; and on a line of its own, in the panel.
    static let yourTurn = "your turn"
    static let turn = "Your turn"
    static let waiting = "Loading"
    /// Of the lowest of a stack still open.
    static let next = "next to merge"
    /// The rows of a card an agent's line can cover the last of.
    static let mostLines = 3
}
