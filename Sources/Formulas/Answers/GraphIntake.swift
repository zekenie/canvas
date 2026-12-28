import Canvas
import Queries
import Topology

// Taking a change in. Every node that is read off the file is brought up to date first: the shapes written are read again, and the
// lists the change may have reached are asked again. One that came out as it was ends there: typing in an order's words works no
// customer out again. One that came out different has everything that reads it marked, however far.

/// What has changed since the answers were last brought up to date: what commits did to shapes, and what else formulas read. One
/// added to another says what both did, whatever order its parts are looked at in: each is read off the file as it is then.
struct FormulaChange: Sendable {
    /// The file was opened, or another put in its place: every shape is read.
    var isWholeFile = false
    /// Shapes whose records say something they didn't, come and gone ones among them.
    var written: Set<ShapeID> = []
    /// Those of them that are in another place than they were, or at another place in its order, that came or went, or are of another
    /// kind.
    var placed: Set<ShapeID> = []
    /// Shapes that only moved on their board.
    var moved: Set<ShapeID> = []
    /// The shapes at an end of edges that came, went or changed, by the edges' type.
    var ends: [EdgeTypeID: Set<ShapeID>] = [:]
    /// What some keys' names are now.
    var names: [FormulaNamesKey: FormulaNames] = [:]
    /// Every giver of the file; nil where those are as they were.
    var givers: [ShapeID]?
    /// Something queries read beside shapes has moved (a fact a plugin's word takes).
    var hasMovedFacts = false
    /// What the properties that take a formula judge an answer by has moved (`FormulaTarget.problem(with:in:)`).
    var hasMovedTargets = false

    var isEmpty: Bool {
        !isWholeFile && written.isEmpty && placed.isEmpty && moved.isEmpty && ends.isEmpty && names.isEmpty && givers == nil && !hasMovedFacts
            && !hasMovedTargets
    }

    /// How many things there are to look at.
    var count: Int { written.count + moved.count + ends.values.reduce(0) { $0 + $1.count } }

    mutating func add(_ other: FormulaChange) {
        isWholeFile = isWholeFile || other.isWholeFile
        written.formUnion(other.written)
        placed.formUnion(other.placed)
        moved.formUnion(other.moved)
        ends.merge(other.ends) { $0.union($1) }
        names.merge(other.names) { $1 }
        givers = other.givers ?? givers
        hasMovedFacts = hasMovedFacts || other.hasMovedFacts
        hasMovedTargets = hasMovedTargets || other.hasMovedTargets
    }
}

extension FormulaGraph {
    /// Brings everything read off the file up to date with it. False where it has to stop: the rest is kept for the next run.
    func takeIn() -> Bool {
        if dayRead != file.today {
            dayRead = file.today
            if let node = todayNode { changed(node) }
        }
        if !inbox.names.isEmpty {
            for (key, names) in inbox.names { renew(key, names) }
            inbox.names = [:]
        }
        if inbox.hasMovedTargets {
            inbox.hasMovedTargets = false
            judgeAgain()
        }
        if let givers = inbox.givers {
            take(givers: givers)
            inbox.givers = nil
        }
        if inbox.isWholeFile {
            guard limit.allows(Cost.glance * file.size) else { return stop(.time) }
            guard readWholeFile() else { return stop(.question) }
        } else if !inbox.isEmpty {
            guard limit.allows(Cost.reached * inbox.count) else { return stop(.time) }
            for id in inbox.written {
                if let ref = known(id) { readAgain(ref) } else if keepsAll, let record = file.topology.shape(id), isFilled(record) { readAgain(shape(id)) }
            }
            // Looking again at what was looked at already changes nothing, so it may stop in the middle and begin again.
            guard reach(inbox), followTitles(inbox) else { return false }
            if fileNames != nil { unnamed.formUnion(inbox.written) }
        }
        inbox = FormulaChange()
        return seekShapes() && readShapes() && askLists() && settleNames()
    }

    /// False, the run stopping here.
    func stop(_ pause: Pause) -> Bool {
        self.pause = pause
        return false
    }

    // MARK: Names

