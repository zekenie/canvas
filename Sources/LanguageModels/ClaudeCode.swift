import Foundation
import os
import Programs

/// Claude Code, the person's own `claude` program, as the app runs it: found once, then run with an
/// environment of the app's making and the app's own configuration folder (`configDirectory`), so
/// none of the person's own Claude Code setup is read or written: their settings, hooks, CLAUDE.md,
/// memory, plugins, history and sign-in stay as they are. The app never sees a token: `claude`
/// signs in through Anthropic's own page and keeps the app's sign-in in a Keychain entry it keys to
/// that folder, and the app only asks it whether it's signed in (`status()`), to sign in
/// (`signIn()`) or out (`signOut()`), and to answer (`ClaudeCodeModel`).
///
/// Every run has Claude Code's background updates off (`DISABLE_AUTOUPDATER`), so no run of the
/// app's updates the program, and every run writes only in the app's folder, so any run may be
/// stopped partway.
public struct ClaudeCode: Sendable {
    /// Where the program is, looked for again even if it wasn't found a moment ago when the
    /// argument says so; nil when it isn't installed.
    let locate: @Sendable (_ lookAgain: Bool) -> URL?
    /// The app's Claude Code configuration (`CLAUDE_CONFIG_DIR` for every run): its sign-in, its
    /// settings, what Claude Code caches. Never the person's own (`~/.claude`).
    public let configDirectory: URL
    /// Where each run that may read files gets a folder of its own (`ClaudeCodeStream`), made for it
    /// and removed after.
    public let runsDirectory: URL

    /// The program at `executable`, configured in `configDirectory` (tests give a script and
    /// temporary directories).
    public init(executable: URL, configDirectory: URL, runsDirectory: URL = ClaudeCode.standardRunsDirectory) {
        locate = { _ in FileManager.default.isExecutableFile(atPath: executable.path) ? executable : nil }
        self.configDirectory = configDirectory
        self.runsDirectory = runsDirectory
    }

    /// The person's program, found as their login shell finds it, else where Claude Code's
    /// installers put it, and kept once found (`ProgramLocator`); configured in the app's folder.
    public static let standard = ClaudeCode(locator: locator, configDirectory: standardConfigDirectory)

    /// `claude`, and where Claude Code's installers put it.
    static let locator = ProgramLocator("claude", knownPaths: ["~/.local/bin/claude", "~/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"])

    /// The app's: `~/Library/Application Support/InfiniteCanvas/claude-code`, beside the key.
    public static var standardConfigDirectory: URL {
        AnthropicKeyStore.standard.url.deletingLastPathComponent().appending(path: "claude-code", directoryHint: .isDirectory)
    }

    /// Under the empty directory every run runs in, so outside the person's home.
    public static var standardRunsDirectory: URL {
        FileManager.default.temporaryDirectory.appending(path: "InfiniteCanvas-ClaudeCode/runs", directoryHint: .isDirectory)
    }

    init(locator: ProgramLocator, configDirectory: URL) {
        locate = { locator.find(lookingAgain: $0) }
        self.configDirectory = configDirectory
        runsDirectory = Self.standardRunsDirectory
    }

