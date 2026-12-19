@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Foundation
import TestKit

// The check that holds what boards store to what main writes (CanvasTesting's `StoredCheck`). Each test has a
// kind as main has it and as a change leaves it, and says what someone making that change is told: nothing to
// do for an addition, and for the rest the step to write.

/// A crate as main has it, at version 1: it has had a step.
private struct Carton: BoxShapeProps {
    static let kind: ShapeKind = "crate"
    static let migrations: [Migration] = [.rename("name", to: "label")]
    static let properties = Properties<Carton> {
        Property("frame", \.frame).required()
        Property("label", \.label)
        Property("size", \.size)
        Property("seal", \.seal)
        Property("items", \.items)
    }
    var frame: CGRect = .zero
    var label = ""
    var size = Size.small
    var seal: Double?
    var items: [Item] = []

    enum Size: String, Codable, Sendable, SchemaCases {
        case small, large
        var schemaTitle: String { rawValue }
    }

    struct Item: SchemaDefined, Equatable {
        static let properties = Properties<Item>(definition: "crate-item") {
            Property("id", \.id).required()
            Property("name", \.name)
            Property("count", \.count)
        }
        var id = PartID()
        var name = ""
        var count = 1.5
    }
}

/// What a change leaves of the crate: each is the kind main's boards are then read as.
private protocol Changed: BoxShapeProps {}
extension Changed { static var kind: ShapeKind { "crate" } }

/// Two additions: a member of the crate, and one of each item; and a new choice.
private struct Added: Changed {
    static let migrations = Carton.migrations
    static let properties = Properties<Added> {
        Property("frame", \.frame).required()
        Property("label", \.label)
        Property("size", \.size)
        Property("seal", \.seal)
        Property("items", \.items)
        Property("fragile", \.fragile)
    }
    var frame: CGRect = .zero
    var label = ""
    var size = Size.small
    var seal: Double?
    var items: [Item] = []
    var fragile = false

    enum Size: String, Codable, Sendable, SchemaCases {
        case small, large, huge
        var schemaTitle: String { rawValue }
    }

    struct Item: SchemaDefined, Equatable {
        static let properties = Properties<Item>(definition: "crate-item") {
            Property("id", \.id).required()
            Property("name", \.name)
            Property("count", \.count)
            Property("comment", \.comment)
        }
        var id = PartID()
        var name = ""
        var count = 1.5
        var comment: String?
    }
}

/// The crate with its members as `Told` says, so one struct shows many changes: `title` for `label`, an item's
/// `pieces` for its `count`.
private struct Renamed<Told: History>: Changed {
    static var migrations: [Migration] { Carton.migrations + Told.steps }
    static var properties: Properties<Renamed<Told>> {
        Properties {
            Property("frame", \.frame).required()
            Property("title", \.title)
            Property("size", \.size)
            Property("seal", \.seal)
            Property("items", \.items)
        }
    }
    var frame: CGRect = .zero
    var title = ""
    var size = Carton.Size.small
    var seal: Double?
    var items: [Item] = []

    struct Item: SchemaDefined, Equatable {
        static var properties: Properties<Item> {
            Properties(definition: "crate-item") {
                Property("id", \.id).required()
                Property("name", \.name)
                Property("pieces", \.pieces)
            }
        }
        var id = PartID()
        var name = ""
        var pieces = 1.5
    }
}

private protocol History: Sendable { static var steps: [Migration] { get } }
private enum Nothing: History { static var steps: [Migration] { [] } }

/// The crate with other types under the same names: a seal that's text, a size of other choices, a count
/// that's whole.
private struct Retyped<Told: History>: Changed {
    static var migrations: [Migration] { Carton.migrations + Told.steps }
    static var properties: Properties<Retyped<Told>> {
        Properties {
            Property("frame", \.frame).required()
            Property("label", \.label)
            Property("size", \.size)
            Property("seal", \.seal)
            Property("items", \.items)
        }
    }
    var frame: CGRect = .zero
    var label = ""
    var size = Size.little
    var seal: String?
    var items: [Item] = []

    enum Size: String, Codable, Sendable, SchemaCases {
        case little, large
        var schemaTitle: String { rawValue }
    }

    struct Item: SchemaDefined, Equatable {
        static var properties: Properties<Item> {
            Properties(definition: "crate-item") {
                Property("id", \.id).required()
                Property("name", \.name)
                Property("count", \.count)
            }
        }
        var id = PartID()
        var name = ""
        var count = 2
    }
}

/// The crate with the same members, held otherwise: a seal no crate is without, another default label, and an
/// owner every crate must have.
private struct Stricter<Told: History>: Changed {
    static var migrations: [Migration] { Carton.migrations + Told.steps }
    static var properties: Properties<Stricter<Told>> {
        Properties {
            Property("frame", \.frame).required()
            Property("label", \.label)
            Property("size", \.size)
            Property("seal", \.seal).required()
            Property("items", \.items)
            Property("owner", \.owner).required()
        }
    }
    var frame: CGRect = .zero
    var label = "Unlabelled"
    var size = Carton.Size.small
    var seal = 0.5
    var items: [Carton.Item] = []
    var owner = ""
}

