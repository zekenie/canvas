import Canvas
import CanvasRPC
import Foundation
import Mentions

/// What a row with more in it reads: one line in plain words, then `›`. One place, so the row, the fold
/// and the card's head say the same.
public enum FieldSummary: Equatable, Sendable {
    /// Nothing yet: `add gift note`, faint italic (`FieldWords.add`).
    case empty(String)
    /// A plain value; an either, as whichever branch the value is.
    case value(String)
    /// Values joined by commas; the drawer ends the line `+N` when it is cut.
    case items([String])
    /// `2 items`.
    case count(Int)
    /// The first pair and how many more: `size: L, +1`.
    case pair(first: String, more: Int)
    /// A field no control suits: `edited as JSON in the panel`.
    case json

    /// The summary of the value `field` holds (nil for none), read by the field's kind. `types` is the
    /// shape's own list, as `FieldBook.field(at:types:)` takes it. A mention in it reads as its name, the one its shape has now;
    /// `keepingMentions`, each text of the summary is mention text in its stored form, for what draws pills.
    @MainActor
    public static func of(_ value: JSONValue?, field: Resolved.Field, in book: FieldBook, types: [ShapeID],
                          keepingMentions: Bool = false, locale: Locale = .autoupdatingCurrent) -> FieldSummary {
        let empty = FieldSummary.empty(FieldWords.add(FieldName.words(of: field.field)))
        guard let value, let value = FieldValues.pruned(value) else { return empty }
        let words = Words(locale: locale, keepsMentions: keepingMentions)
        return summary(of: keepingMentions ? value : book.live(value), field: field, in: book, words: words) ?? empty
    }

    /// How a summary says a plain value: as its row shows it, or as mention text in its stored form.
    private struct Words {
        let locale: Locale
        let keepsMentions: Bool

        func shown(_ value: JSONValue, as kind: PlainKind) -> String { stored(value) ?? said(FieldText.shown(value, as: kind, locale: locale)) }

        func shown(_ value: JSONValue, asOneOf kinds: [PlainKind]) -> String { stored(value) ?? said(FieldText.shown(value, asOneOf: kinds, locale: locale)) }

        /// Words that are no value's (a name, a count), as the rest is said.
        func said(_ text: String) -> String { keepsMentions ? MentionText(plain: text).stored : text }

        private func stored(_ value: JSONValue) -> String? {
            guard keepsMentions, case .string(let text) = value, MentionText.mayMention(stored: text) else { return nil }
            return FieldText.oneLine(text)
        }
    }

    /// The summary as one string, the way a group's summary holds a member that has more in it:
    /// `2 items`, `gift, mugs`, `size: L, +1`.
    public var text: String {
        switch self {
        case .empty(let words): words
        case .value(let text): text
        case .items(let items): items.joined(separator: ", ")
        case .count(let count): FieldWords.items(count)
        case .pair(let first, let more): more > 0 ? "\(first), +\(more)" : first
        case .json: FieldWords.editedAsJSON
        }
    }

    // MARK: Reading

    @MainActor
    private static func summary(of value: JSONValue, field: Resolved.Field, in book: FieldBook, words: Words) -> FieldSummary? {
        switch book.kind(of: field) {
        case .plain(let kind):
            return .value(words.shown(value, as: kind))
        case .choices(let options):
            return items(of: value, words: words) { words.shown($0, as: .choice(options)) }
        case .list(let kind):
            return items(of: value, words: words) { words.shown($0, as: kind) }
        case .group, .typeFields:
            return group(value, field: field, in: book, words: words)
        case .listOfGroups, .listOfTypeFields:
            guard let elements = value.arrayValue else { return .value(words.shown(value, asOneOf: [])) }
            return .count(elements.count)
        case .pairs(let kind):
            guard let members = value.objectValue else { return .value(words.shown(value, asOneOf: [])) }
            guard let first = members.keys.sorted().first, let firstValue = members[first] else { return nil }
            return .pair(first: "\(words.said(first)): \(words.shown(firstValue, as: kind))", more: members.count - 1)
        case .either(let first, let second):
            return either(value, first, second, field: field, in: book, words: words)
        case .other:
            return .json
        }
    }

    private static func items(of value: JSONValue, words: Words, shown: (JSONValue) -> String) -> FieldSummary {
        guard let elements = value.arrayValue else { return .value(words.shown(value, asOneOf: [])) }
        return .items(elements.map(shown))
    }

    /// A group and another type's fields: the filled members' shown values in the members' order, a member
    /// with more in it as its own summary (`2 items`), one edited as JSON left out (a sentence is not a value), a ticked box as its name. A type that is gone has no
    /// members: the stored object's string and number leaves, in key order.
    @MainActor
    private static func group(_ value: JSONValue, field: Resolved.Field, in book: FieldBook, words: Words) -> FieldSummary? {
        guard let members = value.objectValue else { return .value(words.shown(value, asOneOf: [])) }
        let fields = book.members(of: field)
        var shown: [String] = []
        if fields.isEmpty {
            shown = leaves(of: value, words: words)
        } else {
            for member in fields {
                guard let held = members[member.field.name] else { continue }
                if case .plain(.yesNo) = book.kind(of: member) {
                    if held == .bool(true) { shown.append(words.said(FieldName.words(of: member.field))) }
                } else if let found = summary(of: held, field: member, in: book, words: words), found != .json {
                    shown.append(found.text)
                }
            }
        }
        return shown.isEmpty ? nil : .items(shown)
    }

    private static func leaves(of value: JSONValue, words: Words) -> [String] {
        switch value {
        case .string: [words.shown(value, as: .text)]
        case .number(let number): [FieldText.shortest(number)]
        case .object(let members): members.keys.sorted().flatMap { leaves(of: members[$0] ?? .null, words: words) }
        case .array(let elements): elements.flatMap { leaves(of: $0, words: words) }
        case .bool, .null: []
        }
    }

    /// An either, as whichever branch the value is.
    @MainActor
    private static func either(_ value: JSONValue, _ first: FieldKind, _ second: FieldKind, field: Resolved.Field, in book: FieldBook,
                               words: Words) -> FieldSummary? {
        let branches = book.branches(of: field)
        if case .plain(let a) = first, case .plain(let b) = second {
            return .value(words.shown(value, asOneOf: [a, b]))
        }
        guard branches.count == 2 else { return .value(words.shown(value, asOneOf: [])) }
        for branch in branches where fits(value, book.kind(of: branch)) {
            return summary(of: value, field: branch, in: book, words: words)
        }
        return .value(words.shown(value, asOneOf: []))
    }

    /// Whether a stored value is the shape of a kind: a list for the kinds of lists, an object for the
    /// kinds of groups, a scalar for the rest.
    static func fits(_ value: JSONValue, _ kind: FieldKind) -> Bool {
        switch (kind, value) {
        case (.choices, .array), (.list, .array), (.listOfGroups, .array), (.listOfTypeFields, .array): true
        case (.group, .object), (.typeFields, .object), (.pairs, .object): true
        case (.plain, .array), (.plain, .object): false
        case (.plain, _): true
        case (.either(let a, let b), _): fits(value, a) || fits(value, b)
        default: false
        }
    }
}