    /// The program; nil when it isn't installed, or wasn't a moment ago (a model's call on every
    /// edit doesn't look for it each time), or, with `lookingAgain`, looked for now. Looked for on a
    /// thread of GCD's, never one Swift's tasks run on: a login shell may take seconds.
    public func executable(lookingAgain: Bool = false) async -> URL? {
        let locate = locate
        return await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: locate(lookingAgain)) }
        }
    }

    /// Whether `claude` said a moment ago that the app isn't signed in in this folder: a model's
    /// call fails at once then, rather than start a run that would say it again, until a status
    /// check or a sign-in says otherwise, or `ClaudeCodeSignedOut.wait` passes.
    var isKnownSignedOut: Bool { ClaudeCodeSignedOut.isKnown(configDirectory) }

    /// Keeps whether `claude` said the app is signed out in this folder.
    func remember(signedOut: Bool) { ClaudeCodeSignedOut.set(configDirectory, signedOut) }

    // MARK: Signing in

    /// How long `status()` waits for `claude auth status`.
    static let statusTimeout: TimeInterval = 15
    /// How long `signIn()` waits for the person to approve in their browser.
    static let signInTimeout: TimeInterval = 600
    /// How long `signOut()` waits for `claude auth logout`.
    static let signOutTimeout: TimeInterval = 30

    /// Whether Claude Code is installed and the app signed in to it, and as whom: `claude auth
    /// status`, which answers in JSON. It looks for the program again, so an install made a moment
    /// ago is found.
    public func status() async -> ClaudeCodeStatus {
        guard let executable = await executable(lookingAgain: true) else { return .notInstalled }
        guard let output = try? await run(executable, ["auth", "status"], timeout: Self.statusTimeout) else { return .signedOut }
        let status = Self.status(fromJSON: output.stdout)
        if case .signedIn = status { remember(signedOut: false) } else { remember(signedOut: true) }
        return status
    }

    /// What `claude auth status` says: signed in, with the account's email and plan where it gives
    /// them, or signed out (anything else, an answer that can't be read included).
    public static func status(fromJSON data: Data) -> ClaudeCodeStatus {
        struct Status: Decodable {
            let loggedIn: Bool?
            let email: String?
            let subscriptionType: String?
        }
        guard let status = try? JSONDecoder().decode(Status.self, from: data), status.loggedIn == true else { return .signedOut }
        return .signedIn(ClaudeCodeAccount(email: status.email.flatMap { $0.isEmpty ? nil : $0 },
                                           plan: status.subscriptionType.flatMap(ClaudeCodeAccount.planName)))
    }

    /// Signs the app in with the person's Claude account: `claude auth login --claudeai`, which
    /// opens Anthropic's page in their browser and ends once they've approved there; it needs no
    /// terminal. What it comes to is `status()` after, or `.signedOut` when the task asking was
    /// cancelled (Cancel), which stops it.
    public func signIn() async -> ClaudeCodeStatus {
        guard let executable = await executable(lookingAgain: true) else { return .notInstalled }
        do throws(ProgramFailure) {
            _ = try await run(executable, ["auth", "login", "--claudeai"], timeout: Self.signInTimeout)
        } catch {
            if error == .cancelled { return .signedOut }
        }
        return await status()
    }

    /// Signs the app out (`claude auth logout`, which also revokes the sign-in), then says where
    /// that leaves it.
    public func signOut() async -> ClaudeCodeStatus {
        guard let executable = await executable(lookingAgain: true) else { return .notInstalled }
        _ = try? await run(executable, ["auth", "logout"], timeout: Self.signOutTimeout)
        return await status()
    }

    // MARK: Running it

    /// Runs `executable` with `arguments` in `directory` (an empty one when nil), with the app's
    /// folder and its environment (`environment(for:extra:)`), `input` on its standard input;
    /// stopped when the task asking is cancelled or `timeout` passes, or it writes nothing for
    /// `idleTimeout`; `onOutput` hears what it writes as it comes (`Program.run`).
    func run(_ executable: URL, _ arguments: [String], input: Data = Data(), extra: [String: String] = [:], directory: URL? = nil,
             timeout: TimeInterval, idleTimeout: TimeInterval? = nil,
             onOutput: (@Sendable (Data) -> Void)? = nil) async throws(ProgramFailure) -> ProgramOutput {
        try? FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        return try await Program.run(executable, arguments, input: input, environment: environment(for: executable, extra: extra),
                                        directory: directory ?? Self.workingDirectory(), timeout: timeout, idleTimeout: idleTimeout,
                                        onOutput: onOutput)
    }

    /// The variables `claude` gets from the app's own environment: who and where the person is,
    /// their language, and any proxy. Nothing else: not an `ANTHROPIC_API_KEY` or another
    /// credential, which `claude -p` would use in place of the sign-in, nor the variables of a
    /// Claude Code session the app was started from, which would make this run that session's.
    public static let inheritedVariables = Program.inheritedVariables.union(["NODE_EXTRA_CA_CERTS"])

    /// What every run of `claude` is given whatever the app's environment says: the app's folder as
    /// Claude Code's configuration, and its background updates off.
    public var fixedVariables: [String: String] {
        ["CLAUDE_CONFIG_DIR": configDirectory.path, "DISABLE_AUTOUPDATER": "1"]
    }

    /// `claude`'s environment: `inheritedVariables` of `inherited`, `PATH` (the directory it was
    /// found in, the one it resolves to, then `Program.standardPath`), `extra`, and `fixedVariables` over
    /// all of them.
    public func environment(for executable: URL, inherited: [String: String] = ProcessInfo.processInfo.environment,
                            extra: [String: String] = [:]) -> [String: String] {
        var environment = Program.environment(for: executable, inherited: inherited, more: Self.inheritedVariables, extra: extra)
        environment.merge(fixedVariables) { $1 }
        return environment
    }

    /// An empty directory `claude` runs in, outside the person's home, so no project's
    /// instructions or settings are read there or in the directories above it.
    static func workingDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: "InfiniteCanvas-ClaudeCode", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

