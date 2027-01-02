import Foundation

// What the app's small model is asked of: one service and its key, or an address (a model running on
// the Mac, or any service that speaks OpenAI's Chat Completions). It is what Settings keeps and
// `ConnectedModel` reads at every call; no feature sees it (`ModelChoice.small`).

/// Whose models a connection asks.
public enum ModelService: String, Codable, CaseIterable, Sendable {
    case claude
    case openAI = "openai"
    case openRouter = "openrouter"
    /// Whatever answers at the connection's address.
    case address

    /// Whose key `key` is, by how it starts; nil where that doesn't say.
    public init?(key: String) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        // OpenAI's start as the others do, and with less.
        switch key {
        case _ where key.hasPrefix("sk-ant-"): self = .claude
        case _ where key.hasPrefix("sk-or-"): self = .openRouter
        case _ where key.hasPrefix("sk-"): self = .openAI
        default: return nil
        }
    }

    /// Its name; nil for an address, which says itself.
    public var name: String? {
        switch self {
        case .claude: "Claude"
        case .openAI: "OpenAI"
        case .openRouter: "OpenRouter"
        case .address: nil
        }
    }

    /// The model the connection asks where the person chose none; nil for an address, which has the ones it has.
    public var smallModel: String? {
        switch self {
        case .claude: AnthropicModel.small
        case .openAI: "gpt-6-luna"
        case .openRouter: "anthropic/claude-haiku-5.5"
        case .address: nil
        }
    }

    /// Where its keys are made; an address's are its own business.
    public var console: URL {
        switch self {
        case .claude, .address: URL(string: "https://console.anthropic.com/settings/keys")!
        case .openAI: URL(string: "https://platform.openai.com/api-keys")!
        case .openRouter: URL(string: "https://openrouter.ai/settings/keys")!
        }
    }

    /// Where its models are asked, but for Claude's (`AnthropicModel`) and an address's.
    var endpoint: URL? {
        switch self {
        case .claude, .address: nil
        case .openAI: URL(string: "https://api.openai.com/v1")
        case .openRouter: URL(string: "https://openrouter.ai/api/v1")
        }
    }
}

/// A service the person connected, and the model of it they chose.
public struct ModelConnection: Codable, Equatable, Sendable {
    public var service: ModelService
    /// Where an address's models answer, up to what every path of theirs begins with (`http://localhost:11434/v1`);
    /// nil for every other service.
    public var address: URL?
    /// The model chosen; nil for the service's own small one.
    public var chosen: String?

    public init(_ service: ModelService, address: URL? = nil, chosen: String? = nil) {
        self.service = service
        self.address = address
        self.chosen = chosen
    }

    /// The model it asks; nil where there is none to ask yet.
    public var model: String? { chosen ?? service.smallModel }

    /// What a person knows it by: "Claude", or an address's host ("localhost:11434").
    public var name: String {
        service.name ?? address.flatMap { url in url.host().map { host in url.port.map { "\(host):\($0)" } ?? host } } ?? "Model"
    }

    /// The models the features' prompts have been run against and met their bar (scripts/query-prompts): any other may
    /// answer worse, and Settings says so. One that meets it is added here.
    static let tested: [ModelService: Set<String>] = [.claude: [AnthropicModel.small]]
    public var isTested: Bool { model.map { Self.tested[service]?.contains($0) == true } ?? false }

    /// The address typed as `text`, as one is kept: nil for what is none. With no scheme it is the Mac's
    /// own or the network's (`http`), else the internet's (`https`), and with no path it is `/v1`, as every server
    /// that answers as OpenAI does has it.
    public static func address(_ text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if !text.contains("://") {
            let host = URL(string: "http://" + text)?.host() ?? ""
            text = (isLocal(host) ? "http://" : "https://") + text
        }
        while text.hasSuffix("/") { text.removeLast() }
        guard var url = URL(string: text), url.scheme == "http" || url.scheme == "https", let host = url.host(), !host.isEmpty else { return nil }
        // A key never goes over the internet in the clear.
        guard url.scheme == "https" || isLocal(host) else { return nil }
        if url.path().isEmpty { url.append(path: "v1") }
        return url
    }

    /// Whether `host` is this Mac or one on its network: by a name only a network gives, or an address only it has.
    static func isLocal(_ host: String) -> Bool {
        if host == "localhost" || host == "::1" || host.hasSuffix(".localhost") || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard parts.count == 4, let first = parts[0], let second = parts[1], parts[2] != nil, parts[3] != nil else { return false }
        return first == 127 || first == 10 || first == 192 && second == 168 || first == 172 && (16...31).contains(second)
    }
}

