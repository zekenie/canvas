import Canvas
import Darwin
import Queries
import Topology

// Working out what is marked. A node is worked out after everything it reads: the run holds the ones it has in hand on a stack of
// its own, so cells that read each other ten thousand deep take no more of the thread's than two do. Loops are found on the way,
// by Tarjan's algorithm: a node met and not finished with is open, and one that leads back to an open one is in a loop with it.
// What is open reads as blank, so a loop is gone round once and told whole, and each of its cells has no answer but that it is in
// one. Which cells those are, and what every other comes to, is the same wherever a run begins and whatever was kept from before.

/// How far a run may go before it comes back.
struct RunLimit: Sendable {
    static let none = RunLimit()

    /// When it must end, by the thread's own time in nanoseconds; nil for never.
    let end: UInt64?
    private let isStopped: (@Sendable () -> Bool)?
    /// What may still be done before the clock is looked at again.
    private var slack: UInt64 = 0
    #if DEBUG
    /// How many more times it may go on; nil for any number.
    private var steps: Int?

    /// The same, but that it ends after some steps as if its time were up.
    func cut(after steps: Int?) -> RunLimit {
        var limit = self
        limit.steps = steps
        return limit
    }

    private mutating func isCut() -> Bool {
        guard let steps else { return false }
        self.steps = steps - 1
        return steps <= 0
    }
    #endif

    /// - Parameters:
    ///   - time: how long it may run, in nanoseconds of the thread's own time.
    ///   - isStopped: asked between any two nodes whether something newer waits.
    init(time: UInt64? = nil, isStopped: (@Sendable () -> Bool)? = nil) {
        end = time.map { threadTime() + $0 }
        self.isStopped = isStopped
    }

    /// Whether there is time for something that takes about this long.
    mutating func allows(_ time: Int) -> Bool {
        #if DEBUG
        if isCut() { return false }
        #endif
        guard let end else { return true }
        let time = UInt64(time)
        if time <= slack {
            slack -= time
            return true
        }
        let now = threadTime()
        guard now + time <= end else { return false }
        slack = min(end - now - time, 20_000)
        return true
    }

    /// Asked between any two nodes: whether to stop there.
    mutating func hasStopped() -> Bool {
        #if DEBUG
        if isCut() { return true }
        #endif
        return isStopped?() ?? false
    }
}

/// The time this thread has run, in nanoseconds: never the wall clock, which counts whatever else the machine runs.
func threadTime() -> UInt64 { clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) }

/// About how long things take, in nanoseconds: what a run with a deadline starts nothing longer than.
enum Cost {
    /// A shape looked at in passing; one of a change looked up; one read again; a node marked; a node looked at.
    static let glance = 300, reached = 1_000, shape = 4_000, mark = 100, node = 1_000
    /// Each thing a formula read last time, read again.
    static let read = 500
    /// A list asked again, and each shape it went by.
    static let list = 5_000, met = 2_000
}

/// Why a run stopped with something left to do.
enum Pause {
    /// Its time is up.
    case time
    /// Something newer waits.
    case stopped
    /// Only the main actor can say something (`FormulaGraph.questions`).
    case question
    /// What somebody waits for is worked out (`FormulaGraph.told`).
    case told
}

/// What only the main actor can say: the names of some keys, which shapes give names, and what the reader of queries waits for.
struct FormulaQuestions: Sendable {
    var keys: Set<FormulaNamesKey> = []
    var isAskingGivers = false
    var isReaderWaiting = false
}

/// A node in hand.
struct Step {
    let node: NodeRef
    /// Its place among those open (`FormulaGraph.opened`).
    let place: Int
    /// What has to be up to date before it goes on, the next one last.
    var needs: [NodeRef] = []
    /// How many of the nodes it read last time are known to be as they were.
    var looked = 0
}

/// A node that is open, and what it came to once it is worked out, kept until it is known to be in no loop.
struct Opened {
    let node: NodeRef
    var outcome: Outcome?
}

/// What one working out has read so far.
struct Reading {
    var reads: [NodeRef] = []
    /// Of what it read, those that have to be brought up to date first.
    var needs: [NodeRef] = []
    /// The earliest met of what it read that is open.
    var leadsTo = Int.max
    /// The first trouble it read.
    var trouble: Trouble?
}

