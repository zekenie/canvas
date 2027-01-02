import AppKit
import Canvas
import CanvasTesting
import Foundation
import LanguageModels
import SwiftUI
import TestKit

// The view's buttons are SwiftUI's own in a grouped form (no NSButton to find), so what they do is
// tested on `ConnectionSettings`, `ClaudeCodeSettings` and `SignInSettings`; here, that the view
// asks for a key and no more, its fields save, and Tab walks it.

/// The settings view in an unshown window, over `account`'s files and the stubbed network.
@MainActor
private func hostSettings(account: AnthropicAccount, answering answers: StubProtocol.Answer...) -> (NSWindow, NSHostingView<ModelSettingsView>) {
    let session = StubProtocol.session(answering: answers.first ?? .failure(.notConnectedToInternet))
    StubProtocol.answer(answers.isEmpty ? [.failure(.notConnectedToInternet)] : answers)
    let model = AppModel(small: ConnectedModel(connections: ModelConnectionStore(claudeKey: account.keys), session: session), named: SignedInModel(account: account))
    let hosting = NSHostingView(rootView: ModelSettingsView(model: model))
    let window = NSWindow(contentRect: CGRect(origin: .zero, size: hosting.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
    // Closed by the test, which holds it: released on close too, it would be released once too often.
    window.isReleasedWhenClosed = false
    window.contentView = hosting
    window.settle()
    return (window, hosting)
}

/// An account with no Claude Code on the Mac, as a newcomer's is.
@MainActor
private func withNewcomer(_ body: (AnthropicAccount) throws -> Void) throws {
    try withTemporaryAccount { account, claude in
        try body(AnthropicAccount(methodURL: account.methodURL, keys: account.keys,
                                  claudeCode: ClaudeCode(executable: URL(fileURLWithPath: "/nonexistent/claude"), configDirectory: claude.configDirectory)))
    }
}

@MainActor let settingsViewTests = Suite("The settings view", [
    test("with nothing connected it asks for a key and no more, the keyboard in its field") {
        try withNewcomer { account in
            let (window, hosting) = hostSettings(account: account)
            defer { window.close() }
            expectEqual(hosting.descendants(NSSecureTextField.self).count, 1)
            expectEqual(hosting.fittingSize.width, 480)
            expect(hosting.fittingSize.height > 80 && hosting.fittingSize.height < 200, "\(hosting.fittingSize)")
            let field = try require(hosting.descendants(NSSecureTextField.self).first)
            expectEqual(field.placeholderString ?? field.placeholderAttributedString?.string, "Claude, OpenAI or OpenRouter")
            window.spin(until: { (window.firstResponder as? NSTextView)?.delegate === field })
        }
    },
    test("a key typed in the field, then Return, is connected, and the pane then lets its model be chosen") {
        try withNewcomer { account in
            let models = StubProtocol.Answer.http(status: 200, body: #"{"data":[{"id":"claude-haiku-5-5","display_name":"Claude Haiku 5.5"}]}"#)
            let (window, hosting) = hostSettings(account: account, answering: models, .http(status: 200, body: reply("OK")))
            defer { window.close() }
            let field = try require(hosting.descendants(NSSecureTextField.self).first)
            expectEqual(hosting.controls(.popUpButton).count, 0, "no model to choose, nothing prompts could run on")
            window.focus(field)
            window.type(testKey)
            window.settle()
            window.pressReturn()
            window.spin(until: { account.keys.read() == testKey })
            window.spin(until: { hosting.controls(.popUpButton).map(\.label) == ["Model"] })
        }
    },
    test("where Claude Code is on the Mac, what prompts run on is asked too; the plan's way asks Claude Code whom the app is signed in as") {
        try withTemporaryAccount { account, claude in
            try account.keys.write(testKey)
            try account.setMethod(.claudeCode)
            try claude.answer(.authStatus, stdout: claudeStatus(signedIn: true))
            let (window, hosting) = hostSettings(account: account)
            defer { window.close() }
            window.spin(until: { hosting.controls(.popUpButton).count == 2 }, timeout: 10)
            expectEqual(hosting.controls(.popUpButton).map { [$0.label, $0.title] }, [["Model", "Claude Haiku 5.5"], ["Prompts run on", "My Claude plan"]])
            window.spin(until: { claude.ran(.authStatus) }, timeout: 10)
            expectEqual(hosting.fittingSize.width, 480)
        }
    },
    test("an address connected shows its fields, the keyboard in the first") {
        try withNewcomer { account in
            try ModelConnectionStore(claudeKey: account.keys).connect(address: URL(string: "http://localhost:11434/v1")!, key: nil)
            let (window, hosting) = hostSettings(account: account)
            defer { window.close() }
            let fields = hosting.descendants(NSTextField.self).filter(\.isEditable)
            expectEqual(fields.count, 2, "where it is, and its key")
            let address = try require(fields.first { !($0 is NSSecureTextField) })
            expectEqual(address.stringValue, "http://localhost:11434/v1")
            window.spin(until: { (window.firstResponder as? NSTextView)?.delegate === address })
        }
    },
    test("a status change is announced, and a failure's detail is its hint") {
        try withTemporaryStore { keys in
            try keys.write(testKey)
            let model = ScriptedLanguageModel()
            model.queue(.unauthorized)
            let settings = KeySettings(keys: keys, model: model)
            var heard: [String] = []
            settings.announce = { heard.append($0) }
            settings.test()
            spinRunLoop(until: { settings.status != .testing })
            expectEqual(heard, ["Testing…", "API key rejected"])
            settings.remove()
            expectEqual(heard.count, 2, "a removal says nothing the field doesn't")
        }
    },
    test("with another key's pane under it, Return in that pane's field saves its key alone") {
        try withNewcomer { account in
            try withTemporaryStore { other in
                let (window, _) = hostSettings(account: account)
                defer { window.close() }
                let app = AppModel(small: ConnectedModel(connections: ModelConnectionStore(claudeKey: account.keys)), named: SignedInModel(account: account))
                // As the Settings window hosts its panes: one under another, only the first taking the keyboard.
                let hosting = NSHostingView(rootView: VStack(spacing: 0) {
                    ModelSettingsView(model: app)
                    KeySettingsView("Other", settings: KeySettings(service: .test, keys: other) { nil })
                        .environment(\.settingsPaneTakesFocus, false)
                })
                window.contentView = hosting
                window.settle()
                let fields = hosting.descendants(NSSecureTextField.self)
                expectEqual(fields.count, 2)
                let field = try require(fields.min { $0.convert($0.bounds, to: nil).maxY < $1.convert($1.bounds, to: nil).maxY })
                window.focus(field)
                window.type("other-key-0123")
                window.settle()
                window.pressReturn()
                window.spin(until: { other.read() == "other-key-0123" })
                expectEqual(account.keys.read(), nil)
            }
        }
    },
    test("by keys: Tab comes round the pane's stops and back to the key field, each shown and named") {
        try withNewcomer { account in
            let (window, hosting) = hostSettings(account: account)
            defer { window.close() }
            let field = try require(hosting.descendants(NSSecureTextField.self).first)
            window.spin(until: { (window.firstResponder as? NSTextView)?.delegate === field })
            let walk = KeyWalk(window)
            let start = walk.focus
            expect(start.acceptsText && start.isMarked, "the key field, with a caret: \(start)")
            // With macOS's Keyboard navigation off, the field is the pane's one stop, and Tab stays on it.
            let cycle = walk.expectCycle(inOrder: [start.id], wraps: walk.keyboardNavigation ? .closed : .stays)
            walk.expectShows(cycle.stops)
            expectEqual(walk.focus.id, start.id, walk.traceText)
        }
    },
])