/// The crate without its label, and with a weight, which is no other name for it.
private struct Swapped: Changed {
    static let migrations = Carton.migrations
    static let properties = Properties<Swapped> {
        Property("frame", \.frame).required()
        Property("size", \.size)
        Property("seal", \.seal)
        Property("items", \.items)
        Property("weight", \.weight)
    }
    var frame: CGRect = .zero
    var size = Carton.Size.small
    var seal: Double?
    var items: [Carton.Item] = []
    var weight: Double?
}

/// The crate as main has it, with whatever steps `Told` says.
private struct Same<Told: History>: Changed {
    static var migrations: [Migration] { Told.steps }
    static var properties: Properties<Same<Told>> {
        Properties {
            Property("frame", \.frame).required()
            Property("label", \.label)
            Property("size", \.size)
            Property("seal", \.seal)
            Property("items", \.items)
        }
    }
    var frame: CGRect = .zero
    var label = ""
    var size = Carton.Size.small
    var seal: Double?
    var items: [Carton.Item] = []
}

/// A trunk as main has it, what it says of itself at its default as often as not: no board holds that, so no step sees it.
private struct Trunk: BoxShapeProps {
    static let kind: ShapeKind = "trunk"
    static let properties = Properties<Trunk> {
        Property("frame", \.frame).required()
        Property("stage", \.stage)
        Property("lid", \.lid)
    }
    var frame: CGRect = .zero
    var stage = "new"
    var lid = Lid()

    struct Lid: SchemaDefined, Equatable {
        static let properties = Properties<Lid> { Property("hinges", \.hinges); Property("padded", \.padded) }
        var hinges = 2
        var padded = false
    }
}

/// The trunk with its stage handed over to an added property, by whatever steps `Told` says.
private struct Staged<Told: History>: BoxShapeProps {
    static var kind: ShapeKind { "trunk" }
    static var migrations: [Migration] { Told.steps }
    static var properties: Properties<Staged<Told>> {
        Properties { Property("frame", \.frame).required(); Property("lid", \.lid) }
    }
    var frame: CGRect = .zero
    var lid = Trunk.Lid()
}

private enum Stage: ShapeProperty {
    static let key: PropertyKey = "stage"
    static var defaultValue: String? { nil }
}

/// The same, where a shape that was told nothing is new, as a trunk was; and called something else.
private enum NewStage: ShapeProperty {
    static let key: PropertyKey = "stage"
    static var defaultValue: String? { "new" }
}

private enum Phase: ShapeProperty {
    static let key: PropertyKey = "phase"
    static let formerly: [PropertyKey] = ["stage"]
    static var defaultValue: String? { nil }
}

private enum UnsaidPhase: ShapeProperty {
    static let key: PropertyKey = "phase"
    static var defaultValue: String? { nil }
}

/// The trunk with heavier lids from now on.
private struct Heavier<Told: History>: BoxShapeProps {
    static var kind: ShapeKind { "trunk" }
    static var migrations: [Migration] { Told.steps }
    static var properties: Properties<Heavier<Told>> {
        Properties { Property("frame", \.frame).required(); Property("stage", \.stage); Property("lid", \.lid) }
    }
    var frame: CGRect = .zero
    var stage = "new"
    var lid = Lid()

    struct Lid: SchemaDefined, Equatable {
        static var properties: Properties<Lid> { Properties { Property("hinges", \.hinges); Property("padded", \.padded) } }
        var hinges = 3
        var padded = false
    }
}

/// Text in an added property: plain on main, and then text that means something.
private struct Markup: Codable, Equatable, Sendable, SchemaDescribed {
    var text = ""
    init(text: String) { self.text = text }
    init(from decoder: any Decoder) throws { text = try decoder.singleValueContainer().decode(String.self) }
    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
    static func schema(in _: inout SchemaDefinitions) -> JSONObject { ["type": "string", "contentMediaType": "text/x-markup"] }
}

private enum PlainRemark: ShapeProperty {
    static let key: PropertyKey = "remark"
    static var defaultValue: String? { nil }
}

private enum MarkedRemark<Told: History>: ShapeProperty {
    static var key: PropertyKey { "remark" }
    static var defaultValue: Markup? { nil }
    static var migrations: [Migration] { Told.steps }
}

/// A value coded by hand that reads past a member it doesn't know, and one that forgets to write what it read.
private struct Careless: Codable, Equatable, Sendable, SchemaDescribed {
    var port = "", quay = ""
    enum Keys: String, CodingKey { case port, quay }
    init(port: String) { self.port = port }
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: Keys.self)
        port = try container.decodeIfPresent(String.self, forKey: .port) ?? ""
        quay = try container.decodeIfPresent(String.self, forKey: .quay) ?? ""
    }
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Keys.self)
        try container.encode(port, forKey: .port)
    }
    static func schema(in _: inout SchemaDefinitions) -> JSONObject {
        ["type": "object", "properties": ["port": ["type": "string"], "quay": ["type": "string"]], "additionalProperties": false]
    }
}

private enum Berth: ShapeProperty {
    static let key: PropertyKey = "berth"
    static var defaultValue: Careless? { nil }
}

/// The crate, called something else, with or without saying so, and with whatever steps `Told` says since.
private struct Tin<Told: History>: BoxShapeProps {
    static var kind: ShapeKind { "tin" }
    static var formerly: [ShapeKind] { ["crate"] }
    static var migrations: [Migration] { Carton.migrations + Told.steps }
    static var properties: Properties<Tin<Told>> {
        Properties {
            Property("frame", \.frame).required()
            Property("title", \.title)
            Property("size", \.size)
            Property("seal", \.seal)
            Property("items", \.items)
        }
    }
    var frame: CGRect = .zero
    var title = ""
    var size = Carton.Size.small
    var seal: Double?
    var items: [Carton.Item] = []
}

