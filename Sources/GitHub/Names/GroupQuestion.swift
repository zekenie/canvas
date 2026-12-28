import Canvas
import CanvasRPC
import Foundation

/// What a group asks GitHub: which pull requests belong in it. Written in words that say whose board it is, `reviews for zed` or
/// `[checks=failed] for zed`, so a board sent to somebody else offers them nothing of its owner's.
public struct GroupQuestion: Hashable, Sendable {
    public enum What: Hashable, Sendable {
        /// Somebody else's, where it's their turn: asked of them by name, or reviewed by them and changed or answered since.
        case reviews
        /// Their own, open.
        case mine
        /// Any on their plate a query finds (Queries' language, asked of each by itself).
        case query(String)

        var text: String {
            switch self {
            case .reviews: "reviews"
            case .mine: "mine"
            case .query(let query): query
            }
        }
    }
    public var what: What
    public var login: String

    public init(_ what: What, for login: String) {
        self.what = what
        self.login = login
    }

    public init?(_ text: String) {
        // Whose it is comes last: a query may say `for` too.
        guard text.range(of: "^\(Self.pattern)$", options: .regularExpression) != nil, let split = text.range(of: " for ", options: .backwards) else { return nil }
        let asked = text[..<split.lowerBound].trimmingCharacters(in: .whitespaces), login = String(text[split.upperBound...])
        guard !asked.isEmpty, asked.count <= Self.longest else { return nil }
        self.init(asked == What.reviews.text ? .reviews : asked == What.mine.text ? .mine : .query(asked), for: login)
    }

    public var text: String { "\(what.text) for \(login)" }
    static let pattern = ".+ for [A-Za-z0-9][A-Za-z0-9_-]{0,99}"
    /// The longest query, in characters.
    static let longest = 1_000

    public func isFor(_ viewer: String) -> Bool { login.caseInsensitiveCompare(viewer) == .orderedSame }
}

extension GroupQuestion: Codable, SchemaDescribed {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let question = GroupQuestion(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "isn't a group's question (\"reviews for <login>\", \"mine for <login>\" or \"<query> for <login>\")")
        }
        self = question
    }
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    public static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "string", "pattern": .string("^\(pattern)$"), "examples": ["reviews for zed", "mine for zed", "[checks=failed] for zed"]]
    }
}

/// A group's question, on any shape that holds others.
public enum GroupAsks: ShapeProperty {
    public static let key: PropertyKey = "asks"
    public static var defaultValue: GroupQuestion? { nil }
    public static var keywords: PropertyKeywords<GroupQuestion> {
        PropertyKeywords().description("Which pull requests belong in it, for it to say when one is missing. Only for a group meant to hold them all.")
    }
}
