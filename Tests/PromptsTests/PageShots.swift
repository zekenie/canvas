import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CoreGraphics
import Foundation
import Geometry
import Prompts
import Selection
import TestKit

/// The board as it looks, at 2x, written to `PROMPT_SHOTS` in both appearances.
@MainActor private func picture(_ h: EditorHarness, _ name: String, _ size: CGSize, dark: Bool = true) throws {
    h.editor.undoHistory.seal()
    try shoot(renderBitmap(h.editor, size: size, scale: 2, dark: dark), name)
    if !dark { return }
    try shoot(renderBitmap(h.editor, size: size, scale: 2, dark: false), "\(name)-light")
}

/// The board of the walkthrough: a skill, its page naming `examples.md` beside it.
@MainActor private func walked(_ said: String = "# Commit messages\n\nSay why the change was made before what it does.\n\n- Before writing, read [examples.md](examples.md)\n",
                                 in size: CGSize = CGSize(width: 640, height: 300)) throws -> (h: EditorHarness, skill: ShapeID, main: ShapeID) {
    let h = try promptHarness()
    let skill = h.skill("commit-message", at: CGRect(origin: CGPoint(x: 40, y: 60), size: size))
    let main = h.file("SKILL.md", "---\nname: commit-message\ndescription: Writes commit messages.\n---\n" + said, in: skill, at: CGPoint(x: 64, y: 100))
    return (h, skill, main)
}

