import Canvas

/// Keyboard shortcuts, as a plugin: every key the canvas answers is registered here, by the plugin
/// that gives it its meaning, one shortcut per chord. A tool's letter switches to the tool, a
/// command's keys run the command (as its menu item does), and any other shortcut does what its
/// plugin says. The core never learns what a key does: it hands each key pressed on the canvas to
/// the plugin that claims key strokes, this one.
extension PluginID {
    public static let keyboard: PluginID = "keyboard"
}

// MARK: The extension point

/// Every keyboard shortcut. Keyed by chord: two shortcuts for one chord (whatever the letter's case)
/// are `RegistryError.conflict` at startup, so plugin order never picks what a key does.
public enum KeyboardShortcuts {}

extension KeyboardShortcuts: KeyedExtensionPoint {
    public typealias Contribution = Shortcut
    public static var owner: PluginID { .keyboard }

    public static func uniqueKeys(of shortcut: Shortcut, for _: ShapeTarget) -> [AnyHashable] { shortcut.joins ? [] : [ChordKey(chord: shortcut.chord)] }

    public static func summary(of shortcut: Shortcut, for _: ShapeTarget) -> String { "shortcut \(shortcut.chord) → \(shortcut.action)" }

    /// A shortcut's tool must be registered, and its commands claimed: a key that would do nothing
    /// is a mistake.
    public static func check(_ registry: Registry) throws(RegistryError) {
        let tools = Set(registry.tools.map(\.id))
        for shortcut in registry.shortcuts {
            if shortcut.joins, !registry.shortcuts.contains(where: { !$0.joins && $0.chord == shortcut.chord && $0.takesJoining }) {
                throw .invalid(point: "KeyboardShortcuts", reason: "\(shortcut.chord) joins no command's key and no key that does something when pressed")
            }
            if case .tool(let id) = shortcut.action, !tools.contains(id) {
                throw .invalid(point: "KeyboardShortcuts", reason: "\(shortcut.chord) switches to tool \(id), which no plugin registers")
            }
            if let command = shortcut.commands.first(where: { !registry.claims($0) }) {
                throw .invalid(point: "KeyboardShortcuts", reason: "\(shortcut.chord) runs command \(command), which no plugin claims")
            }
        }
    }
}

/// A kit switches its plugins' keys: while a plugin's kit is off in a file, its keys pass there (`KeyboardState`
/// reads them through the editor). A key's chord stays claimed either way, so no other plugin may take it.
extension KeyboardShortcuts: KitSwitched {}

/// A chord, as the key a shortcut claims: "shortcut ⌘A" in a conflict.
struct ChordKey: Hashable, CustomStringConvertible {
    let chord: KeyChord
    var description: String { "shortcut \(chord)" }
}

/// A key and what it does, as `KeyboardShortcuts` stores it. Only the sugar below makes one.
public struct Shortcut {
    public let chord: KeyChord
    let effect: Effect
    /// It joins another plugin's key of the same chord, its commands going before what that key does, rather than claiming the chord.
    let joins: Bool

    init(chord: KeyChord, effect: Effect, joins: Bool = false) {
        self.chord = chord
        self.effect = effect
        self.joins = joins
    }

    enum Effect {
        case tool(ToolID)
        /// The first of the commands that can run (one, but for a key that toggles between two: ⇧L's
        /// Lock and Unlock), named `title` where it says one, else as the first command is.
        case commands([CanvasCommand], title: String?, repeats: Bool)
        case custom(title: String, when: @MainActor (CanvasEditor) -> Bool, repeats: Bool, perform: @MainActor (CanvasEditor) -> Void)
        /// Down, `press`; up (or the canvas losing the keyboard), `release`.
        case held(title: String, press: @MainActor (CanvasEditor) -> Void, release: @MainActor (CanvasEditor) -> Void)
    }

    /// Whether commands may join it: a key that runs commands, or a custom one (⌘.'s Cancel); not a tool's or a held key.
    var takesJoining: Bool {
        switch effect {
        case .commands, .custom: true
        case .tool, .held: false
        }
    }

    /// What it does, by name: for the report, tooltips and tests.
    public var action: Action {
        switch effect {
        case .tool(let id): .tool(id)
        case .commands(let commands, _, _): commands.count == 1 ? .command(commands[0]) : .commands(commands)
        case .custom(let title, _, _, _), .held(let title, _, _): .custom(title)
        }
    }

