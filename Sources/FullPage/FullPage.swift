import Adornments
import AppKit
import Canvas
import Keyboard
import Selection
import SwiftUI

// A shape opened to fill the window, so what it holds can be read and written there: a list of its parts along the window's leading
// edge, its contents beside it, and one way back to where the person was. The module names no kind. A kind opts in with what its parts
// are and a view of its contents (`DetailPage`, `fullPage(_:)`); the list, its filter and its keys, the way in and out, Back, the panes,
// what covers the board and what VoiceOver says are here, the same for every kind.
//
// A page keeps no copy of its shape and writes nothing: the list and the contents read the shape as each change to the file is heard,
// and what is changed in them is written by the kind, in steps of its own, as it is on the board.

extension PluginID {
    public static let fullPage: PluginID = "full-page"
}

/// A kind's full page: the parts its list has, and a view of its contents.
@MainActor
public protocol DetailPage<Props> {
    associatedtype Props: ShapeProps
    /// Its parts, in order: a row each of the list, and what the list and the contents tell each other they are at.
    func parts(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> [PagePart]
    /// A view of its contents, every part of them, scrolled by itself. Made as the page opens and kept until it closes.
    func makeBody(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> any PageBody
    /// Does what the list asks of a part: deletes it, moves it, adds one. Written in a step the kind names. By default nothing is.
    func apply(_ edit: PageListEdit, to shape: ShapeID, in editor: CanvasEditor) -> Bool
    /// What it holds, in a few words VoiceOver says as it opens: "11 endpoints". Nil, by default, for nothing said.
    func summary(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> String?
    /// The part to open at where nothing asked for one and the page hasn't been open: the one the person was last at on the board. Nil,
    /// by default, for the top.
    func startingPart(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> AnyHashable?
    /// What its title bar, and a Back button to it, call it. Nil, by default, for the shape's own name.
    func title(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> String?
}

extension DetailPage {
    public func apply(_ edit: PageListEdit, to shape: ShapeID, in editor: CanvasEditor) -> Bool { false }
    public func summary(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> String? { nil }
    public func startingPart(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> AnyHashable? { nil }
    public func title(of shape: ShapeRecord<Props>, in editor: CanvasEditor) -> String? { nil }
}

/// One part of a shape's contents: a row of its page's list (an endpoint, a heading).
public struct PagePart: Identifiable {
    public let id: AnyHashable
    /// What its row says. Asked for once, as its row is shown or something is filtered.
    @MainActor public var label: PageLabel { said.value }
    /// The group it is in, which heads its rows: parts next to each other with the same one are a group. Nil for none.
    public var group: String?
    /// How far in its row is, a level each (a heading under a heading).
    public var depth: Int
    /// What the filter finds it by besides its label: a line of its contents each, the one that matches shown under its row. Asked for
    /// once, as something is filtered.
    @MainActor public var searchText: [String] { searched.value }

    private let said: Once<PageLabel>
    private let searched: Once<[String]>

    /// `label` and `searchText` are kept unevaluated till they are asked for: a page of thousands of parts says few of them.
    public init(id: AnyHashable, label: @autoclosure @escaping @MainActor () -> PageLabel, group: String? = nil, depth: Int = 0,
                searchText: @autoclosure @escaping @MainActor () -> [String] = []) {
        self.id = id
        said = Once(label)
        searched = Once(searchText)
        self.group = group
        self.depth = depth
    }

    /// A value worked out the first time it's asked for, whichever copy of the part asks.
    private final class Once<Value> {
        private let make: @MainActor () -> Value
        private var made: Value?
        init(_ make: @escaping @MainActor () -> Value) { self.make = make }

        @MainActor var value: Value {
            if let made { return made }
            let value = make()
            made = value
            return value
        }
    }
}

/// What a part's row says: a word in a chip of its color, if it has one (a method), and its words.
@MainActor
public struct PageLabel {
    public struct Chip {
        public var text: String
        public var fill: NSColor
        public var ink: NSColor

        public init(_ text: String, fill: NSColor, ink: NSColor = .white) {
            self.text = text
            self.fill = fill
            self.ink = ink
        }
    }

    public var chip: Chip?
    /// Its words, in the font and colors given (on a selected row of a list with the keyboard, all in white).
    public var words: NSAttributedString
    /// A count at the row's far side, as a group's name has one: "136".
    public var trailing: String?
    /// What VoiceOver reads: "GET /orders/{id}".
    public var spoken: String

    public init(chip: Chip? = nil, words: NSAttributedString, trailing: String? = nil, spoken: String? = nil) {
        self.chip = chip
        self.words = words
        self.trailing = trailing
        self.spoken = spoken ?? [[chip?.text, words.string].compactMap { $0 }.joined(separator: " "), trailing].compactMap { $0 }.joined(separator: ", ")
    }

    /// Plain words, in the list's own font and ink.
    public init(_ words: String, trailing: String? = nil) {
        self.init(words: NSAttributedString(string: words, attributes: PageStyle.rowText), trailing: trailing)
    }
}

/// What the list asks of a part (`DetailPage.apply`).
public enum PageListEdit: Equatable {
    /// ⌫: the part is taken out.
    case delete(AnyHashable)
    /// ⌥↑, ⌥↓: moved one up or one down.
    case move(AnyHashable, down: Bool)
    /// ⇧↩: a new one after it (nil: the first there is). A kind that writes nothing until it's typed says true and has the keyboard
    /// where it is typed (`PageState.contents`).
    case add(after: AnyHashable?)
}

/// Where in its contents a page is: the part at the top of what shows, and how far past its top, view points.
public struct PageSpot: Equatable {
    public var part: AnyHashable?
    public var offset: CGFloat
    /// What in it was being typed in, for a body whose words can be gone back to: given to `PageBody.focus` once Back is there.
    public var typing: AnyHashable?

    public init(part: AnyHashable?, offset: CGFloat = 0, typing: AnyHashable? = nil) {
        self.part = part
        self.offset = offset
        self.typing = typing
    }
}

/// A view of a shape's contents, every part of them, that scrolls by itself. It reads the shape, writes what the person changes in it in
/// the kind's own steps, and keeps no copy. The keyboard goes back to the list through `editor.pages?.leaveContents()`.
@MainActor
public protocol PageBody: NSView {
    /// Brings a part to the top.
    func reveal(_ part: AnyHashable)
    /// Told the part at the top as it scrolls, by the person, so the list keeps up.
    var onPartAtTop: (@MainActor (AnyHashable) -> Void)? { get set }
    /// The keyboard to a part, brought into view if it isn't (nil: to the first thing there is).
    func focus(_ part: AnyHashable?)
    /// Marks what's searched for everywhere it's said; empty for nothing.
    func mark(_ query: String)
    /// The file changed: shows what is new, what the person is typing and where they are kept.
    func refresh(_ changes: ChangeSet)
    /// Where it is now, and going there again: at a part, as far past its top.
    var spot: PageSpot { get }
    func go(to spot: PageSpot)
    /// What takes the keyboard when the window gives it to the contents.
    var keyboardEntry: NSView? { get }
    /// Where its column of words starts, from its near edge at a width, so the page's header starts there too; nil for one that keeps the
    /// page's own inset (`PageStyle.inset(in:)`).
    func leading(in width: CGFloat) -> CGFloat?
}

extension PageBody {
    public func mark(_ query: String) {}
    public func leading(in width: CGFloat) -> CGFloat? { nil }
    public var keyboardEntry: NSView? { acceptsFirstResponder ? self : nil }
}

// MARK: Opting in

/// The kinds whose shapes open to fill the window: one page a kind (`fullPage(_:)`).
public enum DetailPages {}

extension DetailPages: KeyedExtensionPoint, KitSwitched {
    public typealias Contribution = DetailPageContribution
    public static var owner: PluginID { .fullPage }
    public static func uniqueKeys(of _: DetailPageContribution, for target: ShapeTarget) -> [AnyHashable] { [target] }
    public static func summary(of _: DetailPageContribution, for target: ShapeTarget) -> String { "full page → \(target)" }

    public static func check(_ registry: Registry) throws(RegistryError) {
        for page in registry.contributions(to: DetailPages.self) {
            guard case .kind(let kind) = page.target, page.value.page(registry, kind) == nil else { continue }
            throw .invalid(point: "DetailPages", reason: "\(page.pluginID) gives \(kind) a full page made of what it doesn't have (its rows, written as lines)")
        }
    }
}

/// A kind's page, whatever its props are. Only `fullPage` makes one.
@MainActor
public struct DetailPageContribution {
    /// The page, found in the registry: a module's own sugar may make one of what the kind gave it elsewhere (its rows written as
    /// lines). Nil where that isn't there, which the registry refuses.
    let page: @MainActor (Registry, ShapeKind) -> AnyDetailPage?

    public init(_ page: @escaping @MainActor (Registry, ShapeKind) -> AnyDetailPage?) { self.page = page }
}

/// A `DetailPage` with its props erased.
@MainActor
public struct AnyDetailPage {
    let parts: @MainActor (AnyShapeRecord, CanvasEditor) -> [PagePart]
    let makeBody: @MainActor (AnyShapeRecord, CanvasEditor) -> (any PageBody)?
    let apply: @MainActor (PageListEdit, ShapeID, CanvasEditor) -> Bool
    let summary: @MainActor (AnyShapeRecord, CanvasEditor) -> String?
    let startingPart: @MainActor (AnyShapeRecord, CanvasEditor) -> AnyHashable?
    let title: @MainActor (AnyShapeRecord, CanvasEditor) -> String?

    public init<Page: DetailPage>(_ page: Page) {
        parts = { record, editor in record.typed(as: Page.Props.self).map { page.parts(of: $0, in: editor) } ?? [] }
        makeBody = { record, editor in record.typed(as: Page.Props.self).map { page.makeBody(of: $0, in: editor) } }
        apply = { page.apply($0, to: $1, in: $2) }
        summary = { record, editor in record.typed(as: Page.Props.self).flatMap { page.summary(of: $0, in: editor) } }
        startingPart = { record, editor in record.typed(as: Page.Props.self).flatMap { page.startingPart(of: $0, in: editor) } }
        title = { record, editor in record.typed(as: Page.Props.self).flatMap { page.title(of: $0, in: editor) } }
    }
}

extension ShapeRegistrar {
    /// This kind's shapes open to fill the window (⌘↓, the button beside the name of one selected), as `page` says:
    ///
    ///     skill.fullPage(SkillPage())
    public mutating func fullPage<Page: DetailPage>(_ page: Page) where Page.Props == Definition.Props {
        contribute(DetailPageContribution { _, _ in AnyDetailPage(page) }, to: DetailPages.self)
    }
}

extension ShapeCapability {
    /// The kinds whose shapes open to fill the window (`fullPage(_:)`).
    public static let fullPage = ShapeCapability("with a full page") { kind in
        !kind.registry.contributions(to: DetailPages.self, for: kind.kind).isEmpty
    }
}

extension CanvasEditor {
    /// A shape's page as this file has it: nil for a kind with none, or one of a kit that's off here.
    func detailPage(of record: AnyShapeRecord) -> AnyDetailPage? {
        contributions(to: DetailPages.self, for: record.kind).first?.page(registry, record.kind)
    }
}

// MARK: What other plugins say on a page

/// What a plugin says of a shape in its page's title bar, at the trailing end: a state, in a word and a symbol ("Locked"), which a click
/// may change (`registrar.pageChip`).
public struct PageChip {
    public var title: String
    public var systemImage: String
    public var help: String?
    /// Run by a click, Return or Space; nil for a chip that only says something.
    public var press: (@MainActor () -> Void)?

    public init(_ title: String, systemImage: String, help: String? = nil, press: (@MainActor () -> Void)? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.help = help
        self.press = press
    }
}

public enum PageChips {}

extension PageChips: ExtensionPoint {
    public typealias Contribution = @MainActor (AnyShapeRecord, CanvasEditor) -> PageChip?
    public static var owner: PluginID { .fullPage }
    public static func summary(of _: Contribution, for target: ShapeTarget) -> String { "page chip → \(target)" }
}

extension PluginRegistrar {
    /// A chip at the end of a page's title bar while `chip` gives one for its shape, read again after each change to the file.
    public mutating func pageChip(_ chip: @escaping @MainActor (AnyShapeRecord, CanvasEditor) -> PageChip?) {
        contribute(chip, to: PageChips.self)
    }
}

// MARK: The plugin

extension CanvasCommand {
    /// Go › Open Full Page (⌘↓ with one selected whose kind has one, ahead of opening it any other way).
    public static let openPage: CanvasCommand = "openPage"
}

/// The button beside the name of a selected shape whose kind has a page, which opens it.
public enum OpenPageButton {}

extension OpenPageButton: Adornment {
    public static var placement: AdornmentPlacement { .aboveTopLeft }
    public static var order: Order<Self> { .last }
}

extension OpenPageButton: ClickableAdornment {
    public static var partTitle: String { PageStyle.openTitle }
    public static func click(_ click: AdornmentClick, in editor: CanvasEditor) { editor.openPage(click.shape) }
    public static func help(for click: AdornmentClick, in editor: CanvasEditor) -> String? { PageStyle.openHelp }
}

public struct FullPagePlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .fullPage }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.service { PageState(editor: $0) }
        registrar.hostPage(isShown: { $0.pages?.page != nil }, showsList: { $0.pages?.listIsShown }, setShowsList: { $0.pages?.showList($1) },
                           keyboardEntry: { $0.pages?.view?.keyboardEntry($1) }) { PageHost(editor: $0) }
        registrar.navigationPlace(current: { $0.pages?.place }, leave: { $0.pages?.leave() })
        registrar.command(.openPage, title: PageStyle.openTitle, in: NavigationSection.self, placed: .after(.openSelection), runs: .whenIdle,
                          isEnabled: { subject in
                              // With rows of its own selected, the key is theirs.
                              subject.shapes.count == 1 && subject.editor.selectedItems?.shape != subject.shapes[0]
                                  && subject.editor.canOpenPage(subject.shapes[0])
                          }) { subject in
            subject.editor.openPage(subject.shapes[0])
        }
        registrar.shortcut(KeyChord(KeyChord.downArrow.key, .command), PageStyle.openTitle, joining: [.openPage])
        // The button, while one is selected alone: it comes and goes with the selection, which is no change to the shape.
        registrar.forShapes(adopting: .fullPage) { kinds in
            kinds.adornment(OpenPageButton.self) { shape, context in
                context.service(PageState.self)?.offersOpening(shape.id) == true ? AdornmentLabel(systemImage: PageStyle.openSymbol) : nil
            }
        }
        registrar.selectionChanged { editor, left, now in
            // It shows on one alone: a marquee over many asks none of them.
            let ids = Set([left, now].filter { $0.count == 1 }.flatMap { Array($0) }).filter { editor.canShowPage(of: $0) }
            if !ids.isEmpty { editor.adornmentsDidChange(for: ids) }
        }
        for hint in PageStyle.hints { registrar.keyHint(hint.keys, hint.title, while: .text) }
    }
}
