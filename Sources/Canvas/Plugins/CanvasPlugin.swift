import AppKit
import CoreGraphics
import Geometry

/// A plugin: a value that says what it adds. Plugins are compiled in, and the app's plugin list is
/// the single place that decides which ship.
@MainActor
public protocol CanvasPlugin {
    /// Unique in the plugin list. An instance property, so a function can generate plugins.
    var id: PluginID { get }
    /// Called once, while the registry is built.
    func register(into registrar: inout PluginRegistrar)
}

/// What a plugin registers into. Only the registry makes one, and it's frozen once built.
@MainActor
public struct PluginRegistrar {
    let pluginID: PluginID
    var contributions: [RawContribution] = []

    init(pluginID: PluginID) { self.pluginID = pluginID }

    /// Contributes to any extension point: another plugin's, or the core's.
    public mutating func contribute<P: ExtensionPoint>(_ value: P.Contribution, to point: P.Type, for target: ShapeTarget = .any) {
        contributions.append(RawContribution(value, to: P.self, for: target, from: pluginID))
    }

    /// A shape kind. Everything registered inside `configure` is stamped with the definition's kind.
    public mutating func shape<D: ShapeDefinition>(_ definition: D, _ configure: (inout ShapeRegistrar<D>) -> Void = { _ in }) {
        contribute(ShapeRegistration(kind: D.Props.kind, definition: definition), to: CorePoints.Shapes.self, for: .kind(D.Props.kind))
        var scope = ShapeRegistrar<D>(pluginID: pluginID)
        configure(&scope)
        contributions += scope.contributions
    }

    /// A toolbar tool. `make` runs once per editor, after the editor's services exist, so it may
    /// look them up with `editor.service(S.self)`.
    public mutating func tool(_ descriptor: ToolDescriptor, _ make: @escaping @MainActor (CanvasEditor) -> any Tool) {
        contribute(ToolRegistration(descriptor: descriptor, make: make), to: CorePoints.Tools.self)
    }

    /// Per-editor state: an engine, a cache, timers. Made when the editor is (before any tool), and
    /// found with `editor.service(S.self)`. A service's `make` may look up other services, whatever
    /// their order in the plugin list; it must not touch tools.
    public mutating func service<S: EditorService>(_ make: @escaping @MainActor (CanvasEditor) -> S) {
        contribute(ServiceRegistration(type: S.self, make: make), to: CorePoints.Services.self)
    }

    /// Something drawn above every shape. Overlays draw in plugin order.
    public mutating func overlay(_ overlay: any CanvasOverlay) {
        contribute(overlay, to: CorePoints.Overlays.self)
    }

    /// Something drawn over the minimap's picture (`MinimapOverlay`), in plugin order.
    public mutating func minimapOverlay(_ overlay: any MinimapOverlay) {
        contribute(overlay, to: CorePoints.MinimapOverlays.self)
    }

    /// Shapes (and rects) to outline, asked on every redraw. See `Outlines`.
    public mutating func outlines(_ outlines: @escaping @MainActor (CanvasEditor) -> Outlines) {
        contribute(outlines, to: CorePoints.OutlineSources.self)
    }

    /// What a key pressed on the canvas does: return true if it did something with it (or keeps
    /// it); false, and it goes on to AppKit's key bindings, as any view's key would. At most one
    /// plugin may claim it (Keyboard, in the shipped app, whose shortcuts say what every key does);
    /// otherwise no key does anything on the canvas. Keys typed where something else has the
    /// keyboard (a note being edited, a panel's field) never come here.
    public mutating func keyStrokes(_ handle: @escaping @MainActor (CanvasEditor, KeyStroke) -> Bool) {
        contribute(handle, to: CorePoints.KeyStrokes.self)
    }

    /// What a key let go on the canvas does, for a key that does something while it's held (Space's
    /// pan): `release` gets the key, or nil when every key is let go at once (the canvas lost the
    /// keyboard, or its window stopped being key, so no key's release will come). At most one plugin
    /// may claim it (Keyboard, in the shipped app).
    public mutating func keyReleases(_ release: @escaping @MainActor (CanvasEditor, KeyStroke?) -> Void) {
        contribute(release, to: CorePoints.KeyReleases.self)
    }

    /// The tool the editor starts in, and returns to on Escape and after placing a shape (a
    /// registered tool, any plugin's). At most one plugin may claim it; otherwise it's the Hand.
    public mutating func defaultTool(_ id: ToolID) {
        contribute(id, to: CorePoints.DefaultTool.self)
    }

    /// The tool ⇧↩ puts a shape down with when the selection is no one kind a tool places (nothing selected, an
    /// arrow, shapes of several kinds): StickyNotes' Note. A selection that is one kind a tool places gets that
    /// kind's tool (`editor.toolBeside`). At most one plugin may claim it; otherwise ⇧↩ does nothing for those.
    public mutating func insertsBesideByDefault(_ id: ToolID) {
        contribute(id, to: CorePoints.InsertBesideByDefault.self)
    }

