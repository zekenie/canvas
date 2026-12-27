import Automation
import Canvas
import CanvasRPC
import Draw
import DrawScript
import Find
import Foundation
import Neighbors
import Queries
import QueryLanguage
import Topology

/// Finds what `canvas highlight` is given, on any board of the file. Written as a script writes a name (`"orders".total`, `"Backend" > "API"`,
/// `#<id>`), it is read as one; else as it reads: a title, then a title and what follows a dot. What follows the dot is a row by its name,
/// else words the shape shows. An arrow is named by its two ends (`"orders" -> "customers"`), as a script draws one.
@MainActor
struct HighlightNames {
    let context: AutomationContext
    let editor: CanvasEditor

    init(_ context: AutomationContext) throws(AutomationError) {
        self.context = context
        editor = try context.board()
    }

    /// What `written` names, each once, in order.
    func targets(_ written: [String]) async throws(AutomationError) -> [HighlightTarget] {
        var targets: [HighlightTarget] = []
        for text in written {
            for target in try await self.targets(text) where !targets.contains(target) { targets.append(target) }
        }
        return targets
    }

    /// One thing, or every arrow between two.
    private func targets(_ text: String) async throws(AutomationError) -> [HighlightTarget] {
        guard let (from, arrow, to) = Self.ends(in: text) else { return [try target(text)] }
        // A title may hold an arrow: as it stands first.
        if !ShapeName.isScriptSpelling(text), let shape = try shape(called: text) { return [HighlightTarget(shape)] }
        return try await arrows(from, arrow, to)
    }

    // MARK: A shape, a row or words

    private func target(_ text: String) throws(AutomationError) -> HighlightTarget {
        if ShapeName.isScriptSpelling(text) { return try spelled(text) }
        // A title may hold a dot: as it stands first.
        if let shape = try shape(called: text) { return HighlightTarget(shape) }
        if let target = try dotted(text) { return target }
        // Nothing is called that: refused with what is near it.
        return HighlightTarget(try context.shapes(named: [text])[0])
    }

    /// The shape that has this title; nil where nothing has, and refused where two have, so they are told.
    private func shape(called title: String) throws(AutomationError) -> ShapeID? {
        do throws(AutomationError) {
            return try context.shapes(named: [title])[0]
        } catch {
            guard error.reason == ScriptError.Reason.unknownTitle.rawValue else { throw error }
            return nil
        }
    }

    private func spelled(_ text: String) throws(AutomationError) -> HighlightTarget {
        let name: ShapeName, row: String?
        do throws(ScriptError) {
            (name, row) = try ShapeName.parsingRow(text)
        } catch {
            throw AutomationError(name: error)
        }
        let shape = try context.shapes(named: [name.written])[0]
        guard let row else { return HighlightTarget(shape) }
        return try part(row, of: shape, said: name.written)
    }

    /// `payments.stripe_id`, with no quotes: the longest title before a dot that is one.
    private func dotted(_ text: String) throws(AutomationError) -> HighlightTarget? {
        for dot in text.indices.reversed() where text[dot] == "." {
            let title = String(text[..<dot]), rest = Self.trimmed(text[text.index(after: dot)...])
            guard !Self.trimmed(title).isEmpty, !rest.isEmpty, let shape = try shape(called: title) else { continue }
            let isQuoted = rest.count > 2 && rest.hasPrefix("\"") && rest.hasSuffix("\"")
            return try part(isQuoted ? String(rest.dropFirst().dropLast()) : rest, of: shape, said: quoted(title))
        }
        return nil
    }