@MainActor let pageShotTests = Suite("Page pictures", [
    test("Links") {
        guard shotsFolder != nil else { return }
        let (h, skill, main) = try walked()
        let file = h.file("examples.md", "# Good ones\n\nMatch how these sound.\n", in: skill, at: CGPoint(x: 520, y: 100))
        try picture(h, "link", CGSize(width: 900, height: 480))
        // The pointer's on the pill: its file lights.
        h.editor.selectedShapeIDs = [main]
        if let pill = h.editor.shapeParts(of: main).first(where: { $0.lights == [file] && $0.role != .connection }) {
            h.editor.selectedShapeIDs = []
            h.move(to: CGPoint(x: pill.rect.midX, y: pill.rect.midY))
            try picture(h, "link-pointed", CGSize(width: 900, height: 480))
            h.move(to: CGPoint(x: 800, y: 440))
        }
        h.editor.selectedShapeIDs = [main]
        if let arrow = h.editor.shapeParts(of: main).first(where: { $0.role == .connection }) {
            h.editor.focusPart(arrow.id, of: main)
            try picture(h, "link-arrow-selected", CGSize(width: 900, height: 480))
        }
    },
    test("Every way of naming a file") {
        guard shotsFolder != nil else { return }
        let (h, skill, _) = try walked("""
        When landing, read [trailers.md › On main](trailers.md#on-main).

        - Run `scripts/condense.py` first
        - Read [../canvas/query.md](../canvas/query.md)
        - Before writing, read [examples.md](examples.md)
        - And [gone.md](gone.md)
        """)
        h.file("trailers.md", "# Trailers\n\n## On main\n\nThe commit names its session.\n", in: skill, at: CGPoint(x: 520, y: 100))
        h.file("scripts/condense.py", "#!/usr/bin/env python3\nimport json, sys\n", in: skill, at: CGPoint(x: 520, y: 300))
        try picture(h, "links-kinds", CGSize(width: 900, height: 560))
    },
    test("Arrows round a card in the way") {
        guard shotsFolder != nil else { return }
        let (h, skill, _) = try walked("Read [far.md](far.md) and [under.md](under.md).\n")
        h.file("near.md", "In the way.\n\nA second line of it.\n\nAnd a third.\n", in: skill, at: CGPoint(x: 520, y: 80))
        h.file("far.md", "# Far\n", in: skill, at: CGPoint(x: 1000, y: 100))
        h.file("under.md", "# Under\n", in: skill, at: CGPoint(x: 64, y: 340))
        try picture(h, "arrows-round", CGSize(width: 1500, height: 520))
    },
    test("Arrows, close up") {
        guard shotsFolder != nil else { return }
        // A tall climb to an empty file across the room a new file is given, the file at rest, pointed at and selected.
        let said = "# Commit messages\nSay why the change was made before what it does.\n\n## First line\n- One sentence, what changed\n\n## Body\n- What started it, and what was ruled out\n- Before writing, read [examples.md](examples.md)\n\n## Landing on main\nEnd with the lines in [trailers.md](trailers.md)\n"
        let (h, skill, main) = try walked(said, in: CGSize(width: 990, height: 460))
        let size = CGSize(width: 420, height: 100)
        let room = try require(h.editor.transact { $0.freeSpot(for: size, in: skill, beside: main) })
        let empty = h.file("examples.md", "", in: skill, at: room.origin)
        h.file("trailers.md", "Session: and its folder.\nThen Co-Authored-By, always last.\n", in: skill, at: CGPoint(x: room.minX + 30, y: room.minY + 190))
        let view = CGSize(width: 1070, height: 560)
        try picture(h, "close-rest", view)
        h.move(to: CGPoint(x: room.minX + 60, y: room.minY + 20))
        try picture(h, "close-pointed", view)
        h.editor.selectedShapeIDs = [empty]
        try picture(h, "close-selected", view)
        h.move(to: CGPoint(x: 1000, y: 550))
        h.editor.selectedShapeIDs = [main]
        try picture(h, "close-page-selected", view)
        h.editor.selectedShapeIDs = []
        h.editor.camera = Camera(origin: .zero, zoom: 0.5)
        try picture(h, "close-half", CGSize(width: 520, height: 280))
        h.editor.camera = Camera(origin: CGPoint(x: room.minX - 175, y: room.minY - 40), zoom: 2)
        try picture(h, "close-double", CGSize(width: 700, height: 500))
    },
    test("Arrows in a crowd") {
        guard shotsFolder != nil else { return }
        let names = ["building", "wording", "joining", "counting", "sorts", "teaching", "asking", "saying", "pointing"]
        let named: [(String, [Int])] = [("Check the app", []), ("The loop", [0]), ("The one idea", []), ("Titles are names", [1, 2, 3]), ("Writing", [0, 1, 2, 4, 5]), ("A complete example", []),
                                        ("Reading the board", [2, 3, 6, 7]), ("Looking at the board", []), ("What will bite you", [1]), ("Reference", Array(0..<9))]
        let said = named.map { title, files in "## \(title)\n" + files.map { "Read [\(names[$0]).md](reference/\(names[$0]).md).\n" }.joined() + String(repeating: "More of it.\n", count: 6) }.joined(separator: "\n")
        let h = try promptHarness()
        let skill = h.skill("canvas", at: CGRect(x: 40, y: 60, width: 824, height: 560))
        h.file("SKILL.md", "---\nname: canvas\ndescription: Draws on a board.\n---\n" + said, in: skill, at: CGPoint(x: 64, y: 116))
        var files: [ShapeID] = []
        for (at, name) in names.enumerated() {
            let file = h.file("reference/\(name).md", "# \(name)\n", in: skill, at: CGPoint(x: 64 + 420 + 72, y: 116 + CGFloat(at) * 48))
            h.editor.transact { $0.update(file, as: SkillFile.self) { $0.props.fold = .line; $0.props.frame.size = SkillSpace.line } }
            files.append(file)
        }
        let view = CGSize(width: 880, height: 640)
        try picture(h, "crowd", view)
        h.move(to: CGPoint(x: 700, y: 116 + 48 * 2 + 18))
        try picture(h, "crowd-pointed", view)
    },
    test("Small things of a skill") {
        guard shotsFolder != nil else { return }
        // A description cut short, headings folded, a file folded and one opened, one that was read, and one that asks something over the next.
        let long = (0..<3).map { "## Part \($0)\n" + String(repeating: "More of it.\n", count: 25) }.joined(separator: "\n")
        let (h, skill, main) = try walked("Read [good.md](good.md) and [more.md](more.md).\n\n" + long, in: CGSize(width: 990, height: 420))
        h.editor.transact { $0.update(main, as: SkillFile.self) { $0.props.text = $0.props.text.replacingOccurrences(of: "Writes commit messages.", with: "Writes commit messages that lead with why, so what started the change, what was decided and what was ruled out. Use when landing a change on main, or when asked for a message.") } }
        let good = h.file("good.md", "## Good ones\nMatch how these sound.\n\n## Others\nLess so.\n", in: skill, at: CGPoint(x: 556, y: 100))
        let more = h.file("more.md", "## More\nOf it.\n", in: skill, at: CGPoint(x: 556, y: 210))
        h.editor.transact {
            $0.update(good, as: SkillFile.self) { $0.props.fold = .opened }
            $0.update(more, as: SkillFile.self) { $0.props.fold = .line; $0.props.frame.size = SkillSpace.line }
        }
        let asks = h.file("asks.md", "Match how these sound.\n", in: skill, at: CGPoint(x: 556, y: 290))
        h.file("next.md", "Session: and its folder.\n", in: skill, at: CGPoint(x: 556, y: 380))
        h.editor.promptBoard?.say(CardNotice("Changed in the folder", choices: [.init("mine", "Keep Mine"), .init("theirs", "Keep Theirs")]), of: asks)
        h.editor.promptBoard?.say(reading: [good], by: ShapeID())
        try picture(h, "small", CGSize(width: 1070, height: 520))
    },
    test("When something's off") {
        guard shotsFolder != nil else { return }
        let h = try promptHarness()
        let skill = h.skill("commit-message", at: CGRect(x: 20, y: 20, width: 1360, height: 640))
        h.file("SKILL.md", "---\nname: commit-message\ndescription: Writes commit messages.\n---\n# Commit messages\n", in: skill, at: CGPoint(x: 44, y: 80))
        h.file("trailers.md", "Session: and its folder.", in: skill, at: CGPoint(x: 520, y: 80))
        let good = h.file("examples.md", "# Good ones\n\nMatch how these sound.\n- Match their length too.", in: skill, at: CGPoint(x: 520, y: 200))
        h.editor.promptBoard?.say(newLines: [3], of: good)
        let both = h.file("tones.md", "# Good ones\n\nMatch how these sound, and\n", in: skill, at: CGPoint(x: 960, y: 80))
        h.editor.promptBoard?.say(CardNotice("Also changed in the folder", choices: [.init("mine", "Keep Mine"), .init("theirs", "Keep Theirs")]), of: both)
        h.editor.promptBoard?.say(reading: [both], by: ShapeID())
        h.asset("condense.py", FileAsset(size: 11_264, hash: "x", mode: 0o755, firstLines: "#!/usr/bin/env python3\nimport json, sys\n…"), in: skill, at: CGPoint(x: 44, y: 300))
        let bytes = drawing(CGSize(width: 180, height: 50), on: .systemBlue) {
            NSColor.systemYellow.setFill()
            NSBezierPath(rect: CGRect(x: 90, y: 0, width: 90, height: 50)).fill()
        }.representation(using: .png, properties: [:])!
        h.asset("before-after.png", FileAsset(size: bytes.count, hash: "y", mode: 0o644, base64: bytes.base64EncodedString()), in: skill, at: CGPoint(x: 520, y: 380))
        h.asset("fonts.bin", FileAsset(size: 48_000, hash: "z", mode: 0o644), in: skill, at: CGPoint(x: 960, y: 300))
        let long = "## Check the app\n" + String(repeating: "word word word\n", count: 40) + "## The loop\n" + String(repeating: "word word word\n", count: 30)
        h.file("long.md", long, in: skill, at: CGPoint(x: 44, y: 480))
        try picture(h, "off", CGSize(width: 1400, height: 680))
    },
])

