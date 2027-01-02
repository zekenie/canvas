import Canvas
import SwiftUI

/// The app's language model, as a plugin: it lends every editor one model (`editor.languageModel`)
/// for any plugin to ask. Generic: it knows nothing of what plugins ask it for. Made from nothing
/// (as the product's list makes it), the model is the app's: `AppModel`, the small model of the service
/// the person connected in Settings, and Claude for a model named. That
/// reaches outside the process, so the plugin is an `OutwardPlugin`: anything but the app that
/// loads the list hands over its own, and tests pass a `ScriptedLanguageModel`, so no test ever
/// reaches the network or runs Claude Code.
///
/// The app's model brings the Settings pane it's connected in (the host's slot for one), over its own
/// files, so the pane and the model read one connection, one key and one Claude Code; a list
/// given another model (a test's scripted one) has no pane, and never points at the app's files.
extension PluginID {
    public static let languageModels: PluginID = "language-models"
}

public struct LanguageModelsPlugin: OutwardPlugin {
    let model: any LanguageModel

    public init() { self.init(model: AppModel()) }
    public init(model: any LanguageModel) { self.model = model }
    public var id: PluginID { .languageModels }

    public func register(into registrar: inout PluginRegistrar) {
        let model = model
        registrar.service { _ in LanguageModelState(model: model) }
        if let app = model as? AppModel {
            registrar.settingsPane(SettingsStyle.pane) { ModelSettingsView(model: app) }
        }
    }
}

/// Per editor: the model the plugin lends.
@MainActor
final class LanguageModelState {
    let model: any LanguageModel
    init(model: any LanguageModel) { self.model = model }
}

extension LanguageModelState: EditorService {}

extension CanvasEditor {
    /// The model plugins ask: the service connected in the app, a scripted one in tests. Nil without
    /// LanguageModelsPlugin.
    public var languageModel: (any LanguageModel)? { service(LanguageModelState.self)?.model }
}
