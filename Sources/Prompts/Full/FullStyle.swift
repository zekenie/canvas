import AppKit
import Canvas
import FullPage

/// The look and the words of a file's and a run's full page.
@MainActor
enum FullStyle {
    /// The width words are read at, and what's kept clear of the pane's edges.
    static func column(in width: CGFloat) -> CGRect {
        let inset = width < FullPage.PageStyle.contentsWidth ? FullPage.PageStyle.narrowInset : FullPage.PageStyle.contentsInset
        let column = max(1, min(FullPage.PageStyle.contentsWidth, width - inset * 2))
        return CGRect(x: inset, y: FullPage.PageStyle.contentsTop, width: column, height: 0)
    }

    /// The widest the two sides of a thread take together.
    static let partedWidth: CGFloat = 1240
    /// Over and under your words on their band, over a side's name, and under a turn.
    static let bandInset: CGFloat = 9, sideTop: CGFloat = 12, turnGap: CGFloat = 6
    /// Over and under the box, between its words and its rows, and the most it grows before it scrolls.
    static let boxTop: CGFloat = 14, boxBottom: CGFloat = 12, boxGap: CGFloat = 6, boxMost: CGFloat = 108
    static let foot: CGFloat = 48
    /// What a label keeps clear at each side of its letters.
    static let labelInset: CGFloat = 2
    static let sectionGap: CGFloat = 24
    static let headingGap: CGFloat = 8
    static let heading = NSFont.systemFont(ofSize: 13, weight: .bold)
    static let mono = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let monoHeading = NSFont.monospacedSystemFont(ofSize: 12, weight: .bold)
    static let found = NSColor.systemYellow.withAlphaComponent(0.4)

    /// How often the list is made again while an answer comes and says nothing new in it, for what its filter finds.
    static let listedEvery = Duration.seconds(1)

    static let openFirst = "Go to First Page", copy = "Copy"
    static let now = "Now", before = "Before", changed = "Changed", beforeYourChange = "Before your change"
    static let filesRead = "Files it read"
    static let gone = "No longer kept"
    static let notRead = "Not given"
}

extension PartID {
    /// The same for one heading from one reading of its page to the next, so a link to it is gone to and Back returns from it.
    static func heading(_ anchor: String) -> PartID {
        var high: UInt64 = 0xcbf2_9ce4_8422_2325, low: UInt64 = 0x8422_2325_cbf2_9ce4
        for byte in anchor.utf8 {
            high = (high ^ UInt64(byte)) &* 0x100_0000_01b3
            low = (low &* 31) &+ UInt64(byte) &+ high
        }
        var uuid: uuid_t = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
        withUnsafeMutableBytes(of: &uuid) { bytes in
            bytes.storeBytes(of: high, as: UInt64.self)
            bytes.storeBytes(of: low, toByteOffset: 8, as: UInt64.self)
        }
        return PartID(UUID(uuid: uuid))
    }
}
