import Foundation
import Programs
import TestKit

/// A folder of a test's own, gone once `body` is done.
@MainActor private func withFolder(_ body: (URL) throws -> Void) throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "programs-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try body(folder)
}

@MainActor private func script(_ text: String, called name: String = "tool", in folder: URL) throws -> URL {
    let url = folder.appending(path: name, directoryHint: .notDirectory)
    try "#!/bin/sh\n\(text)\n".write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url
}

@MainActor private func ran(_ executable: URL, _ arguments: [String] = [], input: String = "", in folder: URL, timeout: TimeInterval = 10) throws -> Result<ProgramOutput, ProgramFailure> {
    var result: Result<ProgramOutput, ProgramFailure>?
    Task { @MainActor in
        do throws(ProgramFailure) {
            result = .success(try await Program.run(executable, arguments, input: Data(input.utf8), environment: Program.environment(for: executable), directory: folder, timeout: timeout))
        } catch { result = .failure(error) }
    }
    expect(spinRunLoop(until: { result != nil }))
    return try require(result)
}

@MainActor let programTests = Suite("Programs", [
    test("the login shell's answer is the line after the marker, among whatever its start-up files print") {
        try withFolder { folder in
            let tool = try script("true", in: folder), link = folder.appending(path: "shim", directoryHint: .notDirectory)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: tool)
            let locator = ProgramLocator("tool", knownPaths: [])
            expectEqual(locator.path(fromShellOutput: Data("Welcome!\nnvm: using node 24\n\(locator.marker)\(link.path)\n".utf8))?.path,
                        folder.resolvingSymlinksInPath().appending(path: "shim").path, "its directory's links followed, not its own")
            expectEqual(locator.path(fromShellOutput: Data("\(locator.marker)\n".utf8)), nil, "not found")
            expectEqual(locator.path(fromShellOutput: Data("\(locator.marker)tool\n".utf8)), nil, "an alias, not a path")
            expectEqual(locator.path(fromShellOutput: Data("\(locator.marker)/nonexistent/tool\n".utf8)), nil)
            expect(ProgramLocator("other", knownPaths: []).marker != locator.marker, "each program's own")
        }
    },
    test("a program the shell doesn't have is where its installers put it, the first there is") {
        try withFolder { folder in
            let tool = try script("true", in: folder)
            let locator = ProgramLocator("no-such-program-anywhere", knownPaths: [folder.path + "/missing", tool.path])
            expectEqual(locator.find()?.lastPathComponent, "tool")
        }
    },
    test("a login shell that leaves something running, or that won't end, is waited for no longer than it's given, and its answer is read") {
        try withFolder { folder in
            let tool = try script("true", in: folder), locator = ProgramLocator("tool", knownPaths: [])
            let answer = "printf '\\n\(locator.marker)%s\\n' '\(tool.path)'"
            // What each leaves behind, had it been waited for.
            let left = folder.appending(path: "left"), stayed = folder.appending(path: "stayed")
            let leaving = try script("(sleep 3; touch '\(left.path)') &\n\(answer)", called: "leaving", in: folder)
            expectEqual(locator.fromLoginShell(leaving.path, timeout: 10)?.lastPathComponent, "tool")
            expect(!FileManager.default.fileExists(atPath: left.path), "not waited for")
            let staying = try script("trap '' TERM\n\(answer)\nsleep 3\ntouch '\(stayed.path)'", called: "staying", in: folder)
            expectEqual(locator.fromLoginShell(staying.path, timeout: 0.5)?.lastPathComponent, "tool")
            expect(!FileManager.default.fileExists(atPath: stayed.path), "killed")
            let silent = try script("trap '' TERM\nexec sleep 3", called: "silent", in: folder)
            expectEqual(locator.fromLoginShell(silent.path, timeout: 0.2), nil)
        }
    },
    test("a program runs with what it's given on its input, and what it wrote and how it ended come back") {
        try withFolder { folder in
            let tool = try script("cat; echo oops >&2; exit 3", in: folder)
            let output = try ran(tool, input: "hello", in: folder).get()
            expectEqual(String(decoding: output.stdout, as: UTF8.self), "hello")
            expectEqual(String(decoding: output.stderr, as: UTF8.self), "oops\n")
            expectEqual(output.status, 3)
        }
    },
    test("one that runs past its time is stopped") {
        try withFolder { folder in
            let tool = try script("exec sleep 30", in: folder)
            guard case .failure(.timedOut) = try ran(tool, in: folder, timeout: 0.2) else { expect(false, "it was let run"); return }
        }
    },
    test("a program is given who and where the person is, and no key or token of the app's surroundings") {
        let around = ["HOME": "/Users/zed", "LANG": "en_US.UTF-8", "GH_TOKEN": "secret", "ANTHROPIC_API_KEY": "secret", "GH_CONFIG_DIR": "/c"]
        let given = Program.environment(for: URL(fileURLWithPath: "/opt/tools/bin/tool"), inherited: around, more: ["GH_CONFIG_DIR"], extra: ["NO_COLOR": "1"])
        expectEqual(given["HOME"], "/Users/zed")
        expectEqual(given["GH_CONFIG_DIR"], "/c")
        expectEqual(given["NO_COLOR"], "1")
        expectEqual(given["GH_TOKEN"], nil)
        expectEqual(given["ANTHROPIC_API_KEY"], nil)
        expect(given["PATH"]?.hasPrefix("/opt/tools/bin:") == true)
    },
])
