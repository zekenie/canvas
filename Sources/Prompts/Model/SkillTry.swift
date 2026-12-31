import AppKit
import Canvas
import Connections
import Titles
import Topology

/// The arrow from a skill to a prompt: the prompt tries that skill, and nothing in the prompt says so. It tries as many as are joined to it.
public enum SkillTry {}

extension SkillTry: Channel {
    public static let id: ChannelID = "skill-try"
    public static var color: NSColor { .controlAccentColor }
    public static var summary: String? { "an arrow from a skill to a prompt that tries it" }
    /// Only a skill and a prompt have ends on it: a subboard takes none.
    public static var isOnEveryChannel: Bool { false }
}

/// One skill a prompt tries, and the arrows that say so.
public struct JoinedSkill: Hashable, Sendable {
    public let skill: ShapeID
    /// What on the prompt's board its arrow starts at: the skill, or a pill that stands for it.
    public let end: ShapeID
    /// One, but for the moment another from the same skill has just been drawn.
    public let arrows: [ShapeID]
}

extension CanvasEditor {
    /// The skills a prompt tries, on whichever boards: whatever drew the arrows, and through a pill that stands for one. In the order they stand
    /// on its board, top to bottom, which is the order they're offered in and their arrows come in.
    public func joinedSkills(of prompt: ShapeID) -> [JoinedSkill] {
        var found: [ShapeID: JoinedSkill] = [:]
        for edge in service(TopologyIndex.self)?.edges(of: prompt, .incoming) ?? [] {
            guard edge.target == prompt, shape(inFile: edge.source)?.kind == Skill.kind,
                  let ends = shape(inFile: edge.carrier).flatMap(registry.connectionEnds) else { continue }
            found[edge.source] = JoinedSkill(skill: edge.source, end: ends.from, arrows: (found[edge.source]?.arrows ?? []) + [edge.carrier])
        }
        func place(_ joined: JoinedSkill) -> (CGFloat, CGFloat, String) {
            let box = shape(inFile: joined.end)?.box ?? .zero
            return (box.midY, box.minX, joined.skill.description)
        }
        return found.values.sorted { place($0) < place($1) }
    }

    /// The skill a shape is, or the one it stands for as a pill does; nil for any other.
    public func skill(at shape: ShapeID) -> ShapeID? {
        if document[shape]?.kind == Skill.kind { return shape }
        guard let standing = standing(of: shape), standing.stood.count == 1, self.shape(inFile: standing.stood[0])?.kind == Skill.kind else { return nil }
        return standing.stood[0]
    }

    /// A skill's line of the list a model is offered: its name, and what its `SKILL.md` says of when to use it.
    func listing(of skill: ShapeID) -> String {
        let text = SkillContents(of: skill, in: file)?.main.map { GuardedPulls(file[PulledLinesProperty.self]).writtenOut($0.props.text, of: $0.id) } ?? ""
        return PromptRequest.Skill.listing(skillName(skill), described: text)
    }

    /// The same, the skills alone.
    public func skills(triedBy prompt: ShapeID) -> [ShapeID] { joinedSkills(of: prompt).map(\.skill) }

    /// What a skill is called.
    public func skillName(_ skill: ShapeID) -> String { shape(inFile: skill)?[TitleProperty.self] ?? JoinedSkill.unnamed }
}

extension JoinedSkill {
    public static let unnamed = "unnamed"

    /// Several names as a sentence has them: "commit-message and changelog".
    public static func said(_ names: [String]) -> String {
        names.count < 2 ? names.first ?? "" : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
}

extension Transaction {
    /// Joins a prompt to a skill of its board by an arrow, beside those it has; nothing where it has that one already. False where the arrow
    /// can't be drawn. `registry` is the editor's, which knows what an arrow is.
    @discardableResult
    public mutating func join(_ prompt: ShapeID, to skill: ShapeID, by registry: Registry) -> Bool {
        guard document[skill]?.kind == Skill.kind else { return false }
        return join(prompt, toEnd: skill, by: registry)
    }

    /// The same, from what an arrow of a skill starts at: the skill, or a pill that stands for it.
    @discardableResult
    mutating func join(_ prompt: ShapeID, toEnd end: ShapeID, by registry: Registry) -> Bool {
        guard document[prompt]?.kind == PromptCard.kind, document[end] != nil else { return false }
        guard !document.shapes.contains(where: { registry.connectionEnds(of: $0).map { $0.from == end && $0.to == prompt } == true }) else { return true }
        // At no side, as one drawn from the dot: it comes in where the card has its arrows, whatever its foot does.
        guard let arrow = registry.connection(ConnectionRequest(from: end, to: prompt, channel: SkillTry.id), in: shapes) else { return false }
        insert(arrow)
        return document[arrow.id] != nil
    }
}

extension PluginRegistrar {
    /// The channel, its dot on a skill's right edge, and its end on a prompt's left.
    mutating func skillTries() {
        channel(SkillTry.self)
        ports(Skill.self, on: SkillTry.self, sides: [.right], role: .source)
        ports(PromptCard.self, on: SkillTry.self, sides: [.left], role: .target)
    }
}
