import Canvas

/// The Prompt kit: File ▸ Kits ▸ Prompt.
public enum PromptKit {}

extension PromptKit: Kit {
    public static let id: KitID = "prompt-kit"
    public static var title: String { "Prompt" }
}
