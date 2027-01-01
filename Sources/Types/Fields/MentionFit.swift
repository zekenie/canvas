import AppKit
import Canvas
import Mentions

// Mention text on one line of a given width: as much of it as fits, a pill the line is too short for cut with `…` where string drawing would
// leave all of it out. What a note's rows, its card and the panel's form lay their values out by.

/// Mention text fitted to a line.
public struct FittedMentions: Equatable, Sendable {
    /// What the line draws: the text, cut after the last pill there is room for.
    public var text: MentionText
    /// What its pills say, where the last is cut to the room; nil where each says its shape's name.
    public var names: [String]?
    /// How wide that is.
    public var width: CGFloat
}

@MainActor
struct MentionFit {
    let style: MentionTextStyle
    let mentions: MentionState?

    /// The least of a name a cut pill shows before its `…`: with less room the pill is left out.
    private static let leastShown = 2

    func width(of text: MentionText, upTo width: CGFloat?) -> CGFloat { style.lineWidth(of: text, width: width, resolve: resolve) }

    /// As much of a text as fits a line `width` wide. Plain words past the end are the drawing's to cut.
    func fit(_ text: MentionText, width: CGFloat) -> FittedMentions {
        // The space a pick leaves after its pill is not drawn, nor measured: a line no wider than its pill would have no room for it.
        let text = Self.withoutSpaceAtEnd(text)
        let whole = self.width(of: text, upTo: width)
        guard whole > width else { return FittedMentions(text: text, width: whole) }
        var kept: [MentionRun] = [], names: [String] = [], x: CGFloat = 0
        for run in text.runs {
            guard case .mention(let target, let held) = run else {
                kept.append(run)
                x += self.width(of: MentionText([run]), upTo: nil)
                if x > width { break }
                continue
            }
            let name = resolve(target).appearance?.label ?? held
            let wide = self.width(of: MentionText([run]), upTo: width)
            if x + wide <= width {
                kept.append(run)
                names.append(name)
                x += wide
            } else if let short = shortened(name, of: target, toFit: width - x) {
                return FittedMentions(text: MentionText(kept + [run]), names: names + [short], width: width)
            } else {
                // No room for any of it: the words before it end the line.
                return FittedMentions(text: MentionText(kept + [.text("…")]), width: width)
            }
        }
        return FittedMentions(text: MentionText(kept), width: min(x, width))
    }

    /// As many of a list's items as fit, a comma between them and the rest counted: `@Ann, @Sam +2`. The first always, cut to the line.
    func fit(_ items: [MentionText], width: CGFloat) -> FittedMentions {
        func line(_ count: Int) -> MentionText {
            let more = items.count - count
            return Self.joined(items.prefix(count), more: more)
        }
        let gap = self.width(of: ", ", upTo: nil)
        var count = 0, x: CGFloat = 0
        // Each item measured once, as far as the line goes.
        for item in items {
            let next = x + (count > 0 ? gap : 0) + self.width(of: Self.withoutSpaceAtEnd(item), upTo: width)
            let rest = items.count - count - 1
            guard next + (rest > 0 ? self.width(of: MentionText(plain: " +\(rest)"), upTo: nil) : 0) <= width else { break }
            (count, x) = (count + 1, next)
        }
        return fit(line(max(1, count)), width: width)
    }

    private static func withoutSpaceAtEnd(_ text: MentionText) -> MentionText {
        guard case .text(let last)? = text.runs.last, last.last?.isWhitespace == true else { return text }
        let kept = String(last.reversed().drop(while: \.isWhitespace).reversed())
        return MentionText(text.runs.dropLast() + (kept.isEmpty ? [] : [.text(kept)]))
    }

    static func joined(_ items: some Sequence<MentionText>, more: Int = 0) -> MentionText {
        var runs: [MentionRun] = []
        for (place, item) in items.enumerated() { runs += (place > 0 ? [.text(", ")] : []) + withoutSpaceAtEnd(item).runs }
        return MentionText(runs + (more > 0 ? [.text(" +\(more)")] : []))
    }

    /// The fitted text as it is drawn, for a view that draws strings; a shape's render draws it by a placement.
    func string(_ fitted: FittedMentions) -> NSAttributedString {
        var place = 0
        return style.attributedString(fitted.text, width: nil) { target in
            defer { place += 1 }
            guard let names = fitted.names, place < names.count else { return resolve(target) }
            return resolve(target).called(names[place])
        }
    }

    private func resolve(_ target: PartAddress) -> MentionResolution { mentions?.resolve(target) ?? .missing }

    /// A pill's name cut with `…` so that the pill is no wider than `room`: the longest that is; nil where there is too little for one.
    private func shortened(_ name: String, of target: PartAddress, toFit room: CGFloat) -> String? {
        let resolution = resolve(target)
        func cut(_ count: Int) -> String { String(name.prefix(count)).trimmingCharacters(in: .whitespaces) + "…" }
        func width(_ count: Int) -> CGFloat {
            style.lineWidth(of: MentionText([.mention(target, label: cut(count))]), width: nil) { _ in resolution.called(cut(count)) }
        }
        var least = Self.leastShown, most = name.count - 1
        guard least <= most, width(least) <= room else { return nil }
        while least < most {
            let middle = (least + most + 1) / 2
            if width(middle) <= room { least = middle } else { most = middle - 1 }
        }
        return cut(least)
    }
}
