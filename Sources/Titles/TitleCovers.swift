import Adornments
import AppKit
import Canvas
import Palette
import Selection

/// A title on its shape, zoomed out: a shape the canvas draws as a skeleton (`editor.drawsSkeleton(of:)`,
/// below the editor's `skeletonZoom`, 35%) shows no adornments, and so no pill, so its title is said
/// on the shape itself (a cover), where it reads from afar. Titles draws it, over every shape, in
/// one overlay, after the shapes and their outlines: on a frame, which holds shapes, it can't be
/// hidden by what the frame holds.
///
/// A cover is plain text on the shape, no plate: in a dark ink on a light surface and a light one on
/// a dark surface, by the surface the kind says its skeleton is drawn on (`coverSurface`: a note's
/// yellow, a frame's gray, which follows the appearance), with a halo of that surface around the
/// glyphs, so it stays clear over what lies under it (the notes a frame holds, a note's greeked
/// lines). Centered on the shape, or at the top left of a container (a frame), where its pill goes
/// in full.
///
/// Its size follows the shape's, not the title's, so equal shapes have equal titles
/// (`sizeFraction` of the shorter side, `minimumFontSize` to `maximumFontSize`, view points): fitted
/// down only as far as the title needs, and never so that a word is broken. A title is wrapped on
/// whole words, the size made smaller until its longest word fits a line (`maximumWordColumns`: a
/// longer one, or text with no spaces, breaks where the line does) and the whole title the room; a
/// word that doesn't fit even at the smallest size puts the title on one line, truncated. A name out
/// of code that would come out much smaller for that, or cut, breaks at its joints instead ("Slash"
/// over "Commands": `parted`), and nowhere else, however long. A title
/// that doesn't fit the room ends in an ellipsis: its last line truncated as AppKit truncates it,
/// after the string is cut to `maximumCharacters` (ending in an ellipsis of its own), so a title
/// of thousands of characters costs what one of a hundred does. Never drawn outside its shape; a
/// shape too small on screen to say anything in (`smallestShape`) gets none, and neither does an
/// untitled one (a placeholder is for grabbing a shape by, and a skeleton has no pill) nor a kind
/// that shows no pill (`pill: false`: it draws its own title). A shape that shows another in its place
/// (`ShowingShapes`: a mirror) has that one's cover, where it draws it, so a card reads the same wherever
/// it's shown.
@MainActor
enum TitleCoverStyle {
    /// The least a shape is on screen, in view points, to have a cover: below it there's no room
    /// for a word at the smallest size, only for an ellipsis (and a card, wide and short, 15 points
    /// tall is the least that holds a line of it).
    static let smallestShape = CGSize(width: 40, height: 15)
    /// Between a shape's edge and its text, where the shape has room for it: a short shape's gives
    /// way to a line of text.
    static let inset: CGFloat = 4
    static let minimumFontSize: CGFloat = 9
    static let maximumFontSize: CGFloat = 28
    /// The size a cover asks for, before it's fitted: this much of the shape's shorter side.
    static let sizeFraction: CGFloat = 0.22
    /// The title's characters laid out, at most: what's past them is the ellipsis.
    static let maximumCharacters = 120
    /// How much of the room the text fills, at most, whatever its size: a wrapped paragraph never
    /// packs its lines solid.
    static let fill: CGFloat = 0.8
    /// A word longer than this, in columns, with no joint breaks where the line does, like text with no spaces.
    static let maximumWordColumns = 16
    /// A word's width is held to this much of the room's.
    static let wordRoom: CGFloat = 0.98
    /// A name is kept whole down to this much of the size its shape would give it; below, it breaks at its joints.
    static let wholeWord: CGFloat = 0.9
    /// The fewest characters on each side of a joint, so "iPhone" and "TypeID" stay whole.
    static let leastPart = 3
    /// What joins the parts of a name besides its capitals, each read with the part before it.
    static let joiningMarks: Set<Character> = ["/", ".", "_", "-", "+", ":"]
    /// Where a line may break inside a word: no width, and no mark where it doesn't.
    private static let joint: Character = "\u{200B}"
    static let weight = NSFont.Weight.semibold
    /// The halo's stroke, as a percent of the font's size (`NSAttributedString.Key.strokeWidth`).
    static let haloWidth: Double = 12
    static let haloOpacity: CGFloat = 0.85
    static let darkInk = NSColor(white: 0.1, alpha: 0.88)
    static let lightInk = NSColor(white: 1, alpha: 0.95)
    /// The surface a kind that doesn't say is taken to draw its skeleton on: the default skeleton's
    /// gray, which dark ink reads on.
    static let defaultSurface = NSColor(white: 0.62, alpha: 1)
    static let options: NSString.DrawingOptions = [.usesLineFragmentOrigin, .truncatesLastVisibleLine]