private struct Unsaid: BoxShapeProps {
    static let kind: ShapeKind = "tin"
    static let migrations = Carton.migrations
    static let properties = Properties<Unsaid> {
        Property("frame", \.frame).required()
        Property("label", \.label)
        Property("size", \.size)
        Property("seal", \.seal)
        Property("items", \.items)
    }
    var frame: CGRect = .zero
    var label = ""
    var size = Carton.Size.small
    var seal: Double?
    var items: [Carton.Item] = []
}

/// The tin, called something else again, where a size nobody gave is large from now on.
private struct Drum<Told: History>: BoxShapeProps {
    static var kind: ShapeKind { "drum" }
    static var formerly: [ShapeKind] { ["crate", "tin"] }
    static var migrations: [Migration] { Carton.migrations + Told.steps }
    static var properties: Properties<Drum<Told>> {
        Properties {
            Property("frame", \.frame).required()
            Property("title", \.title)
            Property("size", \.size)
            Property("seal", \.seal)
            Property("items", \.items)
        }
    }
    var frame: CGRect = .zero
    var title = ""
    var size = Carton.Size.large
    var seal: Double?
    var items: [Carton.Item] = []
}

@MainActor private func registry<P: BoxShapeProps>(_: P.Type) throws -> Registry {
    try Registry(plugins: [Contributor(id: "crates") { $0.shape(PlainDefinition<P>()) }])
}

@MainActor private func registry<V: ShapeProperty>(property _: V.Type) throws -> Registry {
    try Registry(plugins: [Contributor(id: "crates") { r in
        r.declare(V.self)
        r.shape(PlainDefinition<Carton>()) { $0.optIn(to: V.self) }
    }])
}

/// A trunk that opts into `V`.
@MainActor private func registry<P: BoxShapeProps, V: ShapeProperty>(_: P.Type, holding _: V.Type) throws -> Registry {
    try Registry(plugins: [Contributor(id: "trunks") { r in
        r.declare(V.self)
        r.shape(PlainDefinition<P>()) { $0.optIn(to: V.self) }
    }])
}

@MainActor private func check(_ registry: Registry, _ name: String) throws -> StoredCheck {
    StoredCheck(try require(registry.storedTypes.first { $0.place.name == name }), in: registry)
}

/// What the crate is told as `P`, once main has it as `Carton`.
@MainActor private func told<P: BoxShapeProps>(_: P.Type) throws -> (verdict: StoredCheck.Verdict, message: String) {
    let main = try check(registry(Carton.self), "crate").record()
    expectEqual(main.problem, nil)
    let here = try check(registry(P.self), "crate"), verdict = here.verdict(against: main.record)
    return (verdict, here.message(verdict))
}

/// A repository of a test's own, in a folder that goes with it.
@MainActor private final class ScratchRepository {
    let path: String

    init() throws {
        path = FileManager.default.temporaryDirectory.appendingPathComponent("records-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        try git("init", "--quiet", "--initial-branch=main")
    }

    func remove() { try? FileManager.default.removeItem(atPath: path) }

    @discardableResult func git(_ arguments: String...) throws -> String {
        let settings = ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null"]
        let ran = try run(URL(fileURLWithPath: "/usr/bin/git"), ["-C", path] + settings + arguments)
        expectEqual(ran.status, 0, "git \(arguments.joined(separator: " ")): \(ran.error)")
        return ran.output
    }

    func commit(_ message: String) throws {
        try git("add", "--all")
        try git("commit", "--quiet", "--message", message)
    }

    var records: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: path + "/schemas/kinds")) ?? []).sorted() }
    func file(_ name: String) -> String { path + "/schemas/kinds/" + name }
    func record(_ name: String) -> StoredRecord? { FileManager.default.contents(atPath: file(name)).flatMap(StoredRecord.init) }

    /// What a run of the check fails with for these plugins, and what it says.
    func checking(_ registry: Registry) -> (failures: [String], said: [String]) {
        var said: [String] = []
        let failures = runAsTest { expectStoredSchemas(in: registry, directory: "schemas", repository: path, say: { said.append($0) }) }
        return (failures, said)
    }
}