    /// The commands it runs (the first that can), none for a key that runs none.
    public var commands: [CanvasCommand] {
        if case .commands(let commands, _, _) = effect { return commands }
        return []
    }

    public enum Action: Hashable, Sendable, CustomStringConvertible {
        /// Switches to the tool.
        case tool(ToolID)
        /// Runs the command, as the menu item that sends it does.
        case command(CanvasCommand)
        /// Runs the first of the commands that can run (⇧L: Lock, else Unlock).
        case commands([CanvasCommand])
        /// Does what its plugin says; the title names it ("Cancel").
        case custom(String)

        public var description: String {
            switch self {
            case .tool(let id): "tool \(id)"
            case .command(let command): "command \(command)"
            case .commands(let commands): "command " + commands.map(\.rawValue).joined(separator: " or ")
            case .custom(let title): title
            }
        }
    }
}

extension Shortcut {
    /// Whether it takes the key now: a command's while it can run (`editor.canPerform`, as its menu
    /// item is enabled; of several, while one can), a custom shortcut's while its `when` holds, a
    /// tool's while the editor takes the tool (`editor.isToolEnabled`, as its toolbar segment isn't
    /// dimmed), a held key's always.
    @MainActor func applies(in editor: CanvasEditor) -> Bool {
        switch effect {
        case .tool(let id): editor.isToolEnabled(id)
        case .held: true
        case .commands(let commands, _, _): commands.contains(where: editor.canPerform)
        case .custom(_, let when, _, _): when(editor)
        }
    }

    /// Whether a held key's repeats run it again: only a command's or a custom shortcut's that asks
    /// (⌘Z undoes again and again, as a menu's key does).
    var repeats: Bool {
        switch effect {
        case .tool, .held: false
        case .commands(_, _, let repeats), .custom(_, _, let repeats, _): repeats
        }
    }

    @MainActor func run(in editor: CanvasEditor) {
        switch effect {
        case .tool(let id): editor.setTool(id)
        case .commands(let commands, _, _): _ = commands.first(where: editor.perform)
        case .custom(_, _, _, let perform), .held(_, let perform, _): perform(editor)
        }
    }
}

/// What Space presses before it holds the Hand: the thing on the canvas that has the keyboard (a selected
/// shape's focused part, Selection's), as Return does. At most one plugin claims it; it answers whether it
/// pressed something, and Space holds the Hand only when it didn't.
public enum PressFocused {}

extension PressFocused: KeyedExtensionPoint {
    public typealias Contribution = @MainActor (CanvasEditor) -> Bool
    public static var owner: PluginID { .keyboard }
    public static func uniqueKeys(of _: Contribution, for _: ShapeTarget) -> [AnyHashable] { ["what Space presses"] }
    public static func summary(of _: Contribution, for _: ShapeTarget) -> String { "press focused" }
}

// MARK: Sugar (what plugins write)

extension PluginRegistrar {
    /// A key that switches to a tool: any plugin's, the core's Hand included. While the editor doesn't
    /// take the tool (`editor.isToolEnabled`: one that places shapes, on a board that can't take them), the
    /// key goes on as if there were no shortcut.
    public mutating func shortcut(_ chord: KeyChord, forTool tool: ToolID) {
        contribute(Shortcut(chord: chord, effect: .tool(tool)), to: KeyboardShortcuts.self)
    }

    /// A key that does something. `perform` runs when `chord` is pressed on the canvas and `when`
    /// holds; when it doesn't, the key goes on as if there were no shortcut for it. A held key's
    /// repeats run it again only with `repeats`. `title` names it in a few words ("Cancel").
    public mutating func shortcut(_ chord: KeyChord, _ title: String, when: @escaping @MainActor (CanvasEditor) -> Bool = { _ in true },
                                  repeats: Bool = false, perform: @escaping @MainActor (CanvasEditor) -> Void) {
        contribute(Shortcut(chord: chord, effect: .custom(title: title, when: when, repeats: repeats, perform: perform)), to: KeyboardShortcuts.self)
    }

    /// A key that does something while it's held down: `press` runs as it goes down (its repeats are
    /// the shortcut's, and do nothing), `release` as it comes up, or as the canvas loses the keyboard or
    /// its window stops being key, where no release would reach it. `title` names it ("Pan").
    public mutating func shortcut(_ chord: KeyChord, _ title: String, whileHeld press: @escaping @MainActor (CanvasEditor) -> Void,
                                  released release: @escaping @MainActor (CanvasEditor) -> Void) {
        contribute(Shortcut(chord: chord, effect: .held(title: title, press: press, release: release)), to: KeyboardShortcuts.self)
    }

