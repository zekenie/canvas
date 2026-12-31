import Foundation

/// A skill's name, which is its folder's: 1 to 64 lowercase letters, digits and hyphens, with none at either end and never two together
/// (the skill format's rule).
public struct SkillName: Hashable, Sendable, CustomStringConvertible {
    public static let maxLength = 64
    public let text: String
    public var description: String { text }

    /// Nil for a name that isn't one.
    public init?(_ text: String) {
        guard !text.isEmpty, text == Self.typed(text), !text.hasSuffix("-") else { return nil }
        self.text = text
    }

    /// The nearest name to some words ("Commit Message": `commit-message`); nil for words with no letter or digit in them.
    public init?(near words: String) {
        var typed = Self.typed(words)
        while typed.hasSuffix("-") { typed.removeLast() }
        self.init(typed)
    }

    /// What typing `text` leaves in the name's field: capitals made small, a space made a hyphen, and what can't be in a name left out. A
    /// hyphen at the end stays, since more may be coming, so it isn't always a name (`init(_:)`).
    public static func typed(_ text: String) -> String {
        var name = ""
        for scalar in text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil).lowercased().unicodeScalars {
            guard name.utf8.count < maxLength else { break }
            switch scalar {
            case "a"..."z", "0"..."9": name.unicodeScalars.append(scalar)
            case "-", "_": if !name.isEmpty, !name.hasSuffix("-") { name += "-" }
            default: if scalar.properties.isWhitespace, !name.isEmpty, !name.hasSuffix("-") { name += "-" }
            }
        }
        return name
    }

    /// This name, or the first of `name-2`, `name-3` and on that isn't taken.
    public func free(among taken: Set<SkillName>) -> SkillName {
        guard taken.contains(self) else { return self }
        for number in 2... {
            let suffix = "-\(number)"
            if let next = SkillName(near: String(text.prefix(Self.maxLength - suffix.count)).trimmedOfHyphens + suffix), !taken.contains(next) { return next }
        }
        return self
    }
}

private extension String {
    var trimmedOfHyphens: String { trimmingCharacters(in: CharacterSet(charactersIn: "-")) }
}

/// Where a file is in its skill's folder: `examples.md`, `reference/examples.md`. It never leaves the folder and never names a hidden file.
public struct FilePath: Hashable, Sendable, CustomStringConvertible {
    /// The page every skill has.
    public static let main = FilePath(unchecked: "SKILL.md")
    public let text: String
    public var description: String { text }

    private init(unchecked text: String) { self.text = text }

    /// What a link's path has as it is: letters of any script too, which markdown takes.
    private static let inLink = CharacterSet(charactersIn: " ()<>#%?:[]\\\"`{}").union(.whitespacesAndNewlines).inverted

    /// Nil for a path that starts with `/`, or has a part that's empty, `..`, or starts with a dot.
    public init?(_ text: String) {
        guard Self.isPath(text) else { return nil }
        self.text = text
    }

    /// What was typed for a file's name: a space at either end left out, and one with no ending a page (`zoom-notes`: `zoom-notes.md`). A `/`
    /// puts it in a folder. Nil for what can't be a path.
    public init?(typed text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard let path = FilePath(text) else { return nil }
        self = (path.name as NSString).pathExtension.isEmpty ? FilePath(unchecked: text + ".md") : path
    }

    /// The page some words name, a card's title or a file's first heading ("Zoom notes": `zoom-notes.md`); `notes.md` for words with no letter
    /// or digit in them.
    public init(pageFor words: String) {
        self.init(unchecked: (SkillName(near: words)?.text ?? "notes") + ".md")
    }

    private static func isPath(_ text: String) -> Bool {
        guard !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) else { return false }
        return text.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { !$0.isEmpty && !$0.hasPrefix(".") }
    }

    /// Two paths with one key are one file on the Mac's disk, which doesn't tell capitals apart.
    public var key: String { text.precomposedStringWithCanonicalMapping.lowercased() }
    public var isMain: Bool { key == Self.main.key }
    /// Its last part.
    public var name: String { text.split(separator: "/").last.map(String.init) ?? text }
    /// Its last part without the ending: what a note made of the file is called.
    public var stem: String { (name as NSString).deletingPathExtension }
    /// The folder it's in, from the skill's; empty for the skill's own.
    public var folder: String { text.split(separator: "/").dropLast().joined(separator: "/") }
    /// Whether it's markdown, by its ending: a page. Anything else is an asset.
    public var isPage: Bool { ["md", "markdown"].contains((name as NSString).pathExtension.lowercased()) }

    /// This path, or the first of `name-2.md`, `name-3.md` and on that isn't taken, capitals aside.
    public func free(among taken: some Sequence<FilePath>) -> FilePath {
        let keys = Set(taken.map(\.key))
        guard keys.contains(key) else { return self }
        let file = name as NSString, ending = file.pathExtension, folder = folder.isEmpty ? "" : folder + "/"
        for number in 2... {
            let next = FilePath(unchecked: "\(folder)\(file.deletingPathExtension)-\(number)\(ending.isEmpty ? "" : "." + ending)")
            if !keys.contains(next.key) { return next }
        }
        return self
    }

    /// The file a link written in this one goes to: `path` from this file's folder, `./` and `../` followed. Nil for one that leaves the
    /// skill's folder, which another skill's does.
    public func following(_ path: String) -> FilePath? {
        guard !path.hasPrefix("/") else { return nil }
        var parts = folder.split(separator: "/").map(String.init)
        for part in path.split(separator: "/", omittingEmptySubsequences: false) {
            switch part {
            case ".": continue
            case "..": if parts.popLast() == nil { return nil }
            default: parts.append(String(part))
            }
        }
        return FilePath(parts.joined(separator: "/"))
    }

    /// How a link written in `page` says this file: `reference/a.md`, `../b.md`. What would end the link's path is written as the web does
    /// (`zoom%20notes.md`), and `PageText.Link.path` reads it back.
    public func written(from page: FilePath) -> String {
        var own = text.split(separator: "/").map(String.init), from = page.folder.split(separator: "/").map(String.init)
        while own.count > 1, let first = from.first, own[0] == first {
            own.removeFirst()
            from.removeFirst()
        }
        let path = (from.map { _ in ".." } + own).joined(separator: "/")
        // A character at a time: Foundation's own writes every letter that isn't ASCII so, allowed or not.
        return path.unicodeScalars.map { Self.inLink.contains($0) ? String($0) : String($0).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }.joined()
    }
}
