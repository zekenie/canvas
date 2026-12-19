import Canvas
import CanvasRPC
import Foundation
import TestKit

/// Holds everything boards of `registry`'s plugins store to what main's boards already hold, so a member
/// renamed, removed or retyped without a step fails, saying which step to write (`Migration`), and an
/// addition just passes. `StoredCheck` is the check.
///
/// `directory` keeps a record of each type at each version, `kinds/table.v2.json`: its schema, examples as
/// that version's code wrote them, and its steps. This writes it, an addition into today's and a step into
/// the next version's, and nobody edits it: what it holds today's code to is main's record, as git has it,
/// never the one in the checkout. So what never landed can be renamed, and its steps rewritten, freely, and
/// a conflict in a record is settled by taking either side and running this again. `say` hears what a
/// change came to.
@MainActor
public func expectStoredSchemas(in registry: Registry, directory: String, repository: String = ".", say: (String) -> Void = { print($0) },
                                file: StaticString = #fileID, line: UInt = #line) {
    let landed: LandedRecords
    do { landed = try LandedRecords(directory: directory, repository: repository) } catch {
        return expect(false, "\(error)", file: file, line: line)
    }
    let folder = RecordFolder("\(repository)/\(directory)"), stored = registry.storedTypes
    for type in stored {
        let check = StoredCheck(type, in: registry), name = folder.name(of: type.place), (today, problem) = check.record()
        if let problem {
            expect(false, problem, file: file, line: line)
            continue
        }
        for says in check.readsPast(today) { expect(false, says, file: file, line: line) }
        // Held to itself, so a type the check can't follow fails as it's recorded, and not once it has landed.
        for says in check.verdict(against: today).problems { expect(false, "\(check.name), held to its own record: \(says)", file: file, line: line) }
        // Main's record is under what it was called, until what it's called now has landed: of several names, the last,
        // which no other's record says it had before.
        let former = type.formerly.map { folder.name(of: type.place, called: $0) }
        func mains(_ landed: [String: [Int: StoredRecord]]) -> [Int: StoredRecord] {
            let earlier = Set(former.flatMap { (landed[$0] ?? [:]).values.flatMap(\.formerly) }.map { folder.name(of: type.place, called: $0) })
            return landed[name] ?? former.lazy.filter { !earlier.contains($0) }.compactMap { landed[$0] }.first ?? [:]
        }
        let base = mains(landed.base), tip = mains(landed.tip)
        var main = base.max { $0.key < $1.key }?.value
        if let latest = tip.max(by: { $0.key < $1.key })?.value, main.map({ !latest.storesTheSame(as: $0) }) ?? true {
            // Main has changed it since this branch left: the same way, as a branch that already landed has, or another.
            guard today.storesTheSame(as: latest) || main.map(today.storesTheSame) ?? false else {
                expect(false, "main has changed what \(check.name) stores since this branch left it: rebase onto main, then run this again.", file: file, line: line)
                continue
            }
            if today.storesTheSame(as: latest) { main = latest }
        }
        var verdict = main.map(check.verdict(against:)) ?? StoredCheck.Verdict(notes: ["\(check.name) is stored from now on."])
        if verdict.problems.isEmpty {
            let older = base.sorted { $0.key < $1.key }.dropLast().map(\.value) + former.flatMap { (landed.base[$0] ?? [:]).sorted { $0.key < $1.key }.map(\.value) }
            for record in older { verdict.problems += check.verdict(onOlder: record).problems }
        }
        guard verdict.problems.isEmpty else {
            expect(false, verdict.text(check.name, type.typeName), file: file, line: line)
            continue
        }
        if folder.keep(today, as: name, version: type.version, landed: landed.files) {
            say((verdict.notes + ["    Recorded in \(directory)/\(name).v\(type.version).json, which goes in with the change."]).joined(separator: "\n"))
        }
    }
    let known = Set(stored.flatMap { type in ([type.place.name] + type.formerly).map { folder.name(of: type.place, called: $0) } })
    for gone in folder.others(than: known) {
        guard landed.base[gone] != nil else {
            folder.remove(gone)
            continue
        }
        // What it may be called now: a type of its sort that main doesn't have.
        let sort = gone.prefix { $0 != "/" }, name = gone.split(separator: "/").last!
        let new = stored.filter { folder.name(of: $0.place).hasPrefix(sort + "/") && landed.tip[folder.name(of: $0.place)] == nil && $0.formerly.isEmpty }
        expect(false, "main's boards store \(name), and nothing here does: what they hold of it would be hidden."
            + (new.isEmpty ? "\n  If something here was called that, its `formerly` has to say so, for good." : "\n  If it's \(new.map(\.place.name).joined(separator: " or ")) now, say so in \(new.map(\.typeName).joined(separator: " or ")), beside its \(sort == "kinds" ? "kind" : "key"):"
                + "\n      public static let formerly: [\(sort == "kinds" ? "ShapeKind" : "PropertyKey")] = [\"\(name)\"]")
            + "\n  If it's meant to go, delete \(directory)/\(gone).v*.json.", file: file, line: line)
    }
}