    /// A key that runs a command another plugin (or the core) claims, as its menu item does: the
    /// core's undo and redo, say. While the command can't run, the key goes on as if there were no
    /// shortcut. A held key's repeats run it again only with `repeats`.
    public mutating func shortcut(_ chord: KeyChord, forCommand command: CanvasCommand, repeats: Bool = false) {
        contribute(Shortcut(chord: chord, effect: .commands([command], title: nil, repeats: repeats)), to: KeyboardShortcuts.self)
    }

    /// A key that runs the first of several commands that can run: one key for two commands that are
    /// never both possible (⇧L: Lock, else Unlock), named `title` in the Keyboard Shortcuts window
    /// ("Lock or Unlock"). Each command's items show the key. While none can run, the key goes on.
    public mutating func shortcut(_ chord: KeyChord, _ title: String, forCommands commands: [CanvasCommand]) {
        precondition(!commands.isEmpty, "a key that runs commands names one")
        contribute(Shortcut(chord: chord, effect: .commands(commands, title: title, repeats: false)), to: KeyboardShortcuts.self)
    }

    /// A key that another plugin's command key shares: `commands` run before the ones the key runs already, the first that can, and
    /// when none can the key goes on to them (`=` zooms in, but adds a value while one shape that takes one is selected), or to
    /// what a custom key does (⌘.'s Cancel). The key must be a command's or a custom one already, or the registry refuses it.
    public mutating func shortcut(_ chord: KeyChord, _ title: String, joining commands: [CanvasCommand]) {
        precondition(!commands.isEmpty, "a key that runs commands names one")
        contribute(Shortcut(chord: chord, effect: .commands(commands, title: title, repeats: false), joins: true), to: KeyboardShortcuts.self)
    }

    /// What Space presses (see `PressFocused`): `press` presses what has the keyboard on the canvas and says
    /// whether there was something; when there wasn't, Space holds the Hand. At most one plugin claims it.
    public mutating func pressFocused(_ press: @escaping @MainActor (CanvasEditor) -> Bool) {
        contribute(press, to: PressFocused.self)
    }

    /// A toolbar tool (`tool(_:_:)`), and the key that switches to it.
    public mutating func tool(_ descriptor: ToolDescriptor, shortcut: KeyChord, _ make: @escaping @MainActor (CanvasEditor) -> any Tool) {
        tool(descriptor, make)
        self.shortcut(shortcut, forTool: descriptor.id)
    }

    /// A command (the core's `command(_:title:…)`: its title, its menu bar item, what it answers, when it
    /// runs, its rule and what it does), and the key that runs it on the canvas, stated once: its menu
    /// bar item and a context menu's item that runs it show the key, and while its rule says no, the
    /// items are dimmed and the key goes on as if there were no shortcut.
    ///
    ///     registrar.command(.group, title: "Group", in: GroupingSection.self, shortcut: KeyChord("g", [.command, .option]),
    ///                       runs: .whenIdle, isEnabled: { $0.editor.canGroup($0.shapes) }) { $0.editor.group($0.shapes) }
    public mutating func command(_ command: CanvasCommand, title: String, in section: (any MenuBarSection.Type)? = nil,
                                 placed placement: Order<CanvasCommand> = .natural,
                                 answering: StandardAction? = nil, shortcut: KeyChord, runs moment: CommandMoment = .anytime,
                                 whileCovered: Bool = false, menuTitle: (@MainActor (CanvasEditor) -> String)? = nil,
                                 isEnabled: @escaping @MainActor (CommandSubject) -> Bool = { _ in true },
                                 _ run: @escaping @MainActor (CommandSubject) -> Void) {
        self.command(command, title: title, in: section, placed: placement, answering: answering, shortcuts: [shortcut], runs: moment,
                     whileCovered: whileCovered, menuTitle: menuTitle, isEnabled: isEnabled, run)
    }

