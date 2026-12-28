import Canvas
import ContextMenus
import DetailPanel
import SwiftUI

// What the person lets an agent do, by their own hand: Land When Green and Re-run Flaky Checks, checked items in a card's menu and in its
// panel. They read and write the same answers as `canvas github allow`.

/// One of the two, for the cards chosen: what its item says, whether it's in effect, and what choosing it does.
@MainActor
struct Allowance: Identifiable {
    enum Kind: String {
        case land, rerun
        @MainActor var title: String { self == .land ? AllowStyle.land : AllowStyle.rerun }
    }
    let kind: Kind
    let title: String
    let isOn: Bool
    /// False while whose account this is isn't known, so nothing can be kept.
    var isEnabled = true
    let choose: @MainActor () -> Void
    nonisolated var id: Kind { kind }

    static func all(for records: [AnyShapeRecord], on board: GitHubBoard) -> [Allowance] {
        let cards = records.compactMap { GitHubLink(card: $0) }
        guard !cards.isEmpty, cards.count == records.count else { return [] }
        return [land(cards, on: board), rerun(cards, on: board)].compactMap { $0 }
    }

    /// For pull requests' cards and stacks' where a yes could count. It's checked while the next of each may still be landed, though one above
    /// has moved, so it never reads as off while an agent may merge. Choosing it covers the commits the cards show now; choosing it while it's
    /// checked takes the yes back.
    private static func land(_ cards: [GitHubLink], on board: GitHubBoard) -> Allowance? {
        let landings = cards.compactMap { Landing($0, on: board) }.filter(\.takesYes)
        guard landings.count == cards.count else { return nil }
        let isOn = landings.allSatisfy(\.landsNext)
        let note = landings.contains { $0.answer == .paused } ? AllowStyle.paused : landings.contains(where: \.hasNewCommits) ? AllowStyle.newCommits : nil
        let yeses = landings.map(\.yes)
        return Allowance(kind: .land, title: titled(AllowStyle.land, note), isOn: isOn) {
            for (landing, yes) in zip(landings, yeses) { landing.set(isOn ? .never : .yes(yes), byAgent: false) }
        }
    }

    /// For any of the kit's cards: the answer is the board's, for every repository on it.
    private static func rerun(_ cards: [GitHubLink], on board: GitHubBoard) -> Allowance {
        let answers = cards.compactMap(\.repo).map(board.rerunning)
        let isOn = answers.allSatisfy { if case .yes = $0 { true } else { false } }
        let now = board.hub.now
        let note = answers.contains(.paused) ? AllowStyle.paused : nil
        return Allowance(kind: .rerun, title: titled(AllowStyle.rerun, note), isOn: isOn, isEnabled: board.hub.viewer != nil) {
            board.setRerunning(isOn ? .never : .yes(RerunYes(at: now)), repository: nil)
        }
    }

    private static func titled(_ title: String, _ note: String?) -> String { note.map { "\(title) (\($0))" } ?? title }
}

@MainActor
enum AllowStyle {
    static let land = "Land When Green"
    static let rerun = "Re-run Flaky Checks"
    static let paused = "Paused"
    static let newCommits = "New Commits"
    static let spacing: CGFloat = 6
}

/// Where the two go in a card's menu: after the kind's own items.
enum AgentMenuGroup {}
extension AgentMenuGroup: MenuGroup {
    static var order: Order<Self> { .after(ShapeMenuGroup.self) }
}

/// The panel's tab of what an agent may do with a card.
enum AgentTab {}
extension AgentTab: DetailTab {
    static var title: String { "Agent" }
}

private struct AllowSection: View {
    let record: AnyShapeRecord
    let board: GitHubBoard

    var body: some View {
        // Observed: an answer written or taken back, and what GitHub says.
        _ = (board.revision, board.hub.revision)
        return VStack(alignment: .leading, spacing: AllowStyle.spacing) {
            ForEach(Allowance.all(for: [record], on: board)) { allowance in
                Toggle(allowance.title, isOn: Binding(get: { allowance.isOn }, set: { _ in allowance.choose() }))
                    .disabled(!allowance.isEnabled)
            }
        }
    }
}

extension PluginRegistrar {
    /// Land When Green and Re-run Flaky Checks, in the menu and the panel of the kit's cards.
    mutating func personsAnswers() {
        forShapes(adopting: .gitHubCards) { cards in
            cards.contextMenuForCanvas {
                MenuItems(in: AgentMenuGroup.self, id: "github-allow") { subject in
                    let records = subject.shapes.compactMap { subject.editor.document[$0] }
                    for allowance in subject.editor.gitHub.map({ Allowance.all(for: records, on: $0) }) ?? [] where allowance.isEnabled {
                        MenuItem<MenuSubject>(allowance.title, in: AgentMenuGroup.self, id: allowance.kind.rawValue, isChecked: { _ in allowance.isOn },
                                              stepName: allowance.kind.title) { _, _ in allowance.choose() }
                    }
                }
            }
            cards.details {
                DetailSection(in: AgentTab.self, when: { GitHubLink(card: $0) != nil }) { $record in
                    if let board = $record.service(GitHubBoard.self) { AllowSection(record: record, board: board) }
                }
                .enabledWhileReadOnly()
            }
        }
    }
}