    /// The tool whose shape is the plain region of the app, holding whatever is put in it: Frames' Frame. A plugin that
    /// makes shapes that belong together (the states a column goes through) and has no region of its own for them puts one
    /// down around them (`registry.enclosesByDefault`, `editor.place(_:around:)`), naming no other plugin's kind. It must
    /// place a kind that holds shapes. At most one plugin may claim it; otherwise there is none, and they go down bare.
    public mutating func enclosesByDefault(_ id: ToolID) {
        contribute(id, to: CorePoints.EncloseByDefault.self)
    }

    /// The menu a secondary click (a right-click, or a Control-click) opens at the pointer, made
    /// as the click happens; nil, and the click does nothing. At most one plugin may claim it;
    /// otherwise secondary clicks do nothing. It isn't asked while a press is under way.
    public mutating func menuForSecondaryClick(_ make: @escaping @MainActor (CanvasEditor, Pointer) -> NSMenu?) {
        contribute(make, to: CorePoints.SecondaryClickMenu.self)
    }

    /// The menu for the selection, with no click to open it: the items a secondary click on the selected
    /// shapes would open (a menu bar's Shape menu), made when it is asked for, from `omitting`, the
    /// commands to leave out (the ones a menu bar item already runs). Nil: nothing is selected, or
    /// nothing is left to show. At most one plugin may claim it (ContextMenus, in the shipped app);
    /// otherwise the editor has none. `popped` is true when the menu is popped under the selection by a key
    /// or by VoiceOver's Show Menu (`editor.menuForPoppedSelection()`), false for a menu bar's: the item
    /// that pops the menu would only open itself again, so it leaves it out.
    public mutating func menuForSelection(_ make: @escaping @MainActor (CanvasEditor, Set<CanvasCommand>, _ popped: Bool) -> NSMenu?) {
        contribute(make, to: CorePoints.SelectionMenu.self)
    }

    /// Where a drag that moves shapes (a `TranslatingSession`: the selection dragged, a shape just
    /// placed) puts them: `begin` gets the drag as it begins, and returns what each of its events
    /// asks how far to move them, and what draws while it runs (`TranslationAdjuster`), or nil to
    /// leave them following the pointer. At most one plugin may claim it (Snapping, in the shipped
    /// app); otherwise shapes always follow the pointer.
    public mutating func translationAdjuster(_ begin: @escaping @MainActor (CanvasEditor, TranslationStart) -> (any TranslationAdjuster)?) {
        contribute(begin, to: CorePoints.TranslationAdjusters.self)
    }

    /// Which shape takes what a drag moves (a `TranslatingSession`: the selection dragged, or copies of it), let go over
    /// it: `begin` gets the drag as it begins, and returns what each of its events asks for the shape under the pointer that
    /// would take them, and what puts them there at the release (`TranslationTaker`), or nil where none could. While there
    /// is one, it's lit (`editor.dropTargetID`), and nothing shows or changes where they'd be laid down: they follow the
    /// pointer, no container is outlined, and the translation adjuster isn't asked. Never asked for shapes just placed. At most
    /// one plugin may claim it (Moving, in the shipped app); otherwise a drag only lays shapes down.
    public mutating func translationTaker(_ begin: @escaping @MainActor (CanvasEditor, TranslationStart) -> (any TranslationTaker)?) {
        contribute(begin, to: CorePoints.TranslationTakers.self)
    }

    /// What is made of what a drag moves, let go where nothing takes it: `begin` gets the drag as it begins, and returns what each
    /// of its events asks whether something would be, what draws it, and what makes it at the release (`TranslationMaker`), or nil
    /// where none could. While something would, nothing shows or changes where they'd be laid down, as while a shape would take
    /// them. Never asked for shapes just placed. At most one plugin may claim it (Scheduling, in the shipped app).
    public mutating func translationMaker(_ begin: @escaping @MainActor (CanvasEditor, TranslationStart) -> (any TranslationMaker)?) {
        contribute(begin, to: CorePoints.TranslationMakers.self)
    }

    /// What box a drag that resizes a shape (Selection's resize handles) gives it: `begin` gets the
    /// drag as it begins, and returns what each of its events asks for the box, and what draws while
    /// it runs (`ResizeAdjuster`), or nil to leave the box following the pointer. At most one plugin
    /// may claim it (Snapping, in the shipped app); otherwise boxes always follow the pointer.
    public mutating func resizeAdjuster(_ begin: @escaping @MainActor (CanvasEditor, ResizeStart) -> (any ResizeAdjuster)?) {
        contribute(begin, to: CorePoints.ResizeAdjusters.self)
    }

    /// `ShapeRegistrar.placedWithoutTool` for a kind another plugin registers, of `size` and made by `props`: what ⇧↩ beside one puts
    /// down, and what `canvas draw` makes.
    public mutating func placedWithoutTool<P: BoxShapeProps>(_: P.Type, size: CGSize, minimumSize: CGSize = .zero, props: @escaping @MainActor () -> P) {
        contribute(Placement(kind: P.kind, size: size, minimumSize: minimumSize, completion: .edit, props: props), to: CorePoints.Placements.self, for: .kind(P.kind))
    }

