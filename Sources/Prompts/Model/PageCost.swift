import Canvas
import LanguageModels

/// About how many tokens reading a page is, the same wherever it's said: as a run has it, its pulls written out, and `SKILL.md` without its
/// front matter, which is the skill's name and description and counted as those.
enum PageCost {
    static func tokens(of text: String, isMain: Bool) -> Int {
        let read = isMain ? FrontMatter.body(of: text) : text
        return read.isEmpty ? 0 : ModelTokens.estimate(read)
    }

    /// The same of a page whose pulls came to `pulls`, by their ids.
    static func tokens(of text: String, isMain: Bool, pulls: [String: PullAnswer]) -> Int {
        guard !pulls.isEmpty else { return tokens(of: text, isMain: isMain) }
        return tokens(of: CommandGuard.write(text) { pulls[$0.id]?.lines.map(\.text) ?? [] }.text, isMain: isMain)
    }
}
