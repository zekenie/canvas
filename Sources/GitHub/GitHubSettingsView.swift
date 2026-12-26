import AppKit
import SwiftUI

/// The Settings window's GitHub pane: whose account the GitHub CLI is signed in to, or how to sign it in, and what agents were let do. The app
/// signs in to nothing itself. Asked as the pane opens and again whenever the app comes forward, since `gh` may have been installed or signed in
/// since.
struct GitHubSettingsView: View {
    let hub: GitHubHub
    @State private var account = GitHubAccount.asking

    var body: some View {
        Form {
            Section {
                LabeledContent(GitHubSettingsStyle.account) {
                    HStack {
                        if account == .asking { ProgressView().controlSize(.small) }
                        Text(account.text).textSelection(.enabled)
                    }
                }
                if let command = account.command {
                    LabeledContent(GitHubSettingsStyle.inTerminal) { Text(command).monospaced().textSelection(.enabled) }
                }
            } footer: {
                if account == .trouble(.notInstalled) { Link(GitHubSettingsStyle.install, destination: GitHubSettingsStyle.installPage) }
            }
            StandingAnswers(hub: hub)
        }
        .formStyle(.grouped)
        .frame(width: GitHubSettingsStyle.width)
        .fixedSize(horizontal: false, vertical: true)
        .task { await ask() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await ask() } }
    }

    private func ask() async { account = await GitHubAccount.asked(of: hub.client) }
}

/// Whose account it is, as the pane says it.
public enum GitHubAccount: Equatable, Sendable {
    case asking
    case signedIn(String)
    case trouble(GitHubTrouble)

    public static func asked(of client: any GitHubClient) async -> GitHubAccount {
        do { return .signedIn(try await client.viewer()) } catch { return .trouble(error) }
    }

    public var text: String {
        switch self {
        case .asking: ""
        case .signedIn(let login): login
        case .trouble(.notInstalled): "GitHub CLI isn't installed"
        case .trouble(.signedOut): "Not signed in"
        case .trouble(.offline): "Offline"
        case .trouble: "GitHub didn't answer"
        }
    }

    /// What's typed in Terminal to put it right.
    public var command: String? { self == .trouble(.signedOut) ? "gh auth login" : nil }
}

@MainActor
enum GitHubSettingsStyle {
    static let account = "Account"
    static let inTerminal = "In Terminal"
    static let install = "Get GitHub CLI"
    static let installPage = URL(string: "https://cli.github.com")!
    static let width: CGFloat = 480
}