    /// The same, with several keys, the first of which the items show (Delete: ⌫ and ⌦).
    public mutating func command(_ command: CanvasCommand, title: String, in section: (any MenuBarSection.Type)? = nil,
                                 placed placement: Order<CanvasCommand> = .natural,
                                 answering: StandardAction? = nil, shortcuts: [KeyChord], runs moment: CommandMoment = .anytime,
                                 whileCovered: Bool = false, menuTitle: (@MainActor (CanvasEditor) -> String)? = nil,
                                 isEnabled: @escaping @MainActor (CommandSubject) -> Bool = { _ in true },
                                 _ run: @escaping @MainActor (CommandSubject) -> Void) {
        self.command(command, title: title, in: section, placed: placement, answering: answering, runs: moment, whileCovered: whileCovered, menuTitle: menuTitle,
                     isEnabled: isEnabled, run)
        for chord in shortcuts {
            contribute(Shortcut(chord: chord, effect: .commands([command], title: nil, repeats: false)), to: KeyboardShortcuts.self)
        }
    }
}

extension ShapeRegistrar {
    /// A toolbar tool that places this shape (`tool(_:label:systemImage:placing:)`), and the key
    /// that switches to it.
    public mutating func tool(_ id: ToolID? = nil, label: String, systemImage: String, image: ToolImage? = nil, shortcut: KeyChord,
                              placing placement: Placement, making: Placement? = nil) {
        tool(id, label: label, systemImage: systemImage, image: image, placing: placement, making: making)
        contribute(Shortcut(chord: shortcut, effect: .tool(id ?? ToolID(placing: kind))), to: KeyboardShortcuts.self)
    }

    /// A toolbar tool that puts this shape down its own way (`tool(_:label:systemImage:placing:_:)`:
    /// the Frame tool, which draws its rect), and the key that switches to it.
    public mutating func tool(_ id: ToolID? = nil, label: String, systemImage: String, shortcut: KeyChord, placing placement: Placement,
                              _ make: @escaping @MainActor (CanvasEditor) -> any Tool) {
        tool(id, label: label, systemImage: systemImage, placing: placement, make)
        contribute(Shortcut(chord: shortcut, effect: .tool(id ?? ToolID(placing: kind))), to: KeyboardShortcuts.self)
    }
}

// MARK: Reading them

extension Registry {
    /// Every keyboard shortcut, in plugin order.
    public var shortcuts: [Shortcut] { contributions(to: KeyboardShortcuts.self).map(\.value) }

    /// The shortcut that switches to a tool (the first, if it has several).
    public func shortcut(forTool id: ToolID) -> Shortcut? { shortcuts.first { $0.action == .tool(id) } }

    /// A toolbar tool's tooltip: its label, and the key that switches to it: "Note (N)".
    public func help(for tool: ToolDescriptor) -> String {
        shortcut(forTool: tool.id).map { "\(tool.label) (\($0.chord))" } ?? tool.label
    }

    /// The shortcut that runs a command (the first, if it has several; one that runs it or another,
    /// ⇧L for Lock and Unlock, counts).
    public func shortcut(forCommand command: CanvasCommand) -> Shortcut? { shortcuts.first { $0.commands.contains(command) } }

    /// The tooltip of a button that runs a command, as a tool's is: what it's called, and the key
    /// that runs it: "Next (⌘G)"; just the title for a command with no key.
    public func help(_ title: String, forCommand command: CanvasCommand) -> String {
        shortcut(forCommand: command).map { "\(title) (\($0.chord))" } ?? title
    }
}

// MARK: The Keyboard Shortcuts window's rows

extension Registry {
    /// Every key registered here, as the Keyboard Shortcuts window lists them (the host's slot,
    /// `registrar.keyboardHelp`): a row for each thing the keys do, named as a tool's label, a
    /// command's title (`title(of:)`) or a shortcut's own title says, in the order they were
    /// registered. Keys under one name are one row (⌘↓, Return and Enter all open the selection),
    /// filed with the command if one of them runs it, but a tool's keys never share a row with what
    /// isn't a tool (the Note tool's N, Insert › New Shape Beside's ⇧↩), and the four arrows held with the same
    /// modifiers are written as one ("←↑→↓", "⇧←↑→↓"), as the digits 1 to 9 are ("⌘1–9").
    public var keyboardHelpRows: [KeyboardHelpRow] { keyboardHelpRows(kitsOn: Set(kits.map(\.id))) }

