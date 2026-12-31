import Canvas

// A path: something, then steps. `orders.total`, `orders[paid]`, `lines.(quantity * price)`. Each step is taken for all the
// items of all the frames at once, so a name read off a thousand orders is one ask of the world. What a step can't read of an item
// is left out and, for a working, noted: the shapes a test turned away, and those with nothing to give.

extension FormulaRun {
    /// What a part comes to for each frame, with where each value was read: a path as it was walked, any other part as what it
    /// made.
    func entries(_ node: FormulaNode, _ frames: [Frame]) throws(FormulaHalt) -> [[Entry]] {
        if isOneForAll(node, frames) {
            let one = try entries(node, [frames[0]])[0]
            return frames.map { _ in one }
        }
        switch node.content {
        case .name, .query, .path:
            if let answer = try closedValue(of: node, frames) { return answer.map { $0.map(Entry.init(found:)) } }
            return try path(node, frames)
        case .call(let call):
            guard case .builtIn(let built)? = functions.function(named: call.name)?.implementation, [.first, .last, .sort, .unique, .take].contains(built) else { break }
            if let answer = try closedValue(of: node, frames) { return answer.map { $0.map(Entry.init(found:)) } }
            return try picked(built, node, call, frames)
        default: break
        }
        return try work(node, frames).map { $0.map(Entry.init(found:)) }
    }

    /// Whether a part comes to the same for each of several items, reading nothing of them: the day the last one ends, in
    /// `after[ends = max(me.after.ends)]`. It is worked out once, not once for each.
    func isOneForAll(_ node: FormulaNode, _ frames: [Frame]) -> Bool {
        guard frames.count > 1 else { return false }
        if case .constant = node.content { return false }
        return asked(by: node).isEmpty
    }

    /// What a part that reads nothing of the shape came to, where the world kept it; nil to work it out here.
    func closedValue(of node: FormulaNode, _ frames: [Frame]) throws(FormulaHalt) -> [[FormulaValue]]? {
        guard !frames.isEmpty, let part = closed[node.range],
              let answer = try world.closedAnswer(of: part, names: bound.shapes) else { return nil }
        let values = Self.flatten(try take(answer, at: node.range))
        return frames.map { _ in values }
    }

    /// What a part comes to that reads nothing but one other shape, where the world kept it for that shape; nil to work it out here.
    func sharedValue(of node: FormulaNode, _ frames: [Frame]) throws(FormulaHalt) -> [FormulaValue]? {
        guard !isExplaining, frames.count == 1, frames[0].isWhole, let part = tree.shared[node.range] else { return nil }
        let found = try entries(part.root, frames)[0]
        guard found.count == 1, case .shape(let other) = found[0].value,
              case .resolved(let first, _) = try meaning(of: key(part.first), on: found[0]) else { return nil }
        switch first {
        case .row, .list: break
        // One value of its own is read as fast as what is kept of it would be.
        case .value, .title, .color: return nil
        // The arrow that led there says it, and another led there from the next shape.
        case .along, .arrow, .both: return nil
        }
        guard let answer = try world.sharedAnswer(of: part, names: bound.shapes, on: other) else { return nil }
        return Self.flatten(try take(answer, at: node.range))
    }