    /// What the system font's text measures per point of its size, once: how wide a column is (as
    /// `SkeletonText` counts them, a narrow character's) and how tall a line is.
    private struct Metrics {
        let advance: CGFloat
        let lineHeight: CGFloat
    }

    private static let metrics: Metrics = {
        let font = NSFont.systemFont(ofSize: 100, weight: weight)
        let sample = "Front desk, the quick brown fox jumps over the lazy dog"
        let width = NSAttributedString(string: sample, attributes: [.font: font]).size().width
        let height = NSAttributedString(string: "Xg", attributes: [.font: font]).size().height
        return Metrics(advance: width / 100 / CGFloat(SkeletonText.columns(of: sample)), lineHeight: height / 100)
    }()

    // MARK: What it says

    /// What a cover says of a title: the title, or its first `maximumCharacters` characters and an
    /// ellipsis, so a long one is cut before it's laid out. O(`maximumCharacters`).
    static func shown(_ title: String) -> String {
        guard title.utf8.count > maximumCharacters, !title.dropFirst(maximumCharacters).isEmpty else { return title }
        return String(title.prefix(maximumCharacters)) + "…"
    }

    /// How wide each character is per point of the covers' font, measured once.
    private static var advances: [Character: CGFloat] = [:]

    private static func advance(of character: Character) -> CGFloat {
        if let known = advances[character] { return known }
        let measured = NSAttributedString(string: String(character), attributes: [.font: NSFont.systemFont(ofSize: 100, weight: weight)]).size().width / 100
        advances[character] = measured
        return measured
    }

    /// The title's widest word, a word being what whitespace separates, among those that must be kept whole: one of `maximumWordColumns` at
    /// most, and a longer part of a name out of code (`isWord`). Nil if there are none. By how wide its letters are, as words of as many
    /// letters aren't as wide ("Selection", "Observers").
    private static func widestWord(of text: String) -> String? {
        var widest: Substring?, width: CGFloat = 0
        for word in text.split(whereSeparator: \.isWhitespace) {
            let parts = word.split(separator: joint)
            for part in parts where SkeletonText.columns(of: part) <= maximumWordColumns || parts.count > 1 && isWord(part) {
                let across = part.reduce(0) { $0 + advance(of: $1) }
                if across > width { (widest, width) = (part, across) }
            }
        }
        return widest.map(String.init)
    }

    /// Whether a part of a name is one word: letters of a script with capitals, which sets its words apart. Japanese, and an id that mixes
    /// its letters with digits, may break anywhere.
    private static func isWord(_ part: Substring) -> Bool { part.allSatisfy { $0.isCased || joiningMarks.contains($0) } }

    /// The size, `size` at most, in half points, at which the widest word that must be kept whole fits a line `width` across: measured at
    /// each size tried, as the system font sets small text wider for its size. Nil where it doesn't fit at the smallest.
    private static func wordSize(of text: String, at size: CGFloat, across width: CGFloat) -> CGFloat? {
        func inHalves(_ size: CGFloat) -> CGFloat { (size * 2).rounded(.down) / 2 }
        var size = max(minimumFontSize, inHalves(size))
        guard let word = widestWord(of: text) else { return size }
        while true {
            let measured = NSAttributedString(string: word, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).size().width
            if measured <= width * wordRoom { return size }
            size = min(size - 0.5, inHalves(size * width * wordRoom / measured))
            if size < minimumFontSize { return nil }
        }
    }

