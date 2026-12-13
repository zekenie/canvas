import AppKit
import Canvas
import DetailPanel
import Formulas
import Observation
import Palette
import SwiftUI

extension ColorsStyle {
    /// A dot in the panel's row and in its grid.
    public static let dot: CGFloat = 13
    /// A dot's ring in the grid when it is the shape's color, and the gap between it and the dot.
    public static let ringWidth: CGFloat = 1.5
    public static let ringGap: CGFloat = 2
    /// The hairline around a dot, so a pale one reads.
    public static let dotHairline: Double = 0.25
    /// Dots in a row of the grid.
    public static let dotsPerRow = 7
    public static let gridSpacing: CGFloat = 6
    /// Between the groups of the grid, and between the grid and its plain rows.
    public static let groupSpacing: CGFloat = 8
    public static let popoverInset: CGFloat = 10
    public static let popoverRowHeight: CGFloat = 22
    /// The row's measures and type, those of the panel's own rows (`DetailStyle`'s are internal).
    public static let rowHeight: CGFloat = 20
    public static let rowSpacing: CGFloat = 4
    public static let rowGap: CGFloat = 8
    public static let font = Font(DetailStyle.textFont)
    public static let chevron = Font.system(size: 8, weight: .bold)
    /// A dimmed label: the kind's default, and none.
    public static let dimmed: Double = 0.5
    /// Naming a picked color, and a file's color's own menu.
    public static let nameColor = "Name…"
    public static let namePlaceholder = "Name"
    public static let add = "Add"
    public static let rename = "Rename"
    public static let renameColorItem = "Rename…"
    public static let changeColorItem = "Change…"
    public static let removeColorItem = "Remove"
    /// Edit Colors…: the item in Color ▸ and the row in /color, and the list it opens.
    public static let editColors = "Edit Colors…"
    public static let colorsTitle = "Colors"
    public static let noFileColors = "No colors"
    public static let listWidth: CGFloat = 260
    public static let listHeight: CGFloat = 220
    public static let focusWidth: CGFloat = 1.5
    public static let nameFieldWidth: CGFloat = 140
}

/// What the grid's controls ask for.
public enum ColorChoice {
    /// A color to write; nil takes the shape's color away.
    case color(ShapeColor?)
    /// The system color panel.
    case other
    /// The value the shape holds, named: the file gains the color and the shape names it.
    case name(String)
    /// A color of the file's, renamed.
    case rename(NamedColor, to: String)
    /// A color of the file's, given another value in the system color panel.
    case changeValue(NamedColor)
    /// A color of the file's, taken out of it.
    case remove(NamedColor)
    /// The field where a formula that gives the shape its color is written.
    case formula
}

/// What the panel's Color row shows for a shape and what a pick writes, with no view, so a test
/// drives it. It reads the book: a name the file lacks is shown as the kind's default, as the shape
/// is drawn.
@MainActor
public struct ColorRowModel {
    private let id: ShapeID?
    private let own: ShapeColor?
    private let shown: ShapeColor?
    private let book: ColorBook
    /// The formula the shape's color is worked out by, said under the color: its own, as it was left where it is half written, else the one
    /// of its type; a type's, the one that colors its shapes. A color set by hand is said over it all the same, and it waits there.
    public let formula: String?

    /// The model for the file's own colors, with no shape: what Edit Colors… writes through.
    public init(book: ColorBook) {
        self.book = book
        id = nil
        own = nil
        shown = nil
        formula = nil
    }

    public init(record: AnyShapeRecord, book: ColorBook) {
        self.book = book
        id = record.id
        own = record.ownColor
        shown = book.color(of: record)
        formula = Self.formula(of: record, in: book.editor)
    }

    private static func formula(of record: AnyShapeRecord, in editor: CanvasEditor) -> String? {
        guard let formulas = editor.formulas else { return nil }
        let names = formulas.key(of: record)
        if let names, let own = record[FormulasProperty.self]?[ColorFormulas.slot], let text = own.draft ?? own.formula.map({ formulas.worded($0, for: names).text }) {
            return text
        }
        // Nothing is worked out on a type's note: what it says is for the shapes of it.
        let key = names ?? FormulaNamesKey([record.id])
        return formulas.names(for: key)?.targets[ColorFormulas.slot]?.formula.map { formulas.worded($0, for: key).text }
    }

    /// What the row says: a named color's name (a built-in one's first letter capitalized, a
    /// file's as written), a value as its hex, and for a shape with no color of its own its kind's
    /// default the same way, or `None`.
    public var title: String {
        guard let shown else { return ColorsStyle.none }
        switch shown {
        case .value(let value): return value.hexString
        case .named(let name):
            return book.named(name)?.title ?? name
        }
    }

