import Canvas
import CanvasRPC
import Foundation
import TestKit

/// What boards of one version hold of one type, as the check records it in `Fixtures/schemas`: its
/// schema, values written by that version's own code that between them hold every member and choice, the
/// names of the steps that led to it, as many as its version, and what it was called before, if it was.
public struct StoredRecord: Equatable {
    public var formerly: [String]
    public var steps: [String]
    public var schema: JSONObject
    public var examples: [JSONValue]

    public init(formerly: [String] = [], steps: [String], schema: JSONObject, examples: [JSONValue]) {
        (self.formerly, self.steps, self.schema, self.examples) = (formerly, steps, schema, examples)
    }

    public init?(_ data: Data) {
        guard let json = try? JSON(data: data), let steps = json["steps"]?.arrayValue, let schema = json["schema"]?.objectValue,
              let examples = json["examples"]?.arrayValue else { return nil }
        self.init(formerly: json["formerly"]?.arrayValue?.compactMap(\.stringValue) ?? [], steps: steps.compactMap(\.stringValue), schema: schema, examples: examples)
    }

    public var data: Data {
        var json: JSONObject = ["steps": .array(steps.map(JSON.string)), "schema": .object(schema), "examples": .array(examples)]
        if !formerly.isEmpty { json["formerly"] = .array(formerly.map(JSON.string)) }
        return Data((JSON.object(json).prettyText + "\n").utf8)
    }

    /// Whether it stores the same: the examples are only made from it.
    func storesTheSame(as other: StoredRecord) -> Bool { formerly == other.formerly && steps == other.steps && schema == other.schema }
}

/// Holds one stored type to what boards of main already hold of it. Values main's own code wrote go through
/// the steps added since and are read by today's code, and then:
///
/// 1. everything a saved value holds comes back as it was;
/// 2. leaving a member out still means what it meant;
/// 3. a step takes nothing away but by `.remove`, `.rename` or `.handOver`;
/// 4. text still means what it meant;
/// 5. steps on main stay first, in their order, and a new one names something stored and writes over nothing.
///    (A `.change` that changes none of these values is said as the record is written, since some saved one may
///    need it; a whole-value step that changes none is refused, as an addition needs none.)
@MainActor
public struct StoredCheck {
    let stored: StoredType
    let registry: Registry
    let codec: BoardCodec
    let today: StoredSchema

    public init(_ stored: StoredType, in registry: Registry) {
        self.stored = stored
        self.registry = registry
        codec = registry.boardCodec
        today = StoredSchema(stored.schema.json)
    }

    /// What it's called in a message: a kind's name, else what keeps the value.
    var name: String {
        switch stored.place {
        case .kind(let kind): kind.rawValue
        case .property(let key): "the property \(key)"
        case .fileProperty(let key): "the file's \(key)"
        }
    }

    public struct Verdict {
        /// What boards lose or would misread, each a sentence.
        public var problems: [String] = []
        /// Lines to add to its migrations, each with when it's the one.
        public var steps: [(line: String, when: String)] = []
        /// What an addition or a step came to, for whoever made it.
        public var notes: [String] = []

        mutating func suggest(_ line: String, _ when: String) {
            if !steps.contains(where: { $0.line == line }) { steps.append((line, when)) }
        }

        func text(_ name: String, _ typeName: String) -> String {
            var text = "\(name): " + problems.joined(separator: "\n    ")
            if !steps.isEmpty {
                let width = steps.map(\.line.count).max()!
                text += "\n  Add to \(typeName).migrations, last:\n" + steps.map { step in
                    "      " + (step.when.isEmpty ? step.line : step.line.padding(toLength: width, withPad: " ", startingAt: 0) + "    " + step.when)
                }.joined(separator: "\n")
                text += "\n  (Migration.swift has the other steps. A member added with a default needs none.)"
            }
            return text
        }
    }

    /// What a run prints for a verdict that failed.
    public func message(_ verdict: Verdict) -> String { verdict.text(name, stored.typeName) }

    // MARK: Against main