    /// A text with a place for a line to break at each joint of its words, as a name out of code is read: before the capital that starts
    /// a part ("Slash|Commands", "URL|Session") and after a mark between two ("Editor/|Model").
    static func parted(_ text: String) -> String {
        let characters = Array(text)
        var result = "", part = 0
        for (index, character) in characters.enumerated() {
            if character.isWhitespace {
                part = 0
            } else {
                let rest = characters[index...].prefix(leastPart)
                if part >= leastPart, startsPart(characters, at: index), rest.count == leastPart, !rest.contains(where: \.isWhitespace) {
                    result.append(joint)
                    part = 0
                }
                part += 1
            }
            result.append(character)
        }
        return result
    }

    private static func startsPart(_ characters: [Character], at index: Int) -> Bool {
        let character = characters[index], previous = characters[index - 1]
        if joiningMarks.contains(previous) { return character.isLetter || character.isNumber }
        guard character.isUppercase else { return false }
        if previous.isLowercase || previous.isNumber { return true }
        return previous.isUppercase && index + 1 < characters.count && characters[index + 1].isLowercase
    }

    /// Whether dark ink reads on a surface: its luminance, as it's drawn in now (a dynamic color
    /// resolves in the appearance being drawn), is over half.
    nonisolated static func isLight(_ surface: NSColor) -> Bool {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let color = surface.cgColor.converted(to: space, intent: .defaultIntent, options: nil),
              let components = color.components, components.count >= 3 else { return true }
        return 0.2126 * components[0] + 0.7152 * components[1] + 0.0722 * components[2] > 0.5
    }

    // MARK: Where

    /// A cover laid out for a shape `shape` view points across: the text and where it is, from the
    /// shape's top-left corner, in view points.
    struct Layout {
        let text: String
        /// The title in its ink, and the same outlined in the surface's color, drawn under it.
        let string: NSAttributedString
        let halo: NSAttributedString
        let fontSize: CGFloat
        /// What the text takes, whole points.
        let rect: CGRect
        /// Where it's drawn: `rect`, a point wider, since a wrapped line may need the width it was
        /// measured at.
        let drawRect: CGRect
    }