    func path(_ node: FormulaNode, _ frames: [Frame]) throws(FormulaHalt) -> [[Entry]] {
        let root: FormulaNode, steps: [FormulaNode.Step]
        if case .path(let first, let rest) = node.content { (root, steps) = (first, rest) } else { (root, steps) = (node, []) }
        let tracing = frames.count == 1 && frames[0].isTraced

        var lists = try roots(of: root, frames)
        // What is at the far end of the row each frame's name read, where the root says one.
        var fars: [KnownNames?] = Array(repeating: nil, count: frames.count)
        if case .name(let name) = root.content {
            let key = key(name)
            for index in frames.indices { fars[index] = try far(ofName: key, on: frames[index].item) }
        }
        // `me`, as far as no step has left it: what it lacks is as much a slip as a bare name it lacks.
        var isOwn = false
        if case .name(let name) = root.content { isOwn = FormulaWords.plain(name) == FormulaWord.me.rawValue }
        var lead: [ShapeID] = [], turnedAway: [(entry: Entry, test: Range<Int>)] = [], without: [FormulaWorking.Without] = []

        for step in steps {
            switch step.kind {
            case .name(let name):
                let key = key(name)
                try prefetchSubjects(reached(by: lists))
                lists = try openPlaces(lists, asking: [key])
                var meanings: [[Meant]] = []
                for list in lists {
                    var said: [Meant] = []
                    said.reserveCapacity(list.count)
                    for entry in list { said.append(try meaning(of: key, on: entry)) }
                    meanings.append(said)
                }
                // A name none of them has, nor any shape of the file, is a slip, and so is a name after a number or words. What a
                // group holds is nobody's to list, so one without the name is only without it.
                for index in frames.indices where !lists[index].isEmpty {
                    if lists[index].contains(where: \.value.isGroup) || meanings[index].contains(where: { !$0.isNothing }) { continue }
                    if !isOwn, lists[index].allSatisfy(\.value.isShape), try isSomewhere(name) { continue }
                    if isOwn { throw try nothingCalled(key, range: step.range, at: .step) }
                    var frame = frames[index]
                    frame.far = fars[index]
                    frame.among = lists[index]
                    throw try lacks(lists[index].first { !$0.value.isShape } ?? lists[index][0], key, range: step.range, frame: frame, at: .step)
                }

                // Each shape once, however many arrows led to it, where what is read is its own and not the arrow's.
                var asked: [Meant] = [], owners: [(frame: Int, entry: Entry)] = []
                let most = lists.reduce(0) { $0 + $1.count }
                asked.reserveCapacity(most)
                owners.reserveCapacity(most)
                for index in frames.indices {
                    var seen = Set<ShapeID>(minimumCapacity: lists[index].count)
                    for (entry, meant) in zip(lists[index], meanings[index]) {
                        if case .shape(let shape) = entry.value, !meant.isAlong, !seen.insert(shape).inserted { continue }
                        if tracing, let via = entry.via { lead.append(via) }
                        if !meant.isNothing {
                            try checkIsOne(meant, key, at: step.range)
                            asked.append(meant)
                            owners.append((index, entry))
                        } else if tracing, let shape = entry.value.shapeID {
                            without.append(FormulaWorking.Without(shape: shape, via: entry.via, name: name, step: step.range, value: nil))
                        }
                    }
                }
                var next: [[Entry]] = Array(repeating: [], count: frames.count)
                if frames.count == 1 { next[0].reserveCapacity(most) }
                var isGiven = tracing ? Array(repeating: false, count: asked.count) : []
                let isInside = key.word == .inside
                try read(asked) { place, found in
                    let owner = owners[place]
                    if tracing { isGiven[place] = true }
                    switch found {
                    case .shape(let shape, let via?):
                        next[owner.frame].append(Entry(.shape(shape), shape: shape, via: via))
                    case .shape(let shape, nil):
                        next[owner.frame].append(Entry(.shape(shape), shape: shape, isPlace: isInside))
                    case .value(let value):
                        next[owner.frame].append(Entry(value, shape: owner.entry.shape, via: owner.entry.via, isPlace: isInside))
                    }
                }
                if tracing {
                    for (owner, isGiven) in zip(owners, isGiven) where !isGiven {
                        guard let shape = owner.entry.value.shapeID, try hasValue(of: shape, key) else { continue }
                        without.append(FormulaWorking.Without(shape: shape, via: owner.entry.via, name: name, step: step.range, value: nil))
                    }
                }
                if isOwn, next.allSatisfy(\.isEmpty) { noteEmpty(asked.first, in: frames) }
                for index in frames.indices {
                    if let first = lists[index].first, case .shape(let shape) = first.value {
                        fars[index] = try far(ofName: key, on: Entry(.shape(shape), shape: shape))
                    } else {
                        fars[index] = nil
                    }
                }
                lists = next
                isOwn = false
            case .each(let each):
                try prefetchSubjects(reached(by: lists))
                lists = try openPlaces(lists, asking: asked(by: each).map { self.key($0) })
                if !(try isOffArrow(each, lists)) {
                    for index in lists.indices { lists[index] = try once(lists[index]) { _ in true } }
                }
                let (inner, owners) = try itemFrames(for: each, lists: lists, frames: frames, fars: fars, isOwn: isOwn)
                let results = try work(each, inner)
                var next: [[Entry]] = Array(repeating: [], count: frames.count)
                for owner in owners {
                    if tracing, let via = owner.entry.via { lead.append(via) }
                    for value in results[owner.inner] {
                        // A shape it comes to is itself, and no arrow of the item's led to it.
                        next[owner.frame].append(value.isShape ? Entry(found: value) : Entry(value, shape: owner.entry.shape, via: owner.entry.via))
                    }
                }
                lists = next
                isOwn = false
            case .test(let test):
                try prefetchSubjects(reached(by: lists))
                lists = try openPlaces(lists, asking: asked(by: test).map { self.key($0) })
                let (inner, owners) = try itemFrames(for: test, lists: lists, frames: frames, fars: fars, isOwn: isOwn)
                let results = try work(test, inner)
                var next: [[Entry]] = Array(repeating: [], count: frames.count)
                for owner in owners {
                    if tracing, let via = owner.entry.via { lead.append(via) }
                    if try yes(results[owner.inner], test) {
                        next[owner.frame].append(owner.entry)
                    } else if tracing {
                        turnedAway.append((owner.entry, test.range))
                    }
                }
                lists = next
            }
        }
        if tracing { for entry in lists[0] { if let via = entry.via { lead.append(via) } } }
        for index in lists.indices where lists[index].allSatisfy({ $0.value.isShape }) && !lists[index].isEmpty {
            lists[index] = try once(lists[index]) { _ in true }
        }
        if tracing, reads[node.range] == nil {
            let start = node.start
            let builder = ReadBuilder(range: node.range, name: start.name, steps: start.steps)
            builder.items = lists[0]
            builder.turnedAway = turnedAway
            builder.withoutValue = without
            var seen: Set<ShapeID> = []
            builder.arrows = lead.filter { seen.insert($0).inserted }
            reads[node.range] = builder
            readOrder.append(node.range)
        }
        return lists
    }