/// A key that isn't Claude's: in a file of its own beside Claude's (`AnthropicKeyStore`).
public struct ServiceKeyStore: KeyFile, Equatable {
    public let url: URL
    public init(url: URL) { self.url = url }
}

/// Where the connection is kept: what it is in a file, and keys in others that only their owner can read. There
/// is one service's key at a time: one pasted over another takes its place, whosever it is, and says whose it is
/// itself (`ModelService(key:)`), so a key saved with nothing beside it is a connection (Claude's, from before
/// there was anything else to connect). An address has a key of its own, if it needs one, and connecting one
/// leaves the service's where it is, to go back to.
public struct ModelConnectionStore: Sendable, Equatable {
    /// The file that says what is connected.
    public let url: URL
    public let claudeKey: AnthropicKeyStore
    public let serviceKey: ServiceKeyStore
    public let addressKey: ServiceKeyStore

    /// The files beside `claudeKey`'s.
    public init(claudeKey: AnthropicKeyStore) {
        let directory = claudeKey.url.deletingLastPathComponent()
        func file(_ name: String) -> URL { directory.appending(path: name, directoryHint: .notDirectory) }
        url = file("model-connection")
        self.claudeKey = claudeKey
        serviceKey = ServiceKeyStore(url: file("model-api-key"))
        addressKey = ServiceKeyStore(url: file("model-address-key"))
    }

    /// The app's: in `~/Library/Application Support/InfiniteCanvas`.
    public static var standard: ModelConnectionStore { ModelConnectionStore(claudeKey: .standard) }

    /// What is connected; nil for nothing.
    public func read() -> ModelConnection? {
        let kept = FileManager.default.contents(atPath: url.path).flatMap { try? JSONDecoder().decode(ModelConnection.self, from: $0) }
        if let kept, kept.service == .address, kept.address != nil { return kept }
        guard let service = savedService else { return nil }
        return kept?.service == service ? kept : ModelConnection(service)
    }

    /// Whose key is saved, an address's aside.
    public var savedService: ModelService? {
        claudeKey.hasKey ? .claude : serviceKey.read().flatMap(ModelService.init(key:))
    }

    /// Where `service`'s key is kept.
    public func keys(of service: ModelService) -> any KeyFile {
        switch service {
        case .claude: claudeKey
        case .openAI, .openRouter: serviceKey
        case .address: addressKey
        }
    }

    /// Connects the service `key` is of, with the key, in place of the one before; false where the key doesn't say whose it is.
    public func connect(key: String) throws -> Bool {
        guard let service = ModelService(key: key) else { return false }
        let before = read()
        try keys(of: service).write(key)
        // The other's goes once this one is safe.
        try keys(of: service == .claude ? .openAI : .claude).remove()
        try addressKey.remove()
        try write(before?.service == service ? before ?? ModelConnection(service) : ModelConnection(service))
        return true
    }

    /// Connects what answers at `address`. Without a key given, the one kept goes on being its key only where it was
    /// given for the same place: a key never goes to another.
    public func connect(address: URL, key: String?) throws {
        let before = read().flatMap { $0.service == .address ? $0 : nil }
        let isSamePlace = before?.address.map { ($0.scheme, $0.host(), $0.port) == (address.scheme, address.host(), address.port) } ?? false
        if let key {
            try addressKey.write(key)
        } else if !isSamePlace {
            try addressKey.remove()
        }
        try write(ModelConnection(.address, address: address, chosen: before?.address == address ? before?.chosen : nil))
    }

    /// Goes back from an address to the service whose key is saved, if one is.
    public func useSavedKey() throws {
        guard let service = savedService else { return }
        try addressKey.remove()
        try write(ModelConnection(service))
    }

    /// Keeps the model chosen; nil, or the service's own, for the service's own.
    public func choose(_ model: String?) throws {
        guard var connection = read() else { return }
        connection.chosen = model == connection.service.smallModel ? nil : model
        try write(connection)
    }

    /// Forgets what is connected, and its key.
    public func disconnect() throws {
        if let connection = read() { try keys(of: connection.service).remove() }
        do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {}
    }

    private func write(_ connection: ModelConnection) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(connection).write(to: url, options: .atomic)
    }
}
