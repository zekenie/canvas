import CanvasRPC
import Foundation
import LanguageModels
import os
import TestKit

/// The events a stream said, as they came.
final class HeardEvents: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: [ModelEvent]())
    var events: [ModelEvent] { state.withLock { $0 } }
    func hear(_ event: ModelEvent) { state.withLock { $0.append(event) } }
}

/// What `model` streams for `request`: the answer or the error, and the events before it.
@MainActor
func streamed(_ model: any LanguageModel, _ request: ModelRequest = ModelRequest(messages: [.user("Hi")]))
    throws -> (result: Result<ModelResponse, LanguageModelError>, events: [ModelEvent]) {
    let heard = HeardEvents()
    let result: Result<ModelResponse, LanguageModelError> = try awaitResult(timeout: 15) {
        do throws(LanguageModelError) {
            return .success(try await model.stream(request) { heard.hear($0) })
        } catch {
            return .failure(error)
        }
    }
    return (result, heard.events)
}

/// A JSON value's text, its keys in order.
func line(_ value: JSON) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return String(decoding: try! encoder.encode(value), as: UTF8.self)
}

// MARK: The service's events

func messageStart(input: Int, cacheRead: Int = 0) -> JSON {
    ["type": "message_start", "message": ["id": "msg_01", "role": "assistant", "content": [],
                                          "usage": ["input_tokens": .number(Double(input)), "cache_read_input_tokens": .number(Double(cacheRead)),
                                                    "output_tokens": 1]]]
}

private func blockStart(_ index: Int, _ block: JSON) -> JSON {
    ["type": "content_block_start", "index": .number(Double(index)), "content_block": block]
}

private func blockDelta(_ index: Int, _ type: String, _ member: String, _ value: String) -> JSON {
    ["type": "content_block_delta", "index": .number(Double(index)), "delta": ["type": .string(type), member: .string(value)]]
}

private func blockStop(_ index: Int) -> JSON { ["type": "content_block_stop", "index": .number(Double(index))] }

func textBlock(_ index: Int, _ pieces: [String]) -> [JSON] {
    [blockStart(index, ["type": "text", "text": ""])] + pieces.map { blockDelta(index, "text_delta", "text", $0) } + [blockStop(index)]
}

func thinkingBlock(_ index: Int, _ thinking: String, signature: String) -> [JSON] {
    [blockStart(index, ["type": "thinking", "thinking": "", "signature": ""]), blockDelta(index, "thinking_delta", "thinking", thinking),
     blockDelta(index, "signature_delta", "signature", signature), blockStop(index)]
}

/// A tool call, its input's JSON arriving in `pieces`.
func toolBlock(_ index: Int, id: String, name: String = "read_file", _ pieces: [String]) -> [JSON] {
    [blockStart(index, ["type": "tool_use", "id": .string(id), "name": .string(name), "input": [:]])]
        + pieces.map { blockDelta(index, "input_json_delta", "partial_json", $0) } + [blockStop(index)]
}

func messageEnd(_ stopReason: String, output: Int) -> [JSON] {
    [["type": "message_delta", "delta": ["stop_reason": .string(stopReason)], "usage": ["output_tokens": .number(Double(output))]],
     ["type": "message_stop"]]
}

/// One turn's events, as server-sent events are written.
func sse(_ events: [JSON]) -> String {
    events.map { "event: \($0["type"]?.stringValue ?? "")\ndata: \(line($0))\n\n" }.joined()
}

/// A turn that answers `text` and ends.
func answerTurn(_ text: String, input: Int = 10, output: Int = 5, stop: String = "end_turn") -> String {
    sse([messageStart(input: input)] + textBlock(0, [text]) + messageEnd(stop, output: output))
}

/// The API key's model over the stub, waiting for nothing: how long it would have waited is kept.
@MainActor
func withStreamingModel(answering answers: [StubProtocol.Answer], idleTimeout: TimeInterval = 120,
                        _ body: (AnthropicModel, Waits) throws -> Void) throws {
    try withTemporaryStore { keys in
        try keys.write(testKey)
        let waits = Waits()
        let session = StubProtocol.session(answering: answers[0])
        StubProtocol.answer(answers)    // each in turn
        try body(AnthropicModel(keys: keys, session: session, idleTimeout: idleTimeout) { waits.wait($0) }, waits)
    }
}

/// The waits a model asked for, none of them waited.
final class Waits: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: [Duration]())
    var all: [Duration] { state.withLock { $0 } }
    func wait(_ duration: Duration) { state.withLock { $0.append(duration) } }
}

/// The body of a request the stub received, as JSON.
func requestJSON(_ received: StubProtocol.Received) -> JSON {
    (try? JSONDecoder().decode(JSON.self, from: received.body)) ?? .null
}

// MARK: Claude Code's lines

/// One of the service's events as Claude Code passes it on.
func streamLine(_ event: JSON) -> String {
    line(["type": "stream_event", "event": event, "parent_tool_use_id": .null, "session_id": "s1"])
}

func streamLines(_ events: [JSON]) -> [String] { events.map(streamLine) }

/// Claude Code's line for a turn whose tool call reads `path`.
func readCall(_ id: String, _ path: String) -> String {
    line(["type": "assistant", "message": ["content": [["type": "tool_use", "id": .string(id), "name": "Read",
                                                        "input": ["file_path": .string(path)]]]], "parent_tool_use_id": .null])
}

/// Claude Code's line for what its tool came to.
func readResult(_ id: String, _ content: String, isError: Bool = false) -> String {
    line(["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": .string(id), "content": .string(content),
                                                   "is_error": .bool(isError)]]], "parent_tool_use_id": .null])
}

/// Claude Code's last line.
func resultLine(_ text: String, subtype: String = "success", isError: Bool = false, stop: String = "end_turn", status: Int? = nil,
                terminalReason: String? = nil, input: Int = 0, output: Int = 0) -> String {
    var value: [String: JSON] = ["type": "result", "subtype": .string(subtype), "is_error": .bool(isError), "result": .string(text),
                                 "stop_reason": .string(stop), "api_error_status": status.map { .number(Double($0)) } ?? .null,
                                 "usage": ["input_tokens": .number(Double(input)), "output_tokens": .number(Double(output))]]
    if let terminalReason { value["terminal_reason"] = .string(terminalReason) }
    return line(.object(value))
}