    /// The shapes among some items, and the arrows that led to them.
    func reached(by lists: [[Entry]]) -> [ShapeID] {
        var shapes: [ShapeID] = []
        shapes.reserveCapacity(lists.reduce(0) { $0 + $1.count } * 2)
        for list in lists {
            for entry in list {
                if case .shape(let shape) = entry.value { shapes.append(shape) }
                if let via = entry.via { shapes.append(via) }
            }
        }
        return shapes
    }

    // MARK: The first of a path

    /// What a path starts from, for each frame: a query's shapes, the formula's own shape, today, what a name says of the frame's
    /// item, or what any other part came to.
    private func roots(of root: FormulaNode, _ frames: [Frame]) throws(FormulaHalt) -> [[Entry]] {
        switch root.content {
        case .query(let text):
            let shapes = try shapes(foundBy: text, at: root.range)
            let entries = shapes.map { Entry(.shape($0), shape: $0) }
            return frames.map { _ in entries }
        case .name(let written):
            return try rootNames(root, written, frames)
        default:
            return try entries(root, frames)
        }
    }

    private func rootNames(_ node: FormulaNode, _ written: String, _ frames: [Frame]) throws(FormulaHalt) -> [[Entry]] {
        let key = key(written)
        if key.word == .me {
            guard let me else { throw try readFromShape(key, range: node.range) }
            return frames.map { _ in [Entry(.shape(me), shape: me)] }
        }
        // The day is the language's: a value of the shape called so is read as `me.'today'`.
        if key.word == .today {
            let day = [Entry(.day(today))]
            return frames.map { _ in day }
        }
        var shapes: [ShapeID] = []
        for frame in frames {
            guard let item = frame.item else { throw try readFromShape(key, range: node.range) }
            if case .shape(let shape) = item.value { shapes.append(shape) }
            if let via = frame.via { shapes.append(via) }
        }
        try prefetchSubjects(shapes)
        var asked: [Meant] = []
        asked.reserveCapacity(frames.count)
        for frame in frames {
            guard let item = frame.item else { continue }
            let meant = try meaning(of: key, on: item)
            if meant.isNothing { try checkMayLack(key, item, in: frame, at: node.range) }
            try checkIsOne(meant, key, at: node.range)
            asked.append(meant)
        }
        var result: [[Entry]] = Array(repeating: [], count: frames.count)
        let isInside = key.word == .inside
        try read(asked) { place, found in
            switch found {
            case .shape(let shape, let via?): result[place].append(Entry(.shape(shape), shape: shape, via: via))
            case .shape(let shape, nil): result[place].append(Entry(.shape(shape), shape: shape, isPlace: isInside))
            case .value(let value): result[place].append(Entry(value, isPlace: isInside))
            }
        }
        if result.allSatisfy(\.isEmpty) { noteEmpty(asked.first, in: frames) }
        return result
    }

