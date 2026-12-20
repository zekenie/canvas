import Canvas
import Foundation

// What is to become of a thing on the board, where a board says a change before it's made: a row of a table, an API or a class, a
// card of its own, or an arrow is added, removed or modified, and says so (`+`, `-`, `~`). Most say nothing: they stay as they are.
// A mark is a value the thing holds, set by hand, by a paste of a diff or by an agent; nothing works it out from two versions.

/// What is to become of a row, a card or an arrow.
public enum Diff: String, SchemaCases, Codable, Hashable, Sendable {
    case added
    case removed
    case modified

    public var schemaTitle: String { rawValue.capitalized }

    /// What a line that says it starts with, a space after it: `+ create(order)`, as a diff's does.
    public var sign: String {
        switch self {
        case .added: "+"
        case .removed: "-"
        case .modified: "~"
        }
    }

    /// What a sign says, a minus written as a dash too (a paste of typeset text); nil for a character that's none.
    init?(sign: unichar) {
        switch sign {
        case 0x2B: self = .added
        case 0x2D, 0x2212, 0x2013: self = .removed
        case 0x7E: self = .modified
        default: return nil
        }
    }
}

/// What is to become of a card as a whole, or of an arrow: the property `diff`, nil for one that stays as it is. A card's rows, and the
/// arrows at them, go and come with it. An endpoint standing alone is its row, so the two say one thing (`keepRow`).
public enum DiffProperty {}

extension DiffProperty: ShapeProperty {
    public static let key: PropertyKey = "diff"
    public static var defaultValue: Diff? { nil }
}

extension DiffProperty {
    /// What an endpoint standing alone keeps in step (`keepsInStep`): its mark and its row's, which it would have in an API. One put in
    /// with its row marked (taken out of an API, pasted) takes that mark; else its own is what was written, and its row takes it.
    @MainActor
    static func keepRow(_ before: AnyShapeRecord?, _ record: inout AnyShapeRecord) {
        guard let row = record.typed(as: StandaloneEndpoint.self)?.props.endpoint, row.diff != record.diff else { return }
        let diff = before == nil ? record.diff ?? row.diff : record.diff
        record.diff = diff
        record.modify(as: StandaloneEndpoint.self) { $0.props.endpoint.mark(diff) }
    }
}

extension AnyShapeRecord {
    /// What is to become of it as a whole: nil for one that stays as it is, or that takes no mark.
    public var diff: Diff? {
        get { self[DiffProperty.self] }
        set { self[DiffProperty.self] = newValue }
    }
}

extension Registry {
    /// Whether shapes of `kind` can be marked whole: the kit's cards and connections.
    func takesMark(_ kind: ShapeKind) -> Bool { properties(for: kind).contains(DiffProperty.key) }
}

/// A row that says what is to become of it, beside what its line says.
public protocol Diffed: Equatable {
    /// Nil for a row that stays as it is.
    var diff: Diff? { get set }
    /// What its line said before it was modified; nil where nothing it says changed, and for any other row.
    var was: String? { get set }
    /// What its line says now, without its sign, as its grammar prints it.
    var said: String { get }
    /// Whether it says what `other` does: by default by their lines. A column's key is its arrow's, and none of its line's `said`.
    func saysTheSame(as other: Self) -> Bool
}

extension Endpoint {
    /// Gives it another mark, or none, as any row is given one (`Diffed.marked(_:)`).
    mutating func mark(_ diff: Diff?) {
        self.diff = diff
        if diff != .modified { was = nil }
    }
}

extension Diffed {
    public func saysTheSame(as other: Self) -> Bool { said == other.said }

    /// This row with another mark, or none. What it was before goes with a mark that isn't `modified`.
    public func marked(_ diff: Diff?) -> Self {
        var row = self
        row.diff = diff
        if diff != .modified { row.was = nil }
        return row
    }

    /// This row as it's written over `held`, the row it was: modified, what its line said first is kept under it, once its line says
    /// otherwise, and nothing once it says that again. A writer that says what it was itself (a row's card) is taken at its word;
    /// `given`, so is one that says it was nothing (a script's item).
    public func written(over held: Self?, given: Bool = false) -> Self {
        guard diff == .modified else { return marked(diff) }
        var row = self
        if !given, let held, held.was == was, held.said != said { row.was = held.was ?? held.said }
        if let was = row.was, was.isEmpty || was == said { row.was = nil }
        return row
    }
}

/// Its header's mark, or its endpoint's, and what either was.
extension APIRow {
    public var diff: Diff? {
        get {
            switch self {
            case .header(let header): header.diff
            case .endpoint(let endpoint): endpoint.diff
            }
        }
        set {
            switch self {
            case .header(var header):
                header.diff = newValue
                self = .header(header)
            case .endpoint(var endpoint):
                endpoint.diff = newValue
                self = .endpoint(endpoint)
            }
        }
    }

    public var was: String? {
        get {
            switch self {
            case .header(let header): header.was
            case .endpoint(let endpoint): endpoint.was
            }
        }
        set {
            switch self {
            case .header(var header):
                header.was = newValue
                self = .header(header)
            case .endpoint(var endpoint):
                endpoint.was = newValue
                self = .endpoint(endpoint)
            }
        }
    }
}