    public func verdict(against landed: StoredRecord) -> Verdict {
        var verdict = Verdict()
        let steps = stored.migrations, same = zip(steps, landed.steps).prefix(while: isStep).count
        guard same == landed.steps.count else {
            verdict.problems = [same < steps.count
                ? "step \(same + 1) is “\(landed.steps[same])” on main, and “\(steps[same].name)” here. "
                    + "Steps on main stay as they are and come first, in their order; new ones go after them."
                : "main has \(landed.steps.count) steps, and here there are \(steps.count): one that landed never goes away."]
            return verdict
        }
        let new = Array(stored.migrations.dropFirst(landed.steps.count)), before = StoredSchema(landed.schema), known = Set(today.members.map(\.path))
        var stages = [landed.examples]
        for step in new {
            do { stages.append(try stages.last!.map { try Self.after([step], $0) }) } catch {
                verdict.problems = ["“\(step.name)” fails on one that's saved: \(error)"]
                return verdict
            }
        }
        let stepped = stages.last!, meant = changedMeanings(since: before, new, stages)
        judge(new, stages, known, answering: Set(meant.flatMap { [$0.was, $0.path] }), &verdict)
        guard verdict.problems.isEmpty else { return verdict }

        var misfits: [StoredSchema.Misfit] = []
        for value in stepped { for misfit in today.misfits(of: value) where !misfits.contains(where: misfit.says) { misfits.append(misfit) } }
        let added = today.members.filter { member in !before.members.contains { Self.path($0.path, after: new) == member.path } }
        for misfit in misfits { say(misfit, before, added, &verdict) }
        guard verdict.problems.isEmpty else { return verdict }

        for (value, after) in zip(landed.examples, stepped) { comesBack(value, as: after, at: landed.steps.count, &verdict) }
        guard verdict.problems.isEmpty else { return verdict }
        for change in meant where !change.isAnswered {
            verdict.problems.append("\(Self.called(change.path)) was saved as \(change.before) and is read as \(change.now) now, "
                + "so what's saved could mean something else.")
            verdict.suggest(change.path.isEmpty ? "Migration(\"…\") { text in … }" : ".change(\"\(change.path)\") { (text: String) in … }",
                            "escaping what would (the text as it is, if nothing would)")
        }
        for member in before.members { staysOut(member, landed, new, &verdict) }
        if verdict.problems.isEmpty { note(landed, before, stepped, added, new, &verdict) }
        return verdict
    }

    /// Whether a step is the one main recorded by name. One that hands a member over is named for the property too,
    /// which may be called something else since.
    private func isStep(_ step: Migration, _ landed: String) -> Bool {
        guard step.name != landed, case .handsOver(let member, let key, _) = step.effect else { return step.name == landed }
        let former = registry.storedTypes.first { $0.place == .property(key) }?.formerly ?? []
        return former.contains { landed == "\(member) becomes the \($0) property" }
    }

    /// What became of the version before main's newest: it reads, and comes back whole.
    public func verdict(onOlder record: StoredRecord) -> Verdict {
        var verdict = Verdict()
        let since = Array(stored.migrations.dropFirst(record.steps.count))
        for value in record.examples {
            do { comesBack(value, as: try Self.after(since, value), at: record.steps.count, &verdict) } catch {
                verdict.problems.append("one saved at version \(record.steps.count) fails a step: \(error)")
            }
        }
        return verdict
    }

