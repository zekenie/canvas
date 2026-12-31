import Darwin
import Foundation
import os

/// What isn't `Sendable`, handed to the one thread that uses it at a time.
struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
    init(_ value: Value) { self.value = value }
}

/// How a program ended and what it wrote, set by the threads that learn it, and answered once.
private final class Collected: Sendable {
    private struct Parts {
        var status: Int32 = 0
        var stopped: ProgramFailure?
        var stdout = Data()
        var stderr = Data()
        var answered = false
    }

    private let parts = OSAllocatedUnfairLock(initialState: Parts())

    func ended(status: Int32, stopped: ProgramFailure?) {
        parts.withLock { $0.status = status; $0.stopped = stopped }
    }

    func add(_ chunk: Data, toErrors: Bool) {
        parts.withLock { if toErrors { $0.stderr.append(chunk) } else { $0.stdout.append(chunk) } }
    }

    /// The run's answer, the first time it's asked; nil after.
    func answer() -> Result<ProgramOutput, ProgramFailure>? {
        parts.withLock { parts in
            guard !parts.answered else { return nil }
            parts.answered = true
            return parts.stopped.map { .failure($0) } ?? .success(ProgramOutput(status: parts.status, stdout: parts.stdout, stderr: parts.stderr))
        }
    }
}

/// Gives a run's output to whoever asked for it as it comes, a chunk at a time, and nothing once the run has been answered.
private final class Listener: @unchecked Sendable {
    private let lock = NSLock()
    private var heard: (@Sendable (Data) -> Void)?

    init(_ heard: (@Sendable (Data) -> Void)?) { self.heard = heard }

    func hear(_ chunk: Data) { lock.withLock { heard?(chunk) } }
    func close() { lock.withLock { heard = nil } }
}

/// A program run to its end: what it wrote, and how it ended.
public struct ProgramOutput: Sendable {
    public var status: Int32
    public var stdout: Data
    public var stderr: Data
}

/// Why a program run gave no output.
public enum ProgramFailure: Error, Equatable {
    /// It couldn't be started, with the system's words.
    case notStarted(String)
    /// It ran past its time, or wrote nothing for its idle time, and was stopped.
    case timedOut
    /// The task waiting for it was cancelled, and it was stopped.
    case cancelled
}

/// One of the person's own programs, run to its end with an environment of the app's making.
public enum Program {
    /// The variables a program gets from the app's own environment: who and where the person is, their language, and any proxy. Nothing
    /// else: no key, no token, and nothing of a session the app was started from.
    public static let inheritedVariables: Set<String> = [
        "HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "LC_ALL", "LC_CTYPE",
        "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "no_proxy",
    ]

