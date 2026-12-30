import AppKit
import Canvas
import ContextMenus
import CoreGraphics
import DetailPanel
import Geometry
import Palette
import Scheduling
import Selection
import SlashCommands

// Putting a block of a day on one of the person's calendars, by hand: a pill beside the one selected, its line in the panel, the context menu
// and two commands, each with the same calendars to pick from; and its calendar's color down a block that's on one.

/// One of the calendars to put a block on, as every menu lists it.
struct CalendarChoice: Hashable {
    let calendar: CalendarName
    /// What it's called, with whose it is where another has the same name.
    let title: String
    /// Every block it's asked of is on it.
    let isOn: Bool
}

/// What can be done with some blocks and the person's calendars now.
struct CalendarOffer: Equatable {
    let shapes: [ShapeID]
    let choices: [CalendarChoice]
    let canTakeOff: Bool
    /// The person hasn't let the app have their calendar: that's all there is to pick.
    let asksForAccess: Bool
}

extension CalendarBoard {
    /// Nil where nothing can: none of them is a block of a day still to come, there's no calendar to put one on, or the kit is off.
    func offer(for ids: [ShapeID]) -> CalendarOffer? {
        guard editor?.isOn(CalendarKit.id) == true else { return nil }
        let ids = canPutOn(ids)
        guard !ids.isEmpty else { return nil }
        guard hub.access == .allowed else {
            return hub.access == nil ? nil : CalendarOffer(shapes: ids, choices: [], canTakeOff: !canTakeOff(ids).isEmpty, asksForAccess: true)
        }
        let calendars = hub.writable, titles = Dictionary(grouping: calendars, by: \.title), on = Set(ids.map { calendar(of: $0)?.calendar })
        let choices = calendars.map { calendar in
            let isShared = (titles[calendar.title]?.count ?? 0) > 1 && !calendar.account.isEmpty
            return CalendarChoice(calendar: calendar, title: isShared ? "\(calendar.title) (\(calendar.account))" : calendar.title, isOn: on == [calendar.id])
        }
        let canTakeOff = !canTakeOff(ids).isEmpty
        return choices.isEmpty && !canTakeOff ? nil : CalendarOffer(shapes: ids, choices: choices, canTakeOff: canTakeOff, asksForAccess: false)
    }

    func take(_ choice: CalendarChoice, _ offer: CalendarOffer) { putOn(choice.calendar, offer.shapes) }

    /// The menu the pill opens.
    func menu(_ offer: CalendarOffer) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if offer.asksForAccess { menu.addItem(NSMenuItem(title: CalendarWords.access) { [weak hub] in hub?.askForAccess() }) }
        for choice in offer.choices {
            let item = NSMenuItem(title: choice.title) { [weak self] in self?.take(choice, offer) }
            item.state = choice.isOn ? .on : .off
            item.image = PutOnStyle.dotImage(choice.calendar.color)
            menu.addItem(item)
        }
        if offer.canTakeOff {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            menu.addItem(NSMenuItem(title: CalendarWords.takeOff) { [weak self] in self?.takeOff(offer.shapes) })
        }
        return menu
    }
}

// MARK: The pill

/// The pill beside the block selected: which calendar it's on, or that it can be put on one.
@MainActor
struct CalendarPill {
    let offer: CalendarOffer
    let on: OnCalendar?
    /// View points.
    let rect: CGRect

    var shape: ShapeID { offer.shapes[0] }
    var title: String { on?.name ?? CalendarWords.putOn }
    /// VoiceOver's.
    var spoken: String { on.map { "Calendar, \($0.name)" } ?? CalendarWords.putOn }
}

struct CalendarPillButton: Hashable, Sendable { let shape: ShapeID }

@MainActor
enum CalendarPills {
    /// The one there is now: with one block selected and nothing under way but its own press, seen near enough to read.
    static func pill(in editor: CanvasEditor) -> CalendarPill? {
        guard editor.session == nil || editor.isPressingButton, editor.editingShapeID == nil, !editor.drawsSkeletons, let calendar = editor.calendar, let id = editor.selection,
              let record = editor.document[id], record[SlotProperty.self] != nil, let offer = calendar.offer(for: [id]),
              let frame = editor.shapeContext.frame(of: record) else { return nil }
        let zoom = editor.camera.zoom, on = calendar.calendar(of: id)
        let block = CGRect(origin: editor.camera.toView(frame.origin), size: CGSize(width: frame.width * zoom, height: frame.height * zoom))
        guard let rect = place(PutOnStyle.size(title: on?.name ?? CalendarWords.putOn), beside: block, in: editor.clearView.rect) else { return nil }
        return CalendarPill(offer: offer, on: on, rect: rect)
    }