    /// Where a shape Insert puts down goes (`editor.insert`): `spot` gets its size and the shapes it
    /// goes beside (the selection, on the board shown; none for anywhere in view), and returns the
    /// frame to put it in, world units, or nil to leave it in the middle of the view. At most one
    /// plugin may claim it (Draw, in the shipped app, where Placing is); otherwise it goes there.
    public mutating func insertionSpot(_ spot: @escaping @MainActor (CanvasEditor, CGSize, [ShapeID]) -> CGRect?) {
        contribute(spot, to: CorePoints.InsertionSpots.self)
    }

    /// Runs inside the deleting transaction, before the shapes are removed. It may change other
    /// shapes, and delete more (their handlers run too), read-only ones included: what it does keeps
    /// the board whole, which a lock doesn't stand in the way of. It may change shapes on other boards
    /// of the file too (`transaction.update(_:on:_:)`), read-only ones included, in the same undo
    /// step: one undo brings back what it took back, on every board. It runs for a shape deleted on
    /// another board too (`transaction.delete(_:on:)`), with `transaction.board` that board, and it may
    /// delete shapes on any board (`delete(inFile:)`). Each shape's handlers run once per transaction,
    /// whichever boards they cross: asking to delete a shape whose deletion is under way does nothing,
    /// and so does asking to delete the owner of the board shown or of one above it. Every shape being
    /// deleted still exists while any handler runs.
    public mutating func willDelete(_ handler: @escaping @MainActor (Set<ShapeID>, inout Transaction) -> Void) {
        contribute(handler, to: CorePoints.WillDelete.self)
    }

    /// Runs inside the transaction that moves parts of shapes to other places (`Transaction.moveParts`: a row into
    /// another table, out into a new one), after every shape bound to one is bound to where it went: what names a part
    /// as a value (a mention of a row, a pill for one) renames it there, on any board, in the same step. `moves` says
    /// where each part went (a part of another shape, or a shape as a whole, part nil).
    public mutating func partsMoved(_ handler: @escaping @MainActor ([PartAddress: PartAddress], inout Transaction) -> Void) {
        contribute(handler, to: CorePoints.PartsMoved.self)
    }

    /// Says which shapes stand in for a shape (Topology's index: the stand-ins whose record names it, on any board the editor
    /// can show), so the core's part lifecycle (`Transaction.removeParts`, `moveParts`) reaches a binding to a part through a
    /// pill for its shape (a key to a column on another board) in the same step; and `names`, the one shape a stand-in's own record
    /// names (nil for any other shape), so a pill the same step put down earlier, which the index doesn't hold yet, is reached too.
    /// `namers`, the shapes whose records name a shape as a value (a note whose text mentions a table's row), on any board the
    /// editor can show, is what `Transaction.shapesNaming(_:)` reads: `moveParts` renames a moved part's names in them.
    /// One plugin at most gives it.
    public mutating func standInLookup(_ lookup: @escaping @MainActor (CanvasEditor, ShapeID) -> [ShapeID],
                                       names: @escaping @MainActor (AnyShapeRecord, Registry) -> ShapeID? = { _, _ in nil },
                                       namers: @escaping @MainActor (CanvasEditor, ShapeID) -> [ShapeID] = { _, _ in [] }) {
        contribute(StandInLookup(lookup: lookup, names: names, namers: namers), to: CorePoints.StandInLookups.self)
    }

    /// Keeps a shape of this kind when it's deleted but what holds it isn't: asked of each one asked for, as the
    /// board is in the transaction (`Transaction.delete`), unless the container it's in goes too. What it says is why
    /// it stays ("SKILL.md stays"), and nil lets it go: a kept shape is refused, so it shakes and VoiceOver hears why,
    /// and the rest asked for go. A shape that goes with a board's owner is never asked about, nor one its own step made.
    public mutating func keepsOnDelete<P: ShapeProps>(_: P.Type, _ rule: @escaping @MainActor (ShapeRecord<P>, Transaction) -> String?) {
        contribute({ record, transaction in record.typed(as: P.self).flatMap { rule($0, transaction) } },
                   to: CorePoints.KeepsOnDelete.self, for: .kind(P.kind))
    }

    /// `ShapeRegistrar.keepsInStep` for another plugin's kind.
    public mutating func keepsInStep<P: ShapeProps>(_: P.Type, _ rule: @escaping StepRule) {
        contribute(KeptInStep(readsProps: false) { before, record, _ in rule(before, &record) }, to: CorePoints.KeepsInStep.self, for: .kind(P.kind))
    }

    /// Provides a layout input: what `context.layoutInput(key, of:)` reads for a shape nothing set
    /// one for. Asked when the core lays a shape out, of the editor's file and, mid-transaction, of
    /// the file as the transaction leaves it, so a shape that isn't committed yet is laid out as
    /// it will be. Answer from the record and the reading alone, and cheaply: a board first shown
    /// asks for every shape of the kinds that read the key. Nil for a shape with none.
    ///
    /// Whoever provides a key says when its answer for a shape changes for a reason other than a
    /// change to that shape's own record (`editor.shapesDidChangeLayout`): the core keeps what it
    /// laid out until then. That holds for a shape the same commit added or changed too: a
    /// service that hears the commit first may have asked for it already, and been answered from
    /// what the provider's own service kept of the file before. One provider a key.
    public mutating func layoutInput<V>(_ key: LayoutInputKey<V>,
                                        _ provide: @escaping @MainActor (AnyShapeRecord, LayoutReading) -> V?) {
        contribute(LayoutProvider(name: key.name) { record, reading in provide(record, reading) }, to: CorePoints.LayoutProviders.self)
    }