    /// `atTop`: a container's, at its top left, where its title's pill goes; else centered.
    ///
    /// The size is the shape's (`sizeFraction` of its shorter side, within the font sizes), made
    /// smaller where the title wouldn't fill the room (`fill` of it, the room being the shape less
    /// its inset, at the font's measured advance and line height, as the title's columns would be
    /// set), where a line would be taller than the room, and until the widest word, as it's
    /// measured, fits a line: whole down to `wholeWord` of that size, then at its joints. One that
    /// can't fit at the smallest size sets the title on one line, truncated. The text then takes what
    /// the room gives it.
    static func layout(of title: String, in shape: CGSize, atTop: Bool, surface: NSColor?) -> Layout? {
        guard shape.width >= smallestShape.width, shape.height >= smallestShape.height else { return nil }
        let metrics = Self.metrics
        // A line of the smallest size, and a little around it: what a shape less than that is has no room for.
        let line = minimumFontSize * metrics.lineHeight
        guard shape.height >= line + 4 else { return nil }
        // The inset gives way where the shape is short.
        let edge = min(inset, (shape.height - line) / 2)
        let room = CGSize(width: shape.width - 2 * edge, height: shape.height - 2 * edge)
        guard room.width > 0, room.height > line - 0.01 else { return nil }
        let text = shown(title)
        let columns = CGFloat(max(1, SkeletonText.columns(of: text)))
        let wanted = min(maximumFontSize, max(minimumFontSize, sizeFraction * min(shape.width, shape.height)))
        let byArea = (fill * room.width * room.height / (columns * metrics.advance * metrics.lineHeight)).squareRoot()
        var size = max(minimumFontSize, min(wanted, byArea, room.height / metrics.lineHeight))
        // Whole words: the widest is held to a line. A name that would come out much smaller for it, cut, or broken anywhere, breaks at
        // its joints; a word that can't be set at the smallest size puts the title on one line.
        var words = text, fitted = wordSize(of: text, at: size, across: room.width)
        let breaksAnywhere = text.split(whereSeparator: \.isWhitespace).contains { SkeletonText.columns(of: $0) > maximumWordColumns }
        if breaksAnywhere || (fitted ?? 0) < size * wholeWord {
            let parted = parted(text), partSize = wordSize(of: parted, at: size, across: room.width)
            if parted != text, breaksAnywhere || partSize ?? 0 > fitted ?? 0 {
                words = parted
                fitted = partSize
            }
        }
        let oneLine = fitted == nil
        size = fitted ?? minimumFontSize
        let ground = surface ?? defaultSurface
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = atTop ? .left : .center
        paragraph.lineBreakMode = oneLine ? .byTruncatingTail : .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: isLight(ground) ? darkInk : lightInk,
            .paragraphStyle: paragraph,
        ]
        let halo = ground.withAlphaComponent(haloOpacity)
        let haloAttributes = attributes.merging([.foregroundColor: halo, .strokeColor: halo, .strokeWidth: NSNumber(value: haloWidth)]) { $1 }
        let string = NSAttributedString(string: words, attributes: attributes)
        // As large as the text is where the room cuts it, to whole points.
        let limit = CGSize(width: room.width, height: oneLine ? (size * metrics.lineHeight).rounded(.up) : room.height)
        let bound = string.boundingRect(with: limit, options: options)
        let used = CGSize(width: min(room.width, bound.width.rounded(.up)), height: min(limit.height, bound.height.rounded(.up)))
        let origin = atTop ? CGPoint(x: edge, y: edge)
                           : CGPoint(x: ((shape.width - used.width) / 2).rounded(), y: ((shape.height - used.height) / 2).rounded())
        return Layout(text: text, string: string, halo: NSAttributedString(string: words, attributes: haloAttributes), fontSize: size,
                      rect: CGRect(origin: origin, size: used),
                      drawRect: CGRect(origin: origin, size: CGSize(width: used.width + 1, height: used.height)))
    }

    /// What a shape's cover says and what it's on, before it's laid out.
    struct Said {
        let title: String
        let surface: NSColor?
        let atTop: Bool
        /// What it's on, world units: the shape's bounds, or the shape another shows, where it draws it.
        let bounds: CGRect
    }

    /// What a shape's cover says, if it has one: it's titled and shows a title, or shows such a shape in its place, and what the
    /// title goes on is big enough on screen. The shape's, not whether it's drawn as a skeleton, which the caller asks.
    static func said(of record: AnyShapeRecord, in shapes: ShapeContext, editor: CanvasEditor) -> Said? {
        let registry = editor.registry, zoom = shapes.zoom
        func hasRoom(_ rect: CGRect) -> Bool { rect.width * zoom >= smallestShape.width && rect.height * zoom >= smallestShape.height }
        guard !record.isOpaque, let geometry = shapes.geometry(of: record.id), !geometry.outline.isEmpty, !geometry.bounds.isNull,
              hasRoom(geometry.bounds) else { return nil }
        if let cover = registry.titleCover(of: record, in: editor) {
            return Said(title: cover.title, surface: cover.surface, atTop: registry.isContainer(record), bounds: geometry.bounds)
        }
        guard let shown = editor.shown(through: record.id), let original = editor.shape(inFile: shown.id), let frame = editor.frame(inFile: shown.id),
              let cover = registry.titleCover(of: original, in: editor) else { return nil }
        let bounds = frame.applying(shown.transform)
        return hasRoom(bounds) ? Said(title: cover.title, surface: cover.surface, atTop: registry.isContainer(original), bounds: bounds) : nil
    }

    /// A shape's cover, laid out, and what it's on (world units), if it has one.
    static func cover(of record: AnyShapeRecord, in shapes: ShapeContext, editor: CanvasEditor) -> (layout: Layout, bounds: CGRect)? {
        guard let said = said(of: record, in: shapes, editor: editor) else { return nil }
        let size = CGSize(width: said.bounds.width * shapes.zoom, height: said.bounds.height * shapes.zoom)
        return layout(of: said.title, in: size, atTop: said.atTop, surface: said.surface).map { ($0, said.bounds) }
    }
}

