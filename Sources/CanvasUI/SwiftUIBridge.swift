import AppKit
import Canvas
import SwiftUI

/// A window's canvas view, for chrome beside it: a panel hands the keyboard back with `take()`, and
/// menu commands reach the canvas through `canvas`, whatever has the keyboard.
@MainActor
public final class CanvasFocus {
    public internal(set) weak var canvas: CanvasView?
    public init() {}

    /// Makes the canvas its window's first responder.
    public func take() {
        if let canvas { canvas.window?.makeFirstResponder(canvas) }
    }
}

public struct CanvasRepresentable: NSViewRepresentable {
    let editor: CanvasEditor
    let focus: CanvasFocus?
    let showsMinimap: Bool

    public init(editor: CanvasEditor, focus: CanvasFocus? = nil, showsMinimap: Bool = false) {
        self.editor = editor
        self.focus = focus
        self.showsMinimap = showsMinimap
    }

    public func makeNSView(context: Context) -> CanvasView {
        let canvas = CanvasView(editor: editor)
        focus?.canvas = canvas
        canvas.showsMinimap = showsMinimap
        return canvas
    }

    public func updateNSView(_ canvas: CanvasView, context: Context) {
        canvas.showsMinimap = showsMinimap
        canvas.isCovered = context.environment.boardIsCovered
    }
}

extension EnvironmentValues {
    /// Whether a page shows in place of the board (`BoardChrome` says so to the canvas it is around, which goes out of sight).
    var boardIsCovered: Bool {
        get { self[BoardIsCoveredKey.self] }
        set { self[BoardIsCoveredKey.self] = newValue }
    }
}

private struct BoardIsCoveredKey: EnvironmentKey {
    static let defaultValue = false
}

/// The toolbar, built from the registry. The editor is observable, so this follows tool switches
/// made on the canvas (shortcuts, finishing an arrow) with no callback, and dims the tools the board
/// shown can't take (`editor.isToolEnabled`: those that place shapes, on a read-only board). Each
/// tool's tooltip is what a plugin says of it (the host's slot for tool tips, `registry.toolTip(for:)`:
/// the plugin that keeps the keys names the tool's, "Note (N)"), its label alone otherwise. While the
/// tool is locked (`editor.isToolLocked`) the selected segment's symbol carries a small lock, and its
/// tooltip adds ", locked".
///
/// Every tool is a segment, a kit's too, so whatever can be made is seen and is one click away. The tools
/// in no kit are one control, and each kit on in the file (`editor.kits`) has its own after it, a little
/// apart (`registrar.join`); a kit that's off has none. A window's toolbar has them as `ToolPickerItems`.
///
/// AppKit segmented controls, since SwiftUI's segmented `Picker` dims none of its segments:
/// `.disabled` on a segment's content changes nothing there.
public struct ToolPicker: View {
    let editor: CanvasEditor
    /// Which tools it shows: the kits', or those in no kit; nil, all of them.
    let ofKits: Bool?

    public init(editor: CanvasEditor) {
        self.init(editor: editor, ofKits: nil)
    }

    init(editor: CanvasEditor, ofKits: Bool?) {
        self.editor = editor
        self.ofKits = ofKits
    }

    public var body: some View {
        let registry = editor.registry
        // Read here, in the body, so what the editor changes draws this again.
        let controls = editor.toolGroups.filter { ofKits == nil || ofKits == ($0.kit != nil) }.map { group in
            ToolSegments(editor: editor, group: group, tooltips: group.tools.map(registry.toolTip(for:)), current: editor.currentToolID,
                         enabled: group.tools.map { editor.isToolEnabled($0.id) }, isLocked: editor.isToolLocked)
        }
        HStack(spacing: ToolPickerStyle.kitGap) {
            ForEach(controls, id: \.group.id) { $0.fixedSize() }
        }
    }
}

/// The tools in a window's toolbar, in its middle: the tools in no kit an item, and the kits' on in the file one after it, apart
/// from them. In a window too narrow for both, the kits' give way first (into the toolbar's overflow, as its items do), and the
/// tools every board has stay. None while a page covers the board (`editor.isBoardCovered`): there is nowhere to put a shape.
public struct ToolPickerItems: ToolbarContent {
    let editor: CanvasEditor

    public init(editor: CanvasEditor) {
        self.editor = editor
    }