    /// A new step does what it says, and nothing it doesn't.
    private func judge(_ new: [Migration], _ stages: [[JSONValue]], _ known: Set<String>, answering meant: Set<String>, _ verdict: inout Verdict) {
        for (index, step) in new.enumerated() {
            let before = stages[index], after = stages[index + 1], later = Array(new[(index + 1)...])
            let taken = { (path: String) in Migration.change(path) { (_: JSONValue) -> JSONValue? in Optional<JSONValue>.none } }
            func holds(_ path: String) -> Bool { before.contains { (try? Self.after([taken(path)], $0)) != $0 } }
            func isStored(_ path: String) -> Bool { Self.path(path, after: later).map(known.contains) ?? true }
            switch step.effect {
            case .renames(let path, let name):
                let renamed = StoredSchema.joined(StoredSchema.split(path).parent, name)
                if !holds(path) {
                    verdict.problems.append("“\(step.name)” names nothing that's saved: there is no \(path).")
                } else if !isStored(renamed) {
                    verdict.problems.append("“\(step.name)” calls it \(renamed), which isn't stored here.")
                } else if holds(renamed) {
                    verdict.problems.append("“\(step.name)” writes over \(renamed), which saved ones hold already.")
                    verdict.suggest(".remove(\"\(renamed)\")", "before it, if what they hold there should go")
                    verdict.suggest("Migration(\"…\") { value in … }", "in its place, if the two should be joined")
                }
            case .removes(let path):
                if !holds(path) { verdict.problems.append("“\(step.name)” names nothing that's saved: there is no \(path).") }
            case .handsOver(let path, let key, let version):
                let now = registry.storedTypes.first { $0.place == .property(key) }?.version
                if !holds(path) {
                    verdict.problems.append("“\(step.name)” names nothing that's saved: there is no \(path).")
                } else if let now, now != version {
                    verdict.problems.append("“\(step.name)” hands it over at version \(version) of \(key), which is at \(now): "
                        + "give it `version: \(now)`.")
                }
            case .fills(let path):
                if !isStored(path) {
                    verdict.problems.append("“\(step.name)” fills \(path), which isn't stored here.")
                }
            case .changes(let path):
                if !holds(path) {
                    verdict.problems.append("“\(step.name)” names nothing that's saved: there is no \(path).")
                } else if before == after, !meant.contains(path) {
                    verdict.notes.append("“\(step.name)” changes none of the values it was tried on. Keep it only if some saved ones need it.")
                }
            case .rewrites:
                if before == after { verdict.problems.append("“\(step.name)” changes nothing that's saved. A member added with a default takes no step: take it out. "
                    + "(One that only some saved ones need is a .change of the member.)") }
            }
            // A closure may add and change; what it takes away has to be said.
            let own: String? = if case .changes(let path) = step.effect { path } else { nil }
            switch step.effect {
            case .changes, .rewrites:
                for (was, now) in zip(before, after) {
                    for path in Self.gone(was, now) where path != own {
                        let says = "“\(step.name)” also takes away \(path)."
                        if !verdict.problems.contains(says) { verdict.problems.append(says) }
                        verdict.suggest(".remove(\"\(path)\")", "after it, with it left in place by the step, if it should go")
                    }
                }
            default: break
            }
        }
    }

    /// A member, or a type, that a saved value has and today's code doesn't.
    private func say(_ misfit: StoredSchema.Misfit, _ before: StoredSchema, _ added: [StoredSchema.Member], _ verdict: inout Verdict) {
        switch misfit {
        case .unread(let path):
            let (parent, name) = StoredSchema.split(path), key = PropertyKey(rawValue: name)
            // What it may be called now: a new member beside it, of its type.
            let reads = before.members.first { $0.path == path }?.reads
            let beside = added.filter { $0.reads == reads && StoredSchema.split($0.path).parent == parent && !$0.path.hasSuffix("[]") }.map(\.path)
            verdict.problems.append("boards already saved hold \(path), and nothing reads it now."
                + (beside.isEmpty ? "" : " \(beside.joined(separator: " and ")) \(beside.count == 1 ? "is" : "are") new."))
            for new in beside.prefix(3) { verdict.suggest(".rename(\"\(path)\", to: \"\(StoredSchema.split(new).name)\")", "if that's its new name") }
            if case .kind(let kind) = stored.place, parent.isEmpty, registry.properties(for: kind).contains(key),
               let property = registry.storedTypes.first(where: { $0.place == .property(key) }) {
                let version = property.version == 0 ? "" : ", version: \(property.version)"
                verdict.suggest(".handOver(\"\(path)\", to: \(property.typeName).self\(version))", "if the added property holds it now")
            }
            verdict.suggest(".remove(\"\(path)\")", "if it should go")
        case .retyped(let path, let held, let reads):
            verdict.problems.append("boards already saved hold \(Self.called(path)) as \(Self.short(held)), and it reads as \(reads) now.")
            verdict.suggest(path.isEmpty ? "Migration(\"…\") { value in … }" : ".change(\"\(path)\") { (old: \(Self.type(of: held))) in … }",
                            "giving what it holds now")
        case .unknownChoice(let path, let held):
            verdict.problems.append("boards already saved hold \(Self.called(path)) \(Self.short(held)), which is none of its choices now.")
            verdict.suggest(".change(\"\(path)\") { (old: String) in old == \(Self.short(held)) ? \"…\" : old }", "with what it's called now")
        case .missing(let path):
            verdict.problems.append("\(path) is required, and nothing saved has one.")
            verdict.suggest(".fill(\"\(path)\", with: …)", "with what saved ones hold (or give it a default, and no step)")
        }
    }

