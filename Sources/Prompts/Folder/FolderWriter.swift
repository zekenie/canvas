import Foundation

/// The changes made in one skill's folder. Each is made of what the folder was read to have: a file that has changed since is left alone,
/// and nothing is ever written, moved or removed through a link.
struct FolderWriter {
    let root: URL
    let trash: any Trashing

    enum Outcome: Equatable {
        case done
        /// Something else is there now.
        case changed
        /// A link is in the way, or a folder where a file goes.
        case blocked
        case failed(String)
    }

    /// Why something couldn't be done, in the few words there's room for.
    static func why(_ error: any Error) -> String {
        let error = error as NSError
        if error.domain == NSPOSIXErrorDomain { return why(Int32(error.code)) }
        if let under = error.userInfo[NSUnderlyingErrorKey] as? NSError, under.domain == NSPOSIXErrorDomain { return why(Int32(under.code)) }
        return error.localizedDescription
    }

    private static func why(_ code: Int32) -> String {
        switch code {
        case EACCES, EPERM: "no permission"
        case EROFS: "the disk is read-only"
        case ENOSPC, EDQUOT: "the disk is full"
        default: String(cString: strerror(code))
        }
    }

    /// The file at a path, when no folder on the way to it, nor it, is a link.
    private func place(of path: FilePath) -> URL? {
        var url = root
        for part in path.text.split(separator: "/") {
            url.append(path: String(part), directoryHint: .notDirectory)
            if Self.info(url).map({ $0.st_mode & S_IFMT == S_IFLNK }) == true { return nil }
        }
        return url
    }

    static func info(_ url: URL) -> stat? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? info : nil
    }

    /// Whether the file there is the one expected: nil, that there's none.
    private static func holds(_ url: URL, _ expected: String?) -> Bool {
        guard let found = info(url) else { return expected == nil }
        guard found.st_mode & S_IFMT == S_IFREG, let expected, let data = try? Data(contentsOf: url) else { return false }
        return FileAsset.hash(of: data) == expected
    }

    /// A name beside a file that no scan reads, being hidden.
    private static func draft(beside url: URL) -> URL {
        url.deletingLastPathComponent().appending(path: ".\(url.lastPathComponent.prefix(60)).ic-\(UUID().uuidString)", directoryHint: .notDirectory)
    }

    /// Takes a name that must be free.
    static func take(_ url: URL, from draft: URL) -> Outcome {
        if renamex_np(draft.path, url.path, UInt32(RENAME_EXCL)) == 0 { return .done }
        // A volume that can't say "only if it's free" is asked first instead.
        if errno == ENOTSUP, info(url) == nil, rename(draft.path, url.path) == 0 { return .done }
        return errno == EEXIST || info(url) != nil ? refusal(url) : .failed(Self.why(errno))
    }

    /// Why a file that isn't as expected is left: it changed, or what's there is no file (a folder by that name), which reading again won't change.
    private static func refusal(_ url: URL) -> Outcome {
        info(url).map { $0.st_mode & S_IFMT != S_IFREG } == true ? .blocked : .changed
    }

    /// Writes a file whole: beside it, then by one rename, with the old file's permissions, or `mode` for a new one.
    func write(_ data: Data, to path: FilePath, mode: Int?, expecting: String?) -> Outcome {
        guard let url = place(of: path) else { return .blocked }
        let draft = Self.draft(beside: url)
        defer { unlink(draft.path) }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: draft, options: .withoutOverwriting)
        } catch {
            return .failed(Self.why(error))
        }
        if let permissions = Self.info(url).map({ Int($0.st_mode) & 0o7777 }) ?? mode.map({ $0 & 0o777 }) { chmod(draft.path, mode_t(permissions)) }
        // Looked at last, so as little time as can be is left for another to write.
        guard Self.holds(url, expecting) else { return Self.refusal(url) }
        guard expecting != nil else { return Self.take(url, from: draft) }
        return rename(draft.path, url.path) == 0 ? .done : .failed(Self.why(errno))
    }

    /// Renames files, all of them out of the way first, so two may swap names. None is moved whose new name won't be free, nor one that waits
    /// for such a one's: a chain that can't finish isn't started. One that still can't take its name goes back.
    func move(_ moves: [(from: FilePath, to: FilePath, expecting: String)]) -> [Outcome] {
        var outcomes = moves.map { move -> Outcome in
            guard let from = place(of: move.from), place(of: move.to) != nil else { return .blocked }
            return Self.holds(from, move.expecting) ? .done : .changed
        }
        var isSettled = false
        while !isSettled {
            isSettled = true
            let leaving = Set(moves.indices.filter { outcomes[$0] == .done }.map { moves[$0].from.key })
            for index in moves.indices where outcomes[index] == .done && !leaving.contains(moves[index].to.key) {
                guard let to = place(of: moves[index].to), Self.info(to) != nil else { continue }
                outcomes[index] = .blocked
                isSettled = false
            }
        }
        let drafts = moves.indices.map { index -> URL? in
            guard outcomes[index] == .done, let from = place(of: moves[index].from) else { return nil }
            let draft = Self.draft(beside: from)
            guard rename(from.path, draft.path) == 0 else {
                outcomes[index] = .failed(Self.why(errno))
                return nil
            }
            return draft
        }
        for (index, draft) in drafts.enumerated() {
            guard let draft, let to = place(of: moves[index].to) else { continue }
            try? FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            outcomes[index] = Self.take(to, from: draft)
            if outcomes[index] != .done, let kept = putBack(draft, at: moves[index].from), kept != moves[index].from {
                outcomes[index] = .failed("it’s in \(kept) now")
            }
        }
        return outcomes
    }

    /// Back where it was, or under the next name that's free, which it answers: never left under a draft's, which nothing reads.
    private func putBack(_ draft: URL, at path: FilePath) -> FilePath? {
        var tried: [FilePath] = [], name = path
        while let url = place(of: name) {
            if Self.take(url, from: draft) == .done { return name }
            guard Self.info(url) != nil else { break }
            tried.append(name)
            name = path.free(among: tried)
        }
        return nil
    }

    /// Puts a file in the Trash, and says where it went.
    func remove(_ path: FilePath, expecting: String) -> (Outcome, trashed: URL?) {
        guard let url = place(of: path) else { return (.blocked, nil) }
        guard Self.holds(url, expecting) else { return (.changed, nil) }
        do {
            return (.done, try trash.trash(url))
        } catch {
            return (.failed(Self.why(error)), nil)
        }
    }

    /// Brings back a file from where `remove` put it, to a free name.
    func restore(_ trashed: URL, hash: String, to path: FilePath) -> Outcome {
        guard let url = place(of: path) else { return .blocked }
        guard Self.holds(trashed, hash) else { return .failed("it’s no longer in the Trash") }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        return Self.take(url, from: trashed)
    }
}
