import AppKit
import Canvas
import Foundation
import SwiftUI

/// The Settings window's metrics, points, and the AI pane's words.
@MainActor
enum SettingsStyle {
    static let pane = "AI"
    static let width: CGFloat = 480
    /// Between the buttons.
    static let buttonSpacing: CGFloat = 8
    /// The least room between the buttons and the status.
    static let statusGap: CGFloat = 12
    /// Between the status's symbol (or spinner) and its text.
    static let smallSpacing: CGFloat = 6
    /// The status's symbol or spinner: one width, so its text starts in one place.
    static let statusIconWidth: CGFloat = 16

    static let key = "API key"
    static let keyPrompt = "Claude, OpenAI or OpenRouter"
    static let saved = "Saved"
    static let address = "Address"
    static let addressPrompt = "http://localhost:11434/v1"
    static let addressKeyPrompt = "Optional"
    static let model = "Model"
    static let untested = "Untested"
    /// The tooltip of `untested`, and its hint.
    static let untestedHelp = "Answers are checked with Claude Haiku 5.5"
    static let getKey = "Get a key"
    static let useAddress = "Use a local model…"
    static let useKey = "Use an API key…"
    static let removeKey = "Remove key"
    static let removeAddress = "Remove"
    static let promptsRunOn = "Prompts run on"
    static let plan = "My Claude plan"
    static let claudeKey = "API key"
}

/// The Settings window's AI pane: the one key, or address, the app's questions are asked with. Nothing connected,
/// it asks for a key and no more. Connected, it says whose the key is and whether it works, which model is asked
/// (and that one isn't tested, where the features' prompts haven't been), and, where Claude Code is on
/// this Mac, whether prompts run on the person's Claude plan or the key. The app hosts it (Infinite Canvas ›
/// Settings…, ⌘,), afresh each time the window opens. Its first field takes the keyboard as it appears when the
/// window says this is its first pane (`settingsPaneTakesFocus`).
public struct ModelSettingsView: View {
    @State private var settings: ConnectionSettings
    @State private var signIn: SignInSettings
    @FocusState private var focus: Field?
    @Environment(\.settingsPaneTakesFocus) private var takesFocus

    private enum Field { case key, address }

    public init(model: AppModel = AppModel()) {
        _settings = State(initialValue: ConnectionSettings(model: model.small))
        _signIn = State(initialValue: SignInSettings(account: model.named.account))
    }

    /// The action that opens the app's Settings window, which the app answers (Infinite Canvas ›
    /// Settings…, ⌘,; CanvasUI's `BoardMenus.showSettings` is the same selector). A plugin that
    /// can't ask for want of a key sends it up the responder chain with `showSettings()`.
    public static let showSettingsAction = NSSelectorFromString("showSettings:")

    /// Opens Settings, where a model is connected: `showSettingsAction`, sent up the responder chain.
    /// `pane`, by its title, is the one it's opened for, sent as the action's sender. False if nothing answered it (no app
    /// around, as in tests).
    @discardableResult
    public static func showSettings(pane: String? = nil) -> Bool {
        NSApplication.shared.sendAction(showSettingsAction, to: nil, from: pane)
    }

