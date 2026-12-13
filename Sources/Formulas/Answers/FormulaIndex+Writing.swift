import Canvas
import Queries
import QueryLanguage
import Topology

// A formula as it is written: what is wrong with it, which shapes its names mean, and what it says once they are called something
// else. Asked as a person (or a program) writes one, on the main actor, whatever is being worked out.

extension FormulaIndex {
    /// What is wrong with a formula for shapes of these names, before any shape is asked, with what was probably meant: a text that
    /// doesn't read, a name nothing is called, a query in braces that can't be asked. Nil for nothing: it is one to keep. What is
    /// wrong with one that is kept is told by `problem(ofGiver:_:)` and the answers, and said in the words it is shown in by
    /// `shown(_:of:for:)`.
    ///
    /// It costs its length, and the names of every shape where it says a title no shape is kept for, or is wrong.
    public func problem(with formula: FormulaText, for key: FormulaNamesKey) -> FormulaProblem? {
        let tree: FormulaTree
        do {
            tree = try FormulaTree(reading: formula.text)
        } catch {
            return error
        }
        let world = WritingWorld(of: self)
        do throws(FormulaHalt) {
            if let slip = try rules.checker.problem(in: formula, reading: tree, for: key, in: world) { return slip }
        } catch {
            return nil
        }
        for use in tree.queries {
            if let problem = world.problem(asking: use.text, names: formula.names) { return problem.placed(in: use, of: tree) }
        }
        return nil
    }

    /// What a formula most likely comes to for shapes of these names, for the value it is to fill: its kind where a value is made for
    /// it. Nil where nothing in it tells, and for a text that doesn't read.
    public func likelyKind(of formula: FormulaText, for key: FormulaNamesKey) -> FormulaKind? {
        guard let tree = try? FormulaTree(reading: formula.text) else { return nil }
        return try? FormulaTyper(world: WritingWorld(of: self), bound: FormulaBinding(shapes: formula.names, order: formula.order)).likelyKind(of: tree, for: key)
    }

    /// The formula as it is kept, which goes on meaning what it means whatever anything in it is called later: a title in braces
    /// with the one shape called so, a relationship's row with an arrow that declares it, and a value by its key, written in
    /// place of what it is called where that isn't the key's own words. Every writer of a formula keeps what this gives, of one
    /// that says how its names are read: by label first for a person's (`FormulaText.order`), by key for one written beside the
    /// keys.
    ///
    /// A name it comes with keeps its shape while that is there: what is typed over a formula comes with the names that had. So does
    /// one that is nothing now, whose shape may come back, and every name of a text that doesn't read yet. No shape is found for a
    /// name that says none or several. A name is kept with one shape: of two rows called the same (`orders.product.orders`) with the
    /// first's, the other read by what it is called, as a row is that is called what a title of the formula says. `key` says whose
    /// formula it is; nil for nobody's.
    public func bound(_ formula: FormulaText, for key: FormulaNamesKey?) -> FormulaText { rewriting(formula, for: key).formula }

    /// A formula as it is kept, and where its names stood in the text it was written in.
    func rewriting(_ formula: FormulaText, for key: FormulaNamesKey?) -> FormulaRewriting {
        guard var written = read(formula, for: key) else { return FormulaRewriting(formula: FormulaText(formula.text, names: formula.names), changes: []) }
        var names: [String: ShapeID] = [:], changes: [FormulaRewriting.Change] = []
        // Which row a name is says what is at its far end, and so what the names after it are: one at a time, in the order they stand.
        func nextRow() -> (name: String, arrow: ShapeID)? {
            for (reading, senses) in zip(written.readings, written.senses) where names[reading.name] == nil && !written.hasTitle(reading.name) {
                if let arrow = arrow(of: reading, senses, names: formula.names) { return (reading.name, arrow) }
            }
            return nil
        }
        while let row = nextRow() {
            names[row.name] = row.arrow
            let bound = FormulaText(formula.text, names: formula.names.merging(names) { $1 }, order: formula.order)
            guard let read = read(bound, for: key) else { break }
            written = read
        }
        for (reading, senses) in zip(written.readings, written.senses) where arrow(of: reading, senses, names: formula.names) == nil {
            if let value = FormulaSense.value(in: senses) {
                // Its key's own words are kept as they are written, where no other's key is nearer them. A row the formula names may be
                // called as the key is: the key in capitals is then the value's alone.
                let key = [value.key, value.key.uppercased()]
                let candidates = FormulaWords.plain(reading.name) == FormulaWords.plain(value.key) ? [reading.name] + key : key
                if let text = spelling(of: reading, senses, as: candidates, .keysFirst, names: formula.names.merging(names) { $1 }) {
                    changes.append(FormulaRewriting.Change(range: reading.range, text: text))
                }
            }
        }
        if let queries = editor?.queries {
            for use in written.tree.queries { names.merge(queries.bindNames(in: use.text, keeping: formula.names)) { _, shape in shape } }
        }
        for (name, shape) in formula.names where names[name] == nil && written.isNothing(name) { names[name] = shape }
        let kept = FormulaText(formula.text(with: changes.map { ($0.range, $0.text) }), names: names)
        return FormulaRewriting(formula: kept, changes: changes)
    }

