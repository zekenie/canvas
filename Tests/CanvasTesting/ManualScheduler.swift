@_spi(Host) import Canvas

/// Time that only moves when a test says so. Due actions fire in deadline order (ties in the
/// order they were scheduled), and may schedule more.
@MainActor
public final class ManualScheduler: Scheduler {
    public private(set) var now: Duration = .zero
    private var pending: [(id: Int, due: Duration, action: @MainActor () -> Void)] = []
    private var nextID = 0

    public init() {}

    public func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) -> ScheduledTask {
        let id = nextID
        nextID += 1
        pending.append((id, now + delay, action))
        return ScheduledTask { [weak self] in self?.pending.removeAll { $0.id == id } }
    }

    public func advance(by delta: Duration) {
        let end = now + delta
        while let next = pending.filter({ $0.due <= end }).min(by: { ($0.due, $0.id) < ($1.due, $1.id) }) {
            pending.removeAll { $0.id == next.id }
            now = max(now, next.due)
            next.action()
        }
        now = end
    }

    /// Time goes by and nothing fires, as while the main actor is busy: what was due by then comes late, at the next `advance`.
    public func skip(by delta: Duration) { now += delta }

    /// Fires the earliest pending action, whenever it's due, and says whether there was one: for a test
    /// that does something between the slices of work that reschedules itself.
    @discardableResult
    public func runNext() -> Bool {
        guard let next = pending.min(by: { ($0.due, $0.id) < ($1.due, $1.id) }) else { return false }
        pending.removeAll { $0.id == next.id }
        now = max(now, next.due)
        next.action()
        return true
    }

    public var pendingCount: Int { pending.count }

    /// How many pending actions are due by now: what a `wait(0)` would fire. A timer set for later
    /// counts in `pendingCount` but not here.
    public var dueCount: Int { pending.filter { $0.due <= now }.count }
}
