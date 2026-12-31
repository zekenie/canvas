import Foundation

/// One thing a scripted answer does as it is streamed (`ScriptedLanguageModel.queue(script:)`).
public enum ScriptedStep: Equatable, Sendable {
    case waiting(LanguageModelError, seconds: TimeInterval)
    case thinking
    case text(String)
    /// Asks for a file by path, answered from the request's files as a model's read is.
    case read(String)
    case usage(input: Int, output: Int)
    /// Waits for `release()`, as `holdsAnswers` does before an answer's first step.
    case hold
    /// Ends the answer for this reason; a script with no end, `.endTurn`.
    case end(StopReason)
    case fail(LanguageModelError)
}

/// A language model for tests: it keeps every request it's asked, answers each from a queue of
/// answers (a response, an error or a script of a streamed answer) in the order they were queued,
/// and, while `holdsAnswers`, keeps every call waiting until the test calls `release()` (to see
/// what's shown while a call is out). With nothing queued, a call answers `fallback`'s answer, else
/// fails with `.server(status: 0, …)`. Never reaches the network. Signed in, and the models it has,
/// are the test's to say.
///
/// Calls land on the main actor: a test that makes one runs the main run loop until it's done
/// (TestKit's `spinRunLoop(until:)`).
@MainActor
public final class ScriptedLanguageModel: LanguageModel {
    /// Every request asked, in order, answered or not.
    public private(set) var requests: [ModelRequest] = []
    /// The answers not yet given, scripts aside.
    public var queued: [Result<ModelResponse, LanguageModelError>] {
        waitingAnswers.compactMap { if case let .answer(answer) = $0 { answer } else { nil } }
    }
    /// How many calls have been answered (with a response or an error, cancelled ones included).
    public private(set) var answered = 0
    /// While true, each call waits, once its request is kept, until `release()`.
    public var holdsAnswers = false
    /// Answers a call when nothing is queued.
    public var fallback: (@MainActor (ModelRequest) -> Result<ModelResponse, LanguageModelError>)?
    /// What `signInMethod()` says: nil for not signed in.
    public var signedIn: SignInMethod? = .apiKey
    /// What `catalog()` says.
    public var models = ModelCatalog.shipped

    private enum Queued {
        case answer(Result<ModelResponse, LanguageModelError>)
        case script([ScriptedStep])
    }

    private var waitingAnswers: [Queued] = []

    private var held: [(id: Int, resume: CheckedContinuation<Void, Never>)] = []
    private var nextID = 0

    public init(answers: [String] = []) {
        waitingAnswers = answers.map { .answer(.success(ModelResponse(text: $0))) }
    }

    /// The last request asked.
    public var lastRequest: ModelRequest? { requests.last }
    /// How many calls are waiting for `release()`.
    public var waiting: Int { held.count }

    /// Queues an answer that says `text`.
    public func queue(_ text: String, stopReason: StopReason = .endTurn) {
        queue(ModelResponse(text: text, stopReason: stopReason))
    }

    public func queue(_ response: ModelResponse) { waitingAnswers.append(.answer(.success(response))) }

    /// Queues a failure: the call it answers throws `error`.
    public func queue(_ error: LanguageModelError) { waitingAnswers.append(.answer(.failure(error))) }

    /// Queues a streamed answer: its events, in order, as `steps` say them.
    public func queue(script steps: [ScriptedStep]) { waitingAnswers.append(.script(steps)) }

    /// Lets every waiting call go on, in the order they came, each taking the next queued answer as
    /// it does (after this returns, once the main run loop turns). Calls made later still wait while
    /// `holdsAnswers`.
    public func release() {
        let waiting = held
        held.removeAll()
        for call in waiting { call.resume.resume() }
    }

    public func respond(to request: ModelRequest) async throws(LanguageModelError) -> ModelResponse {
        try await answer(request) { _ in }
    }

    public func stream(_ request: ModelRequest, events: @escaping @Sendable (ModelEvent) async -> Void)
        async throws(LanguageModelError) -> ModelResponse {
        try await answer(request, events: events)
    }

    public func signInMethod() async -> SignInMethod? { signedIn }

    public func catalog() async -> ModelCatalog { models }

    private func answer(_ request: ModelRequest, events: @Sendable (ModelEvent) async -> Void)
        async throws(LanguageModelError) -> ModelResponse {
        requests.append(request)
        defer { answered += 1 }
        if holdsAnswers { await hold() }
        if Task.isCancelled { throw .cancelled }
        let next: Queued
        if !waitingAnswers.isEmpty {
            next = waitingAnswers.removeFirst()
        } else if let fallback {
            next = .answer(fallback(request))
        } else {
            throw .server(status: 0, message: "ScriptedLanguageModel has no answer queued")
        }
        switch next {
        case let .answer(result):
            let response = try result.get()
            if !response.text.isEmpty { await events(.text(response.text)) }
            return response
        case let .script(steps):
            return try await play(steps, request, events: events)
        }
    }

    private func play(_ steps: [ScriptedStep], _ request: ModelRequest, events: @Sendable (ModelEvent) async -> Void)
        async throws(LanguageModelError) -> ModelResponse {
        var answer = StreamedAnswer()
        var reading = ModelReading(request.files ?? ModelFiles([]))
        var usage = (input: 0, output: 0)
        func response(_ stop: StopReason) -> ModelResponse {
            ModelResponse(text: answer.text, stopReason: stop, inputTokens: usage.input, outputTokens: usage.output)
        }
        for step in steps {
            if Task.isCancelled { throw .cancelled }
            switch step {
            case let .waiting(error, seconds): await events(.waiting(error, seconds: seconds))
            case .thinking: await events(.thinking)
            case let .text(delta): if let said = answer.add(delta) { await events(.text(said)) }
            case let .read(path):
                await events(.read(path: path, reading.read(path).outcome))
                answer.pause()
            case let .usage(input, output):
                usage = (input, output)
                await events(.usage(input: input, output: output))
            case .hold:
                await hold()
                if Task.isCancelled { throw .cancelled }
            case let .end(stop): return response(stop)
            case let .fail(error): throw error
            }
        }
        if Task.isCancelled { throw .cancelled }
        return response(.endTurn)
    }

    /// Waits for `release()`, or for the task's cancellation.
    private func hold() async {
        let id = nextID
        nextID += 1
        await withTaskCancellationHandler {
            await withCheckedContinuation { held.append((id, $0)) }
        } onCancel: {
            Task { @MainActor in self.releaseCancelled(id) }
        }
    }

    private func releaseCancelled(_ id: Int) {
        guard let index = held.firstIndex(where: { $0.id == id }) else { return }
        held.remove(at: index).resume.resume()
    }
}