@MainActor let storedRecordsTests = Suite("The records of what boards store", [
    test("code is held to main's record as git has it: what never landed changes freely, and no file in the checkout hides what did") {
        enum Steps: History { static var steps: [Migration] { [.rename("label", to: "title"), .rename("items[].count", to: "pieces")] } }
        let main = try registry(Carton.self), added = try registry(Added.self), renamed = try registry(Renamed<Nothing>.self), stepped = try registry(Renamed<Steps>.self)
        let repository = try ScratchRepository()
        defer { repository.remove() }
        try repository.git("commit", "--quiet", "--allow-empty", "--message", "Nothing yet")

        // The first run records what's stored.
        var run = repository.checking(main)
        expectEqual(run.failures, [])
        expectEqual(run.said.map { $0.prefix { $0 != "\n" } }, ["crate is stored from now on."])
        expectEqual(repository.records, ["crate.v1.json"])
        try repository.commit("Crates")
        expect(repository.checking(main) == ([], []), "nothing to write, or say")

        // An addition goes into the record; never landed, it goes again without a word.
        try repository.git("checkout", "--quiet", "-b", "change")
        run = repository.checking(added)
        expectEqual(run.failures, [])
        expect(run.said.first?.hasPrefix("crate stores fragile, items[].comment now. No step is needed") == true, "\(run.said)")
        expect(repository.record("crate.v1.json")?.schema["properties"]?["fragile"] != nil)
        try repository.commit("On the branch, not on main")
        expectEqual(repository.checking(main).failures, [], "as if it was never there")
        expect(repository.record("crate.v1.json")?.schema["properties"]?["fragile"] == nil)

        // What landed doesn't, whatever the checkout's record says.
        run = repository.checking(renamed)
        expectEqual(run.failures.count, 1)
        expect(run.failures.first?.contains("crate: boards already saved hold items[].count, and nothing reads it now.") == true, "\(run.failures)")
        try FileManager.default.removeItem(atPath: repository.file("crate.v1.json"))
        expectEqual(repository.checking(renamed).failures.count, 1, "with the record deleted")

        // With its steps it's a new version, beside main's, which comes back as main has it.
        run = repository.checking(stepped)
        expectEqual(run.failures, [])
        expectEqual(repository.records, ["crate.v1.json", "crate.v3.json"])
        expectEqual(try repository.git("status", "--porcelain", "schemas/kinds/crate.v1.json").isEmpty, false, "the branch's own had the addition")
        expectEqual(repository.record("crate.v1.json"), StoredRecord(Data(try repository.git("show", "main:schemas/kinds/crate.v1.json").utf8)))
        // Steps that never landed go as freely.
        expectEqual(repository.checking(main).failures, [])
        expectEqual(repository.records, ["crate.v1.json"])
    },
    test("where main has moved on, it asks for a rebase, but only for what main changed and the branch did too") {
        enum Steps: History { static var steps: [Migration] { [.rename("label", to: "title"), .rename("items[].count", to: "pieces")] } }
        let main = try registry(Carton.self), added = try registry(Added.self), stepped = try registry(Renamed<Steps>.self)
        let repository = try ScratchRepository()
        defer { repository.remove() }
        expectEqual(repository.checking(main).failures.count, 1, "no commit, so no main")
        try repository.git("commit", "--quiet", "--allow-empty", "--message", "Nothing yet")
        expectEqual(repository.checking(main).failures, [])
        try repository.commit("Crates")
        try repository.git("branch", "change")
        expectEqual(repository.checking(added).failures, [])
        try repository.commit("Someone else's addition")

        try repository.git("checkout", "--quiet", "change")
        expectEqual(repository.checking(main).failures, [], "the branch leaves crates alone")
        expectEqual(repository.checking(added).failures, [], "the branch made the same change, as one that has landed has")
        let failures = repository.checking(stepped).failures
        expectEqual(failures.count, 1)
        expect(failures.first?.contains("main has changed what crate stores since this branch left it: rebase onto main") == true, "\(failures)")
    },
    test("main is the remote's where that is ahead of the one here: what landed there is as landed") {
        let main = try registry(Carton.self), added = try registry(Added.self)
        let repository = try ScratchRepository()
        defer { repository.remove() }
        try repository.git("commit", "--quiet", "--allow-empty", "--message", "Nothing yet")
        expectEqual(repository.checking(main).failures, [])
        try repository.commit("Crates")
        try repository.git("checkout", "--quiet", "-b", "change")
        expectEqual(repository.checking(added).failures, [])
        try repository.commit("An addition")
        expectEqual(repository.checking(main).failures, [], "which never landed")
        try repository.git("checkout", "--quiet", "--", ".")

        try repository.git("update-ref", "refs/remotes/origin/main", "HEAD")
        let failures = repository.checking(main).failures
        expectEqual(failures.count, 1, "it landed, on the remote")
        expect(failures.first?.contains("boards already saved hold fragile, and nothing reads it now.") == true, "\(failures)")
        try repository.git("update-ref", "refs/remotes/origin/main", "main~1")
        expectEqual(repository.checking(main).failures, [], "one that's behind says nothing of it")
    },
    test("a kind called something else is told how to say so, and then is held to what main has under the name it had") {
        enum Titled: History { static var steps: [Migration] { [.rename("label", to: "title")] } }
        let repository = try ScratchRepository()
        defer { repository.remove() }
        try repository.git("commit", "--quiet", "--allow-empty", "--message", "Nothing yet")
        expectEqual(repository.checking(try registry(Carton.self)).failures, [])
        try repository.commit("Crates")

        let unsaid = repository.checking(try registry(Unsaid.self)).failures
        expectEqual(unsaid.count, 1)
        expect(unsaid.first?.contains("""
            main's boards store crate, and nothing here does: what they hold of it would be hidden.
              If it's tin now, say so in Unsaid, beside its kind:
                  public static let formerly: [ShapeKind] = ["crate"]
              If it's meant to go, delete schemas/kinds/crate.v*.json.
            """) == true, "\(unsaid)")

        // Said, main's crates are tins: a member renamed along with it is asked for as ever.
        let untold = repository.checking(try registry(Tin<Nothing>.self)).failures
        expectEqual(untold.count, 1)
        expect(untold.first?.contains("tin: boards already saved hold label, and nothing reads it now. title is new.") == true, "\(untold)")
        expectEqual(repository.checking(try registry(Tin<Titled>.self)).failures, [])
        expectEqual(repository.records, ["crate.v1.json", "tin.v2.json"], "main's stays")
        try repository.commit("Tins")
        expect(repository.checking(try registry(Tin<Titled>.self)) == ([], []), "landed, and both are held to")

        // The name it had is for good: boards nobody has saved since still hold it.
        struct Forgetful: BoxShapeProps {
            static let kind: ShapeKind = "tin"
            static let migrations = Tin<Titled>.migrations
            static let properties = Properties<Forgetful> {
                Property("frame", \.frame).required()
                Property("title", \.title)
                Property("size", \.size)
                Property("seal", \.seal)
                Property("items", \.items)
            }
            var frame: CGRect = .zero
            var title = ""
            var size = Carton.Size.small
            var seal: Double?
            var items: [Carton.Item] = []
        }
        let forgotten = repository.checking(try registry(Forgetful.self)).failures
        expectEqual(forgotten.count, 1)
        expect(forgotten.first?.contains("""
            main's boards store crate, and nothing here does: what they hold of it would be hidden.
              If something here was called that, its `formerly` has to say so, for good.
              If it's meant to go, delete schemas/kinds/crate.v*.json.
            """) == true, "\(forgotten)")
    },
    test("one that had two names is held to what main has under the last of them, in whatever order they're given") {
        enum Sized: History { static var steps: [Migration] { [.rename("label", to: "title"), .fill("size", with: "small")] } }
        let repository = try ScratchRepository()
        defer { repository.remove() }
        try repository.git("commit", "--quiet", "--allow-empty", "--message", "Nothing yet")
        expectEqual(repository.checking(try registry(Carton.self)).failures, [])
        try repository.commit("Crates")
        expectEqual(repository.checking(try registry(Tin<Sized>.self)).failures, [])
        expectEqual(repository.record("tin.v3.json")?.formerly, ["crate"])
        try repository.commit("Tins")
        // The fill landed with the tins: it says nothing of the default that changes now.
        let failures = repository.checking(try registry(Drum<Sized>.self)).failures
        expectEqual(failures.count, 1)
        expect(failures.first?.contains("drum: where size is left out, as a board leaves one at its default, it was \"small\" and is \"large\" now.") == true, "\(failures)")
    },
    test("an added property called something else is told the same, and a kind that handed a member over to it has the step main has") {
        enum ToStage: History { static var steps: [Migration] { [.fill("stage", with: "new"), .handOver("stage", to: Stage.self)] } }
        enum ToPhase: History { static var steps: [Migration] { [.fill("stage", with: "new"), .handOver("stage", to: Phase.self)] } }
        enum ToUnsaid: History { static var steps: [Migration] { [.fill("stage", with: "new"), .handOver("stage", to: UnsaidPhase.self)] } }
        let repository = try ScratchRepository()
        defer { repository.remove() }
        try repository.git("commit", "--quiet", "--allow-empty", "--message", "Nothing yet")
        expectEqual(repository.checking(try registry(Staged<ToStage>.self, holding: Stage.self)).failures, [])
        try repository.commit("Trunks")

        let unsaid = repository.checking(try registry(Staged<ToUnsaid>.self, holding: UnsaidPhase.self)).failures
        expect(unsaid.contains { $0.contains("""
            main's boards store stage, and nothing here does: what they hold of it would be hidden.
              If it's phase now, say so in UnsaidPhase, beside its key:
                  public static let formerly: [PropertyKey] = ["stage"]
              If it's meant to go, delete schemas/added/stage.v*.json.
            """) }, "\(unsaid)")
        expectEqual(repository.checking(try registry(Staged<ToPhase>.self, holding: Phase.self)).failures, [])
        try repository.commit("Phases")
        expect(repository.checking(try registry(Staged<ToPhase>.self, holding: Phase.self)) == ([], []), "landed")
    },
    test("with no main to be found it fails, and says how to get one; a kind that went has to be said too") {
        let main = try registry(Carton.self), none = try Registry(plugins: [])
        let repository = try ScratchRepository()
        defer { repository.remove() }
        try repository.git("commit", "--quiet", "--allow-empty", "--message", "Nothing yet")
        expectEqual(repository.checking(main).failures, [])
        try repository.commit("Crates")
        let gone = repository.checking(none).failures
        expectEqual(gone.count, 1)
        expect(gone.first?.contains("main's boards store crate, and nothing here does") == true, "\(gone)")
        try FileManager.default.removeItem(atPath: repository.file("crate.v1.json"))
        expectEqual(repository.checking(none).failures, [], "said by deleting its record")

        try repository.git("branch", "--quiet", "-m", "main", "trunk")
        let lost = repository.checking(main).failures
        expectEqual(lost.count, 1)
        expect(lost.first?.contains("git fetch origin main:main") == true, "\(lost)")
    },
])

