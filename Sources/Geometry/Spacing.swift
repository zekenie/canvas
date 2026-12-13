import CoreGraphics

/// Places down a line for things that each want one and have to keep apart, in the order they're given: what moves them least
/// in all, so those that want the same place are spread evenly about it.
public enum Spacing {
    /// The places down a shape's side that connections ending there come in at: how far apart where the side is long enough, the
    /// least they may be, and how far in from its ends. What draws them goes by it, and what plans room for them.
    public static let landings: (apart: CGFloat, least: CGFloat, corner: CGFloat) = (24, 16, 14)

    /// A place for each of `wanted`, `apart[i]` at least from the `i`th to the next, inside `range`; nil where it can't hold them.
    /// `weights`: how much more than the others each is to have what it wants, 1 for all where nil.
    public static func places(for wanted: [CGFloat], apart: [CGFloat], weights: [CGFloat]? = nil, within range: ClosedRange<CGFloat>? = nil) -> [CGFloat]? {
        guard !wanted.isEmpty, apart.count == wanted.count - 1 else { return wanted.isEmpty ? [] : nil }
        var offsets: [CGFloat] = [0]
        for step in apart { offsets.append(offsets[offsets.count - 1] + step) }
        if let range, offsets[offsets.count - 1] > range.upperBound - range.lowerBound + 1e-6 { return nil }
        // Runs of those nearer than they may be, each about the middle of what its members ask.
        var runs: [(sum: CGFloat, weight: CGFloat, count: Int)] = []
        for (index, want) in wanted.enumerated() {
            let weight = weights?[index] ?? 1
            runs.append((weight * (want - offsets[index]), weight, 1))
            while runs.count > 1, case let (last, before) = (runs[runs.count - 1], runs[runs.count - 2]), last.sum / last.weight < before.sum / before.weight {
                runs.removeLast(2)
                runs.append((before.sum + last.sum, before.weight + last.weight, before.count + last.count))
            }
        }
        let starts = runs.flatMap { Array(repeating: $0.sum / $0.weight, count: $0.count) }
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