    /// Right of the block at its top, or, with no room there, under its foot; kept in view while the block is. A block no taller than the dot
    /// an arrow is drawn from, halfway down its right side, has it past that.
    static func place(_ size: CGSize, beside block: CGRect, in view: CGRect) -> CGRect? {
        guard block.intersects(view) else { return nil }
        let view = view.insetBy(dx: PutOnStyle.margin, dy: PutOnStyle.margin)
        let gap = block.height / 2 < size.height + PutOnStyle.gap ? PutOnStyle.pastDot : PutOnStyle.gap
        var origin = CGPoint(x: block.maxX + gap, y: block.minY)
        if origin.x + size.width > view.maxX { origin = CGPoint(x: min(block.maxX, view.maxX) - size.width, y: block.maxY + PutOnStyle.under) }
        origin.y = max(min(origin.y, view.maxY - size.height), view.minY)
        return CGRect(origin: origin, size: size)
    }

    static func open(in editor: CanvasEditor) {
        guard let pill = pill(in: editor), let calendar = editor.calendar else { return }
        let menu = calendar.menu(pill.offer)
        editor.popUpMenu(menu, below: world(pill.rect, in: editor), highlighting: menu.items.first { $0.state == .on } ?? menu.items.first)
    }

    static func world(_ rect: CGRect, in editor: CanvasEditor) -> CGRect {
        CGRect(origin: editor.camera.toWorld(rect.origin), size: CGSize(width: rect.width / editor.camera.zoom, height: rect.height / editor.camera.zoom))
    }
}

struct CalendarPillOverlay: CanvasOverlay {
    var space: OverlaySpace { .view }

