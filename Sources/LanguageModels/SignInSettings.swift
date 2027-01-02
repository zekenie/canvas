import AppKit
import Foundation
import Observation

/// What the Settings window's Claude Code does, apart from its view (so tests drive it headlessly):
/// say whether Claude Code is installed and the app signed in to it, and as whom; sign in (Anthropic's
/// page, in the browser), cancel that, and sign out. Coming to
/// signed in posts `languageModelSignInDidChange`, and so does signing out. A sign-in outlives the
/// settings that started it (the person may close Settings while the browser waits): it's the
/// app's one (`ClaudeCodeSignIns`), and settings made meanwhile wait for it.
@MainActor
@Observable
public final class ClaudeCodeSettings {
    /// What Claude Code is, as far as the pane knows.
    public enum State: Equatable, Sendable {
        /// Asked, not yet answered.
        case checking
        case notInstalled
        case signedOut
        /// Waiting for the person to approve in their browser.
        case signingIn
        case signedIn(ClaudeCodeAccount)
    }

    public private(set) var state: State = .checking {
        didSet {
            // A sign-in started here is said by `ClaudeCodeSignIns`, and the first answer only says
            // what already was.
            guard case .signedIn = state, state != oldValue, oldValue != .signingIn, hasAnswered else { return }
            NotificationCenter.default.post(name: .languageModelSignInDidChange, object: self)
        }
    }
    /// Says where a sign-in or a sign-out comes to to whoever uses VoiceOver: by default the app's announcement; a test sets it to hear what was
    /// said.
    @ObservationIgnored public var announce: @MainActor (String) -> Void = KeySettings.announceToVoiceOver

    @ObservationIgnored public let claudeCode: ClaudeCode
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var waitingForSignIn: Task<Void, Never>?
    @ObservationIgnored private var signingOut: Task<Void, Never>?
    /// Whether Claude Code has answered since the settings were made.
    @ObservationIgnored private var hasAnswered = false

    /// Waits for a sign-in under way; else asks at once whether the app is signed in, when `asksNow` (Claude Code's way is
    /// shown), or stays `checking` until `refresh()`, so a person signed in with a key never has
    /// their `claude` run.
    public init(claudeCode: ClaudeCode, asksNow: Bool = true) {
        self.claudeCode = claudeCode
        if let underWay = ClaudeCodeSignIns.underWay(for: claudeCode) {
            state = .signingIn
            wait(for: underWay)
        } else if asksNow {
            refresh()
        }
    }

    isolated deinit {
        checking?.cancel()
        waitingForSignIn?.cancel()
        signingOut?.cancel()
    }

    public var canSignIn: Bool { state == .signedOut }
    public var canSignOut: Bool {
        if case .signedIn = state { true } else { false }
    }

    /// Asks Claude Code again whether the app is signed in, unless it's signing in or out. What the
    /// pane said stays until the answer comes, but for the first ask, which says `checking`.
    public func refresh() {
        guard state != .signingIn, signingOut == nil else { return }
        checking?.cancel()
        let claudeCode = claudeCode
        checking = Task {
            let answer = await claudeCode.status()
            guard !Task.isCancelled, state != .signingIn else { return }
            state = State(answer)
            hasAnswered = true
            checking = nil
        }
    }

    /// Signs in through Claude Code: Anthropic's page opens in the browser, and the pane waits for
    /// the person to approve there. Signed in, it says whom (`ClaudeCodeSignIns` posts
    /// `languageModelSignInDidChange`); else it's signed out again.
    public func signIn() {
        guard canSignIn else { return }
        checking?.cancel()
        state = .signingIn
        wait(for: ClaudeCodeSignIns.start(claudeCode))
    }

    /// Stops the sign-in under way; the pane is signed out again.
    public func cancelSignIn() {
        guard state == .signingIn else { return }
        ClaudeCodeSignIns.cancel(for: claudeCode)
    }

    private func wait(for signIn: Task<ClaudeCodeStatus, Never>) {
        waitingForSignIn = Task {
            let answer = await signIn.value
            guard !Task.isCancelled else { return }
            state = State(answer)
            hasAnswered = true
            waitingForSignIn = nil
            announce(accountText)
        }
    }

    /// Signs the app out of Claude Code (its sign-in revoked), checking meanwhile; what asks then
    /// says Not signed in.
    public func signOut() {
        guard canSignOut else { return }
        checking?.cancel()
        state = .checking
        let claudeCode = claudeCode
        signingOut = Task {
            let answer = await claudeCode.signOut()
            guard !Task.isCancelled else { return }
            state = State(answer)
            signingOut = nil
            announce(accountText)
            NotificationCenter.default.post(name: .languageModelSignInDidChange, object: self)
        }
    }