    /// A formula that is kept, as what it names is called now: what a person reads and types on. A title, a row and a value say
    /// what they are called today, and it means what it meant, its names kept under how it says them now. One that is called what
    /// another name of the formula says is left as it is kept, and so is a formula whose values can't all be told apart by what
    /// they are called (two rows of one name): it is read by key first, as before, and so is what is typed over it.
    public func worded(_ formula: FormulaText, for key: FormulaNamesKey?) -> FormulaText { wording(formula, for: key).formula }

    /// A formula that is kept as it is shown, and where its names stand in the text that is kept.
    private func wording(_ formula: FormulaText, for key: FormulaNamesKey?) -> FormulaRewriting {
        guard let kept = read(formula, for: key) else { return FormulaRewriting(formula: formula, changes: []) }
        var changes: [FormulaRewriting.Change] = [], names: [String: ShapeID] = [:]
        /// Keeps a shape under a name, unless that is another's.
        func keep(_ shape: ShapeID, as name: String) -> Bool {
            if let other = names[name] ?? formula.names[name], other != shape { return false }
            names[name] = shape
            return true
        }
        for (reading, senses) in zip(kept.readings, kept.senses) {
            let row = FormulaSense.row(in: senses), value = FormulaSense.value(in: senses)
            if let arrow = formula.names[reading.name], row != nil || value == nil {
                if let row, row.declared.contains(arrow), FormulaWords.plain(row.label) != FormulaWords.plain(reading.name),
                   let (text, name, _) = reading.place.writing(row.label), !kept.hasTitle(name), keep(arrow, as: name) {
                    changes.append(FormulaRewriting.Change(range: reading.range, text: text))
                } else {
                    _ = keep(arrow, as: reading.name)
                }
            } else if let label = value?.label, let key = value?.key, label.lowercased() != reading.name.lowercased(),
                      let text = spelling(of: reading, senses, as: [label, reading.name, key], .labelsFirst, names: formula.names) {
                changes.append(FormulaRewriting.Change(range: reading.range, text: text))
            }
        }
        if let queries = editor?.queries, !formula.names.isEmpty {
            for use in kept.tree.queries {
                var renamed: [String: ShapeID] = [:]
                for (title, now) in queries.shownKeys(in: use.text, by: formula.names).sorted(by: { $0.key < $1.key }) {
                    guard let shape = formula.names[title] else { continue }
                    if title != now, keep(shape, as: now) { renamed[title] = shape } else { _ = keep(shape, as: title) }
                }
                if !renamed.isEmpty { changes.append(FormulaRewriting.Change(range: use.range, text: "{" + queries.named(use.text, by: renamed, as: .titles) + "}")) }
            }
        }
        // One it can't say now, whose shape has gone, is kept as it was.
        for (name, shape) in formula.names where names[name] == nil && !names.values.contains(shape) { names[name] = shape }
        changes.sort { $0.range.lowerBound < $1.range.lowerBound }
        let worded = FormulaText(formula.text(with: changes.map { ($0.range, $0.text) }), names: names, order: .labelsFirst)
        return read(worded, for: key)?.says(kept) == true ? FormulaRewriting(formula: worded, changes: changes) : FormulaRewriting(formula: formula, changes: [])
    }