    func draw(in context: OverlayContext) {
        guard let pill = CalendarPills.pill(in: context.editor) else { return }
        let cg = context.cg, dark = NSAppearance.currentDrawing().isDark, button = CalendarPillButton(shape: pill.shape)
        let isPressed = context.editor.pressedButton?.base as? CalendarPillButton == button, isHovered = context.editor.hoveredButton?.base as? CalendarPillButton == button
        let capsule = CGPath(roundedRect: pill.rect, cornerWidth: pill.rect.height / 2, cornerHeight: pill.rect.height / 2, transform: nil)
        cg.saveGState()
        // Core Graphics takes a shadow's offset with y up, in a flipped view too.
        cg.setShadow(offset: CGSize(width: 0, height: -PutOnStyle.shadowDrop), blur: PutOnStyle.shadowBlur, color: CGColor(gray: 0, alpha: dark ? 0.45 : 0.2))
        cg.addPath(capsule)
        cg.setFillColor(PutOnStyle.fill(dark: dark, isHovered: isHovered, isPressed: isPressed).cgColor)
        cg.fillPath()
        cg.restoreGState()
        cg.addPath(CGPath(roundedRect: pill.rect.insetBy(dx: 0.5, dy: 0.5), cornerWidth: pill.rect.height / 2 - 0.5, cornerHeight: pill.rect.height / 2 - 0.5, transform: nil))
        cg.setStrokeColor(NSColor.labelColor.withAlphaComponent(0.14).cgColor)
        cg.setLineWidth(1)
        cg.strokePath()
        var x = pill.rect.minX + PutOnStyle.padding
        if let on = pill.on {
            cg.setFillColor((RGB(hexString: on.color) ?? CalendarStyle.noColor).cgColor)
            cg.fillEllipse(in: CGRect(x: x, y: pill.rect.midY - PutOnStyle.dot / 2, width: PutOnStyle.dot, height: PutOnStyle.dot))
            x += PutOnStyle.dot + PutOnStyle.spacing
        } else {
            PutOnStyle.symbol(PutOnStyle.putOnSymbol, PutOnStyle.symbolSize, in: CGRect(x: x, y: pill.rect.minY, width: PutOnStyle.symbolRoom, height: pill.rect.height))
            x += PutOnStyle.symbolRoom + PutOnStyle.spacing
        }
        let words = PutOnStyle.words(pill.title), height = words.size().height, end = pill.rect.maxX - PutOnStyle.padding - PutOnStyle.chevronRoom - PutOnStyle.spacing
        words.draw(with: CGRect(x: x, y: pill.rect.midY - height / 2, width: end - x, height: height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        PutOnStyle.symbol("chevron.down", PutOnStyle.chevronSize, in: CGRect(x: end + PutOnStyle.spacing, y: pill.rect.minY, width: PutOnStyle.chevronRoom, height: pill.rect.height))
    }
}

@MainActor
enum PutOnStyle {
    static let putOnSymbol = "calendar.badge.plus"
    static let font = NSFont.systemFont(ofSize: 13, weight: .medium)
    // The pill, in view points.
    static let height: CGFloat = 28
    static let padding: CGFloat = 11
    static let spacing: CGFloat = 7
    static let dot: CGFloat = 9
    static let symbolSize: CGFloat = 13
    static let symbolRoom: CGFloat = 17
    static let chevronSize: CGFloat = 8.5
    static let chevronRoom: CGFloat = 9
    static let mostWords: CGFloat = 180
    static let gap: CGFloat = 12
    static let pastDot: CGFloat = 28
    static let under: CGFloat = 9
    static let margin: CGFloat = 8
    static let shadowBlur: CGFloat = 8
    static let shadowDrop: CGFloat = 2
    /// The line round a block that's on a calendar, in world units.
    static let edge: CGFloat = 1.5

    static func fill(dark: Bool, isHovered: Bool, isPressed: Bool) -> RGB {
        dark ? RGB(white: isPressed ? 0.18 : isHovered ? 0.29 : 0.23) : RGB(white: isPressed ? 0.88 : isHovered ? 0.95 : 1)
    }

    static func size(title: String) -> CGSize {
        let lead = title == CalendarWords.putOn ? symbolRoom : dot
        return CGSize(width: padding * 2 + lead + min(ceil(words(title).size().width), mostWords) + spacing * 2 + chevronRoom, height: height)
    }

    static func words(_ title: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: title, attributes: [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph])
    }

    static func symbol(_ name: String, _ size: CGFloat, in rect: CGRect) {
        let look = NSImage.SymbolConfiguration(pointSize: size, weight: .medium).applying(NSImage.SymbolConfiguration(paletteColors: [.labelColor]))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(look) else { return }
        image.draw(in: CGRect(x: rect.midX - image.size.width / 2, y: rect.midY - image.size.height / 2, width: image.size.width, height: image.size.height), from: .zero,
                   operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// A calendar's color before its name in a menu.
    static func dotImage(_ color: String) -> NSImage {
        let ink = NSColor(RGB(hexString: color) ?? CalendarStyle.noColor)
        return NSImage(size: NSSize(width: dot + 1, height: dot + 1), flipped: false) { rect in
            ink.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5)).fill()
            return true
        }
    }
}

// MARK: Its color

/// The color of a block's calendar, down its left side and round its edge, as a meeting has its own: whatever kind of card it is, painted on
/// it as it's drawn.
struct CalendarBar {}

extension CalendarBar: ShapePaint {
    func painted(in editor: CanvasEditor) -> Set<ShapeID> { editor.service(CalendarCards.self)?.blocksOnCalendar ?? [] }