    /// The same for a file with these kits on: a key of a plugin in a kit that isn't among them is left out.
    public func keyboardHelpRows(kitsOn on: Set<KitID>) -> [KeyboardHelpRow] {
        var rows: [(title: String, place: KeyboardHelpRow.Place, chords: [KeyChord])] = []
        let shortcuts = contributions(to: KeyboardShortcuts.self).filter { kit(of: $0.pluginID).map(on.contains) ?? true }.map(\.value)
        for shortcut in shortcuts {
            let title: String, place: KeyboardHelpRow.Place
            switch shortcut.effect {
            case .tool(let id): (title, place) = (tools.first { $0.id == id }?.label ?? id.rawValue, .tool)
            case .commands(let commands, let named, _): (title, place) = (named ?? self.title(of: commands[0]) ?? commands[0].rawValue, .command(commands[0]))
            case .custom(let name, _, _, _), .held(let name, _, _): (title, place) = (name, .canvas)
            }
            if let index = rows.firstIndex(where: { $0.title == title && ($0.place == .tool) == (place == .tool) }) {
                rows[index].chords.append(shortcut.chord)
                if case .command = place, rows[index].place == .canvas { rows[index].place = place }
            } else {
                rows.append((title, place, [shortcut.chord]))
            }
        }
        return rows.map { KeyboardHelpRow(keys: KeyChord.written($0.chords), title: $0.title, place: $0.place) }
    }
}

extension KeyChord {
    static let arrows: [KeyChord] = [.leftArrow, .upArrow, .rightArrow, .downArrow]
    static let digits: [KeyChord] = (1...9).map { KeyChord(Character("\($0)")) }

    /// Chords as a list of keys shows them, in order: each as menus write it, but the four arrows
    /// held with the same modifiers, which are one entry where the first of them was ("←↑→↓"), and the digits 1 to 9 the same
    /// ("⌘1–9").
    static func written(_ chords: [KeyChord]) -> [String] {
        var written: [String] = []
        for chord in chords {
            let run = [(arrows, "←↑→↓"), (digits, "1–9")].lazy.map { keys, name in (keys: keys.map { KeyChord($0.key, chord.modifiers) }, name: name) }
                .first { $0.keys.contains(chord) && $0.keys.allSatisfy(chords.contains) }
            let entry = run.map { String(chord.description.dropLast()) + $0.name } ?? chord.description
            if run == nil || !written.contains(entry) { written.append(entry) }
        }
        return written
    }
}

/// Per editor: the shortcuts by chord, gathered once for the kits the file has on (the registry is frozen;
/// a plugin's keys pass while its kit is off), and what a key pressed on the canvas does.
@MainActor
final class KeyboardState {
    private unowned let editor: CanvasEditor
    /// The shortcuts by chord of the plugins on in the file, and the kits they were gathered for: gathered
    /// again when those change.
    private var gathered: (kits: Set<KitID>, shortcuts: [KeyChord: Shortcut])
    /// The keys held down whose shortcuts do something while they're held, by key.
    private var held: [Character: Shortcut] = [:]
    /// The key the canvas last saw go down, until it's let go: a key's repeats run a shortcut again
    /// only for it, so a key held down elsewhere repeats on the canvas as nothing (↓ held in the
    /// table of contents, whose pick gave the canvas the keyboard, never nudges what it picked).
    private var down: Character?
    /// The keys pressed while keys wait (`CanvasEditor.holdKeys`), in order; nil while they don't.
    private var queued: [KeyStroke]?

    init(editor: CanvasEditor) {
        self.editor = editor
        gathered = (editor.kits, Self.shortcuts(of: editor))
    }

    /// The shortcuts by chord of the plugins on in the editor's file.
    private static func shortcuts(of editor: CanvasEditor) -> [KeyChord: Shortcut] {
        let all = editor.contributions(to: KeyboardShortcuts.self).map(\.value)
        var byChord = Dictionary(all.filter { !$0.joins }.map { ($0.chord, $0) }, uniquingKeysWith: { first, _ in first })
        // Commands that join a key run before the key's own, the last plugin's first.
        for joining in all where joining.joins {
            guard let key = byChord[joining.chord] else { continue }
            switch key.effect {
            case .commands(let own, let title, let repeats):
                byChord[joining.chord] = Shortcut(chord: key.chord, effect: .commands(joining.commands + own, title: title, repeats: repeats))
            case .custom(let title, let when, let repeats, let perform):
                // The first of the joined commands that can run takes the key; with none, it does what it did.
                let commands = joining.commands
                byChord[joining.chord] = Shortcut(chord: key.chord, effect: .custom(
                    title: title, when: { commands.contains(where: $0.canPerform) || when($0) }, repeats: repeats,
                    perform: { editor in if !commands.contains(where: editor.perform), when(editor) { perform(editor) } }))
            case .tool, .held: continue
            }
        }
        return byChord
    }