/// Holds shapes and values older builds saved to what they were: each file of `directory`'s `kinds`, `added`
/// and `file`, `<name>.v<N>.json`, must read with nothing left over, and one at today's version must come
/// back with all it holds. They show forms the records' examples don't: a text with real mentions. A new one
/// is never needed. `places` picks some.
@MainActor
public func expectFixtures(in registry: Registry, directory: String, of places: [StoredType.Place]? = nil, file: StaticString = #fileID, line: UInt = #line) {
    let folder = RecordFolder(directory)
    for type in registry.storedTypes where places?.contains(type.place) ?? true {
        let check = StoredCheck(type, in: registry), names = ([type.place.name] + type.formerly).map { folder.name(of: type.place, called: $0) }
        for (name, version, data) in names.flatMap({ name in folder.files(name).sorted { $0.key < $1.key }.map { (name, $0.key, $0.value) } }) {
            let path = "\(directory)/\(name).v\(version).json"
            guard version <= type.version, let saved = try? JSON(data: data) else {
                expect(false, version > type.version ? "\(path) is newer than \(check.name), which is at version \(type.version)" : "\(path) isn't JSON", file: file, line: line)
                continue
            }
            do {
                let written = try check.readBack(saved, at: version)
                guard version == type.version else { continue }
                let lost = StoredCheck.differences(saved, written).filter { $0.was != nil }.map(\.path)
                expect(lost.isEmpty, "\(path) doesn't come back as it was: \(lost.joined(separator: ", "))", file: file, line: line)
            } catch {
                expect(false, "\(path) doesn't read: \(BoardCodec.describe(error))", file: file, line: line)
            }
        }
    }
}

/// Shapes of `kind` that between them hold every member and choice its schema lists, read as a board's are:
/// for a test that goes over every shipped kind, which a new kind or member then needs nothing written for.
@MainActor
public func exampleShapes(of kind: ShapeKind, in registry: Registry) throws -> [AnyShapeRecord] {
    let stored = try require(registry.storedTypes.first { $0.place == .kind(kind) })
    return try StoredCheck(stored, in: registry).record().record.examples.map {
        try registry.boardCodec.decodeRecord(props: JSONEncoder().encode($0), kind: kind, version: stored.version)
    }
}

/// The records in a checkout.
@MainActor
private struct RecordFolder {
    let directory: String
    init(_ directory: String) { self.directory = directory }

    /// Where its records are: under `name`, if it was called something else.
    func name(of place: StoredType.Place, called name: String? = nil) -> String {
        switch place {
        case .kind: "kinds/\(name ?? place.name)"
        case .property: "added/\(name ?? place.name)"
        case .fileProperty: "file/\(name ?? place.name)"
        }
    }

    /// `kinds/table.v2.json` as its name and version.
    static func parts(_ file: String) -> (name: String, version: Int)? {
        guard file.hasSuffix(".json"), let dot = file.dropLast(5).range(of: ".v", options: .backwards), let version = Int(file.dropLast(5)[dot.upperBound...]) else { return nil }
        return (String(file[..<dot.lowerBound]), version)
    }

    private static func file(_ name: String, _ version: Int) -> String { "\(name).v\(version).json" }
    private func url(_ file: String) -> URL { URL(fileURLWithPath: "\(directory)/\(file)") }