    /// Everything the steps leave of a saved value reads, and is written back the same.
    private func comesBack(_ value: JSONValue, as stepped: JSONValue, at version: Int, _ verdict: inout Verdict) {
        let written: JSONValue
        do { written = try readBack(value, at: version) } catch {
            verdict.problems.append("one that's saved doesn't read now: \(BoardCodec.describe(error)).")
            return
        }
        for (path, was, now) in Self.differences(stepped, written) {
            guard let was else { continue }
            let says = "\(Self.called(path)) is saved as \(Self.short(was)), and comes back as \(now.map(Self.short) ?? "nothing")."
            if !verdict.problems.contains(says) { verdict.problems.append(says) }
        }
    }

    /// What a saved value without the member reads as is what it was. A board leaves a member out where it's at
    /// its default, so one changed here would change every shape that had it. (Under a step that changes the
    /// member, the default it had is changed the same way. One a step hands over is looked for in the property
    /// that holds it now: what was left out was never handed over.)
    private func staysOut(_ member: StoredSchema.Member, _ landed: StoredRecord, _ new: [Migration], _ verdict: inout Verdict) {
        let path = member.path, version = landed.steps.count
        guard !member.isRequired, !path.isEmpty else { return }
        // One filled in, or taken away, means what the step says; the steps still run on a value without it.
        let isSaid = isFilled(path, by: new), handed = Self.handed(path, by: new), place = handed?.path ?? Self.path(path, after: new)
        func reads(_ value: JSONValue) throws -> JSONValue {
            guard let key = handed?.key, case .kind(let kind) = stored.place else { return try readBack(value, at: version) }
            let held = try codec.decodeRecord(props: JSONEncoder().encode(value), kind: kind, version: version).propertiesJSON?[key.rawValue]
            return .object(held.map { [key.rawValue: $0] } ?? [:])
        }
        for value in landed.examples {
            guard let without = try? Self.after([.remove(path)], value), without != value else { continue }
            guard !isSaid, let now = place else {
                do { _ = try readBack(without, at: version) } catch {
                    let says = "\(path) could be left out, and a saved one without it doesn't read now: \(BoardCodec.describe(error))."
                    if !verdict.problems.contains(says) { verdict.problems.append(says) }
                }
                continue
            }
            var says: String?, line = ".fill(\"\(now)\", with: …)", when = "so that saved ones say it"
            do {
                let read = try reads(without)
                if let initial = member.initial {
                    // Said where it was, and not filled in: a list's other rows may have no such member.
                    let stated = try reads(Self.after([.change(path) { (_: JSONValue) in initial }], value))
                    if let (at, was, isNow) = Self.differences(stated, read).first {
                        let called = handed == nil ? now : path
                        says = "where \(called) is left out, as a board leaves one at its default, "
                            + "\(at == now ? "it" : at) was \(was.map(Self.short) ?? "nothing") and is \(isNow.map(Self.short) ?? "nothing") now."
                        if handed != nil {
                            (line, when) = (".fill(\"\(path)\", with: \(Self.literal(initial)))", "before it's handed over")
                        } else if let whole = Self.values(at: now, in: stated).first {
                            line = ".fill(\"\(now)\", with: \(Self.literal(whole)))"
                        }
                    }
                } else if handed == nil, let held = Self.differences(read, try Self.after([.remove(now)], read)).first?.was, try reads(without) == read {
                    // (One that reads otherwise each time has a default of its own, a new id, that no schema can state.)
                    says = "\(now) could be left out, and is \(Self.short(held)) now where it is."
                    line = ".fill(\"\(now)\", with: \(Self.literal(held)))"
                }
            } catch { says = "\(now) could be left out, and a saved one without it doesn't read now." }
            if let says, !verdict.problems.contains(says) {
                verdict.problems.append(says)
                verdict.suggest(line, when)
            }
        }
    }