/// A shape's cover as the canvas lays it out now, for what asks where it is.
public struct TitleCover: Equatable {
    /// What it says: the title of the shape, or of the one it shows, as it reads, or its first `TitleCoverStyle.maximumCharacters`
    /// characters and "…" if it's longer. The text drawn is this, set where its room ends.
    public let text: String
    /// What its text takes, in world units, where the shape is (not where a shake draws it).
    public let rect: CGRect
    /// How large its text is, in view points.
    public let fontSize: CGFloat
}

extension CanvasEditor {
    /// Whether a shape has a cover now (`titleCover(of:)`), without laying it out: what a shape that says a title another way where it
    /// has none asks as it draws (a mirror, whose pill's block says it).
    public func hasTitleCover(_ id: ShapeID) -> Bool {
        guard drawsSkeleton(of: id), let record = document[id] else { return false }
        return TitleCoverStyle.said(of: record, in: shapeContext, editor: self) != nil
    }

    /// A shape's cover now: nil unless the canvas draws it as a skeleton (`drawsSkeleton(of:)`, zoomed
    /// out; in full it has its pill), it's titled, its kind shows its title, and it's big enough on
    /// screen to say it on.
    public func titleCover(of id: ShapeID) -> TitleCover? {
        let shapes = shapeContext
        guard drawsSkeleton(of: id), let record = document[id],
              let found = TitleCoverStyle.cover(of: record, in: shapes, editor: self) else { return nil }
        let zoom = shapes.zoom, text = found.layout.rect
        return TitleCover(text: found.layout.text,
                          rect: CGRect(x: found.bounds.minX + text.minX / zoom, y: found.bounds.minY + text.minY / zoom,
                                       width: text.width / zoom, height: text.height / zoom),
                          fontSize: found.layout.fontSize)
    }

    /// Where a shape's title is drawn, whatever says it at the zoom now: its pill or its tab, or, drawn as a skeleton, its cover, its name
    /// plate or its bar; world units, where the shape is. Nil where none shows. What keeps clear of names, or stands beside one, goes by it.
    public func titleRect(of id: ShapeID) -> CGRect? {
        if let shown = titlePillRect(of: id) ?? titleCover(of: id)?.rect { return shown }
        guard drawsSkeleton(of: id), let record = document[id] else { return nil }
        return TitleBar.bar(of: record, in: self, shapes: shapeContext, offset: .zero, selected: { isSelected(id) })?.rect
    }

    /// About where that will be once the view is at `zoom`, for what is placed before the view gets there: at the zoom now, where it is; else
    /// a tab, which is as large on screen at every zoom, or the room of a pill, which a cover or a plate stays within.
    public func titleRect(of id: ShapeID, atZoom zoom: CGFloat) -> CGRect? {
        let shapes = shapeContext, now = shapes.zoom
        guard abs(zoom / now - 1) > 1e-3 else { return titleRect(of: id) }
        guard let record = document[id], let bounds = shapes.geometry(of: id)?.bounds, !bounds.isNull else { return nil }
        if registry.showsTitleTab(record.kind) {
            return titlePillRect(of: id).map { tab in
                let k = now / zoom
                return CGRect(x: bounds.minX + (tab.minX - bounds.minX) * k, y: bounds.minY + (tab.minY - bounds.minY) * k, width: tab.width * k, height: tab.height * k)
            }
        }
        guard registry.showsTitlePill(record.kind), registry.title(of: record) != nil else { return nil }
        let scale = AdornmentLayout.scale(atZoom: zoom), over = AdornmentLayout.rowGap + AdornmentLayout.rowHeight
        return CGRect(x: bounds.minX, y: bounds.minY - over * scale, width: adornmentLeastWidth(of: record) * scale, height: AdornmentLayout.rowHeight * scale)
    }
}