    /// Shapes that can't change while `isReadOnly` says so of them (Locking's locked shapes): no
    /// transaction changes, restacks or deletes one, a drag leaves it where it is, and it isn't
    /// edited. Each such try is refused, and services hear which shapes it was
    /// (`EditorService.didRefuseChanges`). The change that leaves a shape no longer read-only (the
    /// one that unlocks it) goes through, and so does what a deletion does to keep the board whole:
    /// its `willDelete` handlers' changes (a read-only dependent goes with its shape), and a
    /// read-only shape letting go of one that's deleted (`ShapeReferencing`), which keeps it as it's
    /// drawn. What a read-only shape holds is read-only too, and takes nothing new: what's in it, if
    /// it's a container (a locked frame), and the board it owns, if it owns one, and every board under
    /// that (a locked subboard: entered, but nothing on it changes). The rule reads only the record
    /// it's given: a transaction asks it of a shape before and after a change, and the detail panel of
    /// the record it shows. A transaction asks about every shape it changes, so keep it cheap.
    ///
    /// `mayBeDeleted`: the shape is only read, and still goes when it's deleted, with what it holds
    /// (a plugin's skill, whose words are somebody else's, taken off the board).
    ///
    /// `leavingBoardsOpen`: only the shape itself is held, where it is and as it is, and the board it owns
    /// is anybody's: a card something outside the file keeps (a calendar's meeting), which nobody moves or
    /// deletes here and everybody writes on. A container it holds is held as any read-only one is. What
    /// keeps such shapes writes them from outside (`CanvasEditor.fromOutside(_:)`), which these rules, and
    /// no others, let through.
    public mutating func readOnlyShapes(mayBeDeleted: Bool = false, leavingBoardsOpen: Bool = false,
                                        where isReadOnly: @escaping @MainActor (AnyShapeRecord) -> Bool) {
        contribute(CorePoints.ReadOnlyRule(mayBeDeleted: mayBeDeleted, leavesBoardsOpen: leavingBoardsOpen, holds: isReadOnly),
                   to: CorePoints.ReadOnlyRules.self)
    }

    /// What a place takes in: `judge` is asked about shapes about to come into a container, or onto a
    /// board's top level, from somewhere else or new to the file (`Admission`: each shape as it would be
    /// put, the place it leaves and the one it goes to, what it carries, the file as the transaction
    /// leaves it, and whether it's a change or only a try), and any judge's refusal refuses them all, as a
    /// read-only container refuses what would join it: nothing changes, a drop glides back with no step,
    /// a key's nudges go back, `editor.transactWhole` gives the whole up (a paste, a move), a container
    /// resized over a shape leaves it out, a drag's hint outlines no container that would refuse what's
    /// dragged, and what the verdict names shakes, with what it says heard. Never asked for a shape
    /// staying where it is, for what a deletion lets go of, for an undo or a redo putting a step back,
    /// or with no judge installed. Keep it cheap: every drop, placement and move asks it.
    public mutating func admission(_ judge: @escaping @MainActor (Admission) -> Admission.Verdict) {
        contribute(judge, to: CorePoints.Admissions.self)
    }

    /// What a shape a person places is written as, where it lands (`PlacementFit`): every placement of
    /// the core's (`editor.place(_:at:)`, `place(_:in:)`, `placeAtKeyboard`, Insert, shapes placed later,
    /// `place(_:around:)`'s new container) hands `fit` the shape, once settling has said where it goes, in
    /// the placement's own step, and writes back what it answers (nil: nothing), under the shape's id, of
    /// another kind only when the placement's kind is open (`Placement.kindIsOpen`); the shape is settled
    /// again, since it may be laid out another size. Each plugin's in plugin order, each handed the
    /// record as the last wrote it, then the kind's own (`ShapeRegistrar.placementFit`). Never asked of a paste, a
    /// duplicate, a draw or any other insert.
    public mutating func placementFit(_ fit: @escaping @MainActor (PlacementFit) -> AnyShapeRecord?) {
        contribute(fit, to: CorePoints.PlacementFits.self)
    }

    /// The color a shape's symbol has wherever it is listed by its kind, when it has one of its own
    /// (Colors' shapes with a color), asked of one shape at a time: `editor.tint(of:)` answers the
    /// first plugin's color that isn't nil, else the kind's (`ShapeRegistrar.tint`). Asked per row
    /// shown, never per frame, but keep it cheap. A color that changes by anything but a commit to
    /// the shape (the file's colors) says so with `editor.shapeTintsDidChange()`.
    public mutating func shapeTints(_ tint: @escaping @MainActor (AnyShapeRecord, CanvasEditor) -> NSColor?) {
        contribute(tint, to: CorePoints.ShapeTints.self)
    }

