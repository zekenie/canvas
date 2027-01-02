import Foundation
import Observation

/// What the Settings window's AI pane does, apart from its view (so tests drive it headlessly). Connecting is one
/// step: a key pasted says whose it is, so it is saved, its service's small model picked and a tiny real call
/// made, and nothing else need be chosen. The model can be, and an address connected in a key's place. Each
/// change posts `languageModelSignInDidChange`.
@MainActor
@Observable
public final class ConnectionSettings {
    /// What the pane asks for.
    public enum Form: Equatable, Sendable {
        case key
        case address
    }

    public private(set) var form: Form
    /// What is connected; nil for nothing.
    public private(set) var connection: ModelConnection?
    public private(set) var status: KeySettings.Status = .idle {
        didSet {
            guard status != oldValue, let text = status.text else { return }
            announce(text)
        }
    }
    /// The models to choose among: what the connection lists, the one it asks always among them.
    public private(set) var models: [ModelInfo] = []

    /// The key being typed; cleared once saved. Never shown: the field is a secure one. One pasted that says whose
    /// it is is saved at once, as there is nothing to add to it.
    public var draft = "" {
        didSet {
            guard draft != oldValue else { return }
            clearOutcome()
            guard form == .key, draft.count - oldValue.count >= Self.pasted, ModelService(key: draft) != nil else { return }
            // The field is still telling of the change: it is emptied after.
            Task { [weak self] in self?.save() }
        }
    }
    /// The address being typed.
    public var address = "" {
        didSet { if address != oldValue { clearOutcome() } }
    }

    /// Says a status to whoever uses VoiceOver, as it changes: by default the app's announcement; a test sets it
    /// to hear what was said.
    @ObservationIgnored public var announce: @MainActor (String) -> Void = KeySettings.announceToVoiceOver

    @ObservationIgnored public let model: ConnectedModel
    private var connections: ModelConnectionStore { model.connections }
    @ObservationIgnored private var asking: Task<Void, Never>?

    /// Characters added at once that are a paste, not typing.
    static let pasted = 16
    /// The request Test sends: as small as a real call gets, with room for the thinking of a model that thinks.
    public static let testRequest = ModelRequest(system: "Reply with the word OK.", messages: [.user("OK?")], maxTokens: 1024, effort: "low")

    /// The settings of `model`'s connection. What it lists is asked for at once; nothing that costs anything is.
    public init(model: ConnectedModel) {
        self.model = model
        let connection = model.connections.read()
        self.connection = connection
        form = connection?.service == .address ? .address : .key
        address = connection?.address?.absoluteString ?? ""
        models = Self.offered([], for: connection)
        if connection != nil { ask(testing: false) }
    }

    isolated deinit { asking?.cancel() }

    /// Where the key the form asks for is kept.
    public var keys: any KeyFile { connections.keys(of: form == .address ? .address : connections.savedService ?? .claude) }
    /// Where the service whose key is saved makes them; Claude's before one is, as the one the app is tested on.
    public var console: URL { (connections.savedService ?? .claude).console }
    /// Whether a key is saved for what the form asks.
    public var hasKey: Bool { form == .address ? connections.addressKey.hasKey : connections.savedService != nil }
    /// Whether what the form shows is what is connected: an address being typed isn't yet.
    public var isConnected: Bool { connection.map { ($0.service == .address) == (form == .address) } ?? false }
    /// Whether the model is one the features' prompts haven't been tested on.
    public var isUntested: Bool { connection.map { $0.model != nil && !$0.isTested } ?? false }

    public var canSave: Bool {
        let hasDraft = !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        switch form {
        case .key: return hasDraft
        case .address:
            guard !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            return hasDraft || connection?.service != .address || ModelConnection.address(address) != connection?.address
        }
    }

    public var canTest: Bool { isConnected && status != .testing }
    /// Not while a test runs: a key removed then can't be had back.
    public var canRemove: Bool { isConnected && status != .testing }

    // MARK: Connecting

