import Foundation

// What the rest of GitHub's pages are called, and the symbols that say so.

extension ItemName {
    /// What it is, in a word. A branch's link may be a folder's, which only GitHub knows.
    func word(_ facts: ItemFacts?) -> String {
        switch thing {
        case .issue: "issue"
        case .commit: "commit"
        case .tree: facts?.entries == nil ? "branch" : "folder"
        case .file: "file"
        case .release: "release"
        case .run: "run"
        case .account: "account"
        case .page: "page"
        }
    }

    /// The symbol that says what it is.
    func symbol(_ facts: ItemFacts?) -> String {
        switch thing {
        case .issue: "smallcircle.filled.circle"
        case .commit: "circle.and.line.horizontal"
        case .tree: facts?.entries == nil ? "arrow.triangle.branch" : "folder"
        case .file: "doc.text"
        case .release: "tag"
        case .run: "play.circle"
        case .account: facts?.repositories == nil ? "person" : "building.2"
        case .page: "link"
        }
    }

    /// What it's called where its kind is said: "Issue".
    func label(_ facts: ItemFacts?) -> String {
        switch thing {
        case .run: "Workflow Run"
        case .account: facts?.repositories == nil ? "Person" : "Organization"
        default: word(facts).capitalized
        }
    }
}
