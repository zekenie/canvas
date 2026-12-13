import Foundation

// Reading, checking and working a formula out go down its parts, a call within a call, and a thread that isn't the main one has
// little stack (512 KB): a formula nested a few dozen deep would run past its end, and so would every board that holds one. Where
// what is left won't hold it, the work is done on a thread made for it, with the stack it needs, while the caller's waits.

enum FormulaStack {
    /// The most one level of a formula takes, in a build that isn't optimized, and what the calls at the bottom of it take.
    private static let level = 32 << 10, rest = 128 << 10

    /// Runs `body`, which goes `levels` deep, where there is the stack for it.
    static func run<Value, Failure>(levels: Int, _ body: () throws(Failure) -> Value) throws(Failure) -> Value {
        let needed = levels * level + rest
        guard left() < needed else { return try body() }
        return try onItsOwn(page(needed + rest)) { Result(catching: body) }.get()
    }

    /// What the thread made runs: let go of before it ends, so nothing of the caller's outlives the call.
    private final class Work {
        let body: () -> Void

        init(_ body: @escaping () -> Void) { self.body = body }
    }

    private static func onItsOwn<Value>(_ size: Int, _ body: () -> Value) -> Value {
        var result: Value?
        withoutActuallyEscaping({ result = body() }) { body in
            var attributes = pthread_attr_t()
            pthread_attr_init(&attributes)
            defer { pthread_attr_destroy(&attributes) }
            pthread_attr_setstacksize(&attributes, size)
            pthread_attr_set_qos_class_np(&attributes, qos_class_self(), 0)
            var thread: pthread_t?
            let work = Unmanaged.passRetained(Work(body))
            let made = pthread_create(&thread, &attributes, { work in
                Unmanaged<Work>.fromOpaque(work).takeRetainedValue().body()
                return nil
            }, work.toOpaque())
            // None to be had: it is worked out here, and most are not so deep.
            guard made == 0, let thread else {
                work.release()
                return body()
            }
            pthread_join(thread, nil)
        }
        return result!
    }

    /// A stack is whole pages.
    private static func page(_ size: Int) -> Int { (size + 0x3FFF) & ~0x3FFF }

    /// What is left of this thread's stack, in bytes.
    private static func left() -> Int {
        let thread = pthread_self()
        var here: UInt8 = 0
        return withUnsafePointer(to: &here) { here in
            pthread_get_stacksize_np(thread) - (Int(bitPattern: pthread_get_stackaddr_np(thread)) - Int(bitPattern: here))
        }
    }
}
