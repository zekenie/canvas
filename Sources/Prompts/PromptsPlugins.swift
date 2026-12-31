import AppKit
import Canvas

extension PluginID {
    public static let promptKit: PluginID = "prompt-kit"
    public static let prompts: PluginID = "prompts"
    public static let promptFind: PluginID = "prompt-find"
    public static let promptAgents: PluginID = "prompt-agents"
}

/// The kinds, and the ways to make them: the Skill (L) and Prompt (M) tools. The tools go with the kit; a skill, a file and a prompt on a board
/// stay drawn, and whole, with it off.
public struct PromptKitPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .promptKit }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.join(PromptKit.self)
        registrar.skills()
        registrar.skillPanels()
        registrar.promptRows()
        registrar.skillFiles()
        registrar.promptCards()
        registrar.skillTries()
    }
}

/// What holds of the kit's shapes whatever kits are on, so a skill on a board works with the kit off. Made from nothing it's of the person's own
/// home folder, so anything but the app hands over folders of its own; making it reads and writes nothing.
public struct PromptsPlugin: OutwardPlugin {
    let folders: SkillFolders
    let reducesMotion: @MainActor () -> Bool

    public init() { self.init(folders: .standard()) }
    public init(folders: SkillFolders,
                reducesMotion: @escaping @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }) {
        self.folders = folders
        self.reducesMotion = reducesMotion
    }
    public var id: PluginID { .prompts }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.promptBoard()
        registrar.cardNotes()
        registrar.skillRules()
        registrar.skillFolders(folders)
        registrar.pulls(madeBy: PromptKit.id)
        registrar.promptRuns(reducesMotion: reducesMotion)
        registrar.pageLinks(madeBy: PromptKit.id)
        registrar.pageMarks()
        registrar.pageAsking()
        registrar.pageMoves(madeBy: PromptKit.id)
        registrar.pageMenu()
        registrar.promptKeys()
        registrar.turnKeys()
        registrar.fullPages()
    }
}

/// What ⌘F finds in a file and in a prompt: their words. Their names are found in their pills, as any title is (Titles'). A plugin value of its
/// own, after Find and the kit, so a list without Find leaves it out; in no kit, as what's on a board stays with its kit off.
public struct PromptFindPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .promptFind }

    public func register(into registrar: inout PluginRegistrar) {
        PromptFind.register(into: &registrar)
    }
}

/// The words a query has for a prompt (`:running`, `:finished`, `:failed`, `:answered`), apart from the rest so a list without queries leaves
/// them out.
public struct PromptAgentsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .promptAgents }

    public func register(into registrar: inout PluginRegistrar) {
        PromptAgents.register(into: &registrar)
    }
}
