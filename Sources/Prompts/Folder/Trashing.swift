import Foundation

/// Where a file the board no longer has goes: never deleted.
public protocol Trashing: Sendable {
    /// Where it went, for one that can be brought back from there.
    func trash(_ file: URL) throws -> URL?
}

/// The Mac's Trash. A volume without one says so, and the file stays.
public struct MacTrash: Trashing {
    public init() {}

    public func trash(_ file: URL) throws -> URL? {
        var trashed: NSURL?
        try FileManager.default.trashItem(at: file, resultingItemURL: &trashed)
        return trashed as URL?
    }
}

/// Nowhere to put a file, so each stays where it is: what folders made with no Trash have.
public struct NoTrash: Trashing {
    public init() {}
    public func trash(_: URL) throws -> URL? { throw CocoaError(.featureUnsupported) }
}
