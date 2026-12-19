import CanvasRPC
import CoreGraphics

/// One step in the history of something boards store: a kind's props, an added property's value or a
/// file value. Each lists its steps as `static let migrations`; the list's length is the version a
/// board records.
///
/// **Add freely.** A new member with a default, at any depth, or a new enum case takes no step: boards
/// from before read the default, and an older build keeps what it doesn't know. **Rename a member boards
/// already hold, remove it, or change its type, its default or what it means, and add one step at the
/// end.** CompositionTests fails without it, and prints the line:
///
///     .rename("columns[].onDelete", to: "onRemove")
///     .remove("columns[].unread")
///     .change("scale") { (scale: Double) in scale * 100 }
///     .change("columns[].type") { (type: JSONValue) in type["words"] ?? type }
///     .fill("dense", with: false)                     // what saved shapes hold, where that isn't the default
///     .handOver("title", to: TitleProperty.self)      // a kind's own member, to an added property
///     Migration("first and last come from name") { shape in … }       // anything else
///
/// A member is named by where it is: `columns[].type` is the type of each item of `columns`, `[]` each
/// item of a value that is a list, `drawings.*.board` the board under every name in `drawings`. Where
/// it's missing a step leaves the value alone; only `fill` writes there. It's missing wherever it's at its
/// default, which a board leaves out. (`change` passes a null by, and `fill` writes over one.)
///
/// What no test can see, so say it yourself: a new meaning under the same name and type (degrees, then
/// radians). Rename the member as well and it shows.
///
/// A kind or a property called something else takes no step: it says what it was (`formerly`).
///
/// Boards on disk depend on the steps, so a step that landed never changes or goes away, and new ones go
/// after it. A step sees one saved value and nothing else (no registry, other shapes, clock or
/// randomness), and never a type of the app's own, which would change under it. There's no way down.
public struct Migration: Sendable {
    /// Says what the step does: in error messages, and beside the version it makes in the recorded
    /// schemas, which is how steps taken out of order are noticed.
    public let name: String
    /// What it does to the member it names, for what holds steps to that (CanvasTesting).
    public let effect: Effect
    let body: @Sendable (inout JSONValue) throws -> Void

    public enum Effect: Equatable, Sendable {
        case renames(String, to: String)
        case removes(String)
        case changes(String)
        case fills(String)
        /// `version` is the property's that the member is at: pinned, so later steps of the property's
        /// never change what this step hands over.
        case handsOver(String, to: PropertyKey, version: Int)
        /// Whatever its closure does.
        case rewrites
    }

    /// Whether it's a step only a kind can take.
    var isForKindsAlone: Bool {
        if case .handsOver = effect { true } else { false }
    }

    private init(_ name: String, _ effect: Effect, _ body: @escaping @Sendable (inout JSONValue) throws -> Void) {
        self.name = name
        self.effect = effect
        self.body = body
    }

    /// What the step makes of a saved value. (Reading a board runs each a value hasn't been through.)
    public func apply(to value: inout JSONValue) throws { try body(&value) }

    /// Anything the rest can't say: rewrites the whole saved value, a kind's props as an object. It adds
    /// and changes; what it makes redundant goes in a `remove` after it.
    public init(_ name: String, _ body: @escaping @Sendable (_ value: inout JSONValue) throws -> Void) {
        self.init(name, .rewrites, body)
    }

    /// The member is called `name` now, in the same object.
    public static func rename(_ member: String, to name: String) -> Migration {
        let path = MemberPath(member), old = path.member
        return Migration("rename \(member) to \(name)", .renames(member, to: name)) { value in
            path.forEachObject(in: &value) { object in
                guard let held = object.removeValue(forKey: old) else { return }
                object[name] = held
            }
        }
    }

    /// The member goes, and what it held with it.
    public static func remove(_ member: String) -> Migration {
        let path = MemberPath(member), name = path.member
        return Migration("remove \(member)", .removes(member)) { value in path.forEachObject(in: &value) { $0[name] = nil } }
    }

    /// The member holds something else now: what `change` makes of what it held, or nothing, if that's
    /// nil. A value that isn't an `Old` fails, and the shape is kept aside as it was.
    public static func change<Old: MigrationValue, New: MigrationValue>(_ member: String,
                                                                        _ change: @escaping @Sendable (Old) throws -> New?) -> Migration {
        let path = MemberPath(member)
        return Migration("change \(member)", .changes(member)) { value in
            try path.forEachValue(in: &value) { held in
                guard let old = Old._value(of: held) else { throw MigrationProblem("\(member) isn't the \(Old.self) it changes") }
                return try change(old).map(New._json)
            }
        }
    }

    /// What saved shapes hold for a member they don't have, where a new shape's default is something else.
    public static func fill(_ member: String, with filling: JSONValue) -> Migration {
        let path = MemberPath(member), name = path.member
        return Migration("fill \(member)", .fills(member)) { value in
            path.forEachObject(in: &value) { if ($0[name] ?? .null) == .null { $0[name] = filling } }
        }
    }

    /// Hands one of a kind's own members over to an added property the kind now opts into, as the value
    /// it was, which the property reads at `version`, its version today (and then migrates, like any
    /// value of it). The kind no longer has the member; its shapes have the property. One that's missing,
    /// or null, hands nothing over: the shape has the property's default. (So where the member had another, a
    /// `fill` goes before.) For kinds only.
    public static func handOver<P: ShapeProperty>(_ member: String, to _: P.Type, version: Int = 0) -> Migration {
        Migration("\(member) becomes the \(P.key) property", .handsOver(member, to: P.key, version: version)) { $0[member] = nil }
    }
}

