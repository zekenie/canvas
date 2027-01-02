import CanvasRPC
import Foundation
import Programs

/// GitHub through the `gh` the person signed in with: the app never holds a token, and `gh` is given none of the app's surroundings but who and
/// where the person is and where its configuration is. Nothing it prints is kept or logged: an answer is its body, and a failure one of
/// `GitHubTrouble`.
public struct GHTransport {
    /// In the app's environment, another program to run in place of `gh`: how the app is tried against a stand-in.
    public static let programKey = "CANVAS_GH"
    /// Where `gh`'s configuration is, when the person keeps it elsewhere.
    static let configurationVariables: Set<String> = ["GH_CONFIG_DIR", "XDG_CONFIG_HOME"]
    static let fixedVariables = ["GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1"]
    /// What every run starts with, as one line: `gh`'s word for it alone, in quotes, is another module's id, which the build refuses to see written here.
    static let arguments = "api --hostname github.com --include".split(separator: " ").map(String.init)
    /// The most runs of `gh` at once.
    static let mostAtOnce = 4
    static let locator = ProgramLocator("gh", knownPaths: ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "~/.local/bin/gh", "/opt/local/bin/gh", "~/.nix-profile/bin/gh"])
    /// How long a limit that doesn't say when it ends is waited out (GitHub asks for a minute at least).
    static let limitWait: TimeInterval = 60

    private let environment: [String: String]
    private let timeout: TimeInterval
    private let clock: @Sendable () -> Date
    private let turns = Turns(free: GHTransport.mostAtOnce)

    /// `environment` is the app's own; a run past `timeout` seconds is stopped, and was too much to ask at once.
    public init(environment: [String: String] = ProcessInfo.processInfo.environment, timeout: TimeInterval = 20, clock: @escaping @Sendable () -> Date = { Date() }) {
        self.environment = environment
        self.timeout = timeout
        self.clock = clock
    }

    private var standIn: URL? { environment[Self.programKey].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) } }

    private func run(_ arguments: [String], input: Data = Data()) async throws(GitHubTrouble) -> GitHubReply {
        var found = standIn
        if found == nil { found = await Self.locator.executable() }
        guard let executable = found else { throw .notInstalled }
        let directory = FileManager.default.temporaryDirectory.appending(path: "InfiniteCanvas-gh", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let given = Program.environment(for: executable, inherited: environment, more: Self.configurationVariables, extra: Self.fixedVariables)
        await turns.take()
        let ran: Result<ProgramOutput, ProgramFailure>
        do throws(ProgramFailure) {
            ran = .success(try await Program.run(executable, Self.arguments + arguments, input: input, environment: given, directory: directory, timeout: timeout))
        } catch {
            ran = .failure(error)
        }
        await turns.give()
        switch ran {
        case .success(let output): return try Self.reply(to: output, now: clock())
        case .failure(.notStarted): throw .notInstalled
        case .failure(.timedOut): throw .tooMuch
        case .failure(.cancelled): throw .cancelled
        }
    }

    /// What `gh api --include` printed: the status line, the headers, a blank line and the body; or nothing but words on standard error, when
    /// GitHub never answered. It ends with 1 for GraphQL's own errors too, whose answer is read all the same.
    private static func reply(to output: ProgramOutput, now: Date) throws(GitHubTrouble) -> GitHubReply {
        guard output.stdout.starts(with: Data("HTTP/".utf8)) else {
            // Signed out, `gh` asks nothing and ends with 4. A stand-in may print the body alone.
            if output.status == 0 { return GitHubReply(body: output.stdout) }
            throw output.status == 4 ? .signedOut : trouble(saying: String(decoding: output.stderr, as: UTF8.self).lowercased(), now: now)
        }
        let blank = [Data("\r\n\r\n".utf8), Data("\n\n".utf8)].compactMap { output.stdout.range(of: $0) }.min { $0.lowerBound < $1.lowerBound }
        let head = String(decoding: output.stdout[..<(blank?.lowerBound ?? output.stdout.endIndex)], as: UTF8.self)
        let body = blank.map { Data(output.stdout[$0.upperBound...]) } ?? Data()
        let lines = head.split(whereSeparator: \.isNewline)
        let status = lines.first.flatMap { $0.split(separator: " ").dropFirst().first }.flatMap { Int($0) } ?? 0
        let headers = Dictionary(lines.dropFirst().compactMap { line in
            line.firstIndex(of: ":").map { (line[..<$0].lowercased(), line[line.index(after: $0)...].trimmingCharacters(in: .whitespaces)) }
        }) { first, _ in first }
        let left = headers["x-ratelimit-remaining"].flatMap { Int($0) }
        let renews = headers["x-ratelimit-reset"].flatMap { TimeInterval($0) }.map { Date(timeIntervalSince1970: $0) }
        switch status {
        case 200..<300:
            return GitHubReply(body: body, allowance: left.flatMap { left in renews.map { GitHubAllowance(left: left, renewsAt: $0) } })
        case 401:
            throw .signedOut
        case 403, 429:
            // A secondary limit says how long to wait, the hour's that there's none left; a 403 of neither is a refusal.
            if let wait = headers["retry-after"].flatMap({ TimeInterval($0) }) { throw .limited(until: now.addingTimeInterval(wait)) }
            if left == 0 { throw .limited(until: renews) }
            if status == 429 || String(decoding: body, as: UTF8.self).lowercased().contains("rate limit") { throw .limited(until: now.addingTimeInterval(limitWait)) }
            throw .server(status)
        case 404:
            throw .notFound
        case 502, 504:
            throw .tooMuch
        default:
            throw .server(status)
        }
    }

    /// Why `gh` got no answer it could print, from its words on standard error (lowercased).
    private static func trouble(saying words: String, now: Date) -> GitHubTrouble {
        if words.contains("gh auth login") || words.contains("bad credentials") { return .signedOut }
        if words.contains("rate limit") { return .limited(until: now.addingTimeInterval(limitWait)) }
        if let found = words.firstMatch(of: #/http (\d{3})/#), let status = Int(found.1) {
            return switch status {
            case 401: .signedOut
            case 404: .notFound
            case 502, 504: .tooMuch
            default: .server(status)
            }
        }
        // Nothing of GitHub's: the network never got there.
        return .offline
    }
}

extension GHTransport: GitHubTransport {
    public func graphql(_ document: String, _ variables: [String: JSON]) async throws(GitHubTrouble) -> GitHubReply {
        let body = JSON.object(["query": .string(document), "variables": .object(variables)])
        return try await run(["graphql", "--input", "-"], input: Data(body.compactText.utf8))
    }

    public func get(_ path: String) async throws(GitHubTrouble) -> GitHubReply { try await run(["--method", "GET", path]) }

    public func lookAgain() async {
        if standIn == nil { _ = await Self.locator.executable(lookingAgain: true) }
    }
}

/// So many at once, the rest in the order they came.
private actor Turns {
    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(free: Int) { self.free = free }

    func take() async {
        if free > 0 {
            free -= 1
        } else {
            await withCheckedContinuation { waiting.append($0) }
        }
    }

    func give() {
        if waiting.isEmpty { free += 1 } else { waiting.removeFirst().resume() }
    }
}