/// Every shape drawn as a skeleton's cover, above the shapes, back to front. Nothing when shapes
/// are drawn in full; a shape too small on screen is passed over by its kept bounds alone, so a board
/// of thousands zoomed out far costs a look at each shape in view. A shape drawn away from where it
/// is (a shake) has its cover there. The shapes waiting to be placed (`editor.placeLater`) have theirs
/// as they're drawn, faint, where they'd land.
struct TitleCoverOverlay: CanvasOverlay {
    var space: OverlaySpace { .world }
    var followsRaisedShapes: Bool { true }

    func draw(in context: OverlayContext) {
        guard context.drawsSkeletons else { return }
        let editor = context.editor
        // A plate runs on past its shape's right edge by as much as a pill, so a shape off the left of the view may have one in it.
        let reach = context.worldDrawingReach + max(TitleBar.reach / context.zoom, AdornmentLayout.maxRun * AdornmentLayout.scale(atZoom: context.zoom))
        let visible = context.visibleRect.insetBy(dx: -reach, dy: -reach)
        var bars = TitleBars()
        for record in context.paintOrder(in: visible) where context.drawsSkeleton(of: record.id) {
            // The selection's own set, asked only of a shape with a bar: a pass over the selection a shape made a frame of 10,000
            // selected 66 ms, 32.5 with the set.
            if let bar = TitleBar.bar(of: record, in: editor, shapes: context.shapes, offset: context.worldDrawingOffset(of: record.id),
                                      selected: { editor.isSelected(record.id) }) {
                bars.add(bar)
                continue
            }
            guard let found = TitleCoverStyle.cover(of: record, in: context.shapes, editor: editor) else { continue }
            draw(found, offset: context.worldDrawingOffset(of: record.id), in: context)
        }
        bars.fill(in: context.cg, zoom: context.zoom)
        guard !context.pendingShapes.isEmpty else { return }
        context.drawingPending {
            for record in context.pendingShapes {
                guard let found = TitleCoverStyle.cover(of: record, in: context.pendingContext, editor: editor) else { continue }
                draw(found, offset: .zero, in: context)
            }
        }
    }

    /// One cover, on its shape's bounds moved by `offset` (world units).
    private func draw(_ found: (layout: TitleCoverStyle.Layout, bounds: CGRect), offset: CGPoint, in context: OverlayContext) {
        let cg = context.cg, scale = 1 / context.zoom
        cg.saveGState()
        cg.translateBy(x: found.bounds.minX + offset.x, y: found.bounds.minY + offset.y)
        // From here in view points, y down, from the shape's top-left corner.
        cg.scaleBy(x: scale, y: scale)
        found.layout.halo.draw(with: found.layout.drawRect, options: TitleCoverStyle.options)
        found.layout.string.draw(with: found.layout.drawRect, options: TitleCoverStyle.options)
        cg.restoreGState()
    }
}