    /// The part of a board that is something without a shape in it, in world units: what an overlay on its floor draws (a day's
    /// hours), nil on a board it draws nothing on. What shows a board whole takes it in with the board's shapes: a first visit,
    /// Zoom to Fit, Home and End, and a picture of it (`editor.boardBounds`). Read as each is asked, for the board shown and, as one is
    /// read or pictured, another of the file.
    public mutating func boardArea(_ area: @escaping @MainActor (BoardID, CanvasEditor) -> CGRect?) {
        contribute(area, to: CorePoints.BoardAreas.self)
    }

    /// How far above a shape's box something of its own is drawn at 100%, in world units (a title's pill, Adornments'): what a
    /// container that stands its contents in a line (`ShapeContaining.contentLine`) keeps clear over each, the farthest any plugin
    /// says. Asked as a step that touched the line finishes, of the shape as the step leaves it; what an answer reads besides is as it
    /// was before the step.
    public mutating func roomOver(_ room: @escaping @MainActor (AnyShapeRecord, ShapeContext) -> CGFloat) {
        contribute(room, to: CorePoints.RoomsOver.self)
    }
}

extension ScopedRegistrar {
    /// What a copy of one of these shapes takes that its record doesn't have: something the file keeps of it outside it, or worked out of
    /// shapes that may not go where the copy lands. Answers the record as it's copied, given it as it is on its board, by every handler for
    /// its kind in plugin order. Asked by whatever copies shapes (`editor.asCopied`), for those under a board it copies too.
    public mutating func takesWhenCopied(_ adds: @escaping @MainActor (AnyShapeRecord, CanvasEditor) -> AnyShapeRecord) {
        contribute(adds, to: CorePoints.CopyAdditions.self)
    }
}

extension CanvasEditor {
    /// A shape of the file as a copy of it is made (`takesWhenCopied`).
    public func asCopied(_ record: AnyShapeRecord) -> AnyShapeRecord {
        registry.contributions(to: CorePoints.CopyAdditions.self, for: record.kind).reduce(record) { $1($0, self) }
    }
}

/// Registers things for one shape kind; everything is stamped with that kind.
@MainActor
public struct ShapeRegistrar<Definition: ShapeDefinition> {
    let pluginID: PluginID
    var contributions: [RawContribution] = []

    init(pluginID: PluginID) { self.pluginID = pluginID }

    public var kind: ShapeKind { Definition.Props.kind }

    /// A contribution for this kind. A horizontal plugin publishes its sugar as a `ShapeRegistrar`
    /// extension in its own module, calling this with its own point, so a vertical opts in with
    /// one line (`shape.title { ... }`) and never names the kind.
    public mutating func contribute<P: ExtensionPoint>(_ value: P.Contribution, to point: P.Type) {
        contributions.append(RawContribution(value, to: P.self, for: .kind(kind), from: pluginID))
    }

    /// A toolbar tool that places this shape where the canvas is pressed, and its item in the Insert
    /// menu, which puts one down without the pointer (`CanvasCommand.insert`; a right-click on empty
    /// board offers the same, where it was clicked). Its id is the kind's, unless you give one (a kind
    /// with two place tools needs to). `making`: what makes one where no person places it
    /// (`registry.placement(for:)`), when that's another size than a person's.
    public mutating func tool(_ id: ToolID? = nil, label: String, systemImage: String, image: ToolImage? = nil, placing placement: Placement,
                              making: Placement? = nil) {
        tool(id, label: label, systemImage: systemImage, image: image, placing: placement, making: making) { _ in PlaceShapeTool(placement) }
    }

    /// What makes a shape of a kind that has no tool: nothing in the toolbar or the Insert menu, but ⇧↩ beside one of
    /// its kind puts one down (`editor.insertBeside`), and `canvas draw` makes them (`registry.placement(for:)`), which alone does for a
    /// placement that is `onlyByPrograms()`.
    /// A kit switches it, as it does a tool. A kind with a tool that places it says what makes one there (`making:`).
    public mutating func placedWithoutTool(_ placement: Placement) {
        contribute(placement, to: CorePoints.Placements.self)
    }

    /// The kind's own fit of a placed shape to where it landed (`registrar.placementFit`), asked after every plugin's:
    /// what a shape of this kind is once the others have written it. One that makes it another size gives it the frame
    /// the placement would have given one that size (`PlacementFit.frame(of:)`). Asked of a shape of another kind that
    /// lands as this one, too.
    public mutating func placementFit(_ fit: @escaping @MainActor (ShapeRecord<Definition.Props>, PlacementFit) -> ShapeRecord<Definition.Props>?) {
        contribute({ asked in asked.record.typed(as: Definition.Props.self).flatMap { fit($0, asked) }.map { AnyShapeRecord($0) } },
                   to: CorePoints.PlacementFits.self)
    }

