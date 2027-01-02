import Canvas
import CanvasRPC
import Foundation
import Mentions

// A value that is text may mention shapes, as a note's words may: it is stored as the same string, `@[label](shape:UUID)` a mention in it, at
// any depth (a text field, an item of a list, a member of a group). Nothing says which field may: a mention is part of a text, never a kind of
// field, and a note still refers to another as part of its type by a relationship alone.

extension JSONValue {
    /// Whether any string in it may hold a mention: one pass over its bytes.
    public var mayMention: Bool {
        switch self {
        case .string(let text): MentionText.mayMention(stored: text)
        case .array(let items): items.contains(where: \.mayMention)
        case .object(let members): members.values.contains(where: \.mayMention)
        case .null, .bool, .number: false
        }
    }

    /// The value as it reads: each string plain text, a mention in it `@` and its name, the one `label` gives, else the one it holds. What
    /// everything that reads a value reads (a check, a title, a formula, a model), so none of them sees a mention's stored form.
    public func plain(label: (PartAddress) -> String? = { _ in nil }) -> JSONValue {
        mayMention ? mappingText { MentionText.plainText(stored: $0, label: label) } : self
    }

    /// A value someone who was told `plain` of `held` answers with, as it is stored: a mention `held` has stays one wherever its text still says
    /// `@` and the name it was told by, and everything else is the text it is. Of two shapes of one name, a member's are those the same member
    /// held, and each is taken in turn.
    public func keepingMentions(of held: JSONValue?, label: (PartAddress) -> String?) -> JSONValue {
        let all = ToldMentions(in: held, label: label)
        func kept(_ text: String, near: inout ToldMentions) -> String {
            guard text.contains("@") else { return text }
            var runs: [MentionRun] = [], plain = "", rest = text[...]
            while let first = rest.first {
                if first == "@", let says = all.name(startingOff: rest), let mention = near.take(says) ?? all.first(says) {
                    if !plain.isEmpty { runs.append(.text(plain)) }
                    runs.append(mention)
                    plain = ""
                    rest = rest.dropFirst(says.count)
                } else {
                    plain.append(first)
                    rest = rest.dropFirst()
                }
            }
            if !plain.isEmpty { runs.append(.text(plain)) }
            return MentionText(runs).stored
        }
        func keep(_ value: JSONValue, held: JSONValue?, near: inout ToldMentions) -> JSONValue {
            switch value {
            case .string(let text): return .string(kept(text, near: &near))
            case .array(let items): return .array(items.map { keep($0, held: nil, near: &near) })
            case .object(var members):
                for key in members.keys.sorted() {
                    guard let member = members[key] else { continue }
                    if let same = held?.objectValue?[key] {
                        var own = ToldMentions(in: same, label: label)
                        members[key] = keep(member, held: same, near: &own)
                    } else {
                        members[key] = keep(member, held: nil, near: &near)
                    }
                }
                return .object(members)
            case .null, .bool, .number: return value
            }
        }
        var near = all
        return keep(self, held: held, near: &near)
    }

    /// The value with each string in it, at any depth, what `map` makes of it.
    func mappingText(_ map: (String) -> String) -> JSONValue {
        switch self {
        case .string(let text): .string(map(text))
        case .array(let items): .array(items.map { $0.mappingText(map) })
        case .object(let members): .object(members.mapValues { $0.mappingText(map) })
        case .null, .bool, .number: self
        }
    }
}

/// The mentions of a value as someone was told them, each by `@` and a name, in the order the value has them.
private struct ToldMentions {
    private var mentions: [(says: String, mention: MentionRun, isTaken: Bool)] = []

    init(in value: JSONValue?, label: (PartAddress) -> String?) {
        func find(_ value: JSONValue) {
            switch value {
            case .string(let text) where MentionText.mayMention(stored: text):
                for case .mention(let target, let own) in MentionText(stored: text).runs {
                    let says = "@" + (label(target) ?? own)
                    if says.count > 1 { mentions.append((says, .mention(target, label: own), false)) }
                }
            case .array(let items): items.forEach(find)
            case .object(let members): for key in members.keys.sorted() { members[key].map(find) }
            default: break
            }
        }
        value.map(find)
    }