    /// Connects what's typed, and tests it.
    public func save() {
        guard canSave else { return }
        asking?.cancel()
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch form {
            case .key:
                guard try connections.connect(key: key) else { return status = .failed("Not a Claude, OpenAI or OpenRouter key") }
            case .address:
                guard let url = ModelConnection.address(address) else { return status = .failed("Not an address") }
                try connections.connect(address: url, key: key.isEmpty ? nil : key)
                address = url.absoluteString
            }
        } catch {
            return status = .failed("Couldn’t save", detail: error.localizedDescription)
        }
        draft = ""
        didChange()
        ask(testing: true)
    }

    /// Forgets what is connected, and its key; an address gives way to the key kept beside it, if there is one.
    public func remove() {
        guard canRemove else { return }
        asking?.cancel()
        do {
            try connections.disconnect()
        } catch {
            return status = .failed("Couldn’t remove", detail: error.localizedDescription)
        }
        status = .removed
        didChange()
        showConnected()
        if connection != nil { ask(testing: false) }
    }

    /// Asks for an address in the key's place. What is connected stays so until one is.
    public func useAddress() {
        // A test under way is of the key, which this form doesn't show.
        asking?.cancel()
        form = .address
        draft = ""
        status = .idle
    }

    /// Asks for a key in the address's place, or goes back to the one saved.
    public func useKey() {
        asking?.cancel()
        form = .key
        draft = ""
        status = .idle
        guard connections.savedService != nil else { return }
        if connection?.service == .address {
            do {
                try connections.useSavedKey()
            } catch {
                return status = .failed("Couldn’t save", detail: error.localizedDescription)
            }
            didChange()
        }
        ask(testing: false)
    }

    /// Asks `id` from now on, and tests it.
    public func choose(_ id: String) {
        guard id != connection?.model else { return }
        asking?.cancel()
        do {
            try connections.choose(id)
        } catch {
            return status = .failed("Couldn’t save", detail: error.localizedDescription)
        }
        didChange()
        ask(testing: true)
    }

    public func test() {
        guard canTest else { return }
        ask(testing: true)
    }

    // MARK: What came of it

    private func clearOutcome() {
        switch status {
        case .works, .failed: status = .idle
        case .idle, .saved, .removed, .testing: break
        }
    }

    private func showConnected() {
        form = connection?.service == .address ? .address : .key
        address = connection?.address?.absoluteString ?? ""
    }

    private func didChange() {
        let before = connection
        connection = connections.read()
        models = Self.offered(before?.service == connection?.service && before?.address == connection?.address ? models : [], for: connection)
        // An address whose models aren't known yet can't be asked: what waits to ask again hears once one is picked.
        guard connection == nil || connection?.model != nil else { return }
        NotificationCenter.default.post(name: .languageModelSignInDidChange, object: self)
    }

    /// Asks what models there are, picks the first for an address that has none chosen, and, `testing`, makes the tiny call.
    private func ask(testing: Bool) {
        asking?.cancel()
        status = testing ? .testing : status == .testing ? .idle : status
        let model = model, connection = connection
        asking = Task { [weak self] in
            var failure: LanguageModelError?
            var listed = ModelCatalog([])
            do throws(LanguageModelError) { listed = try await model.models() } catch { failure = error }
            guard !Task.isCancelled, let self else { return }
            models = Self.offered(listed.models, for: connection)
            if connection?.model == nil, let first = models.first {
                try? connections.choose(first.id)
                didChange()
            }
            guard testing else { return }
            // A key that can't list its service's models may still ask one; an address with no list has none to ask.
            if self.connection?.model != nil {
                do throws(LanguageModelError) {
                    _ = try await model.respond(to: Self.testRequest)
                    failure = nil
                } catch {
                    failure = error
                }
            }
            guard !Task.isCancelled else { return }
            status = failure.map { .failed($0.message) } ?? (self.connection?.model == nil ? .failed("No models there") : .works)
        }
    }

    /// The models to list: those that take an effort, as every feature says one, where the service tells; the
    /// one asked first where the list doesn't hold it.
    private static func offered(_ listed: [ModelInfo], for connection: ModelConnection?) -> [ModelInfo] {
        guard let connection else { return [] }
        var models = connection.service == .claude ? listed.filter { !$0.efforts.isEmpty && !$0.isDeprecated } : listed
        guard let asked = connection.model else { return models }
        // One listed with its date is the one asked without it: listed once, by the name it is asked by.
        if let listed = ModelCatalog(models)[asked], let place = models.firstIndex(of: listed) {
            models[place].id = asked
        } else {
            models.insert(ModelCatalog.shipped[asked] ?? ModelInfo(id: asked, name: asked), at: 0)
        }
        return models
    }
}