    /// The row of a shape called `written`, else those words where it shows them.
    private func part(_ written: String, of shape: ShapeID, said: String) throws(AutomationError) -> HighlightTarget {
        var refused: AutomationError?
        if editor.file.record(shape).flatMap(editor.registry.parts(of:)) != nil {
            do throws(AutomationError) {
                return HighlightTarget(shape, .row(try context.row(named: written, of: shape, said: said).id))
            } catch {
                guard error.reason == ScriptError.Reason.unknownRow.rawValue else { throw error }
                refused = error
            }
        }
        if let words = editor.findWords(written, on: shape) {
            // What is written on an arrow is the arrow.
            return editor.arrow(shape) == nil ? HighlightTarget(shape, .words(words)) : HighlightTarget(shape)
        }
        if let refused { throw refused }
        let near = editor.texts(near: written, on: shape, limit: 3)
        throw AutomationError("\(said) doesn't say \(quoted(written))", reason: "unknown_words",
                              hint: near.isEmpty ? "it shows no words: name it alone" : "the nearest it says: \(near.map(quoted).joined(separator: ", "))")
    }

    // MARK: An arrow

    /// The longest first: `<->` begins as `<-` does.
    private static let arrows = EdgeArrow.allCases.sorted { $0.rawValue.count > $1.rawValue.count }

    /// The two ends and the arrow between them, outside any quotes; nil where there is none.
    private static func ends(in text: String) -> (from: String, arrow: EdgeArrow, to: String)? {
        var isQuoted = false, at = text.startIndex
        while at < text.endIndex {
            if text[at] == "\\", isQuoted {
                at = text.index(at, offsetBy: 2, limitedBy: text.endIndex) ?? text.endIndex
                continue
            }
            if text[at] == "\"" { isQuoted.toggle() }
            if !isQuoted, let arrow = arrows.first(where: { text[at...].hasPrefix($0.rawValue) }) {
                let from = trimmed(text[..<at]), to = trimmed(text[at...].dropFirst(arrow.rawValue.count))
                return from.isEmpty || to.isEmpty ? nil : (from, arrow, to)
            }
            at = text.index(after: at)
        }
        return nil
    }

    /// The arrows from one end to the other, or either way: all of them, as several between two shapes are named the same.
    private func arrows(_ from: String, _ arrow: EdgeArrow, _ to: String) async throws(AutomationError) -> [HighlightTarget] {
        let first = try end(from), second = try end(to)
        let (start, finish) = arrow == .backward ? (second, first) : (first, second)
        var found = try await arrows(from: start.address, to: finish.address)
        let back = found.isEmpty || arrow == .both ? try await arrows(from: finish.address, to: start.address) : []
        if arrow == .both { found += back.filter { !found.contains($0) } }
        if !found.isEmpty { return found.map { HighlightTarget($0) } }
        throw AutomationError("no arrow goes from \(start.said) to \(finish.said)", reason: "unknown_arrow",
                              hint: back.isEmpty ? "\(RPC.commandName) query '\(start.said):points-to(*)' lists what \(start.said) points to"
                                  : "one goes the other way: \(finish.said) -> \(start.said)")
    }

    private func end(_ text: String) throws(AutomationError) -> (address: PartAddress, said: String) {
        let target = try target(text)
        guard target.words == nil else {
            throw AutomationError("an arrow goes between shapes, or rows of them, and \(text) is words of one", reason: "invalid_params", invalidParams: true)
        }
        return (target.address, ShapeName.isScriptSpelling(text) ? text : quoted(text))
    }

    private func arrows(from start: PartAddress, to end: PartAddress) async throws(AutomationError) -> [ShapeID] {
        guard let queries = editor.queries else {
            throw AutomationError("nothing here finds an arrow by its ends", reason: "unavailable", hint: "name it by its #<id>")
        }
        let query = ":starts-at(\(NeighborLight.selector(of: start))):ends-at(\(NeighborLight.selector(of: end)))"
        do throws(QueryError) {
            return try await queries.run(QueryRequest(query, limit: 50, properties: .none)).rows.map(\.id)
        } catch {
            throw AutomationError(error.message, reason: "query", hint: error.hint)
        }
    }

    private static func trimmed(_ text: some StringProtocol) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