    /// What the shapes of a key answer to now.
    private func renew(_ key: FormulaNamesKey, _ names: FormulaNames) {
        let ref = self.key(key)
        let before = keys[ref].names, gave = keys[ref].given
        guard before != names else { return }
        keys[ref].names = names
        keys[ref].given = names.values.compactMap { value in
            value.formula.map { KnownKey.Given(slot: slot(value.key), text: text($0), source: .giver(value.giver)) }
        } + names.targets.compactMap { name, target in
            guard let formula = target.formula, let giver = target.giver else { return nil }
            return KnownKey.Given(slot: slot(name), text: text(formula), source: .giver(giver))
        } + names.checks.map { KnownKey.Given(slot: slot($0.slot), text: text($0.formula), source: .giver($0.giver), isCheck: true) }
        if before?.readsAlike(names) != true {
            if let node = keys[ref].node { changed(node) }
            keys[ref].shapes.forEach { if let subject = shapes[$0].subject { changed(subject) } }
        }
        // What fills the slots of every shape that has it, and what is typed in them, is looked at again.
        keys[ref].shapes.forEach(readAgain)
        if before != nil, gave.isEmpty, !keys[ref].given.isEmpty, keepsAll { unsought.insert(ref) }
        for old in gave where !keys[ref].given.contains(where: { $0.text == old.text }) { letGoOfCheck(old.text, for: ref) }
        if keys[ref].isGiver { checkGiven(ref) }
        // A formula of its own changes nobody's names.
        if let before, keys[ref].isGiver ? !before.readsAlike(names) : before.defined != names.defined { lookForNamesAgain() }
    }

    /// Every formula that fills a property is judged again: what its answer is checked by has moved.
    private func judgeAgain() {
        for index in 0 ..< cells.count where slots[cells[Ref(index)].slot].isProperty {
            for formula in cells[Ref(index)].formulas { outdate(formulas[formula].node) }
        }
    }

    /// The givers of the file: the formulas of each are checked, whether or not any shape has them.
    private func take(givers: [ShapeID]) {
        let isFirst = self.givers == nil, told = givers.map { key(FormulaNamesKey([$0])) }
        guard told != self.givers else { return }
        self.givers = told
        let now = Set(told)
        for index in 0 ..< keys.count where keys[Ref(index)].isGiver && !now.contains(Ref(index)) {
            keys[Ref(index)].isGiver = false
            movedKeys.insert(Ref(index))
        }
        for ref in now where !keys[ref].isGiver {
            keys[ref].isGiver = true
            checkGiven(ref)
        }
        // Where nothing is worked out but what is asked for, no slip has been told of yet.
        if isFirst, !keepsAll { movedKeys = RefSet() }
        lookForNamesAgain()
    }

    private func checkGiven(_ key: KeyRef) {
        movedKeys.insert(key)
        for given in keys[key].given { want(checkNode(given.text, for: key)) }
    }

    /// The names of a key, or nil, the main actor having to say them first.
    func names(_ key: KeyRef) -> FormulaNames? {
        if let names = keys[key].names { return names }
        questions.keys.insert(keys[key].key)
        return nil
    }

    // MARK: Shapes

    /// Finds every shape some formula fills a slot of, where every answer is kept. False where that waits for names.
    private func readWholeFile() -> Bool {
        var filled: [ShapeID] = []
        var isWaiting = false
        if keepsAll {
            file.topology.forEachShape { record, _ in
                guard let key = rules.naming?.key(record) else { return }
                if names(self.key(key)) == nil { isWaiting = true } else if !isWaiting, isFilled(record) { filled.append(record.id) }
            }
        }
        guard !isWaiting else { return false }
        unsought = []
        // Whatever it knew is of the file as it was.
        for index in 0 ..< shapes.count where shapes[Ref(index)].isRead {
            readAgain(Ref(index))
            tellLoopsAgain(of: Ref(index))
        }
        for id in filled { readAgain(shape(id)) }
        forgetPlans()
        for index in 0 ..< lists.count { again(Ref(index)) }
        lookForNamesAgain()
        return true
    }

    /// Finds the shapes whose givers give them a first formula. False where it has to stop.
    private func seekShapes() -> Bool {
        guard !unsought.isEmpty else { return true }
        guard limit.allows(Cost.glance * file.size) else { return stop(.time) }
        file.topology.forEachShape { record, _ in
            if let key = rules.naming?.key(record), let ref = known(key), unsought.contains(ref) { readAgain(shape(record.id)) }
        }
        unsought = []
        return true
    }