/// The app's folders whose `claude` said the app isn't signed in there, and when (`ClaudeCode.isKnownSignedOut`).
enum ClaudeCodeSignedOut {
    private static let known = OSAllocatedUnfairLock<[URL: Date]>(initialState: [:])

    /// How long a run's word that the app is signed out stands without a status check.
    static let wait: TimeInterval = 300

    static func isKnown(_ folder: URL) -> Bool {
        known.withLock { known in known[folder].map { Date().timeIntervalSince($0) < wait } ?? false }
    }

    static func set(_ folder: URL, _ signedOut: Bool) {
        known.withLock { $0[folder] = signedOut ? Date() : nil }
    }
}

/// Whether Claude Code can answer for the app.
public enum ClaudeCodeStatus: Equatable, Sendable {
    /// No `claude` was found.
    case notInstalled
    case signedOut
    case signedIn(ClaudeCodeAccount)
}

/// Who the app is signed in to Claude Code as, as far as it says.
public struct ClaudeCodeAccount: Equatable, Sendable {
    public var email: String?
    /// The plan, as Anthropic names it ("Max"); nil when it isn't said.
    public var plan: String?

    public init(email: String? = nil, plan: String? = nil) {
        self.email = email
        self.plan = plan
    }

    /// A plan's name from `subscriptionType` ("max" is "Max"); nil for none.
    static func planName(_ type: String) -> String? {
        let type = type.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !type.isEmpty else { return nil }
        return type.prefix(1).uppercased() + type.dropFirst()
    }
}

/// How many model calls of a sort go at once, at most, the rest waiting their turn, which is
/// cancellable. `shared` is Claude Code's `respond`: a type's sync over many notes asks many
/// questions together, and each is a program of its own on the person's machine. `runs` is for the
/// long ones a person starts and watches (`stream`, which takes no turn itself), counted apart, so
/// the app's own questions never hold them up unseen.
public actor ModelTurns {
    public static let shared = ModelTurns(limit: 4)
    public static let runs = ModelTurns(limit: 4)

    public let limit: Int
    private var running = 0
    private var waiting: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    public init(limit: Int) { self.limit = limit }

    /// Waits for a turn: true once it has one, false if the task asking was cancelled first.
    public func take() async -> Bool {
        if Task.isCancelled { return false }
        if running < limit {
            running += 1
            return true
        }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume(returning: false) } else { waiting.append((id, continuation)) }
            }
        } onCancel: {
            Task { await self.giveUp(id) }
        }
    }

    /// Ends a turn taken, handing it to the next waiting.
    public func done() {
        if waiting.isEmpty {
            running -= 1
        } else {
            waiting.removeFirst().continuation.resume(returning: true)
        }
    }

    private func giveUp(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(returning: false)
    }
}