    public var body: some ToolbarContent {
        if !editor.isBoardCovered {
            ToolbarItem(placement: .principal) { ToolPicker(editor: editor, ofKits: false) }
            if editor.toolGroups.contains(where: { $0.kit != nil }) {
                // Without it macOS 26 draws the two as one.
                if #available(macOS 26, *) { ToolbarSpacer(.fixed, placement: .principal) }
                ToolbarItem(placement: .principal) { ToolPicker(editor: editor, ofKits: true) }
            }
        }
    }
}

/// The toolbar's look.
@MainActor
enum ToolPickerStyle {
    /// Between two controls of one picker: two kits', and, where it shows them all, the tools in no kit and a kit's.
    static let kitGap: CGFloat = 10
    /// What VoiceOver calls the control of the tools in no kit; a kit's is called as the kit is.
    static let label = "Tool"
}

/// One control of `ToolPicker`'s: a segment a tool of the group, with its symbol and tooltip, dimmed where
/// `enabled` says, the current tool's selected (none, while that's another control's), with a lock on its
/// symbol while `isLocked`; a click on one picks its tool (`editor.setTool`, which may refuse it, and then
/// the selection goes back to the tool that's current). A group's tools never change: the registry is frozen.
struct ToolSegments: NSViewRepresentable {
    let editor: CanvasEditor
    let group: ToolGroup
    /// Each tool's, in the group's order.
    let tooltips: [String]
    let current: ToolID
    /// Whether each tool can be picked, in the group's order.
    let enabled: [Bool]
    let isLocked: Bool

    func makeCoordinator() -> Coordinator { Coordinator(editor: editor, tools: group.tools.map(\.id)) }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = ToolControl()
        control.trackingMode = .selectOne
        control.segmentDistribution = .fillEqually
        control.segmentCount = group.tools.count
        for index in group.tools.indices { control.setImageScaling(.scaleNone, forSegment: index) }
        control.target = context.coordinator
        control.action = #selector(Coordinator.pick(_:))
        control.setAccessibilityLabel(group.kit?.title ?? ToolPickerStyle.label)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        control.isEnabled = context.environment.isEnabled
        let selected = group.tools.firstIndex { $0.id == current }
        let locked = isLocked ? selected : nil
        for index in group.tools.indices {
            let tip = index == locked ? ToolLockStyle.tip(tooltips[index]) : tooltips[index]
            if control.toolTip(forSegment: index) != tip { control.setToolTip(tip, forSegment: index) }
            if control.isEnabled(forSegment: index) != enabled[index] { control.setEnabled(enabled[index], forSegment: index) }
        }
        context.coordinator.show(symbolsOf: group.tools, lockedAt: locked, in: control)
        control.selectedSegment = selected ?? -1
    }

    @MainActor
    final class Coordinator: NSObject {
        let editor: CanvasEditor
        /// The tool of each segment.
        private let tools: [ToolID]
        /// What each segment's image was last made as, so one is made again only when it changes:
        /// plain, or with the lock.
        private var shown: [Int: ToolLockStyle.Look] = [:]

        init(editor: CanvasEditor, tools: [ToolID]) {
            self.editor = editor
            self.tools = tools
        }

        /// Each segment's symbol, plain, the one at `lockedIndex` with a lock on it.
        func show(symbolsOf tools: [ToolDescriptor], lockedAt lockedIndex: Int?, in control: NSSegmentedControl) {
            for (index, tool) in tools.enumerated() {
                let look = ToolLockStyle.Look(symbol: tool.systemImage, isLocked: index == lockedIndex)
                guard shown[index] != look else { continue }
                shown[index] = look
                // The segments are equally wide, as wide as the widest symbol needs: a lock is given that
                // room, so it sits beside a narrow symbol (Select's arrow) rather than over it.
                let widest = look.isLocked ? ToolLockStyle.widestSymbol(of: tools.map(\.systemImage)) : nil
                control.setImage(ToolLockStyle.image(for: look, label: tool.label, width: widest), forSegment: index)
            }
        }

        @objc func pick(_ control: NSSegmentedControl) {
            if tools.indices.contains(control.selectedSegment) { editor.setTool(tools[control.selectedSegment]) }
            control.selectedSegment = tools.firstIndex(of: editor.currentToolID) ?? -1
        }
    }
}