    /// What is wrong with a formula as it is kept (`problem(ofGiver:_:)`, an answer's), said of it as it is read (`worded(_:for:)`):
    /// where in those words, and by the names they say. Only a slip is the formula's own to say otherwise.
    public func shown(_ problem: FormulaProblem, of formula: FormulaText, for key: FormulaNamesKey?) -> FormulaProblem {
        guard problem.kind == .slip else { return problem }
        let wording = wording(formula, for: key)
        guard !wording.changes.isEmpty else { return problem }
        if let key, let said = self.problem(with: wording.formula, for: key) { return said }
        // One that only working it out found, of a name that is called something else there.
        var message = problem.message
        if let range = problem.range, let change = wording.changes.first(where: { $0.range == range }) {
            message = message.replacing("“\(String(Array(formula.text)[range]))”", with: "“\(change.text)”")
        }
        return FormulaProblem(problem.kind, short: problem.short, message: message,
                              hint: problem.hint.map { worded(FormulaText($0, names: formula.names), for: key).text },
                              range: problem.range.map(wording.forth), shapes: problem.shapes, options: problem.options, advice: problem.advice, wanted: problem.wanted)
    }

    /// The slip of a giver's formula, said of it as shapes of these names read it: its own shapes', for none.
    public func slip(ofGiver giver: ShapeID, _ slot: String, for key: FormulaNamesKey? = nil) -> FormulaProblem? {
        let own = FormulaNamesKey([giver])
        guard let problem = problem(ofGiver: giver, slot) else { return nil }
        return names(for: own)?.formula(in: slot, of: giver).map { shown(problem, of: $0.formula, for: key ?? own) } ?? problem
    }

    /// The formula that shows in a slot of a shape, or stands under what is typed there, as what it names is called now; `source` asks
    /// for the shape's own or its giver's, also where that stands under the other. Nil for none.
    public func formula(of shape: ShapeID, _ slot: String, from source: FormulaSource? = nil) -> FormulaText? {
        found(on: shape, slot, from: source).map { worded($0.formula, for: $0.key) }
    }

    /// Whose formula that is: the shape's own, or its giver's. Nil for none.
    public func source(of shape: ShapeID, _ slot: String) -> FormulaSource? { found(on: shape, slot, from: nil)?.source }

    private func found(on shape: ShapeID, _ slot: String, from source: FormulaSource?) -> (formula: FormulaText, source: FormulaSource, key: FormulaNamesKey)? {
        guard let record = file?.record(shape), let key = key(of: record), let names = names(for: key) else { return nil }
        let source = source ?? sources(of: shape)[slot]
        let own = record[FormulasProperty.self]?[slot]?.formula, given = names.formula(in: slot, of: source.flatMap { if case .giver(let giver) = $0 { giver } else { nil } })
        switch source {
        case .own?: return own.map { ($0, .own, key) }
        case .giver(let giver)?: return given.flatMap { $0.giver == giver ? ($0.formula, .giver(giver), key) : nil }
        case nil: return own.map { ($0, .own, key) } ?? given.map { ($0.formula, .giver($0.giver), key) }
        }
    }

    /// The formula after a value that shapes have of their own was renamed on every one of them: each name that reads one is written
    /// `to`. A name some giver gives a value is left as it is, since it reads that.
    public func renamingOwn(_ formula: FormulaText, from: String, to: String, for key: FormulaNamesKey?) -> FormulaText {
        guard let read = read(formula, for: key) else { return formula }
        let wanted = FormulaWords.plain(from)
        let changes = zip(read.readings, read.senses).compactMap { reading, senses -> (range: Range<Int>, text: String)? in
            guard FormulaWords.plain(reading.name) == wanted, formula.names[reading.name] == nil, senses.allSatisfy({ $0 == .nothing }) else { return nil }
            return reading.place.writing(to).map { (reading.range, $0.text) }
        }
        return changes.isEmpty ? formula : FormulaText(formula.text(with: changes), names: formula.names, order: formula.order)
    }

    // MARK: What its names are

    private func read(_ formula: FormulaText, for key: FormulaNamesKey?) -> ReadFormula? {
        guard let tree = try? FormulaTree(reading: formula.text) else { return nil }
        let binding = FormulaBinding(shapes: formula.names, order: formula.order)
        // The shape itself says nothing: a name in quotes is written after it (`me.'2026 budget'`) where another is bare.
        let readings = ((try? FormulaTyper(world: WritingWorld(of: self), bound: binding).readings(of: tree, for: key)) ?? [])
            .filter { $0.place == .step || FormulaWords.plain($0.name) != FormulaWord.me.rawValue }
        return ReadFormula(tree: tree, readings: readings, senses: readings.map { senses(of: $0.name, at: $0.place, in: $0.off, binding) })
    }

