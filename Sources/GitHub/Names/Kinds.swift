import Canvas
import CanvasRPC
import CoreGraphics
import Foundation
import Mentions

// The kinds that stand for something on GitHub, and what a board keeps of each: where it is, which one it is, and the few words that are nobody's to ask GitHub for (a
// person's heading, an agent's line). Never a fact: whose turn it is, what the checks say and who wrote it are GitHub's, asked for while the
// board is open (Hub) and drawn over what's here.

/// What an agent wrote about a card that GitHub can't say, and what it was true of (`saysAbout`), so it goes when that changes.
public protocol CarriesLine: BoxShapeProps {
    var says: String? { get set }
    var saysAbout: String? { get set }
}

/// The most letters of an agent's line a card has room for, on one line.
public let mostSaid = 48

extension CarriesLine {
    static var saysDescription: String {
        "One line GitHub can't say, when it changes what someone does next. It shows while what saysAbout names is still so."
    }
    static var saysAboutDescription: String {
        "What the line is about: a card's or a row's `about` token, copied from `canvas github`; up to three, a space between."
    }
}

/// An agent's line: one line, at most `mostSaid` letters.
let saysSchema: JSONObject = ["maxLength": .number(Double(mostSaid)), "pattern": "^[^\\n\\r]*$", "examples": ["#440 already used migration 0142"]]
let saysAboutSchema: JSONObject = ["pattern": .string("^\(AboutToken.pattern)( \(AboutToken.pattern)){0,2}$"), "examples": ["451@9c1d2ef;9217"]]

/// A pull request, by its name.
public struct PullRequestCard: CarriesLine {
    public static let kind: ShapeKind = "pull-request"
    public static let properties = Properties<PullRequestCard>(title: "Pull Request") {
        Property("frame", \.frame).required()
        Property("pull", \.pull).description("Which one: owner/name#number, as GitHub spells it.")
        Property("headline", \.headline).readOnly().description("Its title on GitHub when the card was last written. The app fills it in.")
        Property("says", \.says).keywords(saysSchema).description(saysDescription)
        Property("saysAbout", \.saysAbout).keywords(saysAboutSchema).description(saysAboutDescription)
        Property("drawn", \.drawn).keywords(["pattern": "^[0-9a-f]{7,40}$", "examples": ["9c1d2ef"]])
            .description("The commit what's drawn inside it shows.")
    }
    public var frame: CGRect
    /// Nil only while it's being named, before there is one.
    public var pull: PullName?
    public var headline: String
    public var says: String?
    public var saysAbout: String?
    public var drawn: String?

    public init(frame: CGRect = .zero, pull: PullName? = nil, headline: String = "", says: String? = nil, saysAbout: String? = nil, drawn: String? = nil) {
        self.frame = frame
        self.pull = pull
        self.headline = headline
        self.says = says
        self.saysAbout = saysAbout
        self.drawn = drawn
    }
    public init() { self.init(frame: .zero) }
}

/// A stack of pull requests, each based on the one below it, by one of them.
public struct StackCard: CarriesLine {
    public static let kind: ShapeKind = "stack"
    public static let properties = Properties<StackCard>(title: "Stack") {
        Property("frame", \.frame).required()
        Property("of", \.of).description("Which one: a pull request in it, the lowest when it was made, then \"stack\": owner/name#number stack.")
        Property("heading", \.heading).description("What the stack is for, in a word or two. GitHub has no name for one.")
        Property("says", \.says).keywords(saysSchema).description(saysDescription)
        Property("saysAbout", \.saysAbout).keywords(saysAboutSchema).description(saysAboutDescription)
    }
    public var frame: CGRect
    public var of: StackName?
    public var heading: String
    public var says: String?
    public var saysAbout: String?

    public init(frame: CGRect = .zero, of: StackName? = nil, heading: String = "", says: String? = nil, saysAbout: String? = nil) {
        self.frame = frame
        self.of = of
        self.heading = heading
        self.says = says
        self.saysAbout = saysAbout
    }
    public init() { self.init(frame: .zero) }
}

