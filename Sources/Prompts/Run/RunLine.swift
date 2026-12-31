import Foundation

/// The runs under way in the app, in the order they were pressed. Four go at a time (`ModelTurns.runs`); each of the rest says how many are
/// before it. One for every editor of the app, as the four are.
@MainActor
final class RunLine {
    static let atATime = 4

    private struct Follower {
        weak var runner: PromptRunner?
    }

    private var tickets: [UUID] = []
    private var followers: [Follower] = []

    func follow(_ runner: PromptRunner) {
        followers.removeAll { $0.runner == nil }
        followers.append(Follower(runner: runner))
    }

    func join() -> UUID {
        let ticket = UUID()
        tickets.append(ticket)
        return ticket
    }

    /// How many are before a run; nil for one that has left.
    func place(of ticket: UUID) -> Int? { tickets.firstIndex(of: ticket) }

    func leave(_ ticket: UUID) {
        guard let index = tickets.firstIndex(of: ticket) else { return }
        tickets.remove(at: index)
        for follower in followers { follower.runner?.lineMoved() }
    }
}