extension ShapeProps {
    /// No steps: version 0.
    public static var migrations: [Migration] { [] }
    /// Never called anything else.
    public static var formerly: [ShapeKind] { [] }

    /// How many steps the kind's props have been through: what a board records for this kind.
    public static var version: Int { migrations.count }
}

struct MigrationProblem: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

/// What a `change` takes and gives: JSON, or one of a few types whose JSON never changes. Adopted here
/// alone: a step does the same thing forever, and a type of the app's own changes as the app does.
public protocol MigrationValue: Sendable {
    static func _value(of json: JSONValue) -> Self?
    static func _json(of value: Self) -> JSONValue
}

extension JSONValue: MigrationValue {
    public static func _value(of json: JSONValue) -> JSONValue? { json }
    public static func _json(of value: JSONValue) -> JSONValue { value }
}

extension String: MigrationValue {
    public static func _value(of json: JSONValue) -> String? { json.stringValue }
    public static func _json(of value: String) -> JSONValue { .string(value) }
}

extension Double: MigrationValue {
    public static func _value(of json: JSONValue) -> Double? { json.numberValue }
    public static func _json(of value: Double) -> JSONValue { .number(value) }
}

extension Bool: MigrationValue {
    public static func _value(of json: JSONValue) -> Bool? { json.boolValue }
    public static func _json(of value: Bool) -> JSONValue { .bool(value) }
}

extension CGPoint: MigrationValue {
    public static func _value(of json: JSONValue) -> CGPoint? { pair(json).map { CGPoint(x: $0, y: $1) } }
    public static func _json(of value: CGPoint) -> JSONValue { [.number(value.x), .number(value.y)] }
}

extension CGSize: MigrationValue {
    public static func _value(of json: JSONValue) -> CGSize? { pair(json).map { CGSize(width: $0, height: $1) } }
    public static func _json(of value: CGSize) -> JSONValue { [.number(value.width), .number(value.height)] }
}

extension CGRect: MigrationValue {
    public static func _value(of json: JSONValue) -> CGRect? {
        guard let parts = json.arrayValue, parts.count == 2, let origin = CGPoint._value(of: parts[0]), let size = CGSize._value(of: parts[1]) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    public static func _json(of value: CGRect) -> JSONValue { [CGPoint._json(of: value.origin), CGSize._json(of: value.size)] }
}

private func pair(_ json: JSONValue) -> (Double, Double)? {
    guard let parts = json.arrayValue, parts.count == 2, let first = parts[0].numberValue, let second = parts[1].numberValue else { return nil }
    return (first, second)
}

/// Where a member is inside a saved value, as a step writes it: `columns[].type`.
struct MemberPath: Sendable {
    enum Step: Hashable, Sendable {
        case member(String)
        /// `[]`: each item of a list.
        case items
        /// `*`: what's under each name of an object whose names are anything.
        case names
    }

    let steps: [Step]
    private let text: String

    init(_ text: String) {
        self.text = text
        steps = text.split(separator: ".", omittingEmptySubsequences: false).flatMap { part -> [Step] in
            var name = part, lists = 0
            while name.hasSuffix("[]") { (name, lists) = (name.dropLast(2), lists + 1) }
            precondition(!name.contains(where: "[]".contains) && (!name.isEmpty || lists > 0), "a step can't name a member “\(text)”: write it as columns[].type")
            return (name.isEmpty ? [] : [name == "*" ? .names : .member(String(name))]) + Array(repeating: .items, count: lists)
        }
    }

    /// The name at its end, for a step about a member and not about each item of a list.
    var member: String {
        guard case .member(let name)? = steps.last else { preconditionFailure("“\(text)” names no member") }
        return name
    }

    /// Calls `body` with each object that may hold the member at its end.
    func forEachObject(in value: inout JSONValue, _ body: (inout JSONObject) throws -> Void) rethrows {
        try Self.visit(&value, steps.dropLast()) { value in
            guard case .object(var object) = value else { return value }
            try body(&object)
            return .object(object)
        }
    }

    /// Replaces each value there is at the path with what `body` makes of it; nil takes it away.
    func forEachValue(in value: inout JSONValue, _ body: (JSONValue) throws -> JSONValue?) rethrows { try Self.visit(&value, steps[...], body) }

    private static func visit(_ value: inout JSONValue, _ path: ArraySlice<Step>, _ body: (JSONValue) throws -> JSONValue?) rethrows {
        guard let step = path.first else {
            value = try body(value) ?? .null
            return
        }
        let rest = path.dropFirst()
        /// What the rest of the path makes of one value inside; nil for one taken away.
        func inside(_ value: JSONValue) throws -> JSONValue? {
            guard value != .null else { return value }
            guard !rest.isEmpty else { return try body(value) }
            var value = value
            try visit(&value, rest, body)
            return value
        }
        switch (step, value) {
        case (.member(let name), .object(var object)):
            guard let held = object[name] else { return }
            object[name] = try inside(held)
            value = .object(object)
        case (.names, .object(let object)):
            value = .object(try object.compactMapValues(inside))
        case (.items, .array(let items)):
            value = .array(try items.compactMap(inside))
        default:
            return
        }
    }
}
