import Foundation

/// Where a skill's folder is on this Mac, from what a board keeps of it (`SkillPlace`), and back; and which project a board is in.
extension SkillFolders {
    /// Where Claude Code looks for skills, under a project's top folder or the person's own.
    public nonisolated static let skills = ".claude/skills"

    /// The person's own skills folder, every project's.
    public nonisolated var personal: URL { home.appending(path: Self.skills, directoryHint: .isDirectory) }

    /// The top folder of the project a board is in: the nearest folder above it with a `.git`, a folder or (in a worktree or a submodule)
    /// a file. Never the home folder, or a skill of "this project" would be every project's. Nil for a board in no project.
    public nonisolated func projectRoot(of board: URL) -> URL? {
        var folder = Self.resolved(board).deletingLastPathComponent()
        let home = Self.resolved(home).path
        while folder.path != home, folder.path != "/" {
            if FileManager.default.fileExists(atPath: folder.appending(path: ".git").path) { return folder }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    /// A place's folder on this Mac. Nil for a project's while the board is in no project (`project`, its top folder), and for a place that
    /// isn't one: a board may say anything. Nil among a repository's own files too, however it's named or linked: git runs what's in
    /// `.git/hooks`.
    public nonisolated func folder(at place: SkillPlace, project: URL?) -> URL? {
        let folder: URL? = switch place {
        case .project(let path): Self.isWithin(path) ? project?.appending(path: path, directoryHint: .isDirectory) : nil
        case .personal(let name):
            Self.isWithin(name) && !name.contains("/") && !name.hasPrefix(".") ? personal.appending(path: name, directoryHint: .isDirectory) : nil
        case .path(let path): path.hasPrefix("/") ? URL(filePath: path, directoryHint: .isDirectory) : nil
        }
        return folder.flatMap { Self.resolved($0).pathComponents.contains { $0.lowercased() == ".git" } ? nil : $0 }
    }

    /// Whether a folder really is in another, the links on the way to both followed.
    nonisolated static func isInside(_ folder: URL, _ root: URL) -> Bool { resolved(folder).path.hasPrefix(resolved(root).path + "/") }

    /// Whether a folder really is one of a skills folder's, this project's or the person's: where Save To… offers to put one.
    nonisolated func isAmongSkills(_ folder: URL, project: URL?) -> Bool {
        let parent = Self.resolved(folder).deletingLastPathComponent().path
        let skills = [personal] + (project.map { [$0.appending(path: Self.skills, directoryHint: .isDirectory)] } ?? [])
        return skills.contains { Self.resolved($0).path == parent }
    }

    /// A folder as a person would say it: from home, where it's there.
    nonisolated func shown(_ path: String) -> String {
        let home = Self.resolved(home).path + "/"
        return path.hasPrefix(home) ? "~/" + path.dropFirst(home.count) : path
    }

    /// How a board says a folder, so another checkout or another Mac finds its own: in the person's skills by name, in the project by its
    /// path from the top, anywhere else by the whole path.
    public nonisolated func place(of folder: URL, project: URL?) -> SkillPlace {
        // By its own name where it's a link: that's where Claude Code finds it, and what it goes to may be elsewhere on another Mac.
        let path = Self.named(folder).path
        func within(_ root: URL) -> String? {
            let root = Self.resolved(root).path + "/"
            return path.hasPrefix(root) ? String(path.dropFirst(root.count)) : nil
        }
        if let name = within(personal), !name.contains("/") { return .personal(name) }
        if let project, let inside = within(project) { return .project(inside) }
        return .path(path)
    }

    /// Whether a relative path stays under what it's from.
    private nonisolated static func isWithin(_ path: String) -> Bool {
        !path.hasPrefix("/") && path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    /// A path with the links on the way to it followed, and not itself, if it's one.
    nonisolated static func named(_ url: URL) -> URL {
        resolved(url.deletingLastPathComponent()).appending(path: url.lastPathComponent, directoryHint: .isDirectory)
    }

    /// A path with its links followed, as far as it's there.
    nonisolated static func resolved(_ url: URL) -> URL {
        var there = url.standardizedFileURL, rest: [String] = []
        while there.path != "/" {
            var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
            if realpath(there.path, &buffer) != nil {
                let real = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
                return rest.reversed().reduce(URL(filePath: real, directoryHint: .isDirectory)) { $0.appending(path: $1) }
            }
            rest.append(there.lastPathComponent)
            there.deleteLastPathComponent()
        }
        return url
    }
}