    /// The shortcuts by chord of the plugins on in the file now.
    private var shortcuts: [KeyChord: Shortcut] {
        if gathered.kits != editor.kits { gathered = (editor.kits, Self.shortcuts(of: editor)) }
        return gathered.shortcuts
    }

    /// A key pressed on the canvas: of the chords it answers to (`KeyChord.answers(to:)`), the first
    /// whose shortcut applies runs it, once per press; one held down runs once until its release. A
    /// repeat runs a shortcut that `repeats` again only when the canvas saw its key go down; one of
    /// a key pressed elsewhere is taken and does nothing. False if none applies, so the key goes on.
    func handle(_ stroke: KeyStroke) -> Bool {
        let key = KeyChord(stroke)?.key
        if !stroke.isRepeat { down = key }
        let wentDownHere = !stroke.isRepeat || (key != nil && key == down)
        let shortcuts = self.shortcuts
        // Whether it applies is known once what it waits for is done. A key held for what it does (Space's pan) never waits:
        // its release would come first.
        if queued != nil, let shortcut = KeyChord.answers(to: stroke).lazy.compactMap({ shortcuts[$0] }).first {
            if case .held = shortcut.effect {} else {
                if !stroke.isRepeat { queued?.append(stroke) }
                return true
            }
        }
        for candidate in KeyChord.answers(to: stroke) {
            guard let shortcut = shortcuts[candidate], shortcut.applies(in: editor) else { continue }
            if case .held = shortcut.effect {
                if held[candidate.key] == nil {
                    held[candidate.key] = shortcut
                    shortcut.run(in: editor)
                }
                return true
            }
            if !stroke.isRepeat || (shortcut.repeats && wentDownHere) { shortcut.run(in: editor) }
            return true
        }
        return false
    }

    func hold() { queued = queued ?? [] }

    /// The keys that waited, in order, until one of them has the rest wait again.
    func pass() {
        var strokes = queued ?? []
        queued = nil
        while queued == nil, !strokes.isEmpty { _ = handle(strokes.removeFirst()) }
        queued?.append(contentsOf: strokes)
    }

    /// A key let go (nil: every key), which a shortcut done while it's held hears.
    func release(_ stroke: KeyStroke?) {
        if stroke.map({ KeyChord($0)?.key == down }) ?? true { down = nil }
        let keys = stroke.map { stroke in KeyChord(stroke).map { [$0.key] } ?? [] } ?? Array(held.keys)
        for key in keys {
            guard let shortcut = held.removeValue(forKey: key), case .held(_, _, let release) = shortcut.effect else { continue }
            release(editor)
        }
    }
}

extension KeyboardState: EditorService {}

extension CanvasEditor {
    /// The canvas's shortcuts pressed from now on wait, in order, for `passHeldKeys`: for a key whose effect lands a moment after it's
    /// pressed (Neighbors' ⌘3, its answer on its way), so the next, pressed at once, acts on what it did. Whoever holds them passes them,
    /// whatever comes of it.
    public func holdKeys() { service(KeyboardState.self)?.hold() }

    /// Runs the keys that waited, as though pressed now.
    public func passHeldKeys() { service(KeyboardState.self)?.pass() }
}

// MARK: The plugin