extension FormulaGraph {
    /// Takes the change in and works out what is marked, until nothing is left or `limit` ends it. Nil when nothing is left.
    func run(_ limit: RunLimit) -> Pause? {
        begin(limit)
        defer { self.limit = .none }
        guard takeIn(), spread() else { return pause }
        if !asks.isEmpty {
            guard tellAsked() else { return pause }
            if !told.isEmpty { return .told }
        }
        var waiting: [NodeRef] = [], next = 0
        defer { wanted = waiting + wanted[next...] }
        while next < wanted.count {
            let node = wanted[next]
            guard nodes[node].mark != .settled, !bring(node) else {
                next += 1
                continue
            }
            // What waits for the main actor holds up nothing else.
            guard pause == .question else { return pause }
            pause = nil
            waiting.append(node)
            next += 1
        }
        guard waiting.isEmpty, asks.isEmpty else { return .question }
        (wanted, next) = ([], 0)
        letGoOfUnread()
        return nil
    }

    /// Takes the change in and marks what it may have changed, working nothing out. Nil when all of it is marked.
    func mark(_ limit: RunLimit) -> Pause? {
        begin(limit)
        defer { self.limit = .none }
        guard takeIn(), spread() else { return pause }
        letGoOfUnread()
        return nil
    }

    /// Brings some nodes up to date for whoever asks, with what they read and nothing else. Nil when they are. Which they are is said
    /// once the change is taken in; nil for what waits for names.
    func run(for asked: () -> [NodeRef]?, _ limit: RunLimit) -> Pause? {
        begin(limit)
        defer { self.limit = .none }
        guard takeIn(), spread() else { return pause }
        guard let asked = asked() else { return .question }
        for node in asked where nodes[node].mark != .settled { guard bring(node) else { return pause } }
        return nil
    }

    /// Works out what somebody waits for and nothing else. Nil when it is.
    func runAsked(_ limit: RunLimit) -> Pause? {
        begin(limit)
        defer { self.limit = .none }
        guard takeIn(), spread(), tellAsked() else { return pause }
        return asks.isEmpty ? nil : .question
    }

    private func begin(_ limit: RunLimit) {
        self.limit = limit
        pause = nil
        revision += 1
    }

    // MARK: Marking

    /// Marks everything that reads what came out different, however far. False where it has to stop: nothing is worked out before
    /// all of it is marked.
    private func spread() -> Bool {
        // The nearest to the change first, so most of what one reads is up to date by the time it is worked out.
        var next = 0
        defer { spreading.removeFirst(next) }
        while next < spreading.count {
            let node = spreading[next]
            guard limit.allows(Cost.mark * (1 + nodes[node].readers.count)) else {
                pause = .time
                return false
            }
            next += 1
            nodes[node].readers.forEach { reader in
                guard nodes[reader].mark == .settled else { return }
                // Nothing a loop's cell read says whether it is in one still.
                nodes[reader].mark = nodes[reader].outcome.isLoop ? .stale : .doubted
                want(reader)
                if !nodes[reader].readers.isEmpty { spreading.append(reader) }
            }
        }
        return true
    }

    // MARK: Bringing a node up to date

    /// Brings a node up to date, after everything it reads. False where it has to stop: all it had in hand is as it was.
    func bring(_ root: NodeRef) -> Bool {
        begin(root)
        while !steps.isEmpty {
            guard goOn() else {
                // What was worked out and not finished with is worked out again: what it read is of no answer it has.
                for open in opened {
                    nodes[open.node].isOpen = false
                    if open.outcome != nil { nodes[open.node].mark = .stale }
                }
                opened = []
                steps = []
                return false
            }
        }
        return true
    }

    private func begin(_ node: NodeRef) {
        lastMet += 1
        nodes[node].met = lastMet
        nodes[node].leadsTo = lastMet
        nodes[node].isOpen = true
        steps.append(Step(node: node, place: opened.count))
        opened.append(Opened(node: node))
    }

    /// Goes on with the node in hand. False where the run has to stop.
    private func goOn() -> Bool {
        let top = steps.count - 1
        if let next = steps[top].needs.popLast() {
            if nodes[next].mark != .settled, !nodes[next].isOpen { begin(next) }
            return true
        }
        if limit.hasStopped() {
            pause = .stopped
            return false
        }
        let node = steps[top].node
        if nodes[node].mark == .doubted { return look(node, top) }
        guard limit.allows(Cost.node + Cost.read * nodes[node].reads.count) else {
            pause = .time
            return false
        }
        guard let outcome = workOut(node) else {
            guard pause == nil else { return false }
            steps[top].needs = reading.needs.reversed()
            return true
        }
        nodes[node].leadsTo = min(nodes[node].leadsTo, reading.leadsTo)
        keep(reading.reads, of: node)
        finish(outcome)
        return true
    }

