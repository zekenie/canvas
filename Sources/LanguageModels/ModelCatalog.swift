import CanvasRPC
import Foundation

/// A model a request may name, and what it takes: the efforts and the limits.
public struct ModelInfo: Equatable, Sendable, Identifiable {
    /// What `ModelRequest.model` says.
    public var id: String
    /// As Anthropic names it: "Claude Opus 5.6".
    public var name: String
    /// The efforts it takes, least first; empty for one that takes none.
    public var efforts: [String]
    /// The effort to ask at when none is chosen; nil when it takes none.
    public var defaultEffort: String?
    /// The most a request to it may hold, and the most an answer may run to, in tokens.
    public var maxInputTokens: Int
    public var maxOutputTokens: Int
    /// Anthropic has said it will be retired.
    public var isDeprecated: Bool

    public init(id: String, name: String, efforts: [String] = ModelCatalog.efforts, defaultEffort: String? = "medium",
                maxInputTokens: Int = 1_000_000, maxOutputTokens: Int = 128_000, isDeprecated: Bool = false) {
        self.id = id
        self.name = name
        self.efforts = efforts
        self.defaultEffort = efforts.isEmpty ? nil : defaultEffort
        self.maxInputTokens = maxInputTokens
        self.maxOutputTokens = maxOutputTokens
        self.isDeprecated = isDeprecated
    }
}

/// The models a sign-in can be asked for (`LanguageModel.catalog()`): with an API key, the ones the
/// service lists for it; through Claude Code, which has no list to ask for, the app's own.
public struct ModelCatalog: Equatable, Sendable {
    /// Every effort there is, least first.
    public static let efforts = ["low", "medium", "high", "xhigh", "max"]

    /// The models the app knows without asking: the current one of each family.
    public static let shipped = ModelCatalog([
        ModelInfo(id: "claude-fable-5-2", name: "Claude Fable 5.2", defaultEffort: "high"),
        ModelInfo(id: "claude-opus-5-6", name: "Claude Opus 5.6"),
        ModelInfo(id: "claude-sonnet-5-6", name: "Claude Sonnet 5.6"),
        ModelInfo(id: "claude-haiku-5-5", name: "Claude Haiku 5.5"),
    ])

    public var models: [ModelInfo]
    /// Whether it is the service's own list, so a model it doesn't hold isn't to be had; the app's
    /// own says nothing of the models it leaves out.
    public var isComplete: Bool

    public init(_ models: [ModelInfo], isComplete: Bool = false) {
        self.models = models
        self.isComplete = isComplete
    }

    /// The model `id` names, which may leave off the date the service lists it with:
    /// `claude-haiku-4-5` is its `claude-haiku-4-5-20251001`.
    public subscript(id: String) -> ModelInfo? {
        models.first { $0.id == id } ?? models.first { $0.id.hasPrefix(id + "-") && $0.id.dropFirst(id.count).wholeMatch(of: /-\d{8}/) != nil }
    }

    /// What `GET /v1/models` answered, newest first as it lists them, the retired ones left out; nil
    /// for an answer that is no list. What it doesn't say of a model is what the app knows of it.
    static func listed(_ data: Data) -> ModelCatalog? {
        guard let reply = try? JSONDecoder().decode(JSON.self, from: data), let entries = reply["data"]?.arrayValue else { return nil }
        let models = entries.compactMap { entry -> ModelInfo? in
            guard let id = entry["id"]?.stringValue else { return nil }
            let lifecycle = entry["lifecycle"]?.stringValue ?? entry["lifecycle"]?["state"]?.stringValue
            guard lifecycle != "retired" else { return nil }
            let known = shipped[id]
            let effort = entry["capabilities"]?["effort"]
            let efforts = effort.map { effort in
                effort["supported"]?.boolValue == false ? [] : self.efforts.filter { effort[$0]?["supported"]?.boolValue == true }
            } ?? known?.efforts ?? []
            return ModelInfo(id: id, name: entry["display_name"]?.stringValue ?? known?.name ?? id, efforts: efforts,
                             defaultEffort: known?.defaultEffort ?? (efforts.contains("high") ? "high" : efforts.last),
                             maxInputTokens: entry["max_input_tokens"]?.intValue ?? known?.maxInputTokens ?? 200_000,
                             maxOutputTokens: entry["max_tokens"]?.intValue ?? known?.maxOutputTokens ?? 64_000,
                             isDeprecated: lifecycle == "deprecated")
        }
        return models.isEmpty ? nil : ModelCatalog(models, isComplete: true)
    }

    /// Whether `model` answers without thinking unless a request asks it to think.
    static func thinksOnlyWhenAsked(_ model: String) -> Bool {
        ["claude-opus-4-6", "claude-opus-4-7", "claude-opus-4-8", "claude-sonnet-4-6"].contains { model.hasPrefix($0) }
    }
}