    /// What a name is on each kind of shape it is known to be read off; on every giver's where it says nothing on those and they
    /// may be others.
    private func senses(of name: String, at place: FormulaNameUse.Place, in off: KnownNames, _ binding: FormulaBinding) -> [FormulaSense] {
        let key = binding.key(name), known = off.names.map { FormulaSense(of: key, at: place, in: $0) }
        return off.isWhole || known.contains { $0 != .nothing } ? known : everybodysNames.map { FormulaSense(of: key, at: place, in: $0) }
    }

    /// An arrow that declares the row a name says: the one it was kept with while that does, else the first. Of a name that is a
    /// row on some giver's, for all that is known, one that declares every row of the file so called. Nil where it is no row.
    private func arrow(of reading: FormulaReading, _ senses: [FormulaSense], names: [String: ShapeID]) -> ShapeID? {
        guard let row = FormulaSense.row(in: senses) else { return nil }
        let kept = names[reading.name]
        if reading.off.names.contains(where: { $0.rows.contains(row) }) { return kept.flatMap { row.declared.contains($0) ? $0 : nil } ?? row.declared.first }
        if let kept, fileNames?.isRowDeclared(by: kept) == true { return kept }
        return fileNames?.arrow(ofRowsCalled: FormulaWords.plain(reading.name))
    }

    /// What a name is written as, for it to be read as what it is now in another order: the first of these that is. Nil where that is
    /// how it is written already, and where none is.
    private func spelling(of reading: FormulaReading, _ senses: [FormulaSense], as candidates: [String], _ order: FormulaText.NameOrder,
                          names: [String: ShapeID]) -> String? {
        let binding = FormulaBinding(shapes: names, order: order)
        for name in candidates {
            if name == reading.name {
                if self.senses(of: name, at: reading.place, in: reading.off, binding) == senses { return nil }
            } else if let (text, read, place) = reading.place.writing(name), self.senses(of: read, at: place, in: reading.off, binding) == senses,
                      !mayBeOwn(reading.name, off: reading.off), !mayBeOwn(read, off: reading.off) {
                return text
            }
        }
        return nil
    }

    /// Whether a name may be a value that some shape it is read off has of its own, where nothing is known of those shapes.
    private func mayBeOwn(_ name: String, off: KnownNames) -> Bool {
        !off.isWhole && off.names.isEmpty && fileNames?.isOwn(FormulaWords.plain(name)) == true
    }
}

/// A formula with what each of its names is.
private struct ReadFormula {
    let tree: FormulaTree
    let readings: [FormulaReading]
    /// For each, on each kind of shape it may be read off.
    let senses: [[FormulaSense]]

    /// Whether each name is what it is in another reading of the same formula. Of a name read off a row, more may be known once an
    /// arrow says which row that is: it is then one of what it may have been.
    func says(_ other: ReadFormula) -> Bool {
        senses.count == other.senses.count && zip(senses, other.senses).allSatisfy { now, before in
            let now = now.filter { $0 != .nothing }, before = before.filter { $0 != .nothing }
            return now.isEmpty == before.isEmpty && now.allSatisfy(before.contains)
        }
    }

    /// Whether a title in braces is written as this name is. Each is kept under how it is written, and a title's is what is asked by.
    func hasTitle(_ name: String) -> Bool { tree.queries.contains { $0.text.contains(FormulaPrinter.titled(name)) } }

    /// Whether it says a name that is nothing of any shape it is read off, or one no shape is found for that is a title in braces.
    func isNothing(_ name: String) -> Bool {
        let said = zip(readings, senses).filter { $0.0.name == name }
        return hasTitle(name) || !said.isEmpty && said.allSatisfy { $0.1.allSatisfy { $0 == .nothing } }
    }
}

extension FormulaSense {
    /// The row it is of the first kind of shape that has one called so; nil for none.
    fileprivate static func row(in senses: [FormulaSense]) -> FormulaNames.Row? {
        for case .row(let row) in senses { return row }
        return nil
    }

    /// The one value it is wherever it is one, and what that is called where every one is called the same; nil for none or several.
    fileprivate static func value(in senses: [FormulaSense]) -> (key: String, label: String?)? {
        var found: (key: String, label: String?)?
        for case .value(let key, let label) in senses {
            guard let before = found else {
                found = (key, label)
                continue
            }
            guard before.key == key else { return nil }
            if before.label != label { found = (key, nil) }
        }
        return found
    }
}

