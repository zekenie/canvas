import SwiftUI

/// Every answer an agent goes by, on this Mac, each taken back with its button: part of the kit's Settings pane.
struct StandingAnswers: View {
    let hub: GitHubHub

    var body: some View {
        // Observed: an answer written or taken back while the pane is open.
        _ = hub.revision
        let entries = hub.answers.all()
        return Group {
            if !entries.isEmpty {
                Section(StandingAnswersStyle.title) {
                    ForEach(Array(entries.enumerated()), id: \.offset) { _, entry in
                        let (what, said) = (StandingAnswersStyle.what(entry), StandingAnswersStyle.said(entry))
                        LabeledContent {
                            Button(StandingAnswersStyle.takeBack) { hub.takeBack(entry) }
                                .accessibilityLabel("\(StandingAnswersStyle.takeBack), \(what), \(said)")
                        } label: {
                            Text(what)
                            Text(said)
                        }
                    }
                }
            }
        }
    }
}

enum StandingAnswersStyle {
    static let title = "Agents"
    static let takeBack = "Take Back"
    static let untitled = "Untitled"

    /// What was answered about.
    static func what(_ entry: Answers.Entry) -> String {
        switch entry.about {
        case .landing(let card): "Land \(card)"
        case .rerunning(let repository): "Re-run checks in \(repository ?? "every repository")"
        }
    }

    /// The answer, the board it's for, and whose account.
    static func said(_ entry: Answers.Entry) -> String {
        let answer: String = switch entry.said {
        case .land(let answer): word(answer)
        case .rerun(let answer): word(answer)
        }
        return [answer, entry.boardName.isEmpty ? untitled : entry.boardName, entry.account].joined(separator: " · ")
    }

    private static func word<Yes>(_ answer: Answer<Yes>) -> String {
        switch answer {
        case .never: ""
        case .yes: "Yes"
        case .no: "No"
        case .paused: "Paused"
        }
    }
}
