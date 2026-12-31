import Foundation

/// A skill Claude Code would find from a board: the project's, the person's own, a plugin's.
public struct ListedSkill: Sendable, Equatable {
    public enum Scope: Sendable, Equatable {
        case project, personal
        /// A plugin's, by its name: replaced when the plugin updates, so only read.
        case plugin(String)
        /// Brought down from claude.ai, and only read.
        case synced

        fileprivate var rank: Int {
            switch self {
            case .project: 0
            case .personal: 1
            case .synced: 2
            case .plugin: 3
            }
        }
    }

    public let name: String
    public let description: String
    public let scope: Scope
    public let folder: URL
    /// Whether it can be read and copied and never written.
    public let isReadOnly: Bool
    /// A personal skill has its name, and is the one Claude Code picks.
    public var isHidden = false
    /// It's the one picked over a project's of the same name.
    public var hidesAnother = false
}

extension SkillFolders {
    /// The skills Claude Code would find from a board: in `.claude/skills` of its folder and of each above it up to the project's top, in
    /// the person's own, and in plugins. In that order, each by name. Reads the disk, so call it off the main thread.
    public nonisolated func skills(near board: URL?) -> [ListedSkill] {
        var list: [ListedSkill] = [], seen = Set<String>()
        func add(_ folder: URL, _ scope: ListedSkill.Scope, readOnly: Bool) {
            guard let skill = Self.skill(at: folder, scope, readOnly: readOnly), seen.insert(Self.resolved(folder).path).inserted else { return }
            list.append(skill)
        }
        let project = board.flatMap { projectRoot(of: $0) }
        if let board, let project {
            var folder = Self.resolved(board).deletingLastPathComponent()
            while folder.path.hasPrefix(project.path) {
                for skill in Self.folders(in: folder.appending(path: Self.skills)) { add(skill, .project, readOnly: false) }
                folder.deleteLastPathComponent()
            }
        }
        var plugged: [(folder: URL, plugin: String)] = installedPlugins(project: project)
        for skill in Self.folders(in: personal) {
            // A folder of the person's skills with a plugin's manifest is a plugin, not a skill.
            if skill.lastPathComponent == "synced" {
                for synced in Self.folders(in: skill) { add(synced, .synced, readOnly: true) }
            } else if FileManager.default.fileExists(atPath: skill.appending(path: ".claude-plugin/plugin.json").path) {
                plugged.append((skill, skill.lastPathComponent))
            } else {
                add(skill, .personal, readOnly: false)
            }
        }
        for (folder, plugin) in plugged {
            for skill in Self.folders(in: folder.appending(path: "skills")) { add(skill, .plugin(plugin), readOnly: true) }
        }

        let personalNames = Set(list.filter { $0.scope == .personal }.map(\.name))
        let projectNames = Set(list.filter { $0.scope == .project }.map(\.name))
        for index in list.indices {
            list[index].isHidden = list[index].scope == .project && personalNames.contains(list[index].name)
            list[index].hidesAnother = list[index].scope == .personal && projectNames.contains(list[index].name)
        }
        return list.sorted { ($0.scope.rank, $0.name, $0.folder.path) < ($1.scope.rank, $1.name, $1.folder.path) }
    }

    /// Whether a folder is one that's replaced from elsewhere, a plugin's or claude.ai's: its skill is read and copied, never saved into.
    public nonisolated func isReplaceable(_ folder: URL) -> Bool {
        let path = Self.resolved(folder).path
        return [plugins, personal.appending(path: "synced")].contains { path.hasPrefix(Self.resolved($0).path + "/") }
    }

    private nonisolated static func folders(in folder: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted().map { folder.appending(path: $0, directoryHint: .isDirectory) }
    }

    private nonisolated static func skill(at folder: URL, _ scope: ListedSkill.Scope, readOnly: Bool) -> ListedSkill? {
        let main = folder.appending(path: FilePath.main.text)
        guard let size = try? main.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= FolderContents.mostRead,
              let data = try? Data(contentsOf: main) else { return nil }
        let matter = FrontMatter(String(decoding: data, as: UTF8.self))
        return ListedSkill(name: matter?.name.flatMap { $0.isEmpty ? nil : $0 } ?? folder.lastPathComponent, description: matter?.description ?? "",
                           scope: scope, folder: folder, isReadOnly: readOnly || !FileManager.default.isWritableFile(atPath: folder.path))
    }

    /// Where each plugin Claude Code installed is, from its own list; one installed for a project counts in that project alone.
    private nonisolated func installedPlugins(project: URL?) -> [(folder: URL, plugin: String)] {
        guard let data = try? Data(contentsOf: plugins.appending(path: "installed_plugins.json")),
              let list = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let installed = list["plugins"] as? [String: Any] else { return [] }
        return installed.sorted { $0.key < $1.key }.flatMap { key, value in
            let entries = value as? [[String: Any]] ?? (value as? [String: Any]).map { [$0] } ?? []
            return entries.compactMap { entry -> (URL, String)? in
                if let own = entry["projectPath"] as? String, project.map({ Self.resolved(URL(filePath: own)).path != $0.path }) ?? true { return nil }
                return (entry["installPath"] as? String).map { (URL(filePath: $0, directoryHint: .isDirectory), String(key.prefix { $0 != "@" })) }
            }
        }
    }
}