    func paint(_ id: ShapeID, in context: OverlayContext) {
        guard let record = context.shapes.shape(id), let on = record.onCalendar, let frame = context.shapes.frame(of: record),
              let path = context.editor.registry.indicatorPath(of: record, in: context.shapes) else { return }
        let cg = context.cg, dark = NSAppearance.currentDrawing().isDark
        let color = Swatch.reading(RGB(hexString: on.color) ?? CalendarStyle.noColor, against: [Swatch.canvas[dark: dark]], atLeast: Swatch.lineContrast).cgColor
        cg.addPath(path)
        cg.clip()
        cg.setFillColor(color)
        cg.fill(CGRect(x: frame.minX, y: frame.minY, width: min(max(CalendarStyle.bar, 2 / context.zoom), frame.width), height: frame.height))
        cg.addPath(path)
        cg.setStrokeColor(color)
        // Half of it is clipped away.
        cg.setLineWidth(max(PutOnStyle.edge, 1 / context.zoom) * 2)
        cg.strokePath()
    }
}

// MARK: Registered

enum CalendarMenuGroup {}

extension CalendarMenuGroup: MenuGroup {
    static var order: Order<Self> { .before(StateMenuGroup.self) }
}

extension PluginRegistrar {
    mutating func putOnCalendar() {
        overlay(CalendarPillOverlay())
        canvasButtons(at: { editor, point in CalendarPills.pill(in: editor).flatMap { $0.rect.contains(point) ? CalendarPillButton(shape: $0.shape) : nil } },
                      click: { _, editor in CalendarPills.open(in: editor) })
        shapePaint(CalendarBar())
        forShapes(holding: OnCalendarProperty.self) { block in
            block.shapeParts(named: "Put on Calendar") { editor, record in
                guard let pill = CalendarPills.pill(in: editor), pill.shape == record.id else { return [] }
                return [ShapePart(id: CalendarPillButton(shape: record.id), title: pill.spoken, role: .menuButton, rect: CalendarPills.world(pill.rect, in: editor)) { CalendarPills.open(in: $0) }]
            }
            block.detailStatus { record, context in context.service(CalendarBoard.self)?.lines(of: record) ?? [] }
            block.accessibility { record, _ in record.onCalendar.map { AccessibleTraits(states: ["on \($0.name)"]) } }
            block.contextMenuForCanvas {
                MenuItems(in: CalendarMenuGroup.self, id: "put-on-calendar") { subject in
                    if let calendar = subject.editor.calendar, let offer = calendar.offer(for: subject.shapes) {
                        Submenu(CalendarWords.putOn, in: CalendarMenuGroup.self, id: "calendars") {
                            if offer.asksForAccess {
                                MenuItem(CalendarWords.access, in: CalendarMenuGroup.self) { _, editor in editor.calendar?.hub.askForAccess() }
                            }
                            for choice in offer.choices {
                                MenuItem(choice.title, in: CalendarMenuGroup.self, id: choice.calendar.id, isChecked: { _ in choice.isOn }, stepName: CalendarWords.putOn) { _, editor in
                                    editor.calendar?.take(choice, offer)
                                }
                            }
                        }
                        if offer.canTakeOff {
                            MenuItem(CalendarWords.takeOff, in: CalendarMenuGroup.self) { _, editor in editor.calendar?.takeOff(offer.shapes) }
                        }
                    }
                }
            }
        }
        selectionSlashCommand(.choosing("put-on-calendar", argument: "calendar", when: { target, editor in
            Self.offer(target, editor) != nil
        }, choices: { target, editor in
            guard let offer = Self.offer(target, editor) else { return [] }
            if offer.asksForAccess { return [SlashChoice("", title: CalendarWords.access)] }
            return offer.choices.map { SlashChoice($0.calendar.id, title: $0.title, symbol: "circle.fill", step: CalendarWords.putOn, isPreferred: $0.isOn) }
        }, perform: { target, choice, editor in
            guard let calendar = editor.calendar, let offer = Self.offer(target, editor) else { return }
            if offer.asksForAccess { return calendar.hub.askForAccess() }
            if let picked = offer.choices.first(where: { $0.calendar.id == choice.id }) { calendar.take(picked, offer) }
        }).otherWords("event"))
        selectionSlashCommand(.atOnce("take-off-calendar", step: CalendarWords.takeOff, when: { target, editor in
            guard case .selection(let ids) = target else { return false }
            return editor.calendar?.canTakeOff(ids).isEmpty == false
        }, run: { target, _, editor in editor.calendar?.takeOff(target.shapes) }))
    }

    @MainActor
    private static func offer(_ target: SlashTarget, _ editor: CanvasEditor) -> CalendarOffer? {
        guard case .selection(let ids) = target else { return nil }
        return editor.calendar?.offer(for: ids)
    }
}

extension CalendarBoard {
    /// Its calendar in the panel, under its times, with the calendars to pick from; and what its calendar wouldn't do.
    func lines(of record: AnyShapeRecord) -> [DetailStatus] {
        guard record[SlotProperty.self] != nil else { return [] }
        _ = revision
        let on = record.onCalendar, offer = offer(for: [record.id])
        guard on != nil || offer != nil else { return [] }
        var lines: [DetailStatus] = []
        if let offer {
            var items = offer.choices.map { choice in
                DetailMenuItem(choice.title, image: PutOnStyle.dotImage(choice.calendar.color), isOn: choice.isOn) { [weak self] in self?.take(choice, offer) }
            }
            if offer.asksForAccess { items.append(DetailMenuItem(CalendarWords.access) { [weak hub] in hub?.askForAccess() }) }
            if offer.canTakeOff { items.append(DetailMenuItem(CalendarWords.takeOff, startsGroup: true) { [weak self] in self?.takeOff(offer.shapes) }) }
            lines.append(DetailStatus("Calendar", actions: [DetailStatusAction(on?.name ?? "None", of: record.id, menu: items)]))
        } else if let on {
            lines.append(DetailStatus("On \(on.name)"))
        }
        if let trouble = trouble(of: record.id) { lines.append(DetailStatus(trouble, tone: .warning)) }
        return lines
    }
}
