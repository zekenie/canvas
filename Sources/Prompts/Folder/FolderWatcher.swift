import CoreServices
import Foundation

/// Hears of changes in a skill's folder. What changed isn't said: the folder is read again.
public protocol FolderWatching: Sendable {
    /// Calls `changed` on the main thread after anything in `folder` does, or the folder itself comes or goes, until the watch is stopped.
    /// `folder` is as `realpath` has it, and needn't be there yet.
    @MainActor func watch(_ folder: URL, changed: @escaping @MainActor @Sendable () -> Void) -> any FolderWatch
}

@MainActor
public protocol FolderWatch: AnyObject {
    func stop()
}

/// Hears nothing: what folders made with no watcher have.
public struct NoWatcher: FolderWatching {
    public init() {}
    public func watch(_: URL, changed _: @escaping @MainActor @Sendable () -> Void) -> any FolderWatch { Watch() }

    private final class Watch: FolderWatch {
        func stop() {}
    }
}

/// The file system's own events. A folder that isn't there is watched for from the nearest one that is, so a checkout that brings it back
/// is heard.
public struct FSEventsWatcher: FolderWatching {
    public init() {}

    public func watch(_ folder: URL, changed: @escaping @MainActor @Sendable () -> Void) -> any FolderWatch {
        var there = folder
        while !FileManager.default.fileExists(atPath: there.path), there.path != "/" { there.deleteLastPathComponent() }
        return Stream(watching: there.path, for: folder.path, changed: changed)
    }

    /// What the stream's callback is handed: only what's under the folder, or above it, is heard.
    fileprivate final class Heard: Sendable {
        let folder: String
        let changed: @MainActor @Sendable () -> Void

        init(folder: String, changed: @escaping @MainActor @Sendable () -> Void) {
            self.folder = folder
            self.changed = changed
        }

        func hear(_ paths: [String], wasMoved: Bool) {
            let concerns = wasMoved || paths.contains { path in
                let path = path.hasSuffix("/") ? String(path.dropLast()) : path
                return path == folder || path.hasPrefix(folder + "/") || folder.hasPrefix(path + "/")
            }
            guard concerns else { return }
            let changed = changed
            DispatchQueue.main.async { MainActor.assumeIsolated { changed() } }
        }
    }

    private final class Stream: FolderWatch {
        private var stream: FSEventStreamRef?

        init(watching path: String, for folder: String, changed: @escaping @MainActor @Sendable () -> Void) {
            var context = FSEventStreamContext(version: 0, info: Unmanaged.passRetained(Heard(folder: folder, changed: changed)).toOpaque(), retain: nil,
                                               release: released, copyDescription: nil)
            let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer
                | kFSEventStreamCreateFlagUseCFTypes
            stream = FSEventStreamCreate(nil, received, &context, [path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3,
                                         FSEventStreamCreateFlags(flags))
            guard let stream else { return }
            FSEventStreamSetDispatchQueue(stream, DispatchQueue.global(qos: .utility))
            FSEventStreamStart(stream)
        }

        func stop() {
            guard let stream else { return }
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }

        isolated deinit { stop() }
    }
}

// The stream's callbacks run on its queue, so they're written here, where nothing is taken to be the main thread's.

private func received(_: ConstFSEventStreamRef, info: UnsafeMutableRawPointer?, count: Int, paths: UnsafeMutableRawPointer,
                      flags: UnsafePointer<FSEventStreamEventFlags>, _: UnsafePointer<FSEventStreamEventId>) {
    guard let info else { return }
    let heard = Unmanaged<FSEventsWatcher.Heard>.fromOpaque(info).takeUnretainedValue()
    let wasMoved = (0..<count).contains { flags[$0] & UInt32(kFSEventStreamEventFlagRootChanged) != 0 }
    heard.hear(Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? [], wasMoved: wasMoved)
}

private func released(_ info: UnsafeRawPointer?) {
    info.map { Unmanaged<FSEventsWatcher.Heard>.fromOpaque($0).release() }
}