extension FormulaNames {
    /// The giver's formula that fills a slot, and whose it is; nil for none. Of a slot several givers check by, that of `giver`.
    fileprivate func formula(in slot: String, of giver: ShapeID? = nil) -> (giver: ShapeID, formula: FormulaText)? {
        if let check = checks.first(where: { $0.slot == slot && (giver == nil || $0.giver == giver) }) { return (check.giver, check.formula) }
        if let target = targets[slot], let giver = target.giver, let formula = target.formula { return (giver, formula) }
        guard let value = values.first(where: { $0.key == slot }), let formula = value.formula else { return nil }
        return (value.giver, formula)
    }
}

/// The shapes of a file by the letters and digits of what they are called, in the file's order.
struct CalledShapes {
    private var titles: [ShapeID: String] = [:]
    private var shapes: [String: [ShapeID]] = [:]

    init(_ titled: some Sequence<(ShapeID, String?)>) {
        for (shape, title) in titled {
            guard let title else { continue }
            titles[shape] = title
            shapes[title, default: []].append(shape)
        }
    }

    func title(of shape: ShapeID) -> String? { titles[shape] }
    func shapes(called plain: String) -> [ShapeID] { shapes[plain] ?? [] }
}

/// What the main actor says of the file while a formula is written: the names, whether a query can be asked, and, to word what is
/// wrong, what shapes are called and what they show. Nothing asks it what shapes lead to.
@MainActor
private final class WritingWorld {
    private let index: FormulaIndex
    private lazy var reader = try? index.editor?.queries?.reader()

    init(of index: FormulaIndex) { self.index = index }

    /// Why a query can't be asked of any shape, with the title that was probably meant where no shape has the one it says, or that it
    /// tests a value it can't see; nil where it can.
    func problem(asking query: String, names: [String: ShapeID]) -> FormulaProblem? {
        let refusal: QueryError
        switch reader?.plan(query, names: names, binding: .scope) {
        case .success(let plan)?:
            guard case .failure(let refused)? = ask({ reader throws(QueryReaderStop) in try reader.check(plan) }) else { return untold(by: plan, query) }
            refusal = refused
        case .failure(let refused)?: refusal = refused
        case nil: return nil
        }
        var meant: String?
        if let title = refusal.unknownTitle, case .success(let names)? = ask({ reader throws(QueryReaderStop) in try reader.names(like: title, limit: 1) }) { meant = names.first }
        // A value's bare name in brackets is meant as the value it is, tested after the braces.
        if case .hasMember(_, let member)? = refusal.premise?.claim, isValueSomewhere(member) { meant = FormulaTest.after(braces: query, on: member) }
        return FormulaProblem(query: refusal, hint: meant)
    }

    /// A query in braces reads what is typed, so its test of a value that every giver of one works out finds nothing: it goes after
    /// the braces.
    private func untold(by plan: QueryPlan, _ query: String) -> FormulaProblem? {
        let tested = reader?.shownMembers(testedBy: plan) ?? []
        guard !tested.isEmpty else { return nil }
        let everybodys = index.everybodysNames.flatMap(\.values)
        guard let key = tested.sorted().first(where: { key in
            let given = everybodys.filter { $0.key == key }
            return !given.isEmpty && given.allSatisfy { $0.formula != nil }
        }) else { return nil }
        let after = FormulaTest.after(braces: query, on: key)
        return FormulaProblem(.slip, short: "doesn’t read", message: "“\(key)” is tested after the braces.", hint: after,
                              advice: after == nil ? "find the shapes in braces, then test “\(key)” in brackets after them" : nil)
    }

    /// What the reader says or refuses, once the main actor has told it what it lacks; nil where it can't say.
    private func ask<Answer>(_ question: (QueryReader) throws(QueryReaderStop) -> Answer) -> Result<Answer, QueryError>? {
        guard let reader else { return nil }
        while true {
            do throws(QueryReaderStop) {
                return .success(try question(reader))
            } catch {
                switch error {
                case .needsMain: reader.answerNow()
                case .refused(let refusal): return .failure(refusal)
                case .cancelled: return nil
                }
            }
        }
    }
}

extension WritingWorld: @MainActor FormulaWorld {
    var today: FormulaDay { index.today() }

    func names(for key: FormulaNamesKey) -> FormulaNames { index.names(for: key) ?? FormulaNames() }

    func isValueSomewhere(_ name: String) -> Bool { !kinds(called: name).isEmpty }
    func kinds(called name: String) -> [FormulaKind] { index.fileNames?.kinds(called: FormulaWords.plain(name)) ?? [] }
    func isRowSomewhere(_ name: String) -> Bool { index.fileNames?.hasRow(called: FormulaWords.plain(name)) ?? false }

