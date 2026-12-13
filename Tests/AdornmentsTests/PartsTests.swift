import Adornments
import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Geometry
import Selection
import TestKit

// The parts of a label: values said after its text, each with words in inks, a place of its own, and an id its plugin knows it by. A tab
// shows as many as it has room for and `+n ›` for the rest; they never count in how wide a shape must be for its title to show whole; a
// tab turned down its edge says its title alone, and so does a skeleton's; a part is lit by the look its plugin gives it, is a spot by its id,
// and is pressed before the button it is on.

private func part(_ id: Int, _ name: String, _ value: String, gap: CGFloat = 10, worked: Bool = false, ownName: Int? = nil) -> AdornmentPart {
    let words = [AdornmentPart.Word(name, ink: .name, id: ownName.map { AdornmentPartID($0) })]
        + (worked ? [.init("=", ink: .mark, gap: 5), .init(value, ink: .value, gap: 3)] : [.init(value, ink: .value, gap: 5)])
    return AdornmentPart(AdornmentPartID(id), words: words, gap: gap, spoken: "\(name), \(value)")
}

private let more = AdornmentPartID("more")

/// A box the tab's words and two parts fit in, in the view.
private let wide = CGRect(x: 20, y: 100, width: 370, height: 120)

private func values(_ parts: [AdornmentPart], unseen: Int = 0) -> AdornmentValues {
    AdornmentValues(parts, more: more, unseen: unseen)
}

private let threeParts = [part(1, "points", "24", worked: true), part(2, "capacity", "22"), part(3, "owner", "Dana Whitfield")]

private func request(_ width: CGFloat, _ height: CGFloat, _ item: AdornmentLayout.Item) -> AdornmentLayout.TabRequest {
    AdornmentLayout.TabRequest(shape: CGRect(x: 0, y: 0, width: width, height: height), item: item)
}

/// A tab 120 wide before its three parts of 60.
private let tabWithParts = AdornmentLayout.Item(.onTopEdge, width: 120, isText: true,
                                                parts: AdornmentLayout.PartsRoom(widths: [60, 60, 60], rest: 26))

/// The tab's parts as its shape has them, in view points through the camera.
@MainActor private func tabParts(_ h: EditorHarness, _ id: ShapeID) -> [AdornmentFrame.Part] {
    h.editor.adornmentFrames(of: id).first { $0.adornment == .of(Banner.self) }?.parts ?? []
}

@MainActor private func lobby(_ parts: [AdornmentPart], unseen: Int = 0) -> Contributor {
    everyShape(Banner.self) { _ in AdornmentLabel("Lobby").following(values(parts, unseen: unseen)) }
}

/// Which parts a look is given, and to which it gives a red box.
@MainActor private final class Lit {
    var ids: Set<Int> = []
}

@MainActor private func lights(_ lit: Lit) -> Contributor {
    Contributor(id: "lights") { r in
        r.adornmentPartLooks { _, _, part, _ in
            guard let id = part.base.base as? Int, lit.ids.contains(id) else { return nil }
            return AdornmentPartLook(fill: CGColor(red: 1, green: 0, blue: 0, alpha: 1), ink: CGColor(red: 0, green: 1, blue: 0, alpha: 1))
        }
    }
}