    /// Whether the row shows what the shape does not hold itself: its kind's default, or none.
    public var isDimmed: Bool { own.map { !book.has($0) } ?? true }

    /// The dot's color: the color itself, as a swatch shows one, the same in both appearances (its
    /// roles are what a shape draws); nil for none.
    public var tone: Tone? {
        switch shown {
        case .value(let value)?: Tone(value)
        case .named(let name)?: book.named(name).map { Tone($0.value) }
        case nil: nil
        }
    }

    /// The grid's groups: the built-in colors, then the file's when it has any.
    public var groups: [[NamedColor]] {
        [BuiltInColors.all, book.fileColors.filter { !$0.isBuiltIn }].filter { !$0.isEmpty }
    }

    /// Whether the shape's own color is this one (a value is none of the dots).
    public func isRinged(_ color: NamedColor) -> Bool {
        guard let own, let canonical = book.canonical(own) else { return false }
        return canonical == color.color
    }

    /// What a dot writes: the name in its list's spelling.
    public func writes(dot color: NamedColor) -> ShapeColor { book.canonical(color.color) ?? color.color }

    /// What None writes: the shape's color taken away.
    public var writesNone: ShapeColor? { nil }

    /// What a color the system color panel reports writes: its value as sRGB. Nil for a color with
    /// no sRGB form (a pattern).
    public func writes(picked color: NSColor) -> ShapeColor? {
        guard let srgb = color.usingColorSpace(.sRGB) else { return nil }
        return .value(RGB(Double(srgb.redComponent), Double(srgb.greenComponent), Double(srgb.blueComponent)))
    }

    /// Whether a formula may give the shape's color: the grid ends in `Formula…`.
    public var offersFormula: Bool { id.map { book.editor.canWriteColorFormula(of: $0) } ?? false }

    /// The value the shape holds that can be given a name: its own color, when that is a value.
    public var nameable: RGB? {
        if case .value(let value)? = own { return value }
        return nil
    }

    /// Why a name can't be given (nil: it can): to a new color, or to `old`, one being renamed.
    public func refusal(ofName name: String, renaming old: NamedColor? = nil) -> ColorNameRefusal? {
        book.refusal(ofName: name, renaming: old?.name)
    }

    /// What a choice in the grid does, through the shape's binding of its color: a color is written
    /// (one write, one step), and Other opens the system color panel, each color it reports
    /// written through the same binding, so a drag in it is one step. `openPanel` is the panel's
    /// opener (the system's when nil): it starts at a color and hands back each one the panel reports.
    public func apply(_ choice: ColorChoice, to color: Binding<ShapeColor?>,
                      openPanel: ((NSColor?, @escaping (NSColor) -> Void) -> Void)? = nil) {
        switch choice {
        case .color(let new): color.wrappedValue = new
        case .other:
            let open = openPanel ?? { [id] in ColorPanelTarget.open(starting: $0, for: id, report: $1) }
            open(panelColor()) { picked in
                if let new = writes(picked: picked) { color.wrappedValue = new }
            }
        case .name(let name):
            if let id { book.editor.nameColor(of: id, name) }
        case .rename(let named, let name):
            book.editor.renameColor(named.name, to: name)
        case .changeValue(let named):
            let open = openPanel ?? { ColorPanelTarget.open(starting: $0, report: $1) }
            let editor = book.editor, name = named.name
            open(NSColor(named.value)) { picked in
                guard case .value(let value)? = writes(picked: picked) else { return }
                editor.setColorValue(of: name, to: value, coalescing: FileColorRun(name: ShapeColor.key(of: name)))
            }
        case .remove(let named):
            book.editor.removeColor(named.name)
        case .formula:
            if let id { book.editor.writeColorFormula(of: id) }
        }
    }

    /// What the system color panel starts from: the color itself, as its dot shows it (never a role
    /// of it, or a value picked and left alone would come back as another).
    public func panelColor() -> NSColor? {
        tone.map { NSColor($0.light) }
    }
}

/// What a drag in the color panel over one of the file's colors is one undo step by.
private struct FileColorRun: Hashable {
    let name: String
}

/// The system color panel, reporting into one handler at a time: the row that opened it last. A
/// drag in it reports a color a tick; the handler writes each, and the binding it writes through
/// runs them together as one step. The panel outlives the row (it floats until it's closed), so a
/// row that opened it for its shape lets go of it when it shows another or goes (`release`): what
/// is picked after that is written nowhere, never to a shape no longer shown.
@MainActor
final class ColorPanelTarget: NSObject {
    private static var current: ColorPanelTarget?
    private let handler: (NSColor) -> Void
    /// The shape whose color it writes; nil for one of the file's colors, which is no shape's.
    private let shape: ShapeID?