    /// A bare name that says nothing of what it is read off. Of the formula's own shape it is a slip; in a test it is blank on an item
    /// that has none, and a slip where no item has it and no shape of the file either, or where none can be expected to and the
    /// formula's own shape has it: `me.` was left out. A number or words have no names.
    private func checkMayLack(_ key: NameKey, _ item: Entry, in frame: Frame, at range: Range<Int>) throws(FormulaHalt) {
        switch item.value {
        case .shape:
            guard let asked = frame.asked, !frame.isOwn else { throw try nothingCalled(key, range: range, at: .shape) }
            guard !asked.ofSome.contains(key.written) else { return }
            guard try isSomewhere(key.written) else { throw try lacks(item, key, range: range, frame: frame, at: .item) }
            guard asked.ofNone.contains(key.written), !lacked.contains(where: { $0.name == key.written }) else { return }
            let slip = try lacks(item, key, range: range, frame: frame, at: .item)
            if try isMine(key) { throw slip }
            if case .problem(let problem) = slip, let place = names(in: whole).firstIndex(where: { $0.range == range }) {
                lacked.append(FormulaLack(name: key.written, message: problem.message, place: place))
            }
        // One that says nothing by the name may say it another time: what a group holds is nobody's to list.
        case .group: break
        default: throw halt("\(item.value.quoted()) has no “\(key.written)”.", at: range)
        }
    }

    /// Whether the name says something of the formula's own shape.
    private func isMine(_ key: NameKey) throws(FormulaHalt) -> Bool {
        guard let me else { return false }
        return try answers(Entry(.shape(me), shape: me), key)
    }

    /// Takes what the world kept of a part. A name that nothing the part read it off has is this formula's slip where its own shape has
    /// it, as it would be were the part worked out here.
    private func take(_ answer: FormulaPartAnswer, at range: Range<Int>) throws(FormulaHalt) -> FormulaValue {
        for lack in answer.lacks where try isMine(key(lack.name)) {
            let names = names(in: range)
            throw halt(lack.message, hint: Self.mine(lack.name), at: names.indices.contains(lack.place) ? names[lack.place].range : range, wanting: .name)
        }
        return answer.value
    }

    /// The names in a part of the formula, in the order they stand.
    private func names(in part: Range<Int>) -> [FormulaNameUse] { tree.names.filter { part.contains($0.range.lowerBound) } }