@MainActor let storedCheckTests = Suite("What boards store", [
    test("a record holds every member and every choice, as that version's code writes them, the same each time") {
        let (record, problem) = try check(registry(Carton.self), "crate").record()
        expectEqual(problem, nil)
        expectEqual(record.steps, ["rename name to label"])
        expectEqual(record.examples.count, 2, "one for each size: the rest is in both")
        expectEqual(Set(record.examples.compactMap { $0["size"]?.stringValue }), ["small", "large"])
        let item = try require(record.examples.first?["items"]?.arrayValue?.first?.objectValue)
        expectEqual(Set(item.keys), ["id", "name", "count"])
        expect(item["count"]?.numberValue.map { $0 != $0.rounded() } ?? false, "a fraction, so a count made whole shows")
        expect(record.examples.first?["label"]?.stringValue?.contains("@[") == true, "what may be taken for a mention")
        expectEqual(try check(registry(Carton.self), "crate").record().record, record)
        expectEqual(StoredRecord(record.data), record, "read back from its file")
        expectEqual(record.schema["properties"]?["label"], ["type": "string", "default": ""], "less what says nothing of what's stored")
    },
    test("nothing changed, nothing said") {
        let verdict = try told(Carton.self).verdict
        expectEqual(verdict.problems, [])
        expectEqual(verdict.notes, [])
    },
    test("an addition needs nothing, at any depth, and is told what it means for saved ones and older builds") {
        let verdict = try told(Added.self).verdict
        expectEqual(verdict.problems, [])
        expectEqual(verdict.notes, [
            "crate stores fragile, items[].comment now. No step is needed: saved ones read their defaults.",
            "    If they should hold something else: .fill(\"fragile\", with: …) in Added.migrations.",
        ])
    },
    test("a member renamed with no step fails, and is told both lines it could be") {
        let (verdict, message) = try told(Renamed<Nothing>.self)
        expectEqual(verdict.steps.map(\.line), [
            ".rename(\"items[].count\", to: \"pieces\")", ".remove(\"items[].count\")", ".rename(\"label\", to: \"title\")", ".remove(\"label\")",
        ])
        expectEqual(message, """
            crate: boards already saved hold items[].count, and nothing reads it now. items[].pieces is new.
                boards already saved hold label, and nothing reads it now. title is new.
              Add to Renamed<Nothing>.migrations, last:
                  .rename("items[].count", to: "pieces")    if that's its new name
                  .remove("items[].count")                  if it should go
                  .rename("label", to: "title")             if that's its new name
                  .remove("label")                          if it should go
              (Migration.swift has the other steps. A member added with a default needs none.)
            """)
    },
    test("a new member of another type isn't taken for its new name") {
        let verdict = try told(Swapped.self).verdict
        expectEqual(verdict.problems, ["boards already saved hold label, and nothing reads it now."])
        expectEqual(verdict.steps.map(\.line), [".remove(\"label\")"])
    },
    test("with its steps it passes, and is shown what became of each member") {
        enum Steps: History { static var steps: [Migration] { [.rename("label", to: "title"), .rename("items[].count", to: "pieces")] } }
        let verdict = try told(Renamed<Steps>.self).verdict
        expectEqual(verdict.problems, [])
        expectEqual(verdict.notes.first, "crate is at version 3. What the new steps do to one that's saved:")
        expectEqual(verdict.notes.count, 5, "\(verdict.notes)")
        expect(verdict.notes.contains { $0.hasPrefix("    title: nothing → ") }, "\(verdict.notes)")
    },
    test("a step that misses, or misnames, says so") {
        enum Misspelled: History { static var steps: [Migration] { [.rename("lable", to: "title"), .rename("items[].count", to: "pieces")] } }
        expectEqual(try told(Renamed<Misspelled>.self).verdict.problems, ["“rename lable to title” names nothing that's saved: there is no lable."])
        enum Misnamed: History { static var steps: [Migration] { [.rename("label", to: "titel"), .rename("items[].count", to: "pieces")] } }
        expectEqual(try told(Renamed<Misnamed>.self).verdict.problems, ["“rename label to titel” calls it titel, which isn't stored here."])
        enum Half: History { static var steps: [Migration] { [.rename("label", to: "title")] } }
        expectEqual(try told(Renamed<Half>.self).verdict.problems, ["boards already saved hold items[].count, and nothing reads it now. items[].pieces is new."])
        enum Gone: History { static var steps: [Migration] { [.remove("label"), .remove("items[].count")] } }
        expectEqual(try told(Renamed<Gone>.self).verdict.problems, [], "removed on purpose: the new names are additions")
    },
    test("another type, a choice there's none of now, and a number made whole each ask for a change") {
        let verdict = try told(Retyped<Nothing>.self).verdict
        expectEqual(verdict.problems.map { $0.replacing(/[0-9]+\.5/, with: "N") }, [
            "boards already saved hold items[].count as N, and it reads as a whole number now.",
            "boards already saved hold seal as N, and it reads as text now.",
            "boards already saved hold size \"small\", which is none of its choices now.",
        ])
        expectEqual(verdict.steps.map(\.line), [
            ".change(\"items[].count\") { (old: Double) in … }", ".change(\"seal\") { (old: Double) in … }",
            ".change(\"size\") { (old: String) in old == \"small\" ? \"…\" : old }",
        ])
        enum Steps: History {
            static var steps: [Migration] {
                [.change("items[].count") { (count: Double) in count.rounded() }, .change("seal") { (seal: Double) in "\(seal)" },
                 .change("size") { (size: String) in size == "small" ? "little" : size }]
            }
        }
        expectEqual(try told(Retyped<Steps>.self).verdict.problems, [])
        enum Partly: History {
            static var steps: [Migration] {
                [.change("items[].count") { (count: Double) in count.rounded() }, .change("seal") { (seal: Double) in "\(seal)" },
                 .change("size") { (size: String) in size == "large" ? "little" : size }]
            }
        }
        expectEqual(try told(Retyped<Partly>.self).verdict.problems, ["boards already saved hold size \"small\", which is none of its choices now."], "every choice is tried")
    },
    test("a member that has to be there, and one left out that means something else now, ask to be filled") {
        expectEqual(try told(Stricter<Nothing>.self).verdict.problems, ["owner is required, and nothing saved has one."])
        enum Owned: History { static var steps: [Migration] { [.fill("owner", with: "no one")] } }
        let verdict = try told(Stricter<Owned>.self).verdict
        expectEqual(verdict.problems, [
            "where label is left out, as a board leaves one at its default, it was \"\" and is \"Unlabelled\" now.",
            "seal could be left out, and a saved one without it doesn't read now.",
        ])
        expectEqual(verdict.steps.map(\.line), [".fill(\"label\", with: \"\")", ".fill(\"seal\", with: …)"])
        enum Filled: History { static var steps: [Migration] { [.fill("owner", with: "no one"), .fill("label", with: ""), .fill("seal", with: 0.5)] } }
        expectEqual(try told(Stricter<Filled>.self).verdict.problems, [])
        enum Follows: History { static var steps: [Migration] { [.fill("owner", with: "no one"), .fill("label", with: "Unlabelled"), .fill("seal", with: 0.5)] } }
        expectEqual(try told(Stricter<Follows>.self).verdict.problems, [], "they may follow the new default, if someone says so")
        enum Elsewhere: History { static var steps: [Migration] { [.fill("ownr", with: "no one")] } }
        expectEqual(try told(Stricter<Elsewhere>.self).verdict.problems, ["“fill ownr” fills ownr, which isn't stored here."])
    },
    test("a board leaves out a member at its default, so a default that changes, or is handed over with none, asks for it to be filled in") {
        let main = try check(registry(Trunk.self), "trunk").record()
        expectEqual(main.problem, nil)
        // A default in a default: the lid where it's left out whole, and its hinges where the rest of it isn't.
        let heavier = try check(registry(Heavier<Nothing>.self), "trunk").verdict(against: main.record)
        expectEqual(heavier.problems, [
            "where lid is left out, as a board leaves one at its default, lid.hinges was 2 and is 3 now.",
            "where lid.hinges is left out, as a board leaves one at its default, it was 2 and is 3 now.",
        ])
        expectEqual(heavier.steps.map(\.line), [".fill(\"lid\", with: [\"hinges\": 2, \"padded\": false])", ".fill(\"lid.hinges\", with: 2)"])
        enum Kept: History { static var steps: [Migration] { [.fill("lid", with: ["hinges": 2, "padded": false]), .fill("lid.hinges", with: 2)] } }
        expectEqual(try check(registry(Heavier<Kept>.self), "trunk").verdict(against: main.record).problems, [])

        enum Handed: History { static var steps: [Migration] { [.handOver("stage", to: Stage.self)] } }
        let handed = try check(registry(Staged<Handed>.self, holding: Stage.self), "trunk").verdict(against: main.record)
        expectEqual(handed.problems, ["where stage is left out, as a board leaves one at its default, it was \"new\" and is nothing now."])
        expect(handed.steps.map { [$0.line, $0.when] } == [[".fill(\"stage\", with: \"new\")", "before it's handed over"]], "\(handed.steps)")
        enum Filled: History { static var steps: [Migration] { [.fill("stage", with: "new"), .handOver("stage", to: Stage.self)] } }
        expectEqual(try check(registry(Staged<Filled>.self, holding: Stage.self), "trunk").verdict(against: main.record).problems, [])
        expectEqual(try check(registry(Staged<Handed>.self, holding: NewStage.self), "trunk").verdict(against: main.record).problems, [], "the property's default is what it was")
    },
    test("a member that had to be there and needn't now passes, and says what it costs a build that needs it") {
        struct Strict: BoxShapeProps {
            static let kind: ShapeKind = "keg"
            static let properties = Properties<Strict> { Property("frame", \.frame).required(); Property("litres", \.litres).required() }
            var frame: CGRect = .zero
            var litres = 50
        }
        struct Loose: BoxShapeProps {
            static let kind: ShapeKind = "keg"
            static let properties = Properties<Loose> { Property("frame", \.frame).required(); Property("litres", \.litres) }
            var frame: CGRect = .zero
            var litres = 50
        }
        let verdict = try check(registry(Loose.self), "keg").verdict(against: check(registry(Strict.self), "keg").record().record)
        expectEqual(verdict.problems, [])
        expectEqual(verdict.notes, ["keg may leave out litres now, and a board does where it's at its default: a build from before needs it, and hides those."])
    },
    test("steps on main stay, first and in their order; one that does nothing, or takes away what it doesn't say, is refused") {
        enum Dropped: History { static var steps: [Migration] { [] } }
        expectEqual(try told(Same<Dropped>.self).verdict.problems, ["main has 1 steps, and here there are 0: one that landed never goes away."])
        enum Before: History { static var steps: [Migration] { [.fill("seal", with: 1), .rename("name", to: "label")] } }
        expectEqual(try told(Same<Before>.self).verdict.problems, [
            "step 1 is “rename name to label” on main, and “fill seal” here. Steps on main stay as they are and come first, in their order; new ones go after them.",
        ])
        enum Idle: History { static var steps: [Migration] { Carton.migrations + [Migration("seal may be higher") { _ in }] } }
        expectEqual(try told(Same<Idle>.self).verdict.problems, [
            "“seal may be higher” changes nothing that's saved. A member added with a default takes no step: take it out. "
                + "(One that only some saved ones need is a .change of the member.)",
        ])
        // One for values the check didn't try (within a bound that narrowed, say) is the engineer's to judge: it's said.
        enum Clamped: History { static var steps: [Migration] { Carton.migrations + [.change("seal") { (seal: Double) in min(seal, 1000) }] } }
        let clamped = try told(Same<Clamped>.self).verdict
        expectEqual(clamped.problems, [])
        expectEqual(clamped.notes, [
            "“change seal” changes none of the values it was tried on. Keep it only if some saved ones need it.", "crate is at version 2.",
        ])
        enum Mistyped: History { static var steps: [Migration] { Carton.migrations + [.change("itmes[]") { (item: JSONValue) in item }] } }
        expectEqual(try told(Same<Mistyped>.self).verdict.problems, ["“change itmes[]” names nothing that's saved: there is no itmes[]."])
        enum Rebuilt: History {
            static let shouted = Migration.change("items[]") { (item: JSONValue) in
                guard let id = item["id"], let name = item["name"]?.stringValue else { return item }
                return .object(["id": id, "name": .string(name.uppercased())])
            }
            static var steps: [Migration] { Carton.migrations + [shouted] }
        }
        let rebuilt = try told(Same<Rebuilt>.self).verdict
        expectEqual(rebuilt.problems, ["“change items[]” also takes away items[].count."])
        expectEqual(rebuilt.steps.map(\.line), [".remove(\"items[].count\")"])
        enum Over: History { static var steps: [Migration] { Carton.migrations + [.rename("label", to: "size")] } }
        expectEqual(try told(Same<Over>.self).verdict.problems, ["“rename label to size” writes over size, which saved ones hold already."])
        enum Hasty: History {
            struct NoSeal: Error {}
            static let sealed = Migration("the label says the seal") { crate in
                guard let seal = crate["seal"]?.numberValue else { throw NoSeal() }
                crate["label"] = .string("sealed at \(seal)")
            }
            static var steps: [Migration] { Carton.migrations + [sealed, .remove("seal")] }
        }
        let hasty = try told(Same<Hasty>.self).verdict.problems
        expectEqual(hasty.count, 1, "\(hasty)")
        expect(hasty.first?.hasPrefix("seal could be left out, and a saved one without it doesn't read now") == true, "a step is tried without what a later one takes away")
        enum Halved: History { static var steps: [Migration] { Carton.migrations + [.change("seal") { (seal: Double) in seal / 2 }] } }
        expectEqual(try told(Same<Halved>.self).verdict.problems, [], "another unit, which no check would have asked for")
        enum Scaled: History { static var steps: [Migration] { Carton.migrations + [.change("items[].count") { (count: Double) in count * 100 }] } }
        let scaled = try told(Same<Scaled>.self).verdict
        expectEqual(scaled.problems, ["where items[].count is left out, as a board leaves one at its default, it was 150 and is 1.5 now."], "its default stayed in the old unit")
        expectEqual(scaled.steps.map(\.line), [".fill(\"items[].count\", with: 150)"])
    },
    test("text that may mean something now asks for a step, which may leave it as it is") {
        let main = try check(registry(property: PlainRemark.self), "remark").record()
        expectEqual(main.problem, nil)
        let plain = try check(registry(property: MarkedRemark<Nothing>.self), "remark").verdict(against: main.record)
        expectEqual(plain.problems, ["it was saved as plain text and is read as text/x-markup now, so what's saved could mean something else."])
        enum Escaped: History { static var steps: [Migration] { [Migration("remarks may hold markup") { $0 = .string(($0.stringValue ?? "").replacing("@[", with: "\\@[")) }] } }
        expectEqual(try check(registry(property: MarkedRemark<Escaped>.self), "remark").verdict(against: main.record).problems, [])
    },
    test("what's coded by hand is held to it too: a member it doesn't write back, and one it doesn't know") {
        let berth = try check(registry(property: Berth.self), "berth"), (record, problem) = berth.record()
        expect(problem?.hasPrefix("the property berth: no example of it holds quay") == true, problem ?? "nothing said")
        let past = berth.readsPast(record)
        expectEqual(past.count, 1)
        expect(past.first?.hasPrefix("the property berth reads past what it doesn't know in itself") == true, past.first ?? "nothing said")
        expectEqual(try check(registry(Carton.self), "crate").readsPast(try check(registry(Carton.self), "crate").record().record), [], "a property list does it by itself")
    },
    test("every version main recorded still comes through") {
        let older = StoredRecord(steps: [], schema: [:], examples: [["frame": [[0, 0], [1, 1]], "name": "From before"]])
        expectEqual(try check(registry(Carton.self), "crate").verdict(onOlder: older).problems, [])
        let odd = StoredRecord(steps: [], schema: [:], examples: [["frame": [[0, 0], [1, 1]], "colour": "red"]])
        expectEqual(try check(registry(Carton.self), "crate").verdict(onOlder: odd).problems, ["one that's saved doesn't read now: this build doesn't know colour."])
    },
])
