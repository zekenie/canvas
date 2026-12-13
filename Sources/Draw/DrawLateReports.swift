import Canvas
import CanvasRPC
import Foundation

// What a run says that only comes once the file has answered what the run changed: a shape's answers to its formulas, and what is
// wrong with a formula that only showed as they were worked out (Types'). A real run asks when the file's answers have settled, the
// second look at its issues (`laterIssues`); a run on a copy, where nothing comes later, as soon as it is drawn.

/// What says the rest of what a run says. Only the sugar makes one (`registrar.drawLateReports`).
@MainActor
public struct DrawLateReporting {
    /// The keys of the members it may add to a row.
    let members: [String]
    let applies: @MainActor (_ drawn: [AnyShapeRecord], CanvasEditor) -> Bool
    let report: @MainActor ([ShapeID], CanvasEditor) -> [ShapeID: DrawShapeReport]
}

/// What reports on a run's shapes once the file has answered: each plugin for members of its own.
public enum DrawLateReports {}

extension DrawLateReports: KeyedExtensionPoint {
    public typealias Contribution = DrawLateReporting
    public static var owner: PluginID { .drawEngine }
    public static func uniqueKeys(of reporting: DrawLateReporting, for _: ShapeTarget) -> [AnyHashable] {
        reporting.members.map { DrawPointKey(name: "\(label) member \($0)") }
    }
    public static func summary(of reporting: DrawLateReporting, for _: ShapeTarget) -> String { label + " members " + reporting.members.joined(separator: ", ") }
    static let label = "draw late reports"

    /// Its members are held to what a report's are (`DrawReports.check`), and none is one a report adds already.
    public static func check(_ registry: Registry) throws(RegistryError) {
        let reported = Set(registry.drawReporting?.members ?? [])
        for reporting in registry.contributions(to: DrawLateReports.self).map(\.value) {
            try checkRowMembers(reporting.members, taken: reported, point: "DrawLateReports", in: registry)
        }
    }
}

extension PluginRegistrar {
    /// Adds to the rows of `canvas draw` what only comes once the file has answered what the run changed. `applies` says whether
    /// there can be anything to say, given the shapes the run draws, so a run on a file that has nothing of it waits for nothing
    /// and is worked out once. `report` is given the shapes of the rows (an edge's is its arrow), in the rows' order, and an
    /// editor whose answers have come (or, past the wait, have come as far as they have), and answers the shapes it has
    /// something to say of: `members` (the keys declared here) go beside the row's own, `problems` after those the row has, and
    /// `warnings` with the run's, each on its row's line (all that a document's run says of it: its verdicts have no such rows). What
    /// the run said already is for the plugin to leave out. At most one plugin adds a member of a name.
    public mutating func drawLateReports(members: [String], applies: @escaping @MainActor (_ drawn: [AnyShapeRecord], CanvasEditor) -> Bool,
                                         _ report: @escaping @MainActor ([ShapeID], CanvasEditor) -> [ShapeID: DrawShapeReport]) {
        contribute(DrawLateReporting(members: members, applies: applies, report: report), to: DrawLateReports.self)
    }
}

extension Registry {
    /// The late reports of every plugin that makes one, as one; nil for none.
    @MainActor var drawLateReporting: DrawLateReporting? {
        let all = contributions(to: DrawLateReports.self).map(\.value)
        guard all.count > 1 else { return all.first }
        return DrawLateReporting(members: all.flatMap(\.members), applies: { drawn, editor in all.contains { $0.applies(drawn, editor) } }) { shapes, editor in
            all.reduce(into: [:]) { said, reporting in
                said.merge(reporting.report(shapes, editor)) { one, other in
                    DrawShapeReport(warnings: one.warnings + other.warnings, problems: one.problems + other.problems,
                                    members: one.members.merging(other.members) { first, _ in first })
                }
            }
        }
    }
}

extension DrawResult {
    /// Adds what the late report says now to the rows and the warnings, once for a run.
    @MainActor
    mutating func reportLate(in editor: CanvasEditor) {
        guard reportsLate, let reporting = editor.registry.drawLateReporting else { return }
        reportsLate = false
        let rows = changes.map { row in row.did == .deleted ? nil : row.arrow ?? row.id.flatMap(UUID.init(uuidString:)).map(ShapeID.init) }
        var seen: Set<ShapeID> = []
        let reports = reporting.report(rows.compactMap { $0 }.filter { seen.insert($0).inserted }, editor)
        let declared = Set(reporting.members)
        var warned: Set<ShapeID> = [], late: [DrawWarning] = []
        for (index, shape) in rows.enumerated() {
            guard let shape, let report = reports[shape] else { continue }
            if warned.insert(shape).inserted {
                late += report.warnings.map { DrawWarning(line: changes[index].line, changes[index].called, issue: $0, about: shape) }
            }
            changes[index].members.merge(report.members.filter { declared.contains($0.key) }) { _, late in late }
            let said = Set(changes[index].problems ?? [])
            let problems = report.problems.filter { !said.contains($0) }
            if !problems.isEmpty { changes[index].problems = (changes[index].problems ?? []) + problems }
        }
        if !late.isEmpty { warnings = (warnings + late).inLineOrder }
    }
}

extension [DrawWarning] {
    /// By the line each is about, those of one line as they were, and those with no line last.
    var inLineOrder: [DrawWarning] {
        enumerated().sorted { ($0.element.line ?? .max, $0.offset) < ($1.element.line ?? .max, $1.offset) }.map(\.element)
    }
}
