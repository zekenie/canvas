/// Words looked for as they read, in texts folded as Find folds them (`FoldedText`: case, diacritics and width), and besides:
/// any run of white space is one space, curly quotes and apostrophes are straight ones, and a no-break hyphen or an en dash is
/// a hyphen. No typo is forgiven (`TextSearch` is what forgives one). Pure and `Sendable`.
public struct ReadingPhrase: Sendable {
    /// Where the words are in a text: its UTF-16 units, covering whole characters, and whether they stand there as whole words.
    public struct Place: Hashable, Sendable {
        public let range: Range<Int>
        public let isWholeWords: Bool
    }

    private let units: [UInt16]

    /// The words asked for, the white space round them dropped; nil for none.
    public init?(_ words: String) {
        units = ReadingPhrase.read(FoldedText(words)).units
        if units.isEmpty { return nil }
    }

    /// Every place the words are in `text` (`folded` is it, folded), in order, overlapping ones too. A place that would take
    /// only part of a character (half a ligature, a letter without the rest of its character) is none.
    public func places(in folded: FoldedText, of text: String) -> [Place] {
        let read = ReadingPhrase.read(folded)
        guard read.units.count >= units.count else { return [] }
        var boundaries: Set<Int>?
        var found: [Place] = []
        for start in 0...(read.units.count - units.count) where read.units[start..<(start + units.count)].elementsEqual(units) {
            let lower = read.sources[start], upper = read.sources[start + units.count - 1] + 1
            if let sources = folded.sources {
                // Folded to more units than one (ß, ﬁ): a place starts and ends between characters, not inside one.
                if lower > 0, sources.starts[lower] == sources.starts[lower - 1] { continue }
                if upper < folded.units.count, sources.starts[upper] == sources.starts[upper - 1] { continue }
            }
            let range = folded.original(lower..<upper)
            if boundaries == nil {
                var offset = 0, offsets: Set<Int> = [0]
                for character in text {
                    offset += character.utf16.count
                    offsets.insert(offset)
                }
                boundaries = offsets
            }
            guard let boundaries, boundaries.contains(range.lowerBound), boundaries.contains(range.upperBound) else { continue }
            let isWhole = folded.units.withUnsafeBufferPointer {
                TextSearch.isWordBoundary($0, lower) && TextSearch.isWordBoundary($0, upper)
            }
            found.append(Place(range: range, isWholeWords: isWhole))
        }
        return found
    }

    /// How alike `folded` is to the words, 0 to 1, by the pairs of letters the two share: what ranks a hint's lines when the
    /// words are in none.
    public func likeness(to folded: FoldedText) -> Double {
        let other = ReadingPhrase.read(folded).units
        guard units.count > 1, other.count > 1 else { return 0 }
        var pairs: [UInt32: Int] = [:]
        for i in 1..<units.count { pairs[UInt32(units[i - 1]) << 16 | UInt32(units[i]), default: 0] += 1 }
        var shared = 0
        for i in 1..<other.count {
            let pair = UInt32(other[i - 1]) << 16 | UInt32(other[i])
            if let left = pairs[pair], left > 0 {
                pairs[pair] = left - 1
                shared += 1
            }
        }
        return Double(2 * shared) / Double(units.count + other.count - 2)
    }

    /// The folded units as they read, and where each was among them: none of the white space at either end, one space for each
    /// run of it, and one mark for the quotes, apostrophes and hyphens that read alike.
    private static func read(_ folded: FoldedText) -> (units: [UInt16], sources: [Int]) {
        var units: [UInt16] = [], sources: [Int] = []
        var space: Int?
        for (index, unit) in folded.units.enumerated() {
            if unit == 0x20 {
                if !units.isEmpty, space == nil { space = index }
                continue
            }
            if let at = space {
                units.append(0x20)
                sources.append(at)
                space = nil
            }
            units.append(alike(unit))
            sources.append(index)
        }
        return (units, sources)
    }

    private static func alike(_ unit: UInt16) -> UInt16 {
        switch unit {
        case 0x2018, 0x2019, 0x201A, 0x201B, 0x2032: 0x27
        case 0x201C, 0x201D, 0x201E, 0x201F, 0x2033: 0x22
        case 0x2010, 0x2011, 0x2013: 0x2D
        default: unit
        }
    }
}