    private init(shape: ShapeID?, _ handler: @escaping (NSColor) -> Void) {
        self.shape = shape
        self.handler = handler
    }

    /// Stops the panel reporting, if it reports for `shape`.
    static func release(_ shape: ShapeID) {
        guard current?.shape == shape else { return }
        current = nil
        NSColorPanel.shared.setTarget(nil)
        NSColorPanel.shared.setAction(nil)
    }

    static func open(starting color: NSColor?, for shape: ShapeID? = nil, report: @escaping (NSColor) -> Void) {
        let panel = NSColorPanel.shared
        let target = ColorPanelTarget(shape: shape, report)
        current = target
        panel.showsAlpha = false
        panel.isContinuous = true
        if let color { panel.color = color }
        panel.setTarget(target)
        panel.setAction(#selector(changed(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func changed(_ panel: NSColorPanel) { handler(panel.color) }
}

/// Where the keyboard is in the grid: a dot (its group and place in it) or one of the plain rows under them.
public enum ColorGridStop: Hashable {
    case dot(group: Int, index: Int)
    case row(Int)
}

/// The grid's arrow keys, with no view: dots in rows of `ColorsStyle.dotsPerRow`, a group after another, then
/// the plain rows. Left and right go dot to dot across the groups and stay at the ends; up and down keep the
/// column where the next row is shorter.
@MainActor
public struct ColorGridMap {
    public enum Direction { case left, right, up, down }

    /// Dots in each group.
    public let groups: [Int]
    /// The plain rows under the dots.
    public let rows: Int

    public init(groups: [Int], rows: Int) {
        self.groups = groups
        self.rows = rows
    }

    private var perRow: Int { ColorsStyle.dotsPerRow }

    /// Where the keyboard starts: `ringed` (a dot) if there is one, else the first dot, else the first row.
    public func start(ringed: ColorGridStop?) -> ColorGridStop? {
        if let ringed { return ringed }
        if !groups.isEmpty, groups[0] > 0 { return .dot(group: 0, index: 0) }
        return rows > 0 ? .row(0) : nil
    }

    /// Where `direction` goes from `stop`; `stop` itself at an edge.
    public func move(_ direction: Direction, from stop: ColorGridStop) -> ColorGridStop {
        switch stop {
        case .dot(let group, let index): return moveDot(direction, group: group, index: index)
        case .row(let row):
            switch direction {
            case .down: return row + 1 < rows ? .row(row + 1) : stop
            case .up:
                if row > 0 { return .row(row - 1) }
                guard let last = groups.lastIndex(where: { $0 > 0 }) else { return stop }
                return .dot(group: last, index: ((groups[last] - 1) / perRow) * perRow)
            case .left, .right: return stop
            }
        }
    }

    private func moveDot(_ direction: Direction, group: Int, index: Int) -> ColorGridStop {
        let here = ColorGridStop.dot(group: group, index: index)
        let size = groups[group]
        let column = index % perRow
        switch direction {
        case .right:
            if index + 1 < size { return .dot(group: group, index: index + 1) }
            guard let next = ((group + 1)..<groups.count).first(where: { groups[$0] > 0 }) else { return here }
            return .dot(group: next, index: 0)
        case .left:
            if index > 0 { return .dot(group: group, index: index - 1) }
            guard let before = (0..<group).last(where: { groups[$0] > 0 }) else { return here }
            return .dot(group: before, index: groups[before] - 1)
        case .down:
            if index + perRow < size { return .dot(group: group, index: index + perRow) }
            if (index / perRow + 1) * perRow < size { return .dot(group: group, index: size - 1) }
            if let next = ((group + 1)..<groups.count).first(where: { groups[$0] > 0 }) {
                return .dot(group: next, index: min(column, groups[next] - 1))
            }
            return rows > 0 ? .row(0) : here
        case .up:
            if index >= perRow { return .dot(group: group, index: index - perRow) }
            guard let before = (0..<group).last(where: { groups[$0] > 0 }) else { return here }
            let lastRow = (groups[before] - 1) / perRow
            return .dot(group: before, index: min(lastRow * perRow + column, groups[before] - 1))
        }
    }
}

/// What is being named in the grid: a new color (the value the shape holds), or one of the file's.
public enum ColorNaming: Equatable {
    case new
    case renaming(NamedColor)
}

/// The grid's levels: the dots, or the name form in their place. Escape in the form goes back to the dots
/// (dropping the name typed); on the dots it is not taken, so the popover closes.
@MainActor
@Observable
public final class ColorGridState {
    public var naming: ColorNaming?

    public init(naming: ColorNaming? = nil) { self.naming = naming }

    /// Escape: one level out. Whether it was taken.
    @discardableResult
    public func escape() -> Bool {
        guard naming != nil else { return false }
        naming = nil
        return true
    }
}
