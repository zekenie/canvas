import Canvas

/// Where the cards' faces come from: for everything that shows one (its drawing, its pill, its panel, VoiceOver), so a card nobody can say
/// anything of yet is the same card everywhere. The app's is what the hub knows; a test's or a picture's says what it likes.
public struct CardFaces: Sendable {
    let known: @MainActor @Sendable (AnyShapeRecord, GitHubBoard?) -> CardFace?

    public init(_ known: @escaping @MainActor @Sendable (AnyShapeRecord, GitHubBoard?) -> CardFace?) { self.known = known }

    /// What GitHub said, as the editor's reading of the hub has it.
    public static let known = CardFaces { record, board in board?.face(of: record) }

    /// What the card of `record` says; before anything is known, only what the board keeps of it, dim, with bars for the rest.
    @MainActor
    func face(of record: AnyShapeRecord, _ board: GitHubBoard?) -> CardFace {
        known(record, board) ?? CardFace(title: Self.kept(record), isWaiting: true)
    }

    private static func kept(_ record: AnyShapeRecord) -> String? {
        let title = record.typed(as: PullRequestCard.self)?.props.headline ?? record.typed(as: StackCard.self)?.props.heading
            ?? record.typed(as: ItemCard.self)?.props.keptTitle
        return title.flatMap { $0.isEmpty ? nil : $0 }
    }
}

extension ItemCard {
    /// What the board keeps of what it's called.
    var keptTitle: String? { link?.ownTitle ?? (headline.isEmpty ? nil : headline) }
}