    /// What is at the far end of the row a name is on an item, where it is one.
    private func far(ofName key: NameKey, on item: Entry?) throws(FormulaHalt) -> KnownNames? {
        guard let shape = item?.value.shapeID, let subject = try subject(shape), let row = key.meaning(in: subject.names).row else { return nil }
        return try typer.far(of: row)
    }

    // MARK: Steps

    /// One frame for each item, to work a test or a `.( )` out for: what the items came by, what they may be asked for. An item in
    /// the lists of several frames is worked out once (`orders[count(placedBy.orders[...]) > 1]` asks of one customer's orders over
    /// and over), so a formula nested in itself costs what there is and not what leads to it.
    private func itemFrames(for node: FormulaNode, lists: [[Entry]], frames: [Frame], fars: [KnownNames?], isOwn: Bool) throws(FormulaHalt) -> ([Frame], [(frame: Int, entry: Entry, inner: Int)]) {
        struct Place: Hashable {
            let shape: ShapeID
            let via: ShapeID?
            let names: Int
        }
        var inner: [Frame] = [], owners: [(frame: Int, entry: Entry, inner: Int)] = []
        var asks: [NamesAsked] = [], places: [Place: Int] = [:]
        for index in frames.indices where !lists[index].isEmpty {
            let asked = try names(of: lists[index], askedBy: node)
            if !asks.contains(asked) { asks.append(asked) }
            let which = asks.firstIndex(of: asked) ?? 0
            for entry in lists[index] {
                if frames.count > 1, let shape = entry.value.shapeID {
                    let place = Place(shape: shape, via: entry.via, names: which)
                    if let at = places[place] {
                        owners.append((index, entry, at))
                        continue
                    }
                    places[place] = inner.count
                }
                owners.append((index, entry, inner.count))
                inner.append(Frame(item: entry, via: entry.via, far: fars[index], asked: asked, among: lists[index], isOwn: isOwn))
            }
        }
        return (inner, owners)
    }

    /// Looks into the places among the items, where one has no value of the names asked and what is inside it has: what is inside is
    /// what a person sees in the place, so a sprint's columns are only layout. Never the card of a subboard, and never a place that
    /// has the name itself, which stands for what it holds.
    private func openPlaces(_ lists: [[Entry]], asking names: [NameKey]) throws(FormulaHalt) -> [[Entry]] {
        var places: [ShapeID] = []
        for list in lists { for entry in list where entry.isPlace { if let shape = entry.value.shapeID { places.append(shape) } } }
        guard !places.isEmpty else { return lists }
        // What is read below the places, together, to the depth there is.
        var frontier = places, visited: Set<ShapeID> = []
        while !frontier.isEmpty {
            try prefetchSubjects(frontier)
            var open: [ShapeID] = []
            for shape in frontier where visited.insert(shape).inserted {
                if let subject = try subject(shape), subject.isOpenPlace { open.append(shape) }
            }
            try prefetchItems(.inside, of: open)
            frontier = []
            for shape in open { for item in try items(.inside, of: shape) { frontier.append(item.shape) } }
        }
        var result: [[Entry]] = []
        for list in lists {
            var opened: [Entry] = []
            for entry in list { opened.append(contentsOf: try open(entry, asking: names)) }
            result.append(opened)
        }
        return result
    }

    private func open(_ entry: Entry, asking names: [NameKey]) throws(FormulaHalt) -> [Entry] {
        guard entry.isPlace, let shape = entry.value.shapeID, let subject = try subject(shape), subject.isOpenPlace else { return [entry] }
        var looksInside = false
        for key in names {
            if try answers(entry, key) { continue }
            if try holds(shape, key) { looksInside = true; break }
        }
        guard looksInside else { return [entry] }
        var result: [Entry] = []
        for item in try items(.inside, of: shape) {
            result.append(contentsOf: try open(Entry(.shape(item.shape), shape: item.shape, isPlace: true), asking: names))
        }
        return result
    }