    // No shape is asked what it comes to.
    func values(in slot: String, of shapes: [ShapeID]) -> [FormulaValue] { shapes.map { _ in .blank } }
    func items(_ list: FormulaList, of shapes: [ShapeID]) -> [[FormulaItem]] { shapes.map { _ in [] } }
    func found(by query: String, names: [String: ShapeID], for shape: ShapeID?) -> [ShapeID] { [] }

    // What words a problem.

    func titles(of shapes: [ShapeID]) -> [String?] {
        if case .success(let titles)? = ask({ reader throws(QueryReaderStop) in try reader.names(of: shapes) }) { titles } else { shapes.map { _ in nil } }
    }

    func shapes(called title: String) -> [ShapeID] {
        let plain = FormulaWords.plain(title)
        guard !plain.isEmpty, let reader else { return [] }
        let written = Array(index.calledWritten)
        index.calledWritten = []
        // Where no shape written since is called anything else, none is: what one is called may say the title of another.
        if let kept = index.calledRead, zip(written, titles(of: written)).allSatisfy({ kept.title(of: $0) == $1.map(FormulaWords.plain) }) { return kept.shapes(called: plain) }
        var all: [ShapeID] = []
        // No arrow: what it says beside its line is no title to a person.
        reader.topology.forEachShape { record, _ in if index.rules.hasBox(record.kind), index.key(of: record) != nil { all.append(record.id) } }
        let read = CalledShapes(zip(all, titles(of: all).map { $0.map(FormulaWords.plain) }))
        index.calledRead = read
        return read.shapes(called: plain)
    }

    func subjects(_ shapes: [ShapeID]) -> [FormulaSubject?] { shapes.map(subject) }

    private func subject(_ shape: ShapeID) -> FormulaSubject? {
        guard let record = index.file?.record(shape), let key = index.key(of: record), let names = index.names(for: key) else { return nil }
        let own = index.rules.naming?.ownKeys(of: record, record[FormulasProperty.self]?.bySlot ?? [:], defined: names.defined) ?? []
        return FormulaSubject(names: names, own: own, isArrow: !index.rules.hasBox(record.kind), isOpenPlace: index.rules.isOpenPlace(record.kind))
    }

    func glance(at slot: String, of shape: ShapeID) -> FormulaValue {
        guard let record = index.file?.record(shape) else { return .blank }
        return index.value(in: slot, on: record) ?? .blank
    }

    func numberNames() -> [String] {
        guard let file = index.file else { return [] }
        var shapes: [FormulaNamesKey: Int] = [:], counts: [String: Int] = [:]
        for board in file.everyBoard { for record in file[board].shapes { if let key = index.key(of: record) { shapes[key, default: 0] += 1 } } }
        for (key, count) in shapes { for value in names(for: key).values where value.kind == .number { counts[value.label, default: 0] += count } }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
    }
}

/// A test in a query's own brackets, as a formula says it.
private enum FormulaTest {
    /// `{:is-a("Customer")}[averageOrder > 60]`, for `:is-a("Customer")[fieldValues.averageOrder>60]` (or the value's bare name). Nil for a query whose last
    /// test of the shapes it finds isn't of that value alone, or is one a formula has no sign for.
    static func after(braces query: String, on key: String) -> String? {
        guard let list = try? SelectorList(parsing: query), list.selectors.count == 1, var found = list.selectors.first,
              var last = found.compounds.last, case .attribute(let test)? = last.filters.last, test.path == [key] || test.path.isEmpty && test.name == key, test.flag == nil,
              let sign = test.op.flatMap(sign), let value = test.value.map(\.text), let name = FormulaSpelling.bare(key) else { return nil }
        last.filters.removeLast()
        if last.head == nil, last.filters.isEmpty { last.head = .any }
        found.compounds[found.compounds.count - 1] = last
        return "{\(found.canonical)}[\(name) \(sign) \(said(value))]"
    }

    private static func sign(_ op: Operator) -> String? {
        switch op {
        case .equals, .notEquals, .less, .lessOrEqual, .greater, .greaterOrEqual: op.rawValue
        case .startsWith, .endsWith, .contains, .hasWord, .dashMatch: nil
        }
    }

    private static func said(_ value: String) -> String {
        switch value {
        case "true": "yes"
        case "false": "no"
        default: Double(value) != nil || FormulaDay(iso: value) != nil ? value : FormulaPrinter.quoted(value)
        }
    }
}
