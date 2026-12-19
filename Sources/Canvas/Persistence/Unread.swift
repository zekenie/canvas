import Foundation

/// What a board holds that this build would lose if it saved it, noted as it's read: a member no
/// property list has (a newer build added it), an item a list steps over. The codec then keeps what
/// it was in aside, whole (the shape, or the one added or file value), and writes it back as it was.
/// That is why a new member needs no version: an older build never drops one.
///
/// Noted and not thrown, since a list that skips what it can't read would swallow an error. Only a
/// board's decoder carries notes (`makeDecoder(notes:)`), so JSON typed by a person or drawn by a
/// script is read as it is. A class, since a decoder hands its `userInfo` down by value; only the
/// thread that reads uses it.
final class UnreadNotes: @unchecked Sendable {
    /// Where each is, inside the value being read, each once: `columns[].comment`.
    private(set) var members: [String] = []
    /// How much of a coding path leads to the value being read.
    private var base = 0

    /// Reads one value, and throws `UnreadMembers` if it held anything this build would lose.
    func refusing<T>(_ read: () throws -> T) throws -> T {
        (members, base) = ([], 0)
        let value = try read()
        guard members.isEmpty else { throw UnreadMembers(members: members) }
        return value
    }

    /// `decoder`, about to read the value: where it is in the file leads to the value, and is no part of a name.
    func reading(_ decoder: any Decoder) -> any Decoder {
        base = decoder.codingPath.count
        return decoder
    }

    func note(_ path: [any CodingKey], _ last: String) {
        var text = ""
        for key in path.dropFirst(base) { text = Self.joined(text, key.intValue == nil ? key.stringValue : "[]") }
        text = Self.joined(text, last)
        if !members.contains(text) { members.append(text) }
    }

    private static func joined(_ path: String, _ step: String) -> String { path.isEmpty || step == "[]" ? path + step : path + "." + step }
}

/// A value held something this build would lose: why a board keeps it aside.
struct UnreadMembers: Error {
    let members: [String]
}

extension CodingUserInfoKey {
    static let unreadNotes = CodingUserInfoKey(rawValue: "canvas.unreadNotes")!
}

/// For a type that codes itself by hand. A property list (`SchemaDefined`) does all of this by itself.
/// Each call notes something only while a board is read; a test puts an unknown member in every object
/// the shipped kinds store, and fails for one that reads past it.
extension Decoder {
    /// Says which members the type reads, so that one it doesn't know keeps what it's in aside.
    public func noteUnknownMembers<Key: CodingKey & CaseIterable>(besides _: Key.Type) {
        guard let notes = userInfo[.unreadNotes] as? UnreadNotes, let container = try? container(keyedBy: PropertyCodingKey.self) else { return }
        for key in container.allKeys where !Key.allCases.contains(where: { $0.stringValue == key.stringValue }) {
            notes.note(codingPath, key.stringValue)
        }
    }

    /// Says that a member is there and the type goes on without it, since it couldn't read it.
    public func noteUnread(_ key: some CodingKey) {
        (userInfo[.unreadNotes] as? UnreadNotes)?.note(codingPath, key.stringValue)
    }

    /// Says that a list steps over an item it couldn't read.
    public func noteUnreadItem() {
        (userInfo[.unreadNotes] as? UnreadNotes)?.note(codingPath, "[]")
    }
}