    /// The account line: who the app is signed in as ("ann@example.com · Max"), or where it is.
    public var accountText: String {
        switch state {
        case .checking: "Checking…"
        case .notInstalled: "Not installed"
        case .signedOut: "Not signed in"
        case .signingIn: "Signing in…"
        case let .signedIn(account): [account.email, account.plan].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? "Signed in"
        }
    }
}

/// The app's sign-in through Claude Code, while one is under way: kept apart from the settings that
/// started it, so closing Settings doesn't stop `claude auth login` while the browser waits. It posts
/// `languageModelSignInDidChange` itself once signed in, whether or not any settings are left to.
@MainActor
enum ClaudeCodeSignIns {
    /// The sign-in under way, and the folder it signs in.
    private static var current: (id: UUID, folder: URL, task: Task<ClaudeCodeStatus, Never>)?

    /// The sign-in under way in `claudeCode`'s folder, if there is one.
    static func underWay(for claudeCode: ClaudeCode) -> Task<ClaudeCodeStatus, Never>? {
        guard let current, current.folder == claudeCode.configDirectory else { return nil }
        return current.task
    }

    /// The sign-in under way in `claudeCode`'s folder, else a new one.
    static func start(_ claudeCode: ClaudeCode) -> Task<ClaudeCodeStatus, Never> {
        if let underWay = underWay(for: claudeCode) { return underWay }
        let id = UUID()
        let signIn = Task {
            let answer = await claudeCode.signIn()
            if current?.id == id { current = nil }
            if case .signedIn = answer { NotificationCenter.default.post(name: .languageModelSignInDidChange, object: nil) }
            return answer
        }
        current = (id, claudeCode.configDirectory, signIn)
        return signIn
    }

    /// Stops the sign-in under way in `claudeCode`'s folder, if there is one: it comes to signed out.
    static func cancel(for claudeCode: ClaudeCode) {
        underWay(for: claudeCode)?.cancel()
    }
}

extension ClaudeCodeSettings.State {
    init(_ status: ClaudeCodeStatus) {
        switch status {
        case .notInstalled: self = .notInstalled
        case .signedOut: self = .signedOut
        case let .signedIn(account): self = .signedIn(account)
        }
    }
}

/// Which way a prompt goes, as Settings chooses it, apart from its view: the person's Claude plan, or their
/// Claude key. Choosing a way keeps it (`AnthropicAccount.setMethod`) and posts `languageModelSignInDidChange`;
/// Claude Code is asked whether the app is signed in only while its way is the one chosen.
@MainActor
@Observable
public final class SignInSettings {
    /// The way chosen (`AnthropicAccount.method()`).
    public private(set) var method: SignInMethod
    /// Whether Claude Code is on this Mac: without it there is one way, and nothing to choose. Looked for, never run.
    public private(set) var hasClaudeCode = false
    /// Why the way chosen couldn't be kept, with the system's words; nil when nothing failed.
    public private(set) var failure: String?

    public let account: AnthropicAccount
    public let claudeCode: ClaudeCodeSettings

    /// Says a failure to keep the way chosen to whoever uses VoiceOver: by default the app's
    /// announcement; a test sets it to hear what was said.
    @ObservationIgnored public var announce: @MainActor (String) -> Void = KeySettings.announceToVoiceOver

    public init(account: AnthropicAccount) {
        let method = account.method()
        self.account = account
        self.method = method
        claudeCode = ClaudeCodeSettings(claudeCode: account.claudeCode, asksNow: method == .claudeCode)
        look()
    }

    /// Whether there is a Claude key for the other way.
    public var hasKey: Bool { account.keys.hasKey }

    private func look() {
        let claudeCode = account.claudeCode
        Task { [weak self] in
            let found = await claudeCode.executable(lookingAgain: true) != nil
            self?.hasClaudeCode = found
        }
    }

    /// Chooses `method`: kept, and said to whoever waits for a sign-in. Claude Code's way asks
    /// Claude Code where the app stands.
    public func choose(_ method: SignInMethod) {
        guard method != self.method || failure != nil else { return }
        do {
            try account.setMethod(method)
            self.method = account.method()
            failure = nil
            NotificationCenter.default.post(name: .languageModelSignInDidChange, object: self)
        } catch {
            failure = error.localizedDescription
            announce("Couldn’t save")
        }
        if self.method == .claudeCode { claudeCode.refresh() }
    }

    /// Looks again: the app has come forward (Claude Code may have been installed meanwhile), or a key was
    /// connected or forgotten, which may change the way.
    public func refresh() {
        method = account.method()
        look()
        if method == .claudeCode { claudeCode.refresh() }
    }
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