/// A title zoomed out, for a kind that asks (`title(bars: true)`): above the shape's top-left corner, where its pill is, in its pill's
/// color. From `wordsZoom` up a name plate: the title in words on a small plate, as far as the board leaves room for it (cut with
/// "…", as the pill runs on and is cut), so a board of tables far out reads by name and the rows that say what a table is like
/// stay uncovered (E8's 30%); where less than `AdornmentLayout.minTextRoom` is free, or farther out, a bar as long as the title
/// reads, with no words. The shapes' plates and bars are filled a color at a time (`TitleBars`).
@MainActor
enum TitleBar {
    /// The bar's height, as much of the pill's.
    static let heightFraction: CGFloat = 0.4
    /// The narrowest shape that has a bar, view points: a bar needs no room for text, so a table of usual width far out (10%) still
    /// has its bar (a cover's floor, `TitleCoverStyle.smallestShape`, is for words).
    static let narrowest: CGFloat = 8
    /// How far above its shape's top edge a bar's bottom is, view points: close enough to read as its own shape's name and never as
    /// the footer of the one above, where tables a few points apart far out stack in a database (UX walk 3 evolve-8, walk 4
    /// structure-45).
    static let gap: CGFloat = 1.5
    /// The same for a selected shape: clear of its outline (the core's, 4 off its edge and 1.5 wide) and of the corner handles on its
    /// edge (Selection's, 4 across their middle and a 1.5 stroke), with a point to spare, so a selected shape's bar is never under
    /// its outline or a handle (UX walk 4 apis-2, review U12-E1: for every shape, a lower table's bar stood nearer the table above).
    static let selectedGap: CGFloat = 6.5
    /// A bar thinner than this, view points, is drawn square: its rounded ends are under a point.
    static let squareBelow: CGFloat = 4
    /// A column of its title, view points: the pill's 11-point text, as `SkeletonText` counts a column.
    static let column: CGFloat = SkeletonTextMetrics.systemFontColumn * 11
    /// What the bar keeps besides its title's columns, view points: the pill's padding at both ends and its symbol.
    static let lead: CGFloat = 26
    /// The farthest a bar reaches above its shape, view points: what the overlay looks past the view's edge for.
    static let reach: CGFloat = AdornmentLayout.rowReach
    /// The pill's gray, which a bar is drawn in where no look tints it: as the pill is in the light appearance, lighter
    /// in the dark, where the pill's dark gray would be lost on the canvas.
    static let fill = NSColor(name: nil) { $0.isDark ? NSColor(white: 0.5, alpha: 0.9) : NSColor(white: 0.25, alpha: 0.9) }

    /// The zoom from which the bar is a name plate: a plate is 14 points, the list step of a table's rows 64 world units, which a plate
    /// clears down to about 24%; where the shape above is nearer, no room is free and the bar is as it was.
    static let wordsZoom: CGFloat = 0.2
    /// A plate's height, view points, and the padding at each end of its words.
    static let plateHeight: CGFloat = 14
    static let platePadding: CGFloat = 5
    /// A plate's words: 10 points, medium.
    static let names = SkeletonNames(font: .systemFont(ofSize: 10, weight: .medium))

    /// A bar or plate, world units: where it is, its fill (nil for the pill's gray), the ink of its words, and its words (a plate's).
    struct Bar {
        var rect: CGRect
        let fill: NSColor?
        let ink: NSColor
        var words: SkeletonNames.Line?
    }