    /// A toolbar tool that puts this shape down its own way (a drag that draws its rect, as the Frame
    /// tool's does), made per editor by `make`. `placement` is what it places, for the tool to put
    /// down (`editor.place`, a click's) and for what makes shapes without the pointer, which reads
    /// it as the kind's tool's (`registry.placement(for:)`: `canvas draw`), or `making` if it's given.
    /// Its id is the kind's, unless you give one.
    public mutating func tool(_ id: ToolID? = nil, label: String, systemImage: String, image: ToolImage? = nil, placing placement: Placement,
                              making: Placement? = nil, _ make: @escaping @MainActor (CanvasEditor) -> any Tool) {
        precondition(placement.kind == kind && making.map { $0.kind == kind } ?? true, "\(kind)'s tool must place \(kind), not \(placement.kind)")
        let descriptor = ToolDescriptor(id: id ?? ToolID(placing: kind), label: label, systemImage: systemImage, image: image)
        contributions.append(RawContribution(ToolRegistration(descriptor: descriptor, placement: placement, making: making, make: make),
                                             to: CorePoints.Tools.self, for: .any, from: pluginID))
        // Every tool that places a shape has its item in Insert, so a new kind is put down from the menu bar with no code of its own.
        let tool = descriptor.id
        // A kit's tools' items go in its submenu (`KitShapes`), once the registry knows the kit.
        contributions.append(RawContribution(CommandRegistration(command: .insert(tool), title: label, section: InsertMenu.Shapes.self,
                                                                 placement: .natural, answering: nil, moment: .whenIdle, menuTitle: nil,
                                                                 isChecked: nil, isEnabled: { $0.editor.canInsert(tool) }, run: { subject in
                                                                     if let point = subject.point {
                                                                         subject.editor.insert(tool, at: point)
                                                                     } else {
                                                                         subject.editor.insert(tool, beside: subject.shapes)
                                                                     }
                                                                 }, inserts: tool),
                                             to: CorePoints.Commands.self, for: .any, from: pluginID))
    }

    /// How a shape of this kind is made when Insert puts it down beside one shape (`editor.insert`):
    /// `make` is handed the shape its placement made and the shape it goes beside, and gives back the
    /// shape to put down, of this kind (StickyNotes' takes that shape's color, as tldraw's adjacent
    /// notes do). One per kind.
    public mutating func madeBeside(_ make: @escaping @MainActor (AnyShapeRecord, AnyShapeRecord) -> AnyShapeRecord) {
        contribute(MadeBesideShape(make: make), to: CorePoints.MadeBeside.self)
    }

    /// What the kind is called, and its symbol, wherever a shape is shown by its kind (a panel's
    /// header, a row, a message): for a kind no tool places (an arrow, drawn from a port), which is
    /// otherwise called by its id. `registry.label(of:)` reads it.
    public mutating func label(_ name: String, systemImage: String) {
        contribute(KindLabel(name: name, systemImage: systemImage), to: CorePoints.KindLabels.self)
    }

    /// The kind's color: its symbol's wherever a shape is shown by its kind on a neutral surface (a
    /// row, a picker, a mention's pill), so a kind has one color in every list. A dynamic color
    /// follows light and dark. `registry.label(of:)` reads it; a kind without one is untinted.
    public mutating func tint(_ color: NSColor) {
        contribute(KindTint(color: color), to: CorePoints.KindTints.self)
    }

    /// Keeps what the kind's shapes hold in step as they're written: two values that say one thing
    /// (a type's color, held as its color and written in its schema). Every transaction asks `rule`
    /// of a shape it puts in (`before` nil: an insert, a paste, a draw; a shape moved onto another
    /// board is not put in, and is asked nothing) and of one whose added values a change changes (`before` the shape as it was), with the
    /// record as it's being written, before the read-only rules judge it, so the rule's writes are in
    /// the same commit and the same step, whoever wrote the shape. A change that only moves a shape,
    /// or changes only its props, asks nothing, and undo and redo put a step back whole. The rule may
    /// change what the shape holds, never its id, place in the stack or container, and its values are
    /// taken as its kind has them after (`normalized`). Keep it cheap: it's asked of every write of
    /// the kind's added values (a title typed, a value set).
    public mutating func keepsInStep(_ rule: @escaping StepRule) {
        contribute(KeptInStep(readsProps: false) { before, record, _ in rule(before, &record) }, to: CorePoints.KeepsInStep.self)
    }

    /// `keepsInStep` where one of the two things that say the same is in the kind's props (a type card's fields, and the schema it
    /// holds): asked of every write of the shape, a drag's too, so compare the props the rule reads first and leave the rest alone.
    /// `shape` finds a shape of the file by its id as the transaction leaves it (what a value names: a type, by its title).
    public mutating func keepsPropsInStep(_ rule: @escaping PropsStepRule) {
        contribute(KeptInStep(readsProps: true, rule: rule), to: CorePoints.KeepsInStep.self)
    }
}

/// A kind's rule for what its shapes hold, kept in step as they're written (`keepsInStep`): handed
/// the shape as it was (nil for one going in) and as it's being written, which it may change.
public typealias StepRule = @MainActor (_ before: AnyShapeRecord?, _ record: inout AnyShapeRecord) -> Void

/// The same for a kind whose props say one of the values (`keepsPropsInStep`), with what finds a shape of the file by its id.
public typealias PropsStepRule = @MainActor (_ before: AnyShapeRecord?, _ record: inout AnyShapeRecord, _ shape: (ShapeID) -> AnyShapeRecord?) -> Void