    /// Whether a formula fills a slot of the shape, its own or its givers'; yes where its givers' names are not known yet.
    private func isFilled(_ record: AnyShapeRecord) -> Bool {
        guard let naming = rules.naming, let key = naming.key(record) else { return false }
        if let own = record[FormulasProperty.self], own.bySlot.contains(where: { $0.value.formula != nil }) { return true }
        return names(self.key(key)) == nil || !keys[self.key(key)].given.isEmpty
    }

    /// Reads the shapes that are to be read again. False where it has to stop.
    private func readShapes() -> Bool {
        var waiting: [ShapeRef] = []
        defer { waiting.forEach(readAgain) }
        while !unread.isEmpty {
            guard limit.allows(Cost.shape), let ref = nextToRead() else { return stop(.time) }
            if !read(ref) {
                waiting.append(ref)
            } else if let title = shapes[ref].title {
                // It may be called something else. One read on the way to an answer is called what it was a moment before.
                unsettled.append(title)
            }
        }
        return waiting.isEmpty || stop(.question)
    }

    /// Reads what the file says of a shape: what it answers to, what is typed on it, and which formulas fill its slots. False where
    /// that waits for its givers' names.
    @discardableResult
    func read(_ ref: ShapeRef) -> Bool {
        let id = shapes[ref].id, record = file.topology.shape(id)
        var says: KnownShape.Says?
        var names: FormulaNames?
        var own: [String: KeptFormula] = [:]
        if let record {
            let key = rules.naming.map { $0.key(record) } ?? FormulaNamesKey([])
            let keyRef = key.map { self.key($0) }
            if let keyRef {
                guard let known = self.names(keyRef) else { return false }
                names = known
                own = record[FormulasProperty.self]?.bySlot ?? [:]
            }
            says = KnownShape.Says(kind: record.kind, key: keyRef, own: names.map { ownKeys(of: record, own, $0) } ?? [])
            #if DEBUG
            work.shapes += 1
            #endif
        }

        if shapes[ref].says?.key != says?.key {
            if let before = shapes[ref].says?.key { keys[before].shapes.remove(ref) }
            if let now = says?.key { keys[now].shapes.insert(ref) }
        }
        let isOther = shapes[ref].says != says, isFirst = !shapes[ref].isRead
        shapes[ref].says = says
        shapes[ref].isRead = true
        if isOther, let subject = shapes[ref].subject { changed(subject) }

        if let key = says?.key, let record {
            for given in keys[key].given where given.isCheck || !slots[given.slot].isProperty || rules.target(slots[given.slot].name, of: record.kind) != nil {
                if existingCell(ref, given.slot) == nil { addCell(ref, given.slot) }
            }
            for (name, kept) in own where kept.formula != nil {
                let slot = self.slot(name)
                if existingCell(ref, slot) == nil { addCell(ref, slot) }
            }
        }
        // What is said of it that no board keeps is read once for all its cells.
        let live = record.flatMap { rules.live.values(of: $0.kind).isEmpty || shapes[ref].cells.isEmpty ? nil : file.reader.live(of: $0.id) }
        for cell in shapes[ref].cells { fill(cell, record, names, own, live) }
        // Where nothing is worked out but what is asked for, one read for the first time has no answer that may have moved.
        if isFirst, !keepsAll { moved.remove(ref) }
        return true
    }

    /// What a shape has values under that its givers don't define: typed, filled by a formula of its own, and said of its kind.
    private func ownKeys(of record: AnyShapeRecord, _ formulas: [String: KeptFormula], _ names: FormulaNames) -> [String] {
        let own = rules.naming?.ownKeys(of: record, formulas, defined: names.defined) ?? [], live = rules.live.values(of: record.kind)
        guard !live.isEmpty else { return own }
        return own + live.map(\.name).filter { !own.contains($0) && !names.defined.contains($0) }
    }

    // MARK: Cells

    /// The cell of a shape's slot, for one the graph has read.
    func cell(_ shape: ShapeRef, _ slot: SlotRef) -> CellRef {
        if let cell = existingCell(shape, slot) { return cell }
        let cell = addCell(shape, slot)
        let record = shapes[shape].says == nil ? nil : file.topology.shape(shapes[shape].id)
        fill(cell, record, shapes[shape].says?.key.flatMap { keys[$0].names }, record?[FormulasProperty.self]?.bySlot ?? [:],
             record.flatMap { rules.live.value(slots[slot].name, of: $0.kind) == nil ? nil : file.reader.live(of: $0.id) })
        return cell
    }

