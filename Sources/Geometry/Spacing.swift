import CoreGraphics

/// Places down a line for things that each want one and have to keep apart, in the order they're given: what moves them least
/// in all, so those that want the same place are spread evenly about it.
public enum Spacing {
    /// A place for each of `wanted`, `apart[i]` at least from the `i`th to the next, inside `range`; nil where it can't hold them.
    public static func places(for wanted: [CGFloat], apart: [CGFloat], within range: ClosedRange<CGFloat>? = nil) -> [CGFloat]? {
        guard !wanted.isEmpty, apart.count == wanted.count - 1 else { return wanted.isEmpty ? [] : nil }
        var offsets: [CGFloat] = [0]
        for step in apart { offsets.append(offsets[offsets.count - 1] + step) }
        if let range, offsets[offsets.count - 1] > range.upperBound - range.lowerBound + 1e-6 { return nil }
        // Runs of those nearer than they may be, each about the middle of what its members ask.
        var runs: [(sum: CGFloat, count: Int)] = []
        for (want, offset) in zip(wanted, offsets) {
            runs.append((want - offset, 1))
            while runs.count > 1, case let (last, before) = (runs[runs.count - 1], runs[runs.count - 2]),
                  last.sum / CGFloat(last.count) < before.sum / CGFloat(before.count) {
                runs.removeLast(2)
                runs.append((before.sum + last.sum, before.count + last.count))
            }
        }
        let starts = runs.flatMap { Array(repeating: $0.sum / CGFloat($0.count), count: $0.count) }
        return zip(starts, offsets).map { start, offset in
            guard let range else { return start + offset }
            return max(range.lowerBound, min(range.upperBound - offsets[offsets.count - 1], start)) + offset
        }
    }

    /// Which of `places` (top to bottom) each of `wanted` has, `apart` at least between two; nil where there are too few.
    public static func places(for wanted: [CGFloat], among places: [CGFloat], apart: CGFloat) -> [Int]? {
        guard let first = wanted.first else { return [] }
        guard wanted.count <= places.count else { return nil }
        func off(_ want: CGFloat, _ place: CGFloat) -> CGFloat { (place - want) * (place - want) }
        // What it costs to have the last one so far at each place, and where the one before it is then.
        var costs = places.map { off(first, $0) }, before: [[Int]] = []
        for want in wanted.dropFirst() {
            var next = Array(repeating: CGFloat.infinity, count: places.count), from = Array(repeating: 0, count: places.count)
            var best: Int?, reached = 0
            for (index, place) in places.enumerated() {
                while places[reached] <= place - apart + 1e-6 {
                    if costs[reached] < best.map({ costs[$0] }) ?? .infinity { best = reached }
                    reached += 1
                }
                guard let best else { continue }
                (next[index], from[index]) = (costs[best] + off(want, place), best)
            }
            costs = next
            before.append(from)
        }
        guard var at = costs.indices.min(by: { costs[$0] < costs[$1] }), costs[at].isFinite else { return nil }
        var found = [at]
        for from in before.reversed() {
            at = from[at]
            found.append(at)
        }
        return found.reversed()
    }
}