    /// Goes through what a doubted node read, as far as the first that came out different since: with none, it is as it was.
    private func look(_ node: NodeRef, _ top: Int) -> Bool {
        guard limit.allows(Cost.mark * (1 + nodes[node].reads.count)) else {
            pause = .time
            return false
        }
        while steps[top].looked < nodes[node].reads.count {
            let read = nodes[node].reads[steps[top].looked]
            if nodes[read].mark == .settled {
                if nodes[read].changedAt > nodes[node].checkedAt {
                    nodes[node].mark = .stale
                    return true
                }
                steps[top].looked += 1
            } else if nodes[read].isOpen {
                nodes[node].mark = .stale
                return true
            } else {
                steps[top].needs = [read]
                return true
            }
        }
        finish(nodes[node].outcome)
        return true
    }

    /// Lays down the node in hand, worked out, and closes what it is the first of.
    private func finish(_ outcome: Outcome) {
        let step = steps.removeLast()
        opened[step.place].outcome = outcome
        let leadsTo = nodes[step.node].leadsTo
        if leadsTo == nodes[step.node].met { close(from: step.place) }
        if let before = steps.last?.node { nodes[before].leadsTo = min(nodes[before].leadsTo, leadsTo) }
    }

    /// Closes the nodes opened from `place` on: they lead to each other, and to nothing else that is open. One alone has what it came
    /// to; several are a loop, since no node reads itself but through another (a cell is read by its formula's text, and reads it).
    private func close(from place: Int) {
        let closing = opened[place...]
        if closing.count == 1, let open = closing.first {
            close(open.node, open.outcome ?? .blank)
        } else {
            let loop = Outcome.loop(shapesIn(closing))
            for open in closing where !isPart(open.node) { close(open.node, loop) }
            // A part is nobody's: whoever reads it waits for what it reads, as if that were read in its place.
            for open in closing where isPart(open.node) { close(open.node, firstTrouble(readBy: open.node).map(Outcome.waits) ?? loop) }
        }
        opened.removeSubrange(place...)
    }

    private func close(_ node: NodeRef, _ outcome: Outcome) {
        nodes[node].isOpen = false
        nodes[node].mark = .settled
        let isFirst = nodes[node].checkedAt == 0
        nodes[node].checkedAt = revision
        guard isFirst || nodes[node].outcome != outcome else { return }
        nodes[node].outcome = outcome
        nodes[node].changedAt = revision
        // Where nothing is worked out but what is asked for, whoever asked has it.
        guard keepsAll else { return }
        switch nodes[node].role {
        case .formula(let formula): if let cell = formulas[formula].cell { moved.insert(cells[cell].shape) }
        case .check(let check): if keys[checks[check].key.key].isGiver { movedKeys.insert(checks[check].key.key) }
        default: break
        }
    }

    private func isPart(_ node: NodeRef) -> Bool { if case .formula(let formula) = nodes[node].role { formulas[formula].cell == nil } else { false } }

    private func firstTrouble(readBy node: NodeRef) -> Trouble? {
        for read in nodes[node].reads {
            if case .cell(let cell) = nodes[read].role, let trouble = nodes[read].outcome.trouble(of: shapes[cells[cell].shape].id) { return trouble }
        }
        return nil
    }

    /// The shapes whose cells go round, each once, in file order.
    private func shapesIn(_ loop: ArraySlice<Opened>) -> [ShapeID] {
        inFileOrder(loop.compactMap { open in if case .cell(let cell) = nodes[open.node].role { shapes[cells[cell].shape].id } else { nil } })
    }

    // MARK: Working one out

    /// What a node comes to over what it reads, all of it noted in `reading`; nil where some of that has to be brought up to date
    /// first, or the run has to stop (`pause`).
    private func workOut(_ node: NodeRef) -> Outcome? {
        reading = Reading()
        lastReading += 1
        switch nodes[node].role {
        case .cell(let cell): return workOut(cell)
        case .formula(let formula): return workOut(formula)
        case .check(let check): return workOut(check)
        case .subject, .names, .list, .title, .somewhere, .today, .gone: return nodes[node].outcome
        }
    }

    /// A cell nothing is typed in: what the nearest of its formulas gives, and, for a property, what the next does where that is nothing.
    private func workOut(_ cell: CellRef) -> Outcome? {
        let givesWay = slots[cells[cell].slot].isProperty
        for formula in cells[cell].formulas {
            guard let outcome = take(formulas[formula].node) else { return nil }
            if givesWay, outcome.isBlank { continue }
            // What reads it has nothing from it, for want of whatever.
            return outcome.isBlank ? .blank : outcome
        }
        return .value(cells[cell].given)
    }
}