    @discardableResult
    private func addCell(_ shape: ShapeRef, _ slot: SlotRef) -> CellRef {
        let cell = cells.next
        let node = nodes.add(Node(.cell(cell)))
        cells.add(Cell(shape: shape, slot: slot, node: node))
        shapes[shape].cells.append(cell)
        return cell
    }

    /// Looks again at what fills a cell: what is typed, the formulas, what it is given, and what is said of it that no board keeps.
    private func fill(_ cell: CellRef, _ record: AnyShapeRecord?, _ names: FormulaNames?, _ own: [String: KeptFormula], _ live: LiveReading?) {
        let slot = slots[cells[cell].slot]
        var typed: FormulaValue?, given = FormulaValue.blank, missing: String?
        var texts: [(text: TextRef, source: FormulaSource)] = []
        if let record, let names {
            let target = rules.target(slot.name, of: record.kind)
            if !slot.isProperty || target != nil, let formula = own[slot.name]?.formula { texts.append((text(formula), .own)) }
            if let target {
                typed = target.typed(on: record)
                if let gives = names.targets[slot.name] {
                    if let formula = gives.formula, let giver = gives.giver { texts.append((text(formula), .giver(giver))) }
                    given = gives.given
                }
            } else if !slot.isProperty {
                let value = names.values.first { $0.key == slot.name }
                typed = self.typed(on: record, slot.name, kind: value?.kind ?? .any)
                if let value, let formula = value.formula { texts.append((text(formula), .giver(value.giver))) }
                // Yes or no with nothing typed is no.
                if value?.kind == .yesNo { given = .yes(false) }
                if value == nil, typed == nil, texts.isEmpty {
                    switch rules.live.answer(slot.name, of: record, live) {
                    case .value(let said)?: given = said
                    case .missing(let why)?: missing = why
                    case nil: break
                    }
                }
            } else {
                for check in names.checks where check.slot == slot.name { texts.append((text(check.formula), .giver(check.giver))) }
            }
        }
        put(texts, typed, given, missing, in: cell)
    }

    /// What is typed under a value's name, as a formula reads it: blank for what isn't of its kind, nil for nothing.
    func typed(on record: AnyShapeRecord, _ name: String, kind: FormulaKind) -> FormulaValue? {
        guard let json = rules.naming?.typed(record, name) else { return nil }
        let read = FormulaValue(json)
        guard !read.isBlank else { return nil }
        return kind.problem(typed: read) == nil ? read : .blank
    }

    private func put(_ texts: [(text: TextRef, source: FormulaSource)], _ typed: FormulaValue?, _ given: FormulaValue, _ missing: String?, in cell: CellRef) {
        let node = cells[cell].node, before = cells[cell]
        var isOther = false
        var filling: [FormulaRef] = []
        for (text, source) in texts {
            if let formula = before.formulas.first(where: { formulas[$0].source == source }) {
                filling.append(formula)
                // Its last answer stands until the new one lands.
                if formulas[formula].text != text {
                    formulas[formula].text = text
                    outdate(formulas[formula].node)
                }
            } else {
                let formula = addFormula(text, cell: cell, source: source)
                want(formulas[formula].node)
                filling.append(formula)
            }
        }
        if filling != before.formulas {
            isOther = true
            for formula in before.formulas where !filling.contains(formula) { letGo(formulas[formula].node) }
            cells[cell].formulas = filling
        }
        let isWorkedOut = typed == nil && !filling.isEmpty
        if (typed == nil) != (before.typed == nil), !filling.isEmpty || !before.formulas.isEmpty { isOther = true }
        cells[cell].typed = typed
        cells[cell].given = given
        if isOther { moved.insert(cells[cell].shape) }
        if isWorkedOut {
            // What it is come to from is another thing: what a property is given counts where its formulas give way to it.
            if isOther || given != before.given { outdate(node) }
        } else {
            keep([], of: node)
            settle(node, missing.map { .waits(Trouble(unanswered: shapes[cells[cell].shape].id, $0)) } ?? .value(typed ?? given))
        }
    }

    /// A node that is right as the file says it, with no working out.
    func settle(_ node: NodeRef, _ outcome: Outcome) {
        nodes[node].mark = .settled
        nodes[node].checkedAt = revision
        guard nodes[node].outcome != outcome || nodes[node].changedAt == 0 else { return }
        nodes[node].outcome = outcome
        changed(node)
    }
}