    /// Whether anything in a place, at any depth of open places, says something by this name.
    private func holds(_ place: ShapeID, _ key: NameKey) throws(FormulaHalt) -> Bool {
        for item in try items(.inside, of: place) {
            let entry = Entry(.shape(item.shape), shape: item.shape)
            if try answers(entry, key) { return true }
            if let subject = try subject(item.shape), subject.isOpenPlace, try holds(item.shape, key) { return true }
        }
        return false
    }

    /// Each shape once, however many arrows led to it, where `applies` says it counts.
    private func once(_ entries: [Entry], where applies: (Entry) throws(FormulaHalt) -> Bool) throws(FormulaHalt) -> [Entry] {
        var seen: Set<ShapeID> = [], result: [Entry] = []
        for entry in entries {
            guard case .shape(let shape) = entry.value, try applies(entry) else {
                result.append(entry)
                continue
            }
            if seen.insert(shape).inserted { result.append(entry) }
        }
        return result
    }

    /// Whether any name a part reads of some items is the arrow's that led to one, and not the item's.
    private func isOffArrow(_ node: FormulaNode, _ lists: [[Entry]]) throws(FormulaHalt) -> Bool {
        for name in asked(by: node) {
            let key = key(name)
            for list in lists { for entry in list where entry.via != nil { if try meaning(of: key, on: entry).isAlong { return true } } }
        }
        return false
    }

    /// Whether the shape has a value of the name, whatever it comes to.
    private func hasValue(of shape: ShapeID, _ key: NameKey) throws(FormulaHalt) -> Bool {
        guard let subject = try subject(shape) else { return false }
        return key.value(in: subject) != nil
    }

    // MARK: What a part asks of its items

    /// The bare names a test or something worked out for each reads: of the item, not of the formula's shape.
    func asked(by node: FormulaNode) -> [String] {
        var result: [String] = []
        func go(_ node: FormulaNode) {
            switch node.content {
            case .name(let name): if ![FormulaWord.me, .today].contains(where: { $0.rawValue == FormulaWords.plain(name) }) { result.append(name) }
            case .path(let root, _): go(root)
            case .not(let part), .minus(let part): go(part)
            case .binary(_, let left, let right): go(left); go(right)
            case .call(let call): call.arguments.forEach(go)
            case .constant, .query: break
            }
        }
        go(node)
        return result
    }

    /// The names a test or a key asks of some items: which of them some have, and which none has.
    func names(of items: [Entry], askedBy node: FormulaNode) throws(FormulaHalt) -> NamesAsked {
        var result = NamesAsked(), missing: Set<String> = []
        for name in asked(by: node) where !result.ofSome.contains(name) && !missing.contains(name) {
            let key = key(name)
            var isFound = false
            for item in items where try answers(item, key) { isFound = true; break }
            if isFound { result.ofSome.insert(name) } else { missing.insert(name) }
        }
        if !missing.isEmpty, try areOfTypes(items) { result.ofNone = missing }
        return result
    }

    /// Whether every one of some shapes is of some type, so that what it can have is said: a shape of none may yet be given anything.
    /// A place of no type is as what it holds, which is what a person sees in it.
    private func areOfTypes(_ items: [Entry]) throws(FormulaHalt) -> Bool {
        var isAnyOfOne = false
        func look(at shape: ShapeID, isPlace: Bool) throws(FormulaHalt) -> Bool {
            guard let subject = try subject(shape) else { return false }
            if subject.names.title != nil {
                isAnyOfOne = true
                return true
            }
            guard isPlace, subject.isOpenPlace else { return false }
            for item in try self.items(.inside, of: shape) where try !look(at: item.shape, isPlace: true) { return false }
            return true
        }
        for item in items {
            guard case .shape(let shape) = item.value, try look(at: shape, isPlace: item.isPlace) else { return false }
        }
        return isAnyOfOne
    }
}