/// A kind's rule as the registry holds it, and whether a change of the props alone asks it.
@MainActor
struct KeptInStep {
    let readsProps: Bool
    let rule: PropsStepRule
}

// Placements, gated by the type system: only box shapes can be placed, and only editable ones can
// be placed straight into editing.
extension ShapeRegistrar where Definition.Props: BoxShapeProps {
    /// Centered where the canvas is pressed, and following the pointer until release. `minimumSize`:
    /// the smallest its shapes are drawn, whoever draws one (`Placement.minimumSize`).
    public func placement(size: CGSize, minimumSize: CGSize = .zero, props: @escaping @MainActor () -> Definition.Props) -> Placement {
        Placement(kind: kind, size: size, minimumSize: minimumSize, completion: .translate, props: props)
    }
}

extension ShapeRegistrar where Definition: Editable, Definition.Props: BoxShapeProps {
    /// Centered where the canvas is pressed, following the pointer until release, and then being
    /// edited (placed with no press under way, at once). `minimumSize`: the smallest its shapes are
    /// drawn, as `placement(size:minimumSize:props:)`'s.
    public func editingPlacement(size: CGSize, minimumSize: CGSize = .zero, props: @escaping @MainActor () -> Definition.Props) -> Placement {
        Placement(kind: kind, size: size, minimumSize: minimumSize, completion: .edit, props: props)
    }
}

/// A toolbar tool. Its key, if it has one, is a keyboard shortcut, which the plugin that claims key
/// strokes keeps (Keyboard, in the shipped app).
public struct ToolDescriptor: Identifiable, Sendable {
    public var id: ToolID
    public var label: String
    public var systemImage: String
    /// A picture of its own where no SF Symbol is one (a product's mark), in place of `systemImage` on its button and its menu items.
    public var image: ToolImage?

    public init(id: ToolID, label: String, systemImage: String, image: ToolImage? = nil) {
        self.id = id
        self.label = label
        self.systemImage = systemImage
        self.image = image
    }

    /// What its button shows, a template image the control tints.
    @MainActor public var picture: NSImage? { image?.make() ?? NSImage(systemSymbolName: systemImage, accessibilityDescription: nil) }
}

/// A tool's own picture: a template image, made as it's shown, as big as an SF Symbol beside it is.
public struct ToolImage: Sendable {
    let make: @MainActor @Sendable () -> NSImage

    public init(_ make: @escaping @MainActor @Sendable () -> NSImage) { self.make = make }
}

/// What a kind is called, its symbol and its color, wherever a shape is shown by its kind:
/// `registry.label(of:)`.
public struct KindLabel: Hashable, Sendable {
    public var name: String
    /// An SF Symbol; nil for a kind that has none.
    public var systemImage: String?
    /// The symbol's color on a neutral surface (`ShapeRegistrar.tint`); nil for a kind that has none.
    public var tint: NSColor?

    public init(name: String, systemImage: String?, tint: NSColor? = nil) {
        self.name = name
        self.systemImage = systemImage
        self.tint = tint
    }
}

/// "Put one of these here", with `editor.place`: used by place tools, and by any plugin that
/// creates shapes the same way (the select tool's double-click). What a kind's tool places is
/// `registry.placement(for:)`.
public struct Placement {
    public let kind: ShapeKind
    /// The size of what it places.
    public let size: CGSize
    /// The smallest its shapes are drawn, the one place a kind says it, which whatever draws one keeps
    /// to: a tool that draws its shape's rect with a drag (the Frame tool), `canvas draw`, which refuses
    /// a `size:` under it, and the kind's own resizing, which it hands this (`resizable(minimumSize:)`).
    /// Zero for none.
    public let minimumSize: CGSize
    /// Whether what it places may become another kind where it lands (a double-click's: what the canvas
    /// makes there is open), as a plugin that fits a placed shape to its place says
    /// (`registrar.placementFit`); a tool keeps its kind. False unless `openingKind()` says so, and kept
    /// by `mapping`, `sized` and `setting`.
    public private(set) var kindIsOpen = false
    /// Whether only a program makes one (`canvas draw`), and no person's key or command does (`onlyByPrograms()`). Kept as `kindIsOpen` is.
    public private(set) var isOnlyByPrograms = false
    /// Whether only a person puts one down, and no program makes one (`onlyByHand()`). Kept as `kindIsOpen` is.
    public private(set) var isOnlyByHand = false
    /// Whether the tool that places it puts one down as it's picked (`atOnce()`). Kept as `kindIsOpen` is.
    public private(set) var isAtOnce = false
    let completion: Completion
    let make: @MainActor (CGRect) -> AnyShapeRecord

    /// What follows the put: the shape follows a press (or settles at once with none), then, for `.edit`, is edited;
    /// `.settled` puts it down settled at once whatever the press, selects nothing and edits nothing (`settled()`).
    enum Completion { case translate, edit, settled }

    init<P: BoxShapeProps>(kind: ShapeKind, size: CGSize, minimumSize: CGSize, completion: Completion, props: @escaping @MainActor () -> P) {
        self.init(kind: kind, size: size, minimumSize: minimumSize, completion: completion) { frame in
            var shape = props()
            shape.frame = frame
            return AnyShapeRecord(ShapeRecord(shape))
        }
    }