    /// Where a program is looked for besides the directory it is in itself (one that runs on Node needs `node` beside it).
    public static let standardPath = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]

    /// `executable`'s environment: `inheritedVariables` and `more` of `inherited`, `PATH` (the directory it was found in, the one it
    /// resolves to, then `standardPath`), and `extra` over all of them.
    public static func environment(for executable: URL, inherited: [String: String] = ProcessInfo.processInfo.environment, more: Set<String> = [],
                                   extra: [String: String] = [:]) -> [String: String] {
        var environment = inherited.filter { inheritedVariables.contains($0.key) || more.contains($0.key) }
        var path: [String] = []
        for directory in [executable.deletingLastPathComponent().path, executable.resolvingSymlinksInPath().deletingLastPathComponent().path]
            + standardPath where !path.contains(directory) {
            path.append(directory)
        }
        environment["PATH"] = path.joined(separator: ":")
        return environment.merging(extra) { $1 }
    }

    /// How long a run waits for what a program wrote once it has ended: past it, what's read is its
    /// output.
    static let outputGrace: TimeInterval = 2
    /// Runs `executable` with `arguments` in `directory`, `input` on its standard input, and waits
    /// for it to end, at most `timeout` seconds; past that, or when the task waiting is cancelled,
    /// it's stopped (SIGTERM, as Control-C stops it in a terminal), waited for, and `.timedOut` or
    /// `.cancelled`. With an `idleTimeout`, one that writes nothing, to either output, for that many
    /// seconds is stopped as timed out too. `onOutput` hears its standard output as it comes, on a
    /// thread of GCD's, a chunk at a time and in order (a chunk may end mid-line or mid-character),
    /// all of it before the run returns; `ProgramOutput` has it whole besides.
    public static func run(_ executable: URL, _ arguments: [String], input: Data = Data(), environment: [String: String],
                    directory: URL, timeout: TimeInterval, idleTimeout: TimeInterval? = nil,
                    onOutput: (@Sendable (Data) -> Void)? = nil) async throws(ProgramFailure) -> ProgramOutput {
        if Task.isCancelled { throw .cancelled }
        let run = Run()
        let result: Result<ProgramOutput, ProgramFailure> = await withTaskCancellationHandler {
            await run.start(executable, arguments, input: input, environment: environment, directory: directory, timeout: timeout,
                            idleTimeout: idleTimeout, listener: Listener(onOutput))
        } onCancel: {
            run.stop(because: .cancelled)
        }
        return try result.get()
    }

    /// One program's run: started once, stopped at most once, for the first reason given, and
    /// answered once, when it ends.
    private final class Run: Sendable {
        private struct State {
            var process: Process?
            var stopped: ProgramFailure?
        }

        private let state = OSAllocatedUnfairLock<State>(uncheckedState: State())

        func start(_ executable: URL, _ arguments: [String], input: Data, environment: [String: String], directory: URL,
                   timeout: TimeInterval, idleTimeout: TimeInterval?, listener: Listener) async -> Result<ProgramOutput, ProgramFailure> {
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.environment = environment
            process.currentDirectoryURL = directory
            let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
            process.standardInput = stdin
            process.standardOutput = stdout
            process.standardError = stderr
            // A program that ends before it has read what it's given makes the write fail, never
            // stop the app with SIGPIPE.
            _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            let alreadyStopped: ProgramFailure? = state.withLockUnchecked { state in
                if state.stopped == nil { state.process = process }
                return state.stopped
            }
            if let alreadyStopped { return .failure(alreadyStopped) }
            // Done when it has ended (its status, said by the handler, the one place it's sure to be
            // set) and all it wrote is read, or `outputGrace` after it ended, should something it
            // started hold its output open. Written, read and waited for on the system's threads,
            // not the tasks' own: a program that writes before it has read all it's given never
            // waits on the app, and a long answer holds no thread Swift's tasks run on.
            let collected = Collected()
            let group = DispatchGroup(), exited = DispatchGroup()
            group.enter()
            exited.enter()
            process.terminationHandler = { [weak self] ended in
                // Why it was stopped, if it was before it ended: a deadline that passes once it has
                // ended, while what it wrote is still being read, doesn't take its answer away.
                collected.ended(status: ended.terminationStatus, stopped: self?.state.withLockUnchecked { $0.stopped })
                exited.leave()
                group.leave()
            }
            do {
                try process.run()
            } catch {
                return .failure(.notStarted(error.localizedDescription))
            }
            // Stopped while it was starting: it's running now, so it can be.
            if state.withLockUnchecked({ $0.stopped }) != nil { process.terminate() }
            let deadline = DispatchWorkItem { [weak self] in self?.stop(because: .timedOut) }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline)
            // The idle time's timer, set again by every chunk (a dispatch source may be set from any thread).
            let idle = idleTimeout.map { seconds in
                let timer = DispatchSource.makeTimerSource(queue: .global())
                timer.setEventHandler { [weak self] in self?.stop(because: .timedOut) }
                timer.schedule(deadline: .now() + seconds)
                timer.resume()
                return Unchecked((timer: timer, seconds: seconds))
            }
            let pipes = Unchecked((stdin, stdout, stderr))
            DispatchQueue.global().async(group: group) {
                try? pipes.value.0.fileHandleForWriting.write(contentsOf: input)
                try? pipes.value.0.fileHandleForWriting.close()
            }
            for (pipe, toErrors) in [(pipes.value.1, false), (pipes.value.2, true)] {
                let handle = Unchecked(pipe.fileHandleForReading)
                DispatchQueue.global().async(group: group) {
                    while case let chunk = handle.value.availableData, !chunk.isEmpty {
                        collected.add(chunk, toErrors: toErrors)
                        if let idle { idle.value.timer.schedule(deadline: .now() + idle.value.seconds) }
                        if !toErrors { listener.hear(chunk) }
                    }
                }
            }
            return await withCheckedContinuation { continuation in
                let pending = Unchecked(deadline)
                let finish: @Sendable () -> Void = {
                    guard let answer = collected.answer() else { return }
                    listener.close()
                    pending.value.cancel()
                    idle?.value.timer.cancel()
                    continuation.resume(returning: answer)
                }
                group.notify(queue: .global(), execute: finish)
                exited.notify(queue: .global()) { DispatchQueue.global().asyncAfter(deadline: .now() + Program.outputGrace, execute: finish) }
            }
        }

        /// Stops the program for `reason`, once (a later reason is ignored): SIGTERM, then its end
        /// is waited for as any end is.
        func stop(because reason: ProgramFailure) {
            let process: Process?? = state.withLockUnchecked { state in
                guard state.stopped == nil else { return .none }
                state.stopped = reason
                return .some(state.process)
            }
            guard case let .some(process) = process, let process, process.isRunning else { return }
            process.terminate()
        }
    }
}
