import AppKit
import Canvas
import CanvasTesting
import CanvasUI
import DecisionModels
import EmbeddingModels
import Foundation
import LanguageModels
import SwiftUI
import TestKit

/// The app's Settings window, never put on screen: `prepare` is what `show` does but bring it
/// forward, and a window never shown is a closed one. Its panes are the registry's, as the app's
/// are, over files in a temporary directory where nothing is connected and a Claude Code that isn't there (no test's
/// registry points at the real key or runs the person's `claude`, and nothing here asks the model anything).
@MainActor let settingsWindowTests = Suite("The Settings window", [
    test("its content is the plugins' panes, made afresh each time it opens, and the window stays where it was, as big as it was") {
        try withSettingsFiles { app, _ in
            let registry = try Registry(plugins: [LanguageModelsPlugin(model: app)])
            expectEqual(registry.settingsPanes.map(\.title), ["AI"])
            let settings = SettingsWindow(registry: registry, autosaveName: nil)
            let window = settings.prepare()
            window.settle()
            expectEqual(window.contentViewController?.view.descendants(NSSecureTextField.self).count, 1, "the key's field")
            let frame = window.frame
            expect(frame.width >= 400 && frame.height >= 100, "sized to its content: \(frame)")
            var shown = window.contentViewController
            for opening in 1...3 {
                expect(settings.prepare() === window, "one window")
                window.settle()
                expect(window.contentViewController !== shown, "made afresh, opening \(opening)")
                expectEqual(window.frame, frame, "opening \(opening)")
                shown = window.contentViewController
            }
        }
    },
    test("a newcomer meets one key's field: the optional keys are folded away under Optional, which Space opens, and Tab then goes down all three and back, each step exact") {
        try withSettingsFiles { app, directory in
            func file(_ name: String) -> URL { directory.appending(path: name, directoryHint: .notDirectory) }
            let registry = try Registry(plugins: [DecisionModelsPlugin(model: JevModel(keys: TypeSafeKeyStore(url: file("typesafe-api-key")))),
                                                  LanguageModelsPlugin(model: app),
                                                  EmbeddingModelsPlugin(model: OpenAIEmbeddingModel(keys: OpenAIKeyStore(url: file("openai-api-key"))))])
            let settings = SettingsWindow(registry: registry, autosaveName: nil)
            let window = settings.prepare()
            defer { window.close() }
            window.settle()
            let view = try require(window.contentViewController?.view)
            @MainActor func fields() -> [NSSecureTextField] {
                view.descendants(NSSecureTextField.self).sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
            }
            @MainActor func focused(_ place: Int) -> Bool { (window.firstResponder as? NSTextView)?.delegate === fields()[place] }
            expectEqual(fields().count, 1, "the AI pane's, above the optional ones wherever its plugin is in the list")
            window.spin(until: { focused(0) })
            let walk = KeyWalk(window)
            // A standard button: with macOS's Keyboard navigation off, Tab passes it by.
            guard walk.keyboardNavigation else { return }
            var steps = 0
            while walk.focus.label != "Optional", steps < 8 { walk.press(.tab); steps += 1 }
            expectEqual(walk.focus.label, "Optional", walk.traceText)
            expectEqual(walk.focus.value, "Collapsed")
            window.press(" ")
            window.spin(until: { fields().count == 3 })
            expect(window.frame.height > 300, "the window grew with them: \(window.frame)")
            window.focus(fields()[0])
            for next in [1, 2] {
                steps = 0
                while !focused(next), steps < 8 { _ = window.press(.tab); window.settle(); steps += 1 }
                expect(focused(next), "down to \(next)")
            }
            for before in [1, 0] {
                steps = 0
                while !focused(before), steps < 8 { _ = window.press(.backTab); window.settle(); steps += 1 }
                expect(focused(before), "back to \(before)")
            }
        }
    },
    test("opened for an optional pane, it is there with the keyboard in its field; asked for while the window is open and it's folded away, it unfolds") {
        try withSettingsFiles { app, directory in
            let registry = try Registry(plugins: [
                LanguageModelsPlugin(model: app),
                DecisionModelsPlugin(model: JevModel(keys: TypeSafeKeyStore(url: directory.appending(path: "typesafe-api-key", directoryHint: .notDirectory)))),
            ])
            let settings = SettingsWindow(registry: registry, autosaveName: nil)
            @MainActor func fields(_ window: NSWindow) -> [NSSecureTextField] {
                (window.contentViewController?.view.descendants(NSSecureTextField.self) ?? [])
                    .sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
            }
            let window = settings.prepare(pane: TypeSafeSettingsView.pane)
            defer { window.close() }
            window.settle()
            expectEqual(fields(window).count, 2)
            window.spin(until: { (window.firstResponder as? NSTextView)?.delegate === fields(window).last })
            settings.prepare()
            window.settle()
            expectEqual(fields(window).count, 1, "opened afresh for nothing: folded away again")
            // On screen, unseen: only a window that is open keeps its content.
            window.alphaValue = 0
            window.orderBack(nil)
            for _ in 1...2 {
                settings.prepare(pane: TypeSafeSettingsView.pane)
                window.spin(until: { fields(window).count == 2 })
                try require(window.contentView?.controls(.button).first { $0.label == "Optional" }).press()
                window.spin(until: { fields(window).count == 1 })
            }
        }
    },
])

/// The app's model over files in a temporary directory, nothing connected and no Claude Code; removed after.
@MainActor
private func withSettingsFiles(_ body: (AppModel, URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: "SettingsWindowTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let account = AnthropicAccount(methodURL: directory.appending(path: "sign-in", directoryHint: .notDirectory),
                                   keys: AnthropicKeyStore(url: directory.appending(path: "anthropic-api-key", directoryHint: .notDirectory)),
                                   claudeCode: ClaudeCode(executable: directory.appending(path: "claude", directoryHint: .notDirectory),
                                                          configDirectory: directory.appending(path: "claude-code", directoryHint: .isDirectory)))
    try body(AppModel(small: ConnectedModel(connections: ModelConnectionStore(claudeKey: account.keys)), named: SignedInModel(account: account)), directory)
}