/// Claims key strokes and their releases, and gives the core's own actions their keys: H for the
/// Hand, and Space held to pan as it does whatever the tool (`editor.isHandHeld`, Figma's and
/// tldraw's), unless it pressed what has the keyboard (`pressFocused`), Escape (⌘. too, as anywhere on the Mac) to cancel, Q for the tool lock
/// (`editor.isToolLocked`, tldraw's), ⌘Z and ⇧⌘Z to undo and redo (held, again and again), and the
/// View menu's zoom keys: ⌘= and ⌘- (held, again and again), = and - alone the same, ⌘0 and ⇧0 for
/// Actual Size, and ⇧1 for Zoom to Fit (tldraw's, and again to go back), the number row's digits
/// whatever the layout types with them; Page Up and Page Down (held, again and again), Home and End.
public struct KeyboardPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .keyboard }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.service { KeyboardState(editor: $0) }
        // The toolbar's tips: a tool's label and the key that switches to it ("Note (N)").
        registrar.toolTips { tool, registry in registry.help(for: tool) }
        // The keys that run a command, for the menu bar's items and a context menu's: the first is the one
        // they show, and the menu bar answers the others too.
        registrar.menuKeys { command, registry in registry.menuKeys[command] ?? [] }
        // The Keyboard Shortcuts window's rows: every key registered here, under what it does.
        registrar.keyboardHelp { registry, kits in registry.keyboardHelpRows(kitsOn: kits) }
        registrar.keyStrokes { editor, stroke in editor.service(KeyboardState.self)?.handle(stroke) ?? false }
        registrar.keyReleases { editor, stroke in editor.service(KeyboardState.self)?.release(stroke) }
        registrar.shortcut("h", forTool: .hand)
        // Space presses what has the keyboard on the canvas, if a plugin says something does (`pressFocused`),
        // and holds nothing; else it holds the Hand.
        registrar.shortcut(.space, "Pan", whileHeld: { editor in
            if editor.registry.contributions(to: PressFocused.self).first?.value(editor) == true { return }
            editor.isHandHeld = true
        }, released: { $0.isHandHeld = false })
        registrar.shortcut(.escape, "Cancel") { $0.cancel() }
        registrar.shortcut(KeyChord(".", .command), "Cancel") { $0.cancel() }
        registrar.shortcut(KeyChord("z", .command), forCommand: .undo, repeats: true)
        registrar.shortcut(KeyChord("z", [.command, .shift]), forCommand: .redo, repeats: true)
        registrar.shortcut("q", "Tool Lock") { $0.isToolLocked.toggle() }
        // ⇧↩ puts a shape of the selection's kind down beside it (the core's Insert › New (kind) Beside), whichever
        // kind that is; a plugin claims the tool for a selection that is no one kind (StickyNotes' Note).
        registrar.shortcut(KeyChord(KeyChord.return.key, .shift), forCommand: .insertBeside)
        // ⌘↩ puts one in the container it is, or is in, that keeps a line (an inbox). A kind that does something of its own on ⌘↩ (a prompt
        // runs) joins the key, and comes first.
        registrar.shortcut(KeyChord(KeyChord.return.key, .command), forCommand: .insertInside)
        registrar.shortcut(KeyChord("=", .command), forCommand: .zoomIn, repeats: true)
        registrar.shortcut(KeyChord("-", .command), forCommand: .zoomOut, repeats: true)
        registrar.shortcut("=", forCommand: .zoomIn, repeats: true)
        registrar.shortcut("-", forCommand: .zoomOut, repeats: true)
        registrar.shortcut(KeyChord("0", .command), forCommand: .zoomToActualSize)
        registrar.shortcut(KeyChord("0", .shift), forCommand: .zoomToActualSize)
        registrar.shortcut(KeyChord("1", .shift), forCommand: .zoomToFit)
        // Page Up and Page Down move the view a page, again and again while held, Home and End to the start and the
        // end of the board's shapes (the core's commands: a key no shortcut takes is swallowed by the canvas).
        registrar.shortcut(.pageUp, forCommand: .pageUp, repeats: true)
        registrar.shortcut(.pageDown, forCommand: .pageDown, repeats: true)
        registrar.shortcut(.home, forCommand: .scrollToStart)
        registrar.shortcut(.end, forCommand: .scrollToEnd)
        // What the core reads of keys held with the pointer, for the Keyboard Shortcuts window: ⇧
        // keeps a drag to one axis (`TranslatingSession`), and ⌘ makes a scroll zoom (`CanvasView`).
        registrar.keyHint("⇧ Drag", "Move Along One Axis", while: .pointer)
        registrar.keyHint("⌘ Scroll", "Zoom", while: .pointer)
    }
}

extension Registry {
    /// The keys of each command, as menus take them, in the order they're registered: the first a menu
    /// shows (`shortcut(forCommand:)`'s). Asked for each command item a menu shows, so worked out once,
    /// as the registry never changes.
    fileprivate var menuKeys: [CanvasCommand: [MenuKey]] {
        memo(MenuKeysOfCommands()) {
            var keys: [CanvasCommand: [MenuKey]] = [:]
            for shortcut in shortcuts {
                for command in shortcut.commands { keys[command, default: []].append(shortcut.chord.menuKey) }
            }
            return keys
        }
    }
}

/// The key of the memo that holds every command's menu key.
private struct MenuKeysOfCommands: Hashable {}