    /// The property a new step hands the member over to, or what it's in, and where in it the member is then.
    private static func handed(_ path: String, by new: [Migration]) -> (key: PropertyKey, path: String)? {
        var path = path
        for step in new {
            if case .handsOver(let named, let key, _) = step.effect, path == named || isInside(path, named) {
                return (key, key.rawValue + path.dropFirst(named.count))
            }
            guard let next = Self.path(path, after: [step]) else { return nil }
            path = next
        }
        return nil
    }

    /// Whether a new step fills the member in, or what it's in: then that's what it means left out.
    private func isFilled(_ path: String, by new: [Migration]) -> Bool {
        var path = path
        return new.contains { step in
            if case .fills(let named) = step.effect { return path == named || Self.isInside(path, named) }
            path = Self.path(path, after: [step]) ?? path
            return false
        }
    }

    /// Text whose schema says it means something else now (`contentMediaType`): what was typed as plain text
    /// may hold what now reads as a mention. `isAnswered` where a new step changes it, or names it and leaves
    /// it as it is: then nothing in it would.
    private func changedMeanings(since before: StoredSchema, _ new: [Migration], _ stages: [[JSONValue]])
        -> [(was: String, path: String, before: String, now: String, isAnswered: Bool)] {
        let now = Dictionary(today.members.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        return before.members.compactMap { member in
            guard let path = Self.path(member.path, after: new), let read = now[path],
                  member.reads == "text", read.reads == "text", read.means != member.means else { return nil }
            var at = member.path
            let isAnswered = new.enumerated().contains { index, step in
                switch step.effect {
                case .changes(let named): return at == named || Self.isInside(at, named)
                case .rewrites: return zip(stages[index], stages[index + 1]).contains { Self.values(at: at, in: $0) != Self.values(at: at, in: $1) }
                default:
                    at = Self.path(at, after: [step]) ?? at
                    return false
                }
            }
            return (member.path, path, member.means ?? "plain text", read.means ?? "plain text", isAnswered)
        }
    }

    // MARK: What it came to

    private func note(_ landed: StoredRecord, _ before: StoredSchema, _ stepped: [JSONValue], _ added: [StoredSchema.Member], _ new: [Migration],
                      _ verdict: inout Verdict) {
        if !new.isEmpty {
            var said: Set<String> = [], changed: [String] = []
            for (was, now) in zip(landed.examples, stepped) {
                for (path, was, now) in Self.differences(was, now) where said.insert(path).inserted {
                    changed.append("    \(Self.called(path)): \(was.map(Self.short) ?? "nothing") → \(now.map(Self.short) ?? "nothing")")
                }
            }
            verdict.notes.append("\(name) is at version \(stored.version)."
                + (changed.isEmpty ? "" : " What the new step\(new.count == 1 ? " does" : "s do") to one that's saved:"))
            verdict.notes += changed
        } else {
            let needed = Set(before.members.filter(\.isRequired).map(\.path))
            for member in today.members where !member.isRequired && needed.contains(member.path) {
                verdict.notes.append("\(name) may leave out \(member.path) now, and a board does where it's at its default: "
                    + "a build from before needs it, and hides those.")
            }
        }
        let outermost = added.filter { member in !member.path.hasSuffix("[]") && !added.contains { Self.isInside(member.path, $0.path) } }
            .filter { member in !new.contains { if case .fills(let path) = $0.effect { path == member.path } else { false } } }
        guard !outermost.isEmpty else { return }
        let paths = outermost.map(\.path), isOne = paths.count == 1
        verdict.notes.append("\(name) stores \(paths.joined(separator: ", ")) now. No step is needed: saved ones read \(isOne ? "its default" : "their defaults").")
        verdict.notes.append("    If they should hold something else: .fill(\"\(paths[0])\", with: …) in \(stored.typeName).migrations.")
    }

    // MARK: Today's record

    /// What today's code writes: every member, choice and form its schema lists, as it's really written. A
    /// problem for what no made shape could show, since a change to it would go unnoticed.
    public func record() -> (record: StoredRecord, problem: String?) {
        var examples: [JSONValue] = [], failed: String?
        for value in today.examples() {
            do {
                let written = try readBack(value, at: stored.version)
                if !examples.contains(written) { examples.append(written) }
            } catch { failed = failed ?? BoardCodec.describe(error) }
        }
        var unseen: [String] = []
        for member in today.members where !member.path.isEmpty && !member.path.hasSuffix("[]") && !member.path.hasSuffix("*") {
            let held = examples.flatMap { Self.values(at: member.path, in: $0) }
            if held.isEmpty { unseen.append(member.path) }
            unseen += member.choices.filter { !held.contains($0) }.map { "\(member.path) \(Self.short($0))" }
        }
        let record = StoredRecord(formerly: stored.formerly, steps: stored.migrations.map(\.name), schema: StoredSchema.plain(stored.schema.json), examples: examples)
        guard !unseen.isEmpty || examples.isEmpty else { return (record, nil) }
        return (record, "\(name): no example of it holds \(unseen.isEmpty ? "anything" : unseen.joined(separator: ", "))"
            + (failed.map { " (\($0))" } ?? "") + ", so a change to what boards hold of it would go unnoticed. Its schema has to say what it takes: "
            + "Property(…).examples(…), or \"examples\" in a schema written by hand.")
    }

    /// An older build must never drop what a newer one wrote: a member, or a choice, it doesn't know comes
    /// back, or keeps what it's in aside. Put in every object and every choice in turn.
    public func readsPast(_ record: StoredRecord) -> [String] {
        let choices = Set(today.members.filter { !$0.choices.isEmpty }.map(\.path))
        var said: [String] = []
        for value in record.examples {
            Self.edits(of: value, choices: choices) { path, edited in
                guard let written = try? readBack(edited, at: stored.version), Self.differences(edited, written).contains(where: { $0.was != nil }) else { return }
                let says = "\(name) reads past what it doesn't know in \(path.isEmpty ? "itself" : path), "
                    + "so a build without a new member, or choice, there would drop it when it saves. Make its type a property list "
                    + "(SchemaDefined), or have its init(from:) say so: decoder.noteUnknownMembers(besides:), noteUnread, noteUnreadItem."
                if !said.contains(says) { said.append(says) }
            }
        }
        return said
    }

    private static func edits(of value: JSONValue, choices: Set<String>, at path: String = "", _ body: (String, JSONValue) -> Void) {
        if choices.contains(path) { body(path, "a choice no one has") }
        switch value {
        case .object(let object):
            body(path, .object(object.merging(["a member no one knows": 1]) { $1 }))
            for (name, held) in object.sorted(by: { $0.key < $1.key }) {
                edits(of: held, choices: choices, at: StoredSchema.joined(path, name)) { path, edited in body(path, .object(object.merging([name: edited]) { $1 })) }
            }
        case .array(let items):
            for (index, held) in items.enumerated() {
                edits(of: held, choices: choices, at: path + "[]") { path, edited in
                    var items = items
                    items[index] = edited
                    body(path, .array(items))
                }
            }
        default: break
        }
    }

    // MARK: Values

    /// A saved value at `version`, read as a board reads it and written as today's build writes it. Throws
    /// where a board would keep it aside.
    func readBack(_ value: JSONValue, at version: Int) throws -> JSONValue {
        let data = try JSONEncoder().encode(value)
        let written = switch stored.place {
        case .kind(let kind): try codec.encodeProps(codec.decodeRecord(props: data, kind: kind, version: version).props)
        case .property(let key): try codec.migrateValue(data, property: key, version: version)
        case .fileProperty(let key): try codec.migrateFileValue(data, property: key, version: version)
        }
        return try JSON(data: written)
    }

    static func after(_ steps: [Migration], _ value: JSONValue) throws -> JSONValue {
        try steps.reduce(into: value) { value, step in try step.apply(to: &value) }
    }

    /// Where two values differ, and what each holds there; null is nothing.
    static func differences(_ a: JSONValue?, _ b: JSONValue?, at path: String = "") -> [(path: String, was: JSONValue?, now: JSONValue?)] {
        let a = a == .null ? nil : a, b = b == .null ? nil : b
        switch (a, b) {
        case _ where a == b: return []
        case (.object(let a)?, .object(let b)?):
            return Set(a.keys).union(b.keys).sorted().flatMap { differences(a[$0], b[$0], at: StoredSchema.joined(path, $0)) }
        case (.array(let a)?, .array(let b)?) where a.count == b.count: return zip(a, b).flatMap { differences($0, $1, at: path + "[]") }
        default: return [(path, a, b)]
        }
    }

    /// Members of objects that stayed objects, and aren't there any more.
    private static func gone(_ was: JSONValue, _ now: JSONValue, at path: String = "") -> [String] {
        switch (was, now) {
        case (.object(let was), .object(let now)):
            was.keys.sorted().flatMap { name in now[name].map { gone(was[name]!, $0, at: StoredSchema.joined(path, name)) } ?? [StoredSchema.joined(path, name)] }
        case (.array(let was), .array(let now)) where was.count == now.count: zip(was, now).flatMap { gone($0, $1, at: path + "[]") }
        default: []
        }
    }

    private static func values(at wanted: String, in value: JSONValue, at path: String = "") -> [JSONValue] {
        if path == wanted { return [value] }
        return switch value {
        case .object(let object): object.flatMap { values(at: wanted, in: $1, at: StoredSchema.joined(path, $0)) }
        case .array(let items): items.flatMap { values(at: wanted, in: $0, at: path + "[]") }
        default: []
        }
    }

    /// Where a member is once the steps have run; nil for one they take away.
    private static func path(_ path: String, after steps: [Migration]) -> String? {
        var path = path
        for step in steps {
            switch step.effect {
            case .renames(let named, let name) where path == named || isInside(path, named):
                path = StoredSchema.joined(StoredSchema.split(named).parent, name) + path.dropFirst(named.count)
            case .removes(let named) where path == named || isInside(path, named): return nil
            case .handsOver(let named, _, _) where path == named || isInside(path, named): return nil
            default: break
            }
        }
        return path
    }

    private static func isInside(_ path: String, _ outer: String) -> Bool { path.hasPrefix(outer + ".") || path.hasPrefix(outer + "[]") }

    // MARK: Words

    private static func called(_ path: String) -> String { path.isEmpty ? "it" : path }

    private static func type(of value: JSONValue) -> String {
        switch value {
        case .string: "String"
        case .number: "Double"
        case .bool: "Bool"
        default: "JSONValue"
        }
    }

    /// A value as a step's code says it.
    private static func literal(_ value: JSONValue) -> String {
        switch value {
        case .null: "nil"
        case .array(let items): "[" + items.map(literal).joined(separator: ", ") + "]"
        case .object(let object): object.isEmpty ? "[:]" : "[" + object.sorted { $0.key < $1.key }.map { "\"\($0)\": \(literal($1))" }.joined(separator: ", ") + "]"
        default: value.compactText
        }
    }

    /// A value on one line, cut where it's long.
    private static func short(_ value: JSONValue) -> String {
        let text = value.compactText
        return text.count > 60 ? text.prefix(57) + "…" : text
    }
}
