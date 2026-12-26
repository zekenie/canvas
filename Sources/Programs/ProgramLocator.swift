import Darwin
import Foundation
import os

/// Finds one of the person's own programs (`claude`, `gh`) once and keeps where: first as their login shell finds it (their
/// terminal's `PATH`, which an app opened from the Finder doesn't have), its directory's links followed (a
/// version manager's per-shell directory is a shell's own), else where its installers put it. A program that's
/// gone since is looked for again; one not found isn't looked for again for `notFoundWait`, so calls
/// made meanwhile (a type's sync on every edit) don't each start a shell. One looks at a time: calls
/// that come while it looks wait for its answer.
public final class ProgramLocator: Sendable {
    /// What it's called in a terminal.
    public let name: String
    /// Where its installers put it, in the order of preference; `~` is the person's home.
    public let knownPaths: [String]
    /// What marks the shell's answer among what its start-up files print.
    public let marker: String

    /// `name` goes in a shell's command as it is: a word of the app's own, never of anyone's typing.
    public init(_ name: String, knownPaths: [String]) {
        precondition(!name.isEmpty && name.utf8.allSatisfy { ($0 >= 97 && $0 <= 122) || $0 == 45 }, "a program's name is letters and hyphens")
        self.name = name
        self.knownPaths = knownPaths
        marker = "__infinite_canvas_\(name)__="
        looking = DispatchQueue(label: "InfiniteCanvas.ProgramLocator.\(name)")
    }

    private struct Found {
        var url: URL?
        /// When nothing was found, if it wasn't.
        var missedAt: Date?
    }

    private let found = OSAllocatedUnfairLock<Found>(initialState: Found())
    private let looking: DispatchQueue

    /// How long a lookup that found nothing stands.
    public static let notFoundWait: TimeInterval = 30

    /// How long the login shell may take to say where it is.
    static let shellTimeout: TimeInterval = 10

    /// Where it is; nil when it isn't installed, or wasn't a moment ago (`lookingAgain` looks now). Waits, on this thread, for a login shell:
    /// `executable` is the way to ask from a task.
    public func find(lookingAgain: Bool = false) -> URL? {
        looking.sync {
            let known = found.withLock { $0 }
            if let url = known.url, FileManager.default.isExecutableFile(atPath: url.path) { return url }
            if !lookingAgain, let missed = known.missedAt, Date().timeIntervalSince(missed) < Self.notFoundWait { return nil }
            let url = fromLoginShell() ?? fromKnownPaths()
            found.withLock { $0 = Found(url: url, missedAt: url == nil ? Date() : nil) }
            return url
        }
    }

    /// As `find`, looked for on a thread of GCD's, never one Swift's tasks run on: a login shell may take seconds.
    public func executable(lookingAgain: Bool = false) async -> URL? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: self.find(lookingAgain: lookingAgain)) }
        }
    }

    func fromKnownPaths() -> URL? {
        knownPaths.lazy.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }.map(Self.steady)
    }

    /// `url` with its directory's links followed but not its own: a version manager's per-shell
    /// directory becomes the version's, which stays, and `node` is beside it, for a Claude Code
    /// that runs on Node (`Program.environment(for:)` puts both the program's directory and the one it
    /// resolves to on `PATH`).
    static func steady(_ url: URL) -> URL {
        url.deletingLastPathComponent().resolvingSymlinksInPath().appending(path: url.lastPathComponent, directoryHint: .notDirectory)
    }

    /// `command -v` of it in an interactive login shell, so its start-up files run as a terminal's
    /// do; waited for on this thread (it's asked off the main actor, from a model's call or a
    /// status). The person's shell, or the one given. It writes to a file, not a pipe: a program its start-up files leave running holds a
    /// pipe open past the shell's end, and the read with it. A shell still running after `timeout` is killed, since an interactive one
    /// ignores SIGTERM, and what it had written by then is read.
    public func fromLoginShell(_ given: String? = nil, timeout: TimeInterval? = nil) -> URL? {
        let shell = given ?? ProcessInfo.processInfo.environment["SHELL"].flatMap { $0.isEmpty ? nil : $0 } ?? "/bin/zsh"
        let file = FileManager.default.temporaryDirectory.appending(path: "infinite-canvas-\(name)-\(UUID().uuidString)", directoryHint: .notDirectory)
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { return nil }
        defer { try? FileManager.default.removeItem(at: file) }
        guard let output = try? FileHandle(forWritingTo: file) else { return nil }
        defer { try? output.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-ilc", "printf '\\n\(marker)%s\\n' \"$(command -v \(name))\""]
        process.environment = ProcessInfo.processInfo.environment.filter { Program.inheritedVariables.contains($0.key) }
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        // Waited for by its handler: `waitUntilExit` off the main thread can miss the end.
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        do { try process.run() } catch { return nil }
        if ended.wait(timeout: .now() + (timeout ?? Self.shellTimeout)) == .timedOut { kill(process.processIdentifier, SIGKILL) }
        return path(fromShellOutput: (try? Data(contentsOf: file)) ?? Data())
    }

    /// The path after `marker`, if it names a program that runs, its directory's links followed
    /// (`steady`).
    public func path(fromShellOutput data: Data) -> URL? {
        let line = String(decoding: data, as: UTF8.self).split(separator: "\n").last { $0.hasPrefix(marker) }
        guard let path = line.map({ String($0.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces) }),
              path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: path) else { return nil }
        return Self.steady(URL(fileURLWithPath: path))
    }
}