    private var all: [String] {
        ["kinds", "added", "file"].flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(atPath: "\(directory)/\(folder)")) ?? []).map { "\(folder)/\($0)" }
        }.sorted()
    }

    func files(_ name: String) -> [Int: Data] {
        all.reduce(into: [:]) { found, file in
            guard let parts = Self.parts(file), parts.name == name else { return }
            found[parts.version] = try? Data(contentsOf: url(file))
        }
    }

    /// The names recorded here besides `names`.
    func others(than names: Set<String>) -> [String] { Set(all.compactMap { Self.parts($0)?.name }).subtracting(names).sorted() }

    func remove(_ name: String) {
        for version in files(name).keys { try? FileManager.default.removeItem(at: url(Self.file(name, version))) }
    }

    /// Writes today's record, unless the one here already stores the same, and leaves the versions before it
    /// as main has them. Whether it wrote today's.
    func keep(_ record: StoredRecord, as name: String, version: Int, landed: [String: Data]) -> Bool {
        let here = files(name), target = url(Self.file(name, version))
        try? FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        for other in Set(here.keys).union(0..<version) where other != version {
            let file = Self.file(name, other), main = other < version ? landed[file] : nil
            if let main, main != here[other] { try? main.write(to: url(file), options: .atomic) }
            if main == nil, here[other] != nil { try? FileManager.default.removeItem(at: url(file)) }
        }
        if let data = here[version], let kept = StoredRecord(data), kept.storesTheSame(as: record), !kept.examples.isEmpty { return false }
        do { try record.data.write(to: target, options: .atomic) } catch { expect(false, "\(target.path) can't be written: \(error)") }
        return true
    }
}

/// Main's records, as git has them: where this branch left main, and at main now.
@MainActor
private struct LandedRecords {
    /// By name, then version.
    let base: [String: [Int: StoredRecord]]
    let tip: [String: [Int: StoredRecord]]
    /// The base's files, as they are.
    let files: [String: Data]

    struct Problem: Error, CustomStringConvertible { let description: String }

    init(directory: String, repository: String) throws {
        func git(_ arguments: [String], input: String? = nil) throws -> ProcessOutput {
            try run(URL(fileURLWithPath: "/usr/bin/git"), ["-C", repository] + arguments, input: input)
        }
        func commit(_ arguments: [String]) throws -> String? {
            let found = try git(arguments)
            return found.status == 0 ? found.output.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        }
        // Main as this repository knows it: its own branch, or the remote's where that is ahead (a branch cut from it, the local one left behind).
        let mains = try ["main", "origin/main"].compactMap { try commit(["rev-parse", "--verify", "--quiet", "\($0)^{commit}"]) }
        guard var main = mains.first else {
            throw Problem(description: "what boards store is held to what main writes, and this checkout has no main: git fetch origin main:main")
        }
        if let remote = mains.last, remote != main, try commit(["merge-base", main, remote]) == main { main = remote }
        let base = try commit(["merge-base", "HEAD", main]) ?? main
        files = try Self.files(in: directory, at: base, git)
        self.base = Self.records(files)
        tip = base == main ? self.base : Self.records(try Self.files(in: directory, at: main, git))
    }

    /// One that isn't a record (a conflict that landed in it) is as good as none: it's written again.
    private static func records(_ files: [String: Data]) -> [String: [Int: StoredRecord]] {
        files.reduce(into: [:]) { records, file in
            guard let parts = RecordFolder.parts(file.key), let record = StoredRecord(file.value) else { return }
            records[parts.name, default: [:]][parts.version] = record
        }
    }

    /// The files under `directory` at a commit, by their place in it.
    private static func files(in directory: String, at commit: String, _ git: ([String], String?) throws -> ProcessOutput) throws -> [String: Data] {
        let listed = try git(["ls-tree", "-r", "--name-only", commit, "--", directory + "/"], nil)
        guard listed.status == 0 else { throw Problem(description: "git can't list what main records: \(listed.error)") }
        let paths = listed.output.split(separator: "\n").map(String.init).filter { $0.hasSuffix(".json") }
        guard !paths.isEmpty else { return [:] }
        // Each as "<id> blob <size>", then its bytes and a line's end.
        let read = try git(["cat-file", "--batch"], paths.map { "\(commit):\($0)\n" }.joined())
        var bytes = Data(read.output.utf8)[...], files: [String: Data] = [:]
        for path in paths {
            guard let end = bytes.firstIndex(of: UInt8(ascii: "\n")), let size = String(decoding: bytes[..<end], as: UTF8.self).split(separator: " ").last.flatMap({ Int($0) }),
                  let from = bytes.index(end, offsetBy: 1, limitedBy: bytes.endIndex), let to = bytes.index(from, offsetBy: size, limitedBy: bytes.endIndex) else {
                throw Problem(description: "git can't read \(path) at \(commit)")
            }
            files[String(path.dropFirst(directory.count + 1))] = Data(bytes[from..<to])
            bytes = bytes[to...].dropFirst()
        }
        return files
    }
}