/// A repository, by its name.
public struct RepositoryCard: CarriesLine {
    public static let kind: ShapeKind = "repository"
    public static let properties = Properties<RepositoryCard>(title: "Repository") {
        Property("frame", \.frame).required()
        Property("repo", \.repo).description("Which one: owner/name, as GitHub spells it.")
        Property("says", \.says).keywords(saysSchema).description(saysDescription)
        Property("saysAbout", \.saysAbout).keywords(saysAboutSchema).description(saysAboutDescription)
    }
    public var frame: CGRect
    public var repo: RepoName?
    public var says: String?
    public var saysAbout: String?

    public init(frame: CGRect = .zero, repo: RepoName? = nil, says: String? = nil, saysAbout: String? = nil) {
        self.frame = frame
        self.repo = repo
        self.says = says
        self.saysAbout = saysAbout
    }
    public init() { self.init(frame: .zero) }
}

/// A search of GitHub's pull requests and issues, by what's searched for. What it finds is GitHub's, and never here.
public struct SearchCard: BoxShapeProps {
    public static let kind: ShapeKind = "github-search"
    public static let properties = Properties<SearchCard>(title: "Search") {
        Property("frame", \.frame).required()
        Property("query", \.query).description("What's searched for, in GitHub's own syntax: is:open label:incident (org:acme OR author:@me).")
    }
    public var frame: CGRect
    /// Nil only while it's being typed, before there is one.
    public var query: SearchText?

    public init(frame: CGRect = .zero, query: SearchText? = nil) {
        self.frame = frame
        self.query = query
    }
    public init() { self.init(frame: .zero) }
}

/// Anything else with a page on github.com, by its link: an issue, a commit, a branch, a file, a release, a workflow run, a person.
public struct ItemCard: BoxShapeProps {
    public static let kind: ShapeKind = "github-item"
    public static let properties = Properties<ItemCard>(title: "GitHub Item") {
        Property("frame", \.frame).required()
        Property("link", \.link).description("Which one: a link to an issue, a commit, a branch, a file, a release, a run, a person or any other page "
            + "of github.com. A pull request, a stack, a repository and a search have kinds of their own.")
        Property("headline", \.headline).readOnly().description("What GitHub called it when the card was last written. The app fills it in.")
    }
    public var frame: CGRect
    /// Nil only for one a program made without saying.
    public var link: ItemName?
    public var headline: String

    public init(frame: CGRect = .zero, link: ItemName? = nil, headline: String = "") {
        self.frame = frame
        self.link = link
        self.headline = headline
    }
    public init() { self.init(frame: .zero) }
}

/// The one field everything of GitHub's is asked for in: a link, or words. It becomes the card of what they mean, so a board holds one only while
/// somebody is asking, or where the words are left.
public struct AskCard: BoxShapeProps {
    public static let kind: ShapeKind = "github-ask"
    public static let properties = Properties<AskCard>(title: "GitHub Field") {
        Property("frame", \.frame).required()
        Property("text", \.text).description("What's asked for: a link to github.com, or a description of something there.")
    }
    public var frame: CGRect
    public var text: MentionText

    public init(frame: CGRect = .zero, text: MentionText = "") {
        self.frame = frame
        self.text = text
    }
    public init() { self.init(frame: .zero) }
}

extension GitHubLink {
    /// What the card of `record` is of, for what an agent reads and may be let do; nil for one that's named nothing yet, for a search and the rest
    /// of GitHub's pages, which are nothing to act on, and for any other shape.
    init?(card record: AnyShapeRecord) {
        if let name = record.typed(as: PullRequestCard.self)?.props.pull {
            self = .pull(name)
        } else if let name = record.typed(as: StackCard.self)?.props.of {
            self = .stack(name)
        } else if let name = record.typed(as: RepositoryCard.self)?.props.repo {
            self = .repository(name)
        } else {
            return nil
        }
    }

    /// What the card of `record` says something of: what it's of, or what a search searches for.
    init?(saidBy record: AnyShapeRecord) {
        if let search = record.typed(as: SearchCard.self)?.props.query {
            self = .search(search)
        } else if let item = record.typed(as: ItemCard.self)?.props.link {
            self = .item(item)
        } else {
            self.init(card: record)
        }
    }
}