    private init(kind: ShapeKind, size: CGSize, minimumSize: CGSize, completion: Completion, make: @escaping @MainActor (CGRect) -> AnyShapeRecord) {
        self.kind = kind
        self.size = size
        self.minimumSize = minimumSize
        self.completion = completion
        self.make = make
    }

    /// The shape it puts down centered on `point` (what `editor.place` inserts there), in no
    /// document yet: for a plugin that creates shapes some other way than with the pointer (the
    /// command line's `draw`).
    @MainActor
    public func shape(at point: CGPoint) -> AnyShapeRecord {
        make(CGRect(center: point, size: size))
    }

    /// The same placement, with every shape it places changed by `transform` after it is made, in a
    /// frame of the placement's size centered where it lands: for a plugin that puts down a record it
    /// built (a shape of a kind with extra values set, props another plugin's data fills in). The record
    /// keeps its id, kind and frame unless `transform` changes them; a record of another kind is a
    /// precondition failure (a placement is of one kind).
    public func mapping(_ transform: @escaping @MainActor (AnyShapeRecord) -> AnyShapeRecord) -> Placement {
        let make = make, kind = kind
        return Placement(kind: kind, size: size, minimumSize: minimumSize, completion: completion) { frame in
            let record = transform(make(frame))
            precondition(record.kind == kind, "a placement of \(kind) shapes can't make \(record.kind) ones")
            return record
        }.keeping(self)
    }

    /// The same placement, of shapes this size: what it makes is placed in a frame of `size` centered
    /// where it lands (or in the rect it is given, `editor.place(_:in:)`). Its smallest size stays.
    public func sized(_ size: CGSize) -> Placement {
        Placement(kind: kind, size: size, minimumSize: minimumSize, completion: completion, make: make).keeping(self)
    }

    /// The same placement, its kind open (`kindIsOpen`): what it places may be made another kind where it
    /// lands, by a plugin that fits a placed shape to its place. A double-click's, which makes whatever
    /// suits the spot; a tool's stays closed.
    public func openingKind() -> Placement {
        var open = self
        open.kindIsOpen = true
        return open
    }

    /// The same placement, for programs alone: `canvas draw` makes what it makes (`registry.placement(for:)`), and nothing a person does puts
    /// one down (`registry.placementByHand(for:)` is nil, and ⇧↩ beside one makes what it makes beside a kind nothing places). For a kind
    /// whose shape is nothing until it's said which thing it is, with nowhere for a person to say so (a calendar's day).
    public func onlyByPrograms() -> Placement {
        var programs = self
        programs.isOnlyByPrograms = true
        return programs
    }

    /// The same placement, for a person alone: its tool puts one down, and `registry.placement(for:)` is nil, so `canvas draw` makes none. For a
    /// kind that is where a person says what they want, and becomes that (the GitHub kit's field).
    public func onlyByHand() -> Placement {
        var hand = self
        hand.isOnlyByHand = true
        return hand
    }

    /// The same placement, which its tool puts down as it's picked, somewhere clear in the middle of the view, as Insert does with nothing
    /// selected (`editor.setTool`): there's no press on the canvas, and the tool is never current. For a shape typed into at once, whose place is
    /// whatever it's asked from.
    public func atOnce() -> Placement {
        var once = self
        once.isAtOnce = true
        return once
    }

    /// This placement with what `other` says beyond what it makes (`kindIsOpen`, `isOnlyByPrograms`, `isOnlyByHand`, `isAtOnce`).
    private func keeping(_ other: Placement) -> Placement {
        var kept = self
        (kept.kindIsOpen, kept.isOnlyByPrograms) = (other.kindIsOpen, other.isOnlyByPrograms)
        (kept.isOnlyByHand, kept.isAtOnce) = (other.isOnlyByHand, other.isAtOnce)
        return kept
    }

    /// The same placement, put down settled where it lands and left at that: no press follows it, nothing is selected
    /// or edited, and the tool stays. What a plugin puts down beside the work under way while the keyboard stays where
    /// it is: a type made for an endpoint's body while its line or card has the caret (Types' `newType(…editing: false)`).
    public func settled() -> Placement {
        Placement(kind: kind, size: size, minimumSize: minimumSize, completion: .settled, make: make).keeping(self)
    }

    /// The same placement, its shape selected where it lands and not edited: one with nothing left to type (a database named
    /// before it's put down: `/database shop`). One that edits nothing is as it was.
    public func unedited() -> Placement {
        Placement(kind: kind, size: size, minimumSize: minimumSize, completion: completion == .edit ? .translate : completion, make: make).keeping(self)
    }

    /// The same placement, with an added property set on every shape it places:
    /// `note.placement(size: size) { StickyNote() }.setting(TitleProperty.self, to: "Zone")`. A
    /// value its kind doesn't opt into is dropped as the shape is placed.
    public func setting<P: ShapeProperty>(_: P.Type, to value: P.Value) -> Placement {
        let make = make
        return Placement(kind: kind, size: size, minimumSize: minimumSize, completion: completion) { frame in
            var record = make(frame)
            record[P.self] = value
            return record
        }.keeping(self)
    }
}
