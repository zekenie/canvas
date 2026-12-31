import Foundation

/// Which lines of a text are still in another, in order: the longest run of them, as a diff has it. Of words it says the same.
struct LineMatch {
    /// The line of the new text each of the old is, and the other way about; nil for one that's gone, and for one that's new.
    private(set) var new: [Int?]
    private(set) var old: [Int?]

    /// Past this many lines that differ nothing is compared line by line: they're all gone, and all new.
    private static let mostCompared = 6_000

    init(from old: [String], to new: [String]) {
        self.new = Array(repeating: nil, count: old.count)
        self.old = Array(repeating: nil, count: new.count)
        var start = 0, oldEnd = old.count, newEnd = new.count
        while start < oldEnd, start < newEnd, old[start] == new[start] {
            pair(start, start)
            start += 1
        }
        while oldEnd > start, newEnd > start, old[oldEnd - 1] == new[newEnd - 1] {
            oldEnd -= 1
            newEnd -= 1
            pair(oldEnd, newEnd)
        }
        guard start < oldEnd, start < newEnd, oldEnd + newEnd - 2 * start <= Self.mostCompared else { return }
        let changes = Array(new[start..<newEnd]).difference(from: Array(old[start..<oldEnd]))
        var gone = Set<Int>(), came = Set<Int>()
        for change in changes {
            switch change {
            case .remove(let offset, _, _): gone.insert(start + offset)
            case .insert(let offset, _, _): came.insert(start + offset)
            }
        }
        for (one, other) in zip((start..<oldEnd).filter { !gone.contains($0) }, (start..<newEnd).filter { !came.contains($0) }) { pair(one, other) }
    }

    /// Where some lines of a text are in another, those of them that still are.
    static func carry(_ lines: Set<Int>, from old: String, to new: String) -> Set<Int> {
        guard !lines.isEmpty else { return [] }
        func words(_ text: String) -> [String] { SourceLines.ranges(in: text as NSString).map { (text as NSString).substring(with: NSRange($0)) } }
        let match = LineMatch(from: words(old), to: words(new))
        return Set(lines.compactMap { match.new.indices.contains($0) ? match.new[$0] : nil })
    }

    private mutating func pair(_ old: Int, _ new: Int) {
        self.new[old] = new
        self.old[new] = old
    }

    /// Where in the new text what was in `range` of the old may be: between the nearest lines before it and after it that are still there.
    func gap(around range: Range<Int>) -> Range<Int> {
        let before = new[..<range.lowerBound].last { $0 != nil } ?? nil, after = new[range.upperBound...].first { $0 != nil } ?? nil
        return (before.map { $0 + 1 } ?? 0)..<(after ?? old.count)
    }

    /// Where the lines in `range` are, one after another; nil where one is gone or something came between.
    func whole(_ range: Range<Int>) -> Range<Int>? {
        guard let first = range.first, let start = new[first] else { return nil }
        return range.allSatisfy { new[$0] == start + $0 - first } ? start..<start + range.count : nil
    }
}
