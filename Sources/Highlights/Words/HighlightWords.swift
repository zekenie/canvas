import Canvas
import Find
import Neighbors
import Topology

/// What a highlight is called where it can't be pointed at: on the label at the view's edge, and to VoiceOver.
@MainActor
enum HighlightWords {
    /// "Highlighted total in orders: where the money is added up. Pointed to by 3", said as it comes.
    static func said(_ highlight: Highlight, in editor: CanvasEditor) -> String {
        let names = highlight.targets.compactMap { target -> String? in
            guard editor.file.record(target.shape) != nil else { return nil }
            if case .words(let words)? = target.part { return "“\(words.words)” in \(name(of: target, in: editor))" }
            return name(of: target, in: editor)
        }
        let led = [("points to", highlight.reach?.down), ("pointed to by", highlight.reach?.up)].compactMap { way, found in
            found.flatMap { $0.things.isEmpty ? nil : "\(way) \($0.things.count)" }
        }.joined(separator: ", ")
        return "Highlighted \(names.joined(separator: ", "))\(highlight.words.map { ": \($0)" } ?? "")\(led.isEmpty ? "" : ". \(led.prefix(1).uppercased())\(led.dropFirst())")"
    }

    /// What a target is called: a row with its shape ("total in orders"), an arrow by the words on it, else by its ends ("orders → customers").
    static func name(of target: HighlightTarget, in editor: CanvasEditor) -> String {
        if target.part == nil, let edge = editor.arrow(target.shape) {
            if let words = editor.accessibleDescription(of: target.shape)?.value { return words }
            if let from = editor.accessibleName(of: PartAddress(edge.source, part: edge.sourcePart)),
               let to = editor.accessibleName(of: PartAddress(edge.target, part: edge.targetPart)) { return "\(from) → \(to)" }
        }
        return editor.accessibleName(of: target.address) ?? editor.accessibleName(of: PartAddress(target.shape)) ?? ""
    }
}

extension CanvasEditor {
    /// What an arrow is between; nil for a shape that isn't one: a note that mentions another, or a reference, carries an edge of its own too.
    func arrow(_ id: ShapeID) -> Edge? { topology?.edges(carriedBy: id).first { $0.isConnection && $0.source != id && $0.target != id } }
}