/// A control of the toolbar, which Tab and ⇧Tab leave for the one beside it, if there is one: each is in a toolbar item of its
/// own, which the window's own order of key views doesn't join.
final class ToolControl: NSSegmentedControl {
    override func keyDown(with event: NSEvent) {
        let held = event.modifierFlags.intersection([.shift, .command, .control, .option])
        guard event.keyCode == Self.tab, held.isEmpty || held == .shift, let other = beside(by: held.isEmpty ? 1 : -1) else {
            return super.keyDown(with: event)
        }
        window?.makeFirstResponder(other)
    }

    private static let tab: UInt16 = 48

    /// The control `step` along from this one in its window, left to right; nil past the last.
    private func beside(by step: Int) -> ToolControl? {
        guard let root = window?.contentView?.superview else { return nil }
        var found: [ToolControl] = []
        func walk(_ view: NSView) {
            guard !view.isHidden else { return }
            if let control = view as? ToolControl { found.append(control) }
            view.subviews.forEach(walk)
        }
        walk(root)
        func left(_ control: NSView) -> CGFloat { control.convert(control.bounds, to: nil).minX }
        found.sort { left($0) < left($1) }
        guard let at = found.firstIndex(where: { $0 === self }), found.indices.contains(at + step) else { return nil }
        return found[at + step]
    }
}

/// The tool lock on the toolbar's selected tool.
@MainActor
enum ToolLockStyle {
    /// A segment's image: a tool's symbol, with the lock or without.
    struct Look: Equatable {
        let symbol: String
        let isLocked: Bool
    }

    /// The lock's size, against the symbol's, and the room it clears around itself in the symbol.
    static let badgeScale: CGFloat = 0.5
    static let haloScale: CGFloat = 1.3
    static let badgeSymbol = "lock.fill"

    /// A locked tool's tooltip: the tool's, and that it's locked.
    static func tip(_ tooltip: String) -> String { tooltip + ", locked" }

    /// The widest of these symbols, in points: the room every segment has. By their alignment rects, which a
    /// segment is laid out by: a symbol's size is that rounded up to a whole point (since macOS 27.3).
    static func widestSymbol(of symbols: [String]) -> CGFloat? {
        symbols.compactMap { NSImage(systemSymbolName: $0, accessibilityDescription: nil)?.alignmentRect.width }.max()
    }

    /// The symbol, a template image the control tints as it does any segment's. Locked, a small lock
    /// sits at its bottom right, on a gap cut out of the symbol around it; a symbol narrower than
    /// `width` (the widest a segment holds) is centered in that width first, so the lock sits beside
    /// it and cuts little or nothing of it, and the segment is as wide as it was.
    static func image(for look: Look, label: String, width: CGFloat? = nil) -> NSImage? {
        let description = look.isLocked ? label + ", locked" : label
        guard let symbol = NSImage(systemSymbolName: look.symbol, accessibilityDescription: description) else { return nil }
        guard look.isLocked, let lock = NSImage(systemSymbolName: badgeSymbol, accessibilityDescription: nil) else { return symbol }
        let size = CGSize(width: max(symbol.size.width, width ?? 0), height: symbol.size.height)
        let image = NSImage(size: size, flipped: false) { rect in
            symbol.draw(in: CGRect(x: (rect.width - symbol.size.width) / 2, y: 0, width: symbol.size.width, height: symbol.size.height))
            let badge = CGSize(width: lock.size.width * size.height * badgeScale / lock.size.height, height: size.height * badgeScale)
            let box = CGRect(x: rect.maxX - badge.width, y: rect.minY, width: badge.width, height: badge.height)
            let halo = box.insetBy(dx: -box.width * (haloScale - 1) / 2, dy: -box.height * (haloScale - 1) / 2)
            lock.draw(in: halo, from: .zero, operation: .destinationOut, fraction: 1)
            lock.draw(in: box)
            return true
        }
        // Laid out as the symbol is, in the width it's given.
        let drawn = symbol.alignmentRect, room = max(drawn.width, width ?? 0)
        let x = (size.width - symbol.size.width) / 2 + drawn.minX - (room - drawn.width) / 2
        image.alignmentRect = CGRect(x: min(max(x, 0), size.width - room), y: drawn.minY, width: room, height: drawn.height)
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }
}