@MainActor let partsLayoutTests = Suite("The parts of a label, laid out", [
    test("the quiet ink of a part's name follows the appearance, however the label was first drawn") {
        for dark in [false, true] {
            let label = AdornmentLabel("Ride").tinted(AdornmentTint(tintColor, ink: .labelColor, style: .light)).following(values(threeParts))
            /// The board laid out for the first time in an appearance, then drawn in the one it is now.
            @MainActor func board(firstDark: Bool) throws -> (picture: NSBitmapImageRep, frame: CGRect) {
                var made: Result<(h: EditorHarness, box: ShapeID, frame: CGRect), any Error>?
                NSAppearance(named: firstDark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance { MainActor.assumeIsolated { made = Result { try tintedBoard(label) } } }
                let board = try require(made).get()
                return (render(board.h, dark: dark), board.frame)
            }
            let switched = try board(firstDark: !dark), now = switched.picture, then = try board(firstDark: dark).picture
            for x in stride(from: switched.frame.minX, to: switched.frame.maxX, by: 1) {
                for y in stride(from: switched.frame.minY, to: switched.frame.maxY, by: 1) where pixel(now, at: CGPoint(x: x, y: y)) != pixel(then, at: CGPoint(x: x, y: y)) {
                    return expect(false, "drawn as it was before the switch at \(x), \(y)")
                }
            }
        }
    },
    test("the parts that fit show, each but the last with room for the rest after it, and the rest after them where it fits") {
        let room = AdornmentLayout.PartsRoom(widths: [60, 60, 60], rest: 26)
        expect(AdornmentLayout.partsShown(room, in: 200) == (3, false, 180), "all of them: the last needs none for the rest")
        expect(AdornmentLayout.partsShown(room, in: 170) == (2, true, 146), "two and the rest")
        expect(AdornmentLayout.partsShown(room, in: 130) == (1, true, 86), "one and the rest")
        expect(AdornmentLayout.partsShown(room, in: 80) == (0, true, 26), "none, and the rest alone")
        expect(AdornmentLayout.partsShown(room, in: 20) == (0, false, 0), "no room for even that")
        expect(AdornmentLayout.partsShown(AdornmentLayout.PartsRoom(widths: [60], rest: 30, alwaysRest: true), in: 10) == (1, true, 90), "a pill says the rest whatever room it has")
        expect(AdornmentLayout.partsShown(AdornmentLayout.PartsRoom(widths: [], rest: 26), in: 100) == (0, false, 0), "nothing to say")
        expect(AdornmentLayout.partsShown(AdornmentLayout.PartsRoom(widths: [14, 16], rest: 26), in: 30) == (2, false, 30), "a last part shorter than the rest is no reason to leave out those before it")
    },
    test("a tab is as long as its text and the parts that fit; the text is cut before the parts show, never for them") {
        let on = { (width: CGFloat) in AdornmentLayout.tabs([request(width, 120, tabWithParts)]) }
        func flat(_ length: CGFloat) -> AdornmentLayout.Tab { AdornmentLayout.Tab(frame: CGRect(x: 10, y: -9, width: length, height: 18), isTurned: false) }
        expectEqual(on(400), [flat(300)], "room for all")
        expectEqual(on(300), [flat(266)], "two and the rest, in the 286 after the inset")
        expectEqual(on(150), [flat(120)], "the text whole, no room for the parts")
        expectEqual(on(100), [flat(86)], "the text cut short, and no part")
        expectEqual(AdornmentLayout.tabs([request(100, 120, AdornmentLayout.Item(.onTopEdge, width: 120, isText: true))]), [flat(86)], "as a tab with none is")
    },
    test("a tab is placed by its text: what one says after it never moves or cuts a tab it meets, and grows only as far as that one") {
        func item(_ width: CGFloat, parts: Bool) -> AdornmentLayout.Item {
            AdornmentLayout.Item(.onTopEdge, width: width, isText: true, parts: parts ? AdornmentLayout.PartsRoom(widths: [60, 60, 60], rest: 26) : nil)
        }
        func at(_ x: CGFloat, _ width: CGFloat, _ item: AdornmentLayout.Item) -> AdornmentLayout.TabRequest {
            AdornmentLayout.TabRequest(shape: CGRect(x: x, y: 0, width: width, height: 120), item: item)
        }
        // A frame 600 wide and one inside it, 200 along, whose top edges meet.
        let bare = AdornmentLayout.tabs([at(0, 600, item(80, parts: false)), at(200, 200, item(150, parts: false))])
        let valued = AdornmentLayout.tabs([at(0, 600, item(80, parts: true)), at(200, 200, item(150, parts: true))])
        expectEqual(valued.map { $0?.frame.minX }, bare.map { $0?.frame.minX }, "where each begins")
        expectEqual(bare[1]?.frame, CGRect(x: 210, y: -9, width: 150, height: 18))
        expectEqual(valued[1]?.frame, CGRect(x: 210, y: -9, width: 176, height: 18), "its text whole, and the rest after it: no room for a value")
        // The outer one has from 90 to the inner one's 210, less the spacing: one part and the rest.
        expectEqual(valued[0]?.frame, CGRect(x: 10, y: -9, width: 80 + 86, height: 18))
        // One turned down its edge beside it stops it too.
        let turned = AdornmentLayout.tabs([at(0, 600, item(80, parts: true)), AdornmentLayout.TabRequest(shape: CGRect(x: 150, y: -60, width: 30, height: 400), item: item(200, parts: true))])
        expectEqual(turned[1]?.isTurned, true)
        expect((turned[0]?.frame.maxX ?? .infinity) < 141, "clear of it: \(String(describing: turned[0]))")
    },
    test("a tab never makes its shape wider for its parts") {
        let bare = AdornmentLayout.Item(.onTopEdge, width: 120, isText: true)
        expectEqual(AdornmentLayout.leastWidth(of: [tabWithParts]), AdornmentLayout.leastWidth(of: [bare]))
        expectEqual(AdornmentLayout.extent(of: [tabWithParts], in: 200), AdornmentLayout.extent(of: [bare], in: 200))
    },
    test("a tab turned down its edge says its text alone") {
        let turned = AdornmentLayout.tabs([request(40, 400, tabWithParts)])
        expectEqual(turned, [AdornmentLayout.Tab(frame: CGRect(x: -9, y: 10, width: 18, height: 120), isTurned: true)])
    },
])

@MainActor let partsTests = Suite("The parts of a label, on a board", [
    test("a tab says its parts after its text, each in a place of its own: its words, its box, and a word of its own, which is a place too") {
        let parts = [part(1, "points", "24", worked: true, ownName: 11), part(2, "capacity", "22")]
        let h = try adornedHarness([lobby(parts)])
        let box = h.add(Box(wide))
        let tab = try require(h.editor.adornmentFrames(of: box).first { $0.adornment == .of(Banner.self) })
        expectEqual(tab.parts.map(\.id), [AdornmentPartID(1), AdornmentPartID(2)])
        expectEqual(tab.parts.map(\.spoken), ["points, 24", "capacity, 22"])
        expect(tab.parts.allSatisfy { tab.rect.contains($0.rect) && !$0.isMore }, "inside the tab")
        let first = tab.parts[0], second = tab.parts[1]
        expect(second.rect.minX > first.rect.maxX, "in order")
        expectEqual(first.words.map(\.ink), [.name, .mark, .value])
        expectEqual(first.words.map(\.id), [AdornmentPartID(11), nil, nil], "the name is a place of its own, the value is the part's")
        expect(first.words[0].rect.maxX < first.words[2].rect.minX, "the name before its value")
        expect(first.rect == first.words[1].rect.union(first.words[2].rect),
               "the box holds the `=` and the value, and not the name: \(first.rect) \(first.words.map(\.rect))")
        expectEqual(first.wordsSize, 11)
        // 10 points between what comes before, 5 and 3 inside; a word's box stands out 3 to each side of it.
        expectClose(second.words[0].rect.minX - first.words[2].rect.maxX, 10 - 6, within: 0.01)
        expectClose(first.words[1].rect.minX - first.words[0].rect.maxX, 5 - 6, within: 0.01)
        expectClose(first.words[2].rect.minX - first.words[1].rect.maxX, 3 - 6, within: 0.01)
    },
    test("what doesn't fit is `+n ›`, a part that stands for the rest; the text stays whole") {
        let h = try adornedHarness([lobby(threeParts)])
        let box = h.add(Box(CGRect(x: 100, y: 100, width: 220, height: 120)))
        let frames = h.editor.adornmentFrames(of: box)
        let tab = try require(frames.first { $0.adornment == .of(Banner.self) })
        let shown = tab.parts.filter { !$0.isMore }, rest = try require(tab.parts.last)
        expect(shown.count < threeParts.count, "some are left out")
        expectEqual(rest.isMore, true)
        expectEqual(rest.id, more)
        expectEqual(rest.spoken, "\(threeParts.count - shown.count) more")
        expectEqual(rest.words.map(\.text), ["+\(threeParts.count - shown.count) ›"])
        expect(tab.rect.maxX <= 100 + 220 - 4 + 0.01, "inside what the edge leaves it")
        let narrow = h.add(Box(CGRect(x: 100, y: 300, width: 90, height: 120)))
        let alone = h.editor.adornmentFrames(of: narrow).first { $0.adornment == .of(Banner.self) }
        expectEqual(alone?.parts.count, 0, "the text is cut short: no part, and not the rest")
    },
    test("zoomed out, a tab says its text alone, as does a skeleton's") {
        let h = try adornedHarness([lobby(threeParts)])
        let box = h.add(Box(world(boxFrame, atZoom: 0.3)))
        h.editor.camera = Camera(origin: .zero, zoom: 0.3)
        let tab = try require(h.editor.adornmentFrames(of: box).first)
        expectEqual(tab.parts.count, 0)
        expectEqual(tab.label.valuesAfter == nil, true)
        h.editor.camera = Camera(origin: .zero, zoom: 0.35)
        expectEqual(try require(h.editor.adornmentFrames(of: box).first).parts.isEmpty, false, "in full they are there")
    },
    test("a tab keeps its size on screen: its parts stand as far apart in world units as the zoom says") {
        let h = try adornedHarness([lobby(threeParts)])
        let box = h.add(Box(CGRect(x: 0, y: 0, width: 800, height: 400)))
        h.editor.camera = Camera(origin: .zero, zoom: 1)
        let at1 = tabParts(h, box)
        h.editor.camera = Camera(origin: .zero, zoom: 0.5)
        let at2 = tabParts(h, box)
        expectEqual(at2.map(\.wordsSize), [22, 22, 22])
        expectClose(at2[0].rect.width, at1[0].rect.width * 2, within: 0.01)
    },
    test("a part is lit by the look its plugin gives it, and nothing else is drawn: the box, and the value in the look's ink") {
        let lit = Lit()
        let h = try adornedHarness([lobby(threeParts), lights(lit)])
        let box = h.add(Box(wide))
        let before = render(h)
        lit.ids = [2]
        h.editor.setNeedsDisplay()
        let after = render(h)
        let rect = h.editor.camera.toView(try require(tabParts(h, box).first { $0.id == AdornmentPartID(2) }).rect)
        let box2 = rect.insetBy(dx: -1, dy: -1).integral
        expect(changedPixels(before, after, in: box2) > 100, "the part's box is filled")
        let outside = changedPixels(before, after, in: wholeView) - changedPixels(before, after, in: box2)
        expectEqual(outside, 0, "nowhere else")
        let corner = CGPoint(x: rect.minX + 1, y: rect.midY - 6)
        let there = pixel(after, at: corner)
        expect(there[0] > 230 && there[1] < 60, "red where the box is: \(there)")
    },
    test("the rect of a tab's text is its rect less what follows it, which is where its title is found and lit") {
        let h = try adornedHarness([lobby(threeParts)]), bare = try adornedHarness([lobby([])])
        let tab = try require(h.editor.adornmentFrames(of: h.add(Box(wide))).first { $0.adornment == .of(Banner.self) })
        let alone = try require(bare.editor.adornmentFrames(of: bare.add(Box(wide))).first { $0.adornment == .of(Banner.self) })
        expectEqual(alone.textRect, alone.rect, "none follow it")
        expectEqual(tab.textRect, alone.rect, "the tab it would be")
        expect(tab.rect.width > alone.rect.width + 100, "longer by its parts")
    },
    test("a pill says the whole of its parts, however long: none is cut off at the widest a text may be") {
        let long = part(1, "a name as long as one may be", String(repeating: "8", count: 40), gap: 0)
        let h = try adornedHarness([TethersPlugin(), everyShape(Lead.self, id: "leads") { _ in AdornmentLabel.saying(values([long], unseen: 2)).tinted(lightTint) }])
        let tether = h.add(Tether(from: CGPoint(x: 0, y: 100), to: CGPoint(x: 1200, y: 100)))
        let pill = try require(h.editor.adornmentFrames(of: tether).first)
        expect(pill.rect.width > 240, "past the widest of a text: \(pill.rect)")
        expectEqual(pill.parts.map(\.isMore), [false, true])
        expectEqual(pill.parts.map(\.spoken), ["\(long.words[0].text), \(long.words[1].text)", "2 more"])
        for part in pill.parts { expect(pill.rect.contains(part.rect), "in the pill: \(part.rect)") }
    },
    test("where a pill has no room for its values but for a dot, the dot stands for them: a part, named by them all") {
        let label = AdornmentLabel.saying(values([part(1, "hours", "4", gap: 0)], unseen: 1)).tinted(lightTint)
            .narrowing(to: [AdornmentLabel.mark(.dot).tinted(lightTint).standing(for: more, spoken: "hours, 4, 1 more")])
        let h = try adornedHarness([TethersPlugin(), everyShape(Lead.self, id: "leads") { _ in label }])
        let tether = h.add(Tether(from: CGPoint(x: 0, y: 100), to: CGPoint(x: 40, y: 100), room: 20))
        let pill = try require(h.editor.adornmentFrames(of: tether).first)
        expectEqual(pill.label.mark, .dot)
        expectEqual(pill.parts.map(\.id), [more])
        expectEqual(pill.parts.first?.spoken, "hours, 4, 1 more")
        expectEqual(pill.parts.first?.rect, pill.rect, "all of it")
    },
    test("a pill's parts are inked for the appearance it is drawn in, whichever it was made in: dark words in the light, light ones in the dark") {
        let gray = AdornmentTint(.systemGray, ink: .labelColor, style: .light)
        let h = try adornedHarness([everyShape(Lead.self, id: "leads") { _ in AdornmentLabel.saying(values([part(1, "mmmm", "8", gap: 0, worked: true)])).tinted(gray) }, TethersPlugin()])
        let tether = h.add(Tether(from: CGPoint(x: 20, y: 100), to: CGPoint(x: 380, y: 100)))
        let name = h.editor.camera.toView(try require(h.editor.adornmentFrames(of: tether).first?.parts.first?.words.first).rect)
        // Made in the first of them, kept for the second.
        let dark = extremes(render(h, dark: true), in: name), light = extremes(render(h, dark: false), in: name)
        let ground = pixel(render(h, dark: false), at: CGPoint(x: name.minX, y: name.midY)), darkGround = pixel(render(h, dark: true), at: CGPoint(x: name.minX, y: name.midY))
        expect(light.darkest < luminance(ground) - 60, "dark on the light canvas: \(light) on \(ground)")
        expect(dark.lightest > luminance(darkGround) + 60, "light on the dark: \(dark) on \(darkGround)")
    },
    test("whoever lights a part is told the ground it is on, when it asks: dark under light ink, light under dark") {
        var grounds: [Bool] = []
        for ink in [NSColor.white, .black] {
            let tint = AdornmentTint(tintColor, ink: ink, style: .solid)
            let h = try adornedHarness([everyShape(Banner.self) { _ in AdornmentLabel("Lobby").following(values([part(1, "a", "b")])).tinted(tint) },
                                        Contributor(id: "lights") { $0.adornmentPartLooks { _, _, _, onDark in grounds.append(onDark()); return nil } }])
            h.add(Box(wide))
            _ = render(h)
        }
        expectEqual(grounds, [true, false])
    },
    test("the part under the pointer is lighter, drawn as the pointer moves onto it and off") {
        let h = try adornedHarness([lobby(threeParts)])
        let box = h.add(Box(wide))
        let counter = DisplayCounter()
        h.editor.delegate = counter
        let parts = tabParts(h, box), view = h.editor.camera.toView(parts[1].rect)
        h.move(to: CGPoint(x: parts[0].rect.midX, y: parts[0].rect.midY))
        let off = render(h), count = counter.redraws
        h.move(to: CGPoint(x: parts[1].rect.midX, y: parts[1].rect.midY))
        expect(counter.redraws > count, "from one part of a tab to the next: the shape hovered is the same")
        let on = render(h)
        expect(changedPixels(off, on, in: view.insetBy(dx: -1, dy: -1).integral) > 100, "its box")
        h.move(to: CGPoint(x: wide.midX, y: wide.midY))
        expectEqual(changedPixels(off, render(h), in: view.insetBy(dx: -1, dy: -1).integral), 0, "and off it, as it was")
    },
    test("the pointer on a part says it by its id, a word of its own by its own, and the shape is hovered; with nothing that answers there, it is no spot") {
        let h = try adornedHarness([everyShape(Banner.self) { _ in AdornmentLabel("Lobby").following(values([part(1, "points", "24", ownName: 11), part(2, "capacity", "22")])) }])
        let box = h.add(Box(wide))
        let tab = try require(h.editor.adornmentFrames(of: box).first { $0.adornment == .of(Banner.self) })
        h.move(to: tab.parts[1].rect.center)
        expectEqual(h.editor.hoveredPart?.id.base as? Int, 2)
        expectEqual(h.editor.hoveredPart?.shape, box)
        expectEqual(h.editor.hoveredSpot, nil, "whether it is a spot is a spot source's to say: what stands back over one (a light) goes on over it")
        expectEqual(h.editor.hovered, box)
        h.move(to: tab.parts[0].words[0].rect.center)
        expectEqual(h.editor.hoveredPart?.id.base as? Int, 11, "a name that is a place of its own")
        h.move(to: tab.parts[0].words[1].rect.center)
        expectEqual(h.editor.hoveredPart?.id.base as? Int, 1)
        h.move(to: CGPoint(x: tab.rect.minX + 2, y: tab.rect.midY))
        expectEqual(h.editor.hoveredPart, nil, "on its text: no part")
        expectEqual(h.editor.hovered, box)
    },
    test("a part of a pill that is a button is pressed before the button; the pill's other places are the button's") {
        let badge = Contributor(id: "badge") { r in
            r.forEveryShape { $0.adornment(Badge.self) { _, _ in AdornmentLabel("Count").noted("12", part: AdornmentPartID("count"), spoken: "twelve") } }
        }
        let h = try adornedHarness([badge])
        let box = h.add(Box(boxFrame))
        let frame = try require(h.editor.adornmentFrames(of: box).first { $0.adornment == .of(Badge.self) })
        let note = try require(frame.parts.first)
        expectEqual(note.id, AdornmentPartID("count"))
        expectEqual(note.spoken, "twelve")
        expect(frame.rect.contains(note.rect), "inside the pill")
        let onNote = h.editor.camera.toView(note.rect.center)
        expectEqual(h.editor.button(atViewPoint: onNote) == nil, true, "no button there")
        h.move(to: note.rect.center)
        expectEqual(h.editor.hoveredPart?.id.base as? String, "count")
        let onText = h.editor.camera.toView(CGPoint(x: frame.rect.minX + 10, y: frame.rect.midY))
        expectEqual(h.editor.button(atViewPoint: onText) != nil, true, "the button on its text")
    },
])

/// A clickable chip, as a relationship's pill is: its text and a note that is a part.
enum Badge {}
extension Badge: ClickableAdornment {
    static var placement: AdornmentPlacement { .aboveTopLeft }
    static func click(_ click: AdornmentClick, in editor: CanvasEditor) {}
}

private extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
