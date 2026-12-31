import CryptoKit
import Foundation

// A file of a skill from its bytes, however they came: read from its folder, or dropped from the Finder.

extension SkillFile {
    /// The file at a path, of these bytes: a page's text, or else an asset, whose bytes the board holds only with `holding` and only up to
    /// `FileAsset.mostHeld`. Its frame is whoever puts it down to give.
    public init(bytes: Data, at path: FilePath, mode: Int = 0o644, holding: Bool = true) {
        if path.isPage, let text = String(everyByteOf: bytes) {
            self.init(text: text)
        } else {
            self.init(asset: FileAsset(bytes: bytes, mode: mode, holding: holding))
        }
    }
}

extension FileAsset {
    public init(bytes: Data, mode: Int = 0o644, holding: Bool = true) {
        self.init(size: bytes.count, hash: Self.hash(of: bytes), mode: mode, firstLines: Self.firstLines(of: bytes),
                  base64: holding && bytes.count <= Self.mostHeld ? bytes.base64EncodedString() : nil)
    }

    /// SHA-256, in hexadecimal: what a folder's files are told apart by.
    public static func hash(of bytes: Data) -> String { SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() }

    /// What a script's card shows of it; empty for what isn't text.
    private static func firstLines(of bytes: Data) -> String {
        guard !bytes.contains(0), let text = String(everyByteOf: bytes) else { return "" }
        let lines = text.split(maxSplits: 12, omittingEmptySubsequences: false, whereSeparator: \.isNewline).prefix(12)
        return String(lines.joined(separator: "\n").prefix(1000))
    }
}

extension String {
    /// Bytes as text, every one of them kept; nil for bytes that aren't UTF-8.
    init?(everyByteOf bytes: Data) {
        let text = String(decoding: bytes, as: UTF8.self)
        guard text.utf8.elementsEqual(bytes) else { return nil }
        self = text
    }
}
