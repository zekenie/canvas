import AppKit
import Automation
import Canvas
import Foundation
import SwiftUI

/// The GitHub kit: File ▸ Kits ▸ GitHub.
public enum GitHubKit {}

extension GitHubKit: Kit {
    public static let id: KitID = "github"
    public static var title: String { "GitHub" }
}

extension PluginID {
    public static let gitHub: PluginID = "github"
    public static let gitHubPullRequests: PluginID = "github-pull-requests"
    public static let gitHubStacks: PluginID = "github-stacks"
    public static let gitHubRepositories: PluginID = "github-repositories"
    public static let gitHubSearches: PluginID = "github-searches"
    public static let gitHubItems: PluginID = "github-items"
    public static let gitHubAsking: PluginID = "github-asking"
    public static let gitHubFind: PluginID = "github-find"
    public static let gitHubValues: PluginID = "github-values"
}

/// The kit's pull requests: the kind and its looks. A card on a board stays drawn, and whole, with the kit off.
public struct GitHubPullRequestsPlugin: ListedPlugin {
    let faces: CardFaces

    public init() { self.init(faces: .known) }
    /// `faces`: what each card says, in place of what GitHub does.
    public init(faces: CardFaces) { self.faces = faces }
    public var id: PluginID { .gitHubPullRequests }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(GitHubKit.self)
        registrar.pullRequests(saying: faces)
    }
}

/// The kit's stacks: the kind and its looks, and Show Its Stack on a pull request's card.
public struct GitHubStacksPlugin: ListedPlugin {
    let faces: CardFaces

    public init() { self.init(faces: .known) }
    /// `faces`: what each card says, in place of what GitHub does.
    public init(faces: CardFaces) { self.faces = faces }
    public var id: PluginID { .gitHubStacks }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(GitHubKit.self)
        registrar.stacks(saying: faces)
    }
}

/// The kit's repositories: the kind and its looks.
public struct GitHubRepositoriesPlugin: ListedPlugin {
    let faces: CardFaces

    public init() { self.init(faces: .known) }
    /// `faces`: what each card says, in place of what GitHub does.
    public init(faces: CardFaces) { self.faces = faces }
    public var id: PluginID { .gitHubRepositories }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(GitHubKit.self)
        registrar.repositories(saying: faces)
    }
}

/// The kit's searches: the kind and its looks, Edit Search, and Add to Board on what one found.
public struct GitHubSearchesPlugin: ListedPlugin {
    let faces: CardFaces

    public init() { self.init(faces: .known) }
    /// `faces`: what each card says, in place of what GitHub does.
    public init(faces: CardFaces) { self.faces = faces }
    public var id: PluginID { .gitHubSearches }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(GitHubKit.self)
        registrar.searches(saying: faces)
    }
}

/// The rest of GitHub's pages: an issue, a commit, a branch, a file, a release, a workflow run, a person, or a page that's only its link.
public struct GitHubItemsPlugin: ListedPlugin {
    let faces: CardFaces

    public init() { self.init(faces: .known) }
    /// `faces`: what each card says, in place of what GitHub does.
    public init(faces: CardFaces) { self.faces = faces }
    public var id: PluginID { .gitHubItems }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(GitHubKit.self)
        registrar.items(saying: faces)
    }
}

/// The kit's one tool, GitHub (G), and `/github`: a field for a link, or for words that say what's meant, which becomes the card of it. Words are asked
/// of the editor's language model, with the settings `--ask` has; the words it's asked in are the product's (`Shipped/ask-github.txt`), which only
/// the product's executables have: in any other it takes links alone, and a test that asks passes words of its own.
public struct GitHubAskingPlugin: ListedPlugin {
    let prompt: String?

    public init() { prompt = ShippedText.named(Self.promptFile) }
    public init(prompt: String?) { self.prompt = prompt }
    public var id: PluginID { .gitHubAsking }

    /// The product's file this plugin reads (`Shipped/<name>.txt`).
    public nonisolated static let promptFile = "ask-github"

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(GitHubKit.self)
        registrar.asking(prompt: prompt)
    }
}

/// What ⌘F finds on the kit's cards: their titles and the lines they say, each marked where the card draws it (`CardFind`).
/// A card's name is found in its pill, as any title is (Titles'). A plugin value of its own, after Find and the kit, so a list
/// without Find leaves it out; in no kit, as a card on a board stays drawn with its kit off.
public struct GitHubFindPlugin: ListedPlugin {
    let faces: CardFaces

    public init() { self.init(faces: .known) }
    /// `faces`: what each card says, in place of what GitHub does.
    public init(faces: CardFaces) { self.faces = faces }
    public var id: PluginID { .gitHubFind }

    public func register(into registrar: inout PluginRegistrar) {
        CardFind.register(into: &registrar, saying: faces)
    }
}

/// What GitHub says of the kit's cards, as values with names (Queries' `LiveValues`): what `canvas query` tests and counts, and formulas read. A
/// plugin value of its own, after Queries and the kit, so a list without Queries leaves it out; in no kit, as `canvas query` works in every file.
public struct GitHubValuesPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .gitHubValues }

    public func register(into registrar: inout PluginRegistrar) { registrar.gitHubValues() }
}

/// What knows GitHub, for every board, whatever kits are on in it: one hub for the whole app, which each editor reads (`editor.gitHub`); how a card
/// opens, and Open on GitHub; links pasted as cards; the `canvas github` commands, what the person lets an agent do and whether one is watching;
/// and the Settings pane. Made from nothing it asks the person's own `gh` and opens their browser, so anything but the app hands over its own
/// client and opener.
public struct GitHubPlugin: OutwardPlugin {
    let hub: GitHubHub
    let open: PageOpener

    public init() { self.init(client: GHClient(), folder: GitHubHub.standardFolder()) }

    /// `folder`: where what's known is kept between launches, nil for memory only. `open`: what opens a web page.
    public init(client: any GitHubClient, folder: URL? = nil, open: @escaping PageOpener = { NSWorkspace.shared.open($0) }) {
        self.init(hub: GitHubHub(client: client, folder: folder), open: open)
    }

    public init(hub: GitHubHub, open: @escaping PageOpener) {
        self.hub = hub
        self.open = open
    }

    public var id: PluginID { .gitHub }

    public func register(into registrar: inout PluginRegistrar) {
        let hub = hub
        GitHubBoard.register(hub, into: &registrar)
        registrar.groups()
        registrar.openingPages(with: open)
        registrar.cardOpens(PullRequestCard.self, placeholder: PullStyle.label, systemImage: PullStyle.symbol, with: open)
        registrar.cardOpens(StackCard.self, with: open)
        registrar.cardOpens(RepositoryCard.self, with: open)
        registrar.cardOpens(SearchCard.self, with: open)
        registrar.cardOpens(ItemCard.self, with: open)
        registrar.linkPaste()
        registrar.gitHubCommands()
        registrar.personsAnswers()
        registrar.watchingPills()
        registrar.settingsPane(GitHubKit.title) { GitHubSettingsView(hub: hub) }
    }
}