    public var body: some View {
        Form {
            Section {
                switch settings.form {
                case .key: keyField(prompt: settings.hasKey ? SettingsStyle.saved : SettingsStyle.keyPrompt)
                case .address: addressFields
                }
                if let connection = settings.connection, settings.isConnected {
                    connected(connection)
                } else if let text = settings.status.text {
                    SettingsStatusLine(text: text, tone: Tone(settings.status), help: settings.status.help ?? text)
                }
                buttons
            } header: {
                Text(SettingsStyle.pane)
            } footer: {
                footer
            }
            if signIn.hasClaudeCode { Section { promptRows } }
        }
        .formStyle(.grouped)
        .onAppear { if takesFocus { focus = settings.form == .address ? .address : .key } }
        .onChange(of: settings.form) { _, form in focus = form == .address ? .address : .key }
        .onChange(of: settings.connection) { signIn.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in signIn.refresh() }
        .frame(width: SettingsStyle.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: What is connected

    private func keyField(prompt: String) -> some View {
        SecureField(SettingsStyle.key, text: $settings.draft, prompt: Text(prompt))
            .onSubmit { settings.save() }
            .focused($focus, equals: .key)
            .help(KeySettingsView.storageHelp(settings.keys))
    }

    @ViewBuilder private var addressFields: some View {
        TextField(SettingsStyle.address, text: $settings.address, prompt: Text(SettingsStyle.addressPrompt))
            .autocorrectionDisabled()
            .onSubmit { settings.save() }
            .focused($focus, equals: .address)
        keyField(prompt: settings.hasKey ? SettingsStyle.saved : SettingsStyle.addressKeyPrompt)
    }

    @ViewBuilder private func connected(_ connection: ModelConnection) -> some View {
        LabeledContent(connection.name) {
            HStack(spacing: SettingsStyle.buttonSpacing) {
                if let text = settings.status.text {
                    SettingsStatusLine(text: text, tone: Tone(settings.status), help: settings.status.help ?? text)
                }
                if settings.status != .works, settings.status != .testing {
                    Button("Test") { settings.test() }
                        .disabled(!settings.canTest)
                        .help("Send a test request")
                }
            }
        }
        if let model = connection.model {
            Picker(SettingsStyle.model, selection: Binding(get: { model }, set: { settings.choose($0) })) {
                ForEach(settings.models) { Text($0.name).tag($0.id) }
            }
            // A form draws the label apart from the menu, which VoiceOver then hears with no name.
            .accessibilityLabel(SettingsStyle.model)
            if settings.isUntested {
                SettingsStatusLine(text: SettingsStyle.untested, tone: .warning, help: SettingsStyle.untestedHelp)
            }
        }
    }

    @ViewBuilder private var buttons: some View {
        if settings.canSave || settings.isConnected {
            HStack(spacing: SettingsStyle.buttonSpacing) {
                // The default button only while a field of this pane has the keyboard: the window may hold several
                // panes, and Return saves what is being typed.
                if settings.canSave {
                    Button("Save") { settings.save() }
                        .keyboardShortcut(focus == nil ? nil : .defaultAction)
                }
                if settings.isConnected {
                    Button(settings.form == .address ? SettingsStyle.removeAddress : SettingsStyle.removeKey) { settings.remove() }
                        .disabled(!settings.canRemove)
                }
            }
        }
    }

    @ViewBuilder private var footer: some View {
        HStack(spacing: SettingsStyle.statusGap) {
            switch settings.form {
            case .key:
                Link(SettingsStyle.getKey, destination: settings.console)
                Button(SettingsStyle.useAddress) { settings.useAddress() }
            case .address:
                Button(SettingsStyle.useKey) { settings.useKey() }
            }
        }
        .buttonStyle(.link)
        .font(.caption)
    }

    // MARK: What prompts run on

    @ViewBuilder private var promptRows: some View {
        if signIn.hasKey {
            Picker(SettingsStyle.promptsRunOn, selection: Binding(get: { signIn.method }, set: { signIn.choose($0) })) {
                Text(SettingsStyle.plan).tag(SignInMethod.claudeCode)
                Text(SettingsStyle.claudeKey).tag(SignInMethod.apiKey)
            }
            .accessibilityLabel(SettingsStyle.promptsRunOn)
        } else {
            LabeledContent(SettingsStyle.promptsRunOn, value: SettingsStyle.plan)
        }
        if let failure = signIn.failure {
            SettingsStatusLine(text: "Couldn’t save", tone: .warning, help: failure)
        }
        if signIn.method == .claudeCode { planRow(signIn.claudeCode) }
    }

    private func planRow(_ claudeCode: ClaudeCodeSettings) -> some View {
        LabeledContent("Claude Code") {
            HStack(spacing: SettingsStyle.buttonSpacing) {
                Text(claudeCode.accountText)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                switch claudeCode.state {
                case .signedOut: Button("Sign In…") { claudeCode.signIn() }.help("Sign in to Claude in your browser")
                case .signingIn: Button("Cancel") { claudeCode.cancelSignIn() }
                case .signedIn: Button("Sign Out") { claudeCode.signOut() }
                case .checking, .notInstalled: EmptyView()
                }
            }
        }
    }
}

/// What a status's symbol says.
enum Tone {
    case working, works, warning

    init(_ status: KeySettings.Status) {
        switch status {
        case .testing: self = .working
        case .works: self = .works
        default: self = .warning
        }
    }
}

/// A test's progress or outcome, or a failure: its symbol (only the symbol takes the tone, as the
/// detail panel's status lines do), then its text, on one line; `help`, when it says more than the
/// text, is its tooltip and its accessibility hint.
struct SettingsStatusLine: View {
    let text: String
    let tone: Tone
    let help: String

    var body: some View {
        HStack(spacing: SettingsStyle.smallSpacing) {
            Group {
                switch tone {
                case .working: ProgressView().controlSize(.small)
                case .works: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                // The warning's tone, as the detail panel shows the same failures: red is kept for
                // what's wrong in what someone made (a schema's errors).
                case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }
            .frame(width: SettingsStyle.statusIconWidth)
            Text(text)
                .lineLimit(1)
                .truncationMode(.tail)
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .help(help)
        .accessibilityElement(children: .combine)
        .accessibilityHint(help == text ? "" : help)
    }
}