    /// A titled shape's bar or plate, where its shape is drawn (moved by `offset`); nil for a kind that draws a cover, an untitled
    /// shape, and one too small on screen to be seen (`narrowest`). It starts at the shape's left edge, as the pill does: a
    /// container's tab gives way to it (Adornments' `RowZoomedOut`, which `kept(of:in:)` answers). `selected`: whether the shape is
    /// selected, so its bar clears its outline and handles, asked only of a shape that has a bar.
    static func bar(of record: AnyShapeRecord, in editor: CanvasEditor, shapes: ShapeContext, offset: CGPoint, selected: () -> Bool = { false }) -> Bar? {
        guard !record.isOpaque, let found = shapes.registry.titleBar(of: record), let geometry = shapes.geometry(of: record.id),
              !geometry.bounds.isNull else { return nil }
        let bounds = geometry.bounds.offsetBy(dx: offset.x, dy: offset.y), zoom = shapes.zoom
        guard bounds.width * zoom >= narrowest else { return nil }
        let scale = AdornmentLayout.scale(atZoom: zoom)
        // Just above its own shape's top edge, `gap` clear of it, so it reads as that shape's name and never as the footer of the
        // shape above (UX walk 3 evolve-8): the pill's row is a line of text tall, which zoomed out reaches most of the way to
        // the shape above.
        let bottom = bounds.minY - (selected() ? selectedGap : gap) / zoom
        let fill = found.tint.map { $0.style == .solid ? $0.color : $0.lightFill }, ink = found.tint?.ink ?? .white
        if zoom >= wordsZoom {
            var words = names.line(TitleCoverStyle.shown(found.title))
            let height = plateHeight * scale
            let whole = (words.width + 2 * platePadding) * scale, wanted = min(whole, AdornmentLayout.maxRun * scale)
            let top = bottom - height
            // From the shape's left edge, over its card too: a plate is free to take the room past the card, as a pill runs on. The shape
            // under a short one has a plate as well, not a row, which would leave the short one none.
            let room = editor.adornmentRoom(of: record.id, over: CGRect(x: bounds.minX, y: top, width: wanted, height: height), reach: selectedGap / zoom + height)
            if room >= min(wanted, AdornmentLayout.minTextRoom * scale) {
                let width = min(room, wanted)
                if width < whole - 0.01 { words = names.cut(words, to: width / scale - 2 * platePadding) ?? words }
                return Bar(rect: CGRect(x: bounds.minX, y: top, width: width, height: height), fill: fill, ink: ink, words: words)
            }
        }
        let height = AdornmentLayout.rowHeight * heightFraction * scale
        let points = lead + column * CGFloat(SkeletonText.columns(of: found.title, upTo: 80))
        return Bar(rect: CGRect(x: bounds.minX, y: bottom - height, width: min(bounds.width, points * scale), height: height), fill: fill, ink: ink, words: nil)
    }

    /// What a shape's bar keeps above it zoomed out, which a container's tab gives way to (Adornments' `RowZoomedOut`): where it is
    /// drawn starting at the shape's left edge, as far above it as a selected shape's; nil for one with no bar.
    static func kept(of record: AnyShapeRecord, in editor: CanvasEditor) -> RowZoomedOut? {
        guard let bar = bar(of: record, in: editor, shapes: editor.shapeContext, offset: .zero, selected: { true }) else { return nil }
        return RowZoomedOut(rect: bar.rect)
    }
}

/// The bars and plates of the shapes in view, by color: each color's filled at once, so a board of hundreds costs a fill a color; then
/// the plates' words, each a kept line.
struct TitleBars {
    private var plain: [CGRect] = []
    private var tinted: [NSColor: [CGRect]] = [:]
    private var words: [TitleBar.Bar] = []

    mutating func add(_ bar: TitleBar.Bar) {
        if bar.words != nil { words.append(bar) }
        if let color = bar.fill { tinted[color, default: []].append(bar.rect) } else { plain.append(bar.rect) }
    }

    /// `zoom`: a bar thinner than `squareBelow` view points has corners too small to see, so it is filled as a plain rect, all of a
    /// color in one call (a board of thousands far out is a bar a table: a path each cost more than the rest of the frame).
    @MainActor func fill(in cg: CGContext, zoom: CGFloat) {
        func fill(_ rects: [CGRect], _ color: NSColor) {
            guard let first = rects.first else { return }
            cg.setFillColor(color.cgColor)
            if first.height * zoom < TitleBar.squareBelow { return cg.fill(rects) }
            for rect in rects {
                let radius = rect.height / 2
                cg.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            }
            cg.fillPath()
        }
        fill(plain, TitleBar.fill)
        for (color, rects) in tinted { fill(rects, color) }
        let scale = AdornmentLayout.scale(atZoom: zoom)
        for bar in words {
            guard let line = bar.words else { continue }
            cg.setFillColor(bar.ink.cgColor)
            TitleBar.names.draw(line, from: CGPoint(x: bar.rect.minX + TitleBar.platePadding * scale, y: bar.rect.midY), scale: scale, in: cg)
        }
    }
}
