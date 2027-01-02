import AppKit
import CanvasTesting
import CanvasUI
import Canvas
import DecisionModels
import EmbeddingModels
import Foundation
import LanguageModels
import TestKit

// The Settings window's AI pane and what is folded away under it: the states of one track, added to `galleryStates`
// (GalleryTypesLook.swift) as `settingsStates`, files `Settings-*`. Over files in a temporary directory and a network that answers
// from here: nothing reads the person's key or reaches a service.

/// Answers every request as the service it is sent to would: its models, and OK.
private final class AnsweringProtocol: URLProtocol {
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AnsweringProtocol.self]
        return URLSession(configuration: configuration)
    }()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let body = switch (url.host(), url.lastPathComponent) {
        case ("api.anthropic.com", "models"): #"{"data":[{"id":"claude-haiku-5-5","display_name":"Claude Haiku 5.5"}]}"#
        case ("api.anthropic.com", _): #"{"content":[{"type":"text","text":"OK"}],"stop_reason":"end_turn","usage":{"input_tokens":1,"output_tokens":1}}"#
        case (_, "models"): #"{"data":[{"id":"qwen3"}]}"#
        default: #"{"choices":[{"message":{"content":"OK"},"finish_reason":"stop"}]}"#
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// The Settings window over files of its own, `connect`ed first, `hasClaudeCode` or not, and what `act` does in it, drawn.
@MainActor
private func settings(_ stage: GalleryStage, hasClaudeCode: Bool = false, connect: (ModelConnectionStore) throws -> Void = { _ in },
                      act: (NSWindow) throws -> Void = { _ in }) throws -> GalleryOutput {
    let directory = FileManager.default.temporaryDirectory.appending(path: "GallerySettings-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    func file(_ name: String) -> URL { directory.appending(path: name, directoryHint: .notDirectory) }
    if hasClaudeCode {
        try #"#!/bin/sh\#necho '{"loggedIn":true,"email":"ann@example.com","subscriptionType":"max"}'\#n"#.write(to: file("claude"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file("claude").path)
        try "claude-code".write(to: file("sign-in"), atomically: true, encoding: .utf8)
    }
    let account = AnthropicAccount(methodURL: file("sign-in"), keys: AnthropicKeyStore(url: file("anthropic-api-key")),
                                   claudeCode: ClaudeCode(executable: file("claude"), configDirectory: file("claude-code")))
    let connections = ModelConnectionStore(claudeKey: account.keys)
    try connect(connections)
    let registry = try Registry(plugins: [
        LanguageModelsPlugin(model: AppModel(small: ConnectedModel(connections: connections, session: AnsweringProtocol.session), named: SignedInModel(account: account))),
        DecisionModelsPlugin(model: JevModel(keys: TypeSafeKeyStore(url: file("typesafe-api-key")))),
        EmbeddingModelsPlugin(model: OpenAIEmbeddingModel(keys: OpenAIKeyStore(url: file("openai-api-key")))),
    ])
    let window = SettingsWindow(registry: registry, autosaveName: nil).prepare()
    defer { window.close() }
    window.appearance = stage.appearance
    window.settle()
    try act(window)
    for _ in 0..<20 { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }
    window.settle()
    let view = try require(window.contentView), rep = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    stage.appearance.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.windowBackgroundColor.setFill()
        view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: rep)
    }
    return .image(rep)
}

@MainActor
private func key(typedIn window: NSWindow) throws {
    window.focus(try require(window.contentView?.descendants(NSSecureTextField.self).first))
    window.type("sk-ant-gallery-0123456789")
    window.pressReturn()
}

@MainActor let settingsStates: [GalleryState] = [
    GalleryState("Settings-1-nothing", "nothing connected: one key asked for") { try settings($0) },
    GalleryState("Settings-2-claude", "a Claude key saved on a Mac with Claude Code: it works, its model, and what prompts run on") { stage in
        try settings(stage, hasClaudeCode: true, act: { try key(typedIn: $0) })
    },
    GalleryState("Settings-3-address", "a model on the Mac: its address and the model it has, untested") { stage in
        try settings(stage, connect: {
            try $0.connect(address: URL(string: "http://localhost:11434/v1")!, key: nil)
            try $0.choose("qwen3")
        })
    },
    GalleryState("Settings-4-optional", "Optional opened: the other two keys, each named for what it does") { stage in
        try settings(stage, act: { window in
            try require(window.contentView?.controls(.button).first { $0.label == "Optional" }).press()
        })
    },
]
