import Foundation

/// The small model: whichever the connection kept in Settings says, read at every call, so one connected works at
/// once and one removed stops working at once.
public struct ConnectedModel: LanguageModel {
    public let connections: ModelConnectionStore
    /// Nil for `URLSession.shared`; tests stub the network.
    let session: URLSession?

    public init(connections: ModelConnectionStore = .standard, session: URLSession? = nil) {
        self.connections = connections
        self.session = session
    }

    public func respond(to request: ModelRequest) async throws(LanguageModelError) -> ModelResponse {
        try await asked().respond(to: request)
    }

    public func catalog() async -> ModelCatalog {
        do throws(LanguageModelError) { return try await models() } catch { return ModelCatalog([]) }
    }

    /// The models the connection can ask.
    public func models() async throws(LanguageModelError) -> ModelCatalog {
        let asked = try asked(needsModel: false)
        if let compatible = asked as? CompatibleModel { return try await compatible.models() }
        return await asked.catalog()
    }

    /// Who answers now. An address asks nothing until a model of its is chosen, but may be asked which it has.
    private func asked(needsModel: Bool = true) throws(LanguageModelError) -> any LanguageModel {
        guard let connection = connections.read() else { throw .noKey }
        guard let model = connection.model ?? (needsModel ? nil : "") else { throw .modelUnavailable("No model chosen") }
        guard let address = connection.address ?? connection.service.endpoint else {
            return AnthropicModel(model: model, keys: connections.claudeKey, session: session)
        }
        return CompatibleModel(address: address, model: model, service: connection.service, keys: connections.keys(of: connection.service),
                               session: session)
    }
}

/// The app's model. What a feature asks goes to the small model, of whatever service is connected
/// (`ConnectedModel`); a model named, which a prompt's is, is Claude's, asked the way chosen for them
/// (`SignedInModel`: the person's Claude plan, or the key).
public struct AppModel: LanguageModel {
    public let small: ConnectedModel
    public let named: SignedInModel

    public init(small: ConnectedModel = ConnectedModel(), named: SignedInModel = SignedInModel()) {
        self.small = small
        self.named = named
    }

    private func asked(for request: ModelRequest) -> any LanguageModel {
        switch request.model {
        case .small: small
        case .named: named
        }
    }

    public func respond(to request: ModelRequest) async throws(LanguageModelError) -> ModelResponse {
        try await asked(for: request).respond(to: request)
    }

    public func stream(_ request: ModelRequest, events: @escaping @Sendable (ModelEvent) async -> Void)
        async throws(LanguageModelError) -> ModelResponse {
        try await asked(for: request).stream(request, events: events)
    }

    public func signInMethod() async -> SignInMethod? { await named.signInMethod() }
    public func catalog() async -> ModelCatalog { await named.catalog() }
}
