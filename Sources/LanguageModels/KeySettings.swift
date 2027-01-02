import AppKit
import Foundation
import Observation

extension Notification.Name {
    /// Posted on the main thread when what answers changes in Settings: a service or an address connected or
    /// forgotten, or its model chosen (`ConnectionSettings`), the way prompts go chosen (`SignInSettings`), or
    /// Claude Code signed in (`ClaudeCodeSettings`). What failed for want of it may go now, so a plugin that said
    /// so can try again by itself.
    public static let languageModelSignInDidChange = Notification.Name("LanguageModels.signInDidChange")
}

/// A service whose API key a Settings pane keeps (`KeySettingsView`): what the pane calls it, how
/// its keys start, where they're made, and what's posted when its key changes.
public struct KeyService: Equatable, Sendable {
    /// Its name: the field is "<name> API key".
    public var name: String
    /// The field's prompt while no key is saved: how the service's keys start.
    public var placeholder: String
    /// Where keys are made ("Get a key").
    public var console: URL
    /// Posted on the main thread when the key is saved, replaced or removed.
    public var keyDidChange: Notification.Name

    public init(name: String, placeholder: String, console: URL, keyDidChange: Notification.Name) {
        self.name = name
        self.placeholder = placeholder
        self.console = console
        self.keyDidChange = keyDidChange
    }
}

/// What a Settings pane's key does, apart from its view (so tests drive it headlessly): save the key
/// typed, remove the saved one, and test it with a tiny real call. Saving and removing post the
/// service's `keyDidChange`. Its status speaks only of a test and of what failed: the field's prompt
/// says whether a key is saved. One for every service a key alone connects: DecisionModels' TypeSafe and
/// EmbeddingModels' OpenAI, each made with its own test. The language model's has more to say (`ConnectionSettings`).
@MainActor
@Observable
public final class KeySettings {
    public enum Status: Equatable, Sendable {
        case idle
        /// Saved, or removed: said by the field (its prompt) and Remove (enabled or not), not by the
        /// status, which has nothing to say (`statusText` is nil).
        case saved
        case removed
        case testing
        /// The test call was answered.
        case works
        /// Saving, removing or the test call failed: what went wrong, in a fragment, and the
        /// system's own words for it, if any, for the status's tooltip.
        case failed(String, detail: String? = nil)
    }

    /// What's typed in the field; cleared once saved. Never shown: the field is a secure one.
    /// Typing another clears what a test or a failure said: that was about the key before.
    public var draft = "" {
        didSet {
            guard draft != oldValue else { return }
            switch status {
            case .works, .failed: status = .idle
            case .idle, .saved, .removed, .testing: break
            }
        }
    }
    /// Whether a key is saved.
    public private(set) var hasKey: Bool
    public private(set) var status: Status = .idle {
        didSet {
            guard status != oldValue, let text = statusText else { return }
            announce(text)
        }
    }

    /// Says a status to whoever uses VoiceOver, as it changes (`statusText`): by default the app's
    /// announcement; a test sets it to hear what was said.
    @ObservationIgnored public var announce: @MainActor (String) -> Void = KeySettings.announceToVoiceOver

    /// An announcement VoiceOver speaks at once.
    public static func announceToVoiceOver(_ text: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Whose key it is.
    public let service: KeyService
    /// Where the key is kept.
    public let keys: any KeyFile
    /// Test's call: nil when it was answered, else what went wrong, in a fragment.
    @ObservationIgnored private let check: @MainActor @Sendable () async -> String?
    @ObservationIgnored private var testing: Task<Void, Never>?

    /// The key of `service` in `keys`, tested by `test`: a tiny real call with the saved key, nil when
    /// it's answered, else its failure's message.
    public init(service: KeyService, keys: any KeyFile, test: @escaping @MainActor @Sendable () async -> String?) {
        self.service = service
        self.keys = keys
        check = test
        hasKey = keys.hasKey
    }

    public var canSave: Bool { !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    public var canTest: Bool { (hasKey || canSave) && status != .testing }
    /// Not while a test runs: a key removed then can't be had back (a service shows one only when
    /// it's made).
    public var canRemove: Bool { hasKey && status != .testing }

    /// Saves what's typed (trimmed) in place of the saved key, and clears the field.
    public func save() {
        guard canSave else { return }
        cancelTest()
        do {
            try keys.write(draft)
            draft = ""
            status = .saved
        } catch {
            status = .failed("Couldn’t save", detail: error.localizedDescription)
        }
        hasKey = keys.hasKey
        if status == .saved { NotificationCenter.default.post(name: service.keyDidChange, object: self) }
    }

    /// Removes the saved key; nothing while a test runs (`canRemove`).
    public func remove() {
        guard canRemove else { return }
        do {
            try keys.remove()
            status = .removed
        } catch {
            status = .failed("Couldn’t remove", detail: error.localizedDescription)
        }
        hasKey = keys.hasKey
        if status == .removed { NotificationCenter.default.post(name: service.keyDidChange, object: self) }
    }

    /// Saves what's typed, if anything, then asks the service something tiny with the saved key. A
    /// save that fails stops it there: the failure stays, and the key saved before isn't tested in
    /// its place. Whether a key is saved is read again with the outcome: a test that finds none
    /// (its file removed while Settings was open) leaves the field and Remove saying so too.
    public func test() {
        if canSave {
            save()
            guard status == .saved else { return }
        }
        guard hasKey, status != .testing else { return }
        status = .testing
        let check = check
        testing = Task {
            let failure = await check()
            guard !Task.isCancelled else { return }
            status = failure.map { .failed($0) } ?? .works
            hasKey = keys.hasKey
            testing = nil
        }
    }

    private func cancelTest() {
        testing?.cancel()
        testing = nil
        if status == .testing { status = .idle }
    }

    /// The status, as the line beside Test says it; nil when there's nothing to say (idle, and
    /// after a save or a removal, which the field says).
    public var statusText: String? { status.text }

    /// The status's tooltip: the system's words for a failure to save or remove, else its text
    /// (which one line may cut short).
    public var statusHelp: String? { status.help }
}

extension KeySettings.Status {
    /// As the line beside Test says it; nil for nothing to say.
    public var text: String? {
        switch self {
        case .idle, .saved, .removed: nil
        case .testing: "Testing…"
        case .works: "Works"
        case let .failed(message, _): message
        }
    }

    /// Its tooltip: the system's words for a failure, if it has any, else its text.
    public var help: String? {
        guard case let .failed(message, detail) = self else { return text }
        return detail ?? message
    }
}