    /// The longest name told that `text` starts with, so `@Ann Lee` is not taken for `@Ann`; none where a letter or a number goes on after it.
    func name(startingOff text: Substring) -> String? {
        mentions.map(\.says).filter { says in
            text.hasPrefix(says) && text.dropFirst(says.count).first.map { !$0.isLetter && !$0.isNumber } ?? true
        }.max { $0.count < $1.count }
    }

    /// The next mention of that name, and the last of them again once each is taken.
    mutating func take(_ says: String) -> MentionRun? {
        guard let place = mentions.firstIndex(where: { $0.says == says && !$0.isTaken }) ?? mentions.lastIndex(where: { $0.says == says }) else { return nil }
        mentions[place].isTaken = true
        return mentions[place].mention
    }

    func first(_ says: String) -> MentionRun? { mentions.first { $0.says == says }?.mention }
}

extension FieldValues {
    /// The values as they read (`JSONValue.plain`).
    public func plain(label: (PartAddress) -> String? = { _ in nil }) -> FieldValues {
        mayMention ? FieldValues(values.mapValues { $0.plain(label: label) }) : self
    }

    /// Whether any text in the values may hold a mention.
    public var mayMention: Bool { values.values.contains(where: \.mayMention) }

    /// Each text in the values that may hold a mention, with the name it stands under (a list's items under the list's, a group's members under
    /// their own), by the names' order.
    public func forEachMentionText(_ body: (_ name: String, _ text: MentionText) -> Void) {
        guard mayMention else { return }
        func walk(_ value: JSONValue, under name: String) {
            switch value {
            case .string(let text): if MentionText.mayMention(stored: text) { body(name, MentionText(stored: text)) }
            case .array(let items): for item in items { walk(item, under: name) }
            case .object(let members): for key in members.keys.sorted() { walk(members[key] ?? .null, under: key) }
            case .null, .bool, .number: break
            }
        }
        walk(.object(values), under: "")
    }

    /// The values with each text that may hold a mention what `map` makes of it.
    private func mappingMentionTexts(_ map: (MentionText) -> MentionText) -> FieldValues {
        guard mayMention else { return self }
        return FieldValues(values.mapValues { value in
            value.mappingText { MentionText.mayMention(stored: $0) ? map(MentionText(stored: $0)).stored : $0 }
        })
    }
}

/// The shapes its texts mention: a copy's mentions name the copies, and each is an edge, as a note's own are.
extension FieldValues: ShapeNaming {
    public func forEachNamedShape(_ body: (ShapeID) -> Void) { forEachMentionText { $1.forEachNamedShape(body) } }

    public func renamingShapes(_ rename: (ShapeID) -> ShapeID?) -> FieldValues { mappingMentionTexts { $0.renamingShapes(rename) } }

    public func renamingParts(_ rename: (PartAddress) -> PartAddress?) -> FieldValues { mappingMentionTexts { $0.renamingParts(rename) } }

    /// Each text, under its field's name, which what quotes it says first (`owner: @Ann`).
    public func forEachNamingLeaf(_ body: (any ShapeNaming) -> Void) {
        forEachMentionText { body(CaptionedMentionText($1, caption: FieldName.words(ofKey: $0))) }
    }
}

extension FieldBook {
    /// A value as it reads, each mention by the name its shape has now. A reading's book, which asks nothing of the editor, has the names the
    /// mentions hold.
    public func live(_ value: JSONValue) -> JSONValue {
        guard !isReading, let mentions = editor?.mentions else { return value.plain() }
        return value.plain { mentions.resolve($0).appearance?.label }
    }

    /// What a value left with no name yet reads as: a draft of mention text in its stored form, or of a formula (`= `), which is as it was typed.
    func liveWords(ofUnnamed draft: String) -> String {
        guard !FormulaEntry.isFormula(draft), case .string(let words) = live(.string(draft)) else { return draft }
        return words
    }

    /// Whether what is typed for a field may mention shapes: text may, a value of the shape's own among it; in a number, a date or a choice `@`
    /// is a letter.
    public func takesMentions(_ field: Resolved.Field) -> Bool {
        if field.isOwn { return true }
        return switch kind(of: field) {
        case .plain(let kind): kind == .text
        case .either(.plain(let first), .plain(let second)): first == .text || second == .text
        default: false
        }
    }
}
