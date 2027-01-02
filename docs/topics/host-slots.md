# Host slots

What a board's window puts around its canvas, and what the app takes from the plugins besides, said by plugins and placed by the host: views over the canvas,
the sidebar, the inspector, the window's subtitle, settings panes, tool tips, the Keyboard Shortcuts window's rows,
the menu bar's commands and the keys menus show, what Copy as Image draws and the commands the app's server runs;
CanvasUI's `BoardChrome` (the panes as sheets over a canvas that fills the window), the inspector's rule, the panes, the Settings window,
the Keyboard Shortcuts window and the menu bar; and the window's look every surface around the board shares (Chrome's `ChromeStyle`).

Related: [build](build.md), [command line](command-line.md), [detail panel](detail-panel.md), [boards](boards.md), [jump to](jump-to.md),
[keyboard](keyboard.md), [language models](language-models.md), [decision models](decision-models.md), [embedding models](embedding-models.md), [find](find.md),
[editor](editor.md), [plugins and kinds](plugins-and-kinds.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Host slots](../plugin-system.md#host-slots).

## Architecture

- **Why it exists.**
  A plugin can't import the window (CanvasUI), and the app and CanvasUI may import only the core, so neither can hand the other a view.
  A module that imported every plugin, Composition, used to join them (`boardChrome`, `detailPanel`, `boardPath`, `coveredTop`, `boardName`, `settings`,
  `help` and `commands(in:)`); it's gone, and nothing joins them now.
  The core (`Sources/Canvas/Plugins/HostSlots.swift`, which imports SwiftUI, since its slots hold views, and the wire,
  whose types the commands are said in) declares what passes between them: fourteen extension points, each the core's (`owner` is `.core`, so always installed),
  each conformed in an extension with a `summary`.
  A plugin contributes from its own `register`, with no plugin value of its own for it (nothing can be missing),
  and a list without the plugin is a window without its piece.
  It knows no plugin and no window.
- **The fourteen slots**, what a plugin says and what the host reads (all `Registry` extensions, public):
  - Views over the canvas (`HostOverlays`, a list in plugin order, a later one over an earlier; the report's `host overlay`):
    `registrar.hostOverlay(alignment:coveredTop:) { editor, onExit in … }` (`alignment` `.center` and `coveredTop` zero by default).
    Read as `registry.hostOverlays` (`HostOverlay`: `alignment`, `coveredTop`, `view(for:onExit:)`) and `registry.hostCoveredTop(on:)`,
    the most any says for a board.
    Not a `CanvasOverlay`, which the canvas draws into itself in the world.
    Shipped: Boards' path (`.top`, covering `BoardPath.coveredHeight(on:)`), then Jump To's palette, over it, then Constraints' board funnel (`.topLeading`,
    covering nothing: whether it shows is the editor's, and on a subboard's board the path's reach covers its row; it is last in the shipped list,
    so over the palette, which it would cover in a canvas under about 860 wide: the two never have the canvas together,
    since each opens through `editor.presentModalOverlay(_:dismiss:)` (which closes the one that had it) and the funnel draws nothing while another has it
    (`editor.modalOverlay`): [constraints](constraints.md)).
    An overlay that takes the whole canvas (a scrim and a card or a field) says so as it opens and closes,
    `editor.presentModalOverlay(_:dismiss:)` and `dismissModalOverlay(_:)` (observed `editor.modalOverlay`, one at a time):
    the one that had it is closed by the `dismiss` it gave, and a view that would sit where the modal one's is leaves while another has the canvas.
    Jump To's palette and Constraints' popover do.
    A view that sits on the path's row at the canvas's edge takes its top from `BoardPath.rowMidline` and its room from `BoardCrumbs.pillWidth` (the path tells
    it as it is laid out; zero while it shows nothing), and its look from Chrome's floating pill (`ChromeStyle.floatPillHeight`, `floatPillPadding`,
    `floatPillFont`, `floatMargin`: the zoom label's and the minimap's, which read them too).
  - The sidebar (`HostSidebars`, keyed, at most one, a second `RegistryError.conflict`; `host sidebar`):
    `registrar.hostSidebar(width:keyboardEntry:) { editor, onExit in … }`: the view, how wide the window makes it (`PaneWidth`: `min`, `ideal`, `max`,
    the width it starts at and the narrowest and widest a drag of its edge takes it to, `clamped(_:)` a width the person left kept within them; `.standard`,
    200, 260 and 400, by default), and the view in it that takes the keyboard when the window gives the sidebar the keyboard (none named by default:
    the window then looks for one).
    Read as `registry.hostSidebar` (`HostSidebar`: `width`, `keyboardEntry`, `view(for:onExit:)`).
    Shipped: the table of contents' list (`TableOfContentsPlugin`, from its own `register`, its outline the entry: [table of contents](table-of-contents.md)).
  - The inspector (`HostInspectors`, keyed, at most one, a second `RegistryError.conflict`; `host inspector`):
    `registrar.hostInspector(width:shownWhile:isRequested:onDismiss:keyboardEntry:) { editor, onExit in … }` (`width` as the sidebar's; `shownWhile`,
    whether it has something to show now, read in a view's body, always by default; never requested, nothing on dismissal and no entry named, by default).
    Read as `registry.hostInspector` (`HostInspector`: `width`, `shownWhile`, `isRequested`, `onDismiss`, `keyboardEntry`, `view(for:onExit:)`).
    Shipped: the detail panel (`DetailPanelPlugin`), with something to show while shapes are selected,
    requested while a takeover or a band is active (`registry.activeDetailTakeover(in:)`, `activeDetailBand(in:)`),
    dismissal running that takeover's `onEscape`, then the band's `onCancel`.
  - The page (`HostPages`, keyed, at most one; `host page`): what the window shows in place of its board while there is one to show:
    `registrar.hostPage(isShown:showsList:setShowsList:keyboardEntry:) { editor in … }`.
    `showsList` and `setShowsList` are the list along its leading edge, which the window's Sidebar button and View › Show Sidebar show and hide while it shows
    (nil: it has none now, and they dim), and `keyboardEntry` the view of a part of it (`HostPage.Part`: `.list`, `.contents`) that takes the keyboard,
    as it opens, by View › Focus Sidebar and as F6 goes between them.
    Read as `registry.hostPage` (`HostPage`: `isShown`, `showsList`, `setShowsList`, `keyboardEntry`, `view(for:)`) and `editor.isBoardCovered`.
    While it shows it is all there is: over the whole window, its title bar's row too (`paneTitleRow`), the canvas hidden under it (not drawn, no clicks,
    no keys,
    not read by VoiceOver), and no sheet, tool, view over the canvas or subtitle.
    A key and the menu bar then run only commands declared `whileCovered: true` ([editor](editor.md)).
    The canvas is the same view and the editor is told the same edges are covered, so the board is found as it was left,
    and the keyboard goes back to the canvas as the page goes (CanvasUITests' `coverTests`).
    Shipped: FullPage's ([full page](full-page.md)).
  - The window's subtitle (`WindowSubtitles`, keyed, at most one; `window subtitle`): `registrar.windowSubtitle { editor in … }`, nil for none.
    Read as `registry.windowSubtitle(for:)`.
    Shipped: Boards, the board shown's crumb's title, none on the root.
  - The files a plugin can start (`NewFiles`, keyed by menu and title, in plugin order; `new file Today`):
    `registrar.newFile(title, in: menu) { NewFile(…) }`, or `registrar.newFile(title, in: menu, asking: { done in form })` for one asked something first.
    Read as `registry.newFiles` (`NewFileItem`: `menu`, `title`, `file` or `form`).
    A `NewFile` is its `name`, its `kits` and what is on it (`start`); `BoardDocument.start(_:)` writes it (`editor.start(new)`, from outside, so no
    step and no edit) and calls the board that until it has a file, the name its save offers too.
    `BoardMenus.newFiles(registry)` puts a submenu a `menu` after File ▸ New, none where no plugin gives one; `NewBoards` (CanvasUI) runs an item,
    with no board open too, and shows a form in one `SecondaryWindow`: asked again it's that window, another item's replaces it, and `done` counts once.
    `NewBoards.shared.show` and `bringForward` are what a test replaces to see the board made and the window without opening either.
    CanvasUITests' `newBoardsTests`.
    Shipped: none yet.
  - Settings panes (`SettingsPanes`, keyed by title, in plugin order; `settings pane AI`): `registrar.settingsPane(title, isOptional:) { … }`,
    the view made each time the window opens, handed no editor.
    Read as `registry.settingsPanes` (`SettingsPane`: `title`, `isOptional`, `view()`).
    An optional one (what the app does without) is folded away under "Optional", below the rest, so a newcomer meets one key's field;
    it is made when that's opened.
    A button that needs one opens the window at it by its title (`SettingsWindow.show(pane:)`, the title sent as `showSettings:`'s sender,
    `ModelSettingsView.showSettings(pane:)`): it is unfolded, with the keyboard in its field.
    Shipped: AI, which `LanguageModelsPlugin(model:)` adds only when its model is an `AppModel`, over that model's files,
    so the pane and the model read one connection, and a registry built with a test's `ScriptedLanguageModel` has no pane and never points
    at the app's files ([language models](language-models.md)); then, optional, Rule checking, the TypeSafe key's, which `DecisionModelsPlugin(model:)` adds
    only when its model is a `JevModel` ([decision models](decision-models.md)), and Measuring links, the OpenAI key's, which `EmbeddingModelsPlugin(model:)`
    adds only when its model is an `OpenAIEmbeddingModel` ([embedding models](embedding-models.md)).
    The window tells each pane whether it's the first (`EnvironmentValues.settingsPaneTakesFocus`, the core's, true by default),
    and only the first takes the keyboard as it opens.
  - Tool tips (`ToolTips`, keyed, at most one; `tool tips`): `registrar.toolTips { tool, registry in … }`.
    Read as `registry.toolTip(for:)`, the tool's label without one.
    Shipped: Keyboard, `registry.help(for:)` ("Note (N)").
  - The Keyboard Shortcuts window's rows (`KeyboardHelp`, keyed, at most one; `keyboard help`): `registrar.keyboardHelp { registry in … }`,
    `[KeyboardHelpRow]` (`keys` as they're written, `title`, `place`: `.tool`, `.command(c)`, `.canvas`, `.pointer`, `.text`), read off the built registry.
    And key hints (`KeyHints`, a list in plugin order; `key hint ⌥ Drag Drag a Copy`): `registrar.keyHint(keys, title, while: .pointer | .text | .canvas)`,
    a key no shortcut has, said beside the code that reads it.
    Read together as `registry.keyboardHelp`, the list's rows then the hints, each row once; none with neither.
    Shipped: Keyboard's rows (`keyboardHelpRows`) and every plugin's hints ([keyboard](keyboard.md)).
  - The menu bar's commands, and the keys menus show (`MenuKeys`, keyed, at most one; `menu keys`):
    a command a plugin declares in a section (`registrar.command(… in:placed:…)`, the core's Commands point: [editor](editor.md)) is in the menu bar,
    read as `registry.menuBarCommands` (`MenuBarCommand`: `command`, `title`, `section`, the `MenuBarSection` it's in, `placement`,
    its place among the section's items, `menu`, the section's menu as a `MenuPath`, and `key`, a `MenuKey`, in plugin order),
    which the window arranges with its own items, section by section ([keyboard](keyboard.md), the menu bar);
    the keys an item has for a command are the plugin's that keeps the keys, `registrar.menuKeys { command, registry in … }` (`[MenuKey]`,
    each the key equivalent as a menu item takes it and the `Modifiers`, `modifierFlags` for the item, the one the item shows first),
    read as `registry.menuKey(of:)`, the first, nil for none, which a context menu's items read too, and `registry.menuKeys(of:)`, all of them,
    whose others held with ⌘ or ⌃ the menu bar answers through hidden items ([keyboard](keyboard.md)).
    Shipped: Keyboard, every key registered to run the command, in the order registered (`KeyChord.menuKey`).
  - What Copy as Image draws (`ImageSources`, keyed, at most one, a second `RegistryError.conflict`; `image source`): `registrar.imageSource(isAvailable:_:)`:
    `isAvailable: (CanvasEditor) -> Bool`, asked as the menu item is validated, so cheap, and the shapes, `(CanvasEditor) -> [ShapeID]`,
    those of the board shown to draw, back to front, none for nothing.
    Read as `registry.imageSource` (`ImageSource`: `isAvailable`, `shapes(for:)`), nil where no plugin says.
    Shipped: Clipboard, over `editor.canCopyAsImage` and `editor.imageShapes()`: the shapes a copy of the selection would take,
    or every copyable shape of the board shown with nothing selected ([clipboard](clipboard.md)).
  - The editor's pasteboard (`Pasteboards`, keyed, at most one; `pasteboard`): `registrar.pasteboard { editor in NSPasteboard }`,
    read as `editor.pasteboard` (nil with none: nothing writes to the person's).
    What cut, copy and paste go through, so another plugin that writes or reads it uses the same one (LineRows' line editor,
    rows selected whole) and a test's stays its own.
    Shipped: Clipboard, its own pasteboard ([clipboard](clipboard.md)).
  - The commands (`HostCommands`, keyed, at most one; `host commands`): `registrar.hostCommands(specs:run:)`,
    what the command line shows of each command and how to run one by name, both handed the frozen registry (the commands are every plugin's,
    known only once it's built).
    Read as `registry.hostCommands`, `(specs, run)`: no specs, and every name `unknown_command`, where no plugin gives any.
    The one slot said in the wire's types (`CommandSpec`, `JSON`, `RPCError`).
    Shipped: Automation, over `automationCommands` and `runAutomationCommand` ([command line](command-line.md)).
- **A view a plugin gives** is made for a window's canvas: handed that board's editor and `onExit`,
  which gives the keyboard back to the canvas (`CanvasFocus.take`), and it follows the editor by itself.
  A view over the canvas is over the whole of it and takes clicks only where it draws.
- **The window's side** (CanvasUI, which knows no plugin):
  - `BoardChrome(editor:showsSidebar:showsInspector:sidebarWidth:inspectorWidth:onExit:)` (`Sources/CanvasUI/BoardChrome.swift`),
    a public view modifier the app applies to its `CanvasRepresentable` after its frame and toolbar,
    in a window whose content runs under its title bar (`BoardWindowController`: `.fullSizeContentView`, the title bar transparent):
    the canvas fills the window, its title bar's row too (`ignoresSafeArea`), so that nothing on the board moves as anything around it comes or goes (the
    owner's ask, 2026-11-01: a pane toggled shifted the board when the sidebar was a split view's column and the inspector SwiftUI's `.inspector`).
    Over it: the sidebar's view (`registry.hostSidebar`) along its leading edge while `showsSidebar`,
    and the inspector's (`registry.hostInspector`) along its trailing edge by the inspector's rule (below), each in a `PaneSheet`,
    a sheet of the chrome's surface flush to the window's side, top and bottom (its top the title bar's row,
    which it hands its content as a `PaneTitleRow` (Chrome's: the row's height, and how far in from the sheet's edges a line there starts and ends,
    clear of the window's own buttons: on the sidebar's sheet past the traffic lights and the Sidebar button, where the window's title starts,
    `BoardChromeStyle.rowPastWindowButtons`, 148; on the inspector's before the Inspector button, `rowBeforeInspectorButton`, 60; a header's inset elsewhere;
    none in a window with no title bar), so each pane's header sits in the row beside the window's buttons rather than under an empty band (the owner's ask,
    2026-11-02: "it should shift up into the header"; [table of contents](table-of-contents.md), [detail panel](detail-panel.md));
    a hairline along its inner edge with the shade the board takes beside it; that edge a grip a drag resizes it by, within the slot's `PaneWidth`,
    the pointer the column-resize one, and to VoiceOver an adjustable element, "Sidebar width" or "Inspector width",
    whose increment and decrement widen and narrow it 20 points (`BoardChromeStyle.edgeStep`): there is no key for it, as the split view's divider had none;
    while a pane is resized the board, the minimap and the zoom follow its edge at once, and glide only as a pane shows or hides, `CoveredEdges.hasSameSides`),
    as wide as the person left it (`sidebarWidth`, `inspectorWidth`, nil for the slot's `ideal`, which the app binds to `BoardViewState`'s, remembered per file:
    [boards on disk](boards-on-disk.md)), coming in from its edge over the board and going back out (`ChromeStyle.paneIn`, 200 ms;
    with Reduce Motion fading in place, `paneFade`), the inspector over the sidebar in a window too narrow for both.
    Each view the plugins put over the canvas (`registry.hostOverlays`, in plugin order, a later one over an earlier,
    each where its alignment puts it) is in the part the title bar and the sheets leave clear, so the path's pill and Jump To center there.
    The editor is told what the chrome covers (`editor.coveredEdges`: the title bar's height along the top, from the safe area,
    read by a `GeometryReader` that keeps to it, since one that ignores the safe area reads none,
    which once left the sheets' headers under the window's buttons and every fit under the title bar; and each sheet's width while it shows, host API,
    [editor](editor.md)), so fits and reveals land in the clear part and the canvas lays out the minimap in its corner ([drawing](drawing.md)).
    The toolbar's buttons: Sidebar at its leading end (`.navigation`, over the sidebar while it shows and where it stays while it doesn't: `sidebar.leading`,
    its tooltip "Show Sidebar" or "Hide Sidebar") and Inspector at its trailing end (`.primaryAction`: `sidebar.trailing`, "Show Inspector" or "Hide Inspector",
    disabled while `!canToggle`; `BoardChromeStyle`).
    No sidebar registered, no sidebar and no button; no inspector, likewise.
    A pane hidden is taken out of the window; a view in it that has the keyboard as it goes gives it back to the canvas itself (the table of contents' list,
    `onLeave`, as it leaves its window with the keyboard in its outline; the detail panel's reader, `onHide`).
    Each sheet has a `PaneMarker` behind it (a view that draws nothing and takes no clicks, `PaneMarkerView`, `.leading` or `.trailing`),
    which is how the window tells its panes apart now that they lie over the canvas (Panes, below).
    `BoardViewState.showsSidebar` (true by default) is remembered per file with `showsDetails`,
    `showsMinimap` and the widths (`BoardViewMemory.View.showsSidebar`; an entry from before reads as true: [boards on disk](boards-on-disk.md)),
    and the app's `ContentView` binds them (`showsSidebar: $view.showsSidebar`).
    The window's title shows only while no sidebar does, whose header names the board shown in the title's own place and type
    (`BoardWindowController.showTitle`, following `showsSidebar`; the title is still set, for the Window menu and Mission Control):
    it shows as the sidebar starts to go, and goes once a sidebar coming in has slid into place (`ChromeStyle.paneIn` later, on `editor.scheduler`),
    so on the root the board's name never leaves its place.
    A press on the board under the title bar's row is the window's, never the board's (`CanvasView.mouseDown` hands a press outside `window.contentLayoutRect`
    to Chrome's `TitleRow.press`, and the drag and release that follow to no one): a drag moves the window,
    and a double-click does what System Settings › Desktop & Dock says (`TitleRow.action`: zoom, minimize or nothing, from `AppleActionOnDoubleClick`),
    except where a view of the toolbar is under the press, which answers it itself (`TitleRow.isUnderToolbar`, the window frame's hit test);
    so does a press on what a pane's header puts in the row that takes none (its words, its symbol, the room beside them: `TitleRowDragArea` behind it).
  - The inspector's rule, public API on `HostInspector` (CanvasUI's `BoardChrome.swift`), shared by the toolbar button and the View menu:
    `isShown(in:chosen:)` is `isRequested || (chosen && shownWhile)`; `canToggle(in:chosen:)` is `isShown || shownWhile`;
    `toggle(in:chosen:onExit:)` hides what shows (`chosen` becomes false, and if something wanted it,
    `onDismiss` then `onExit`) and shows what doesn't (`chosen` becomes true).
    `chosen` is the window's `showsDetails`, the person's choice.
    A request (Find's takeover) shows the inspector by the rule without changing the person's choice,
    and when it ends the inspector is as they chose (and as there is something to show).
    It comes in over the canvas's trailing edge as a shape is selected; the core keeps what was just revealed or selected in view meanwhile,
    panning it clear of the sheet with the sheet's slide ([editor](editor.md), a view kept while the view settles).
    The body reads the rule, so the window follows the selection and a takeover.
    Generic over whatever requests it: the window has never heard of Find, whose ⌘F shows a hidden inspector through the detail panel's takeover
    ([find](find.md), [detail panel](detail-panel.md)).
  - What the canvas covers: `BoardDocument` sets each board's `editor.coveredTop` to `registry.hostCoveredTop(on:)` (host API, [editor](editor.md)),
    so a fit leaves the path's pill clear, measured from under the title bar's row; `BoardChrome` sets `editor.coveredEdges` as the panes come and go;
    `CanvasView` sets `editor.coveredCorners` to the clear part's bottom-left corner the minimap covers, its margin included,
    as it lays the minimap out (none while it's hidden by View ▸ Hide Minimap; on an empty board, where it waits to fade in, its corner is kept), so a put,
    a reveal and the caret kept in view keep out from under it ([editor](editor.md)'s clear view).
    A headless editor is told nothing and covers nothing, which is why this stays the window's to say and isn't a core point the editor reads.
  - The subtitle: `BoardWindowController` reads `registry.windowSubtitle(for:)` observed, so it follows a switch of board or a rename;
    with no plugin saying one it reads nothing, and is never read again.
  - `SettingsWindow` (moved here from Composition): `SettingsWindow(registry:)` hosts `registry.settingsPanes` one under another (`SettingsPanesView`),
    unheaded, since a pane says what it is itself (its section's heading), the optional ones under a button, "Optional", that unfolds them;
    `init(autosaveName:content:)` hosts any view.
    Made afresh each time it opens, sized before it goes in.
    It and the Keyboard Shortcuts window are a `SecondaryWindow` (`SecondaryWindow.swift`, an `NSWindow` whose `cancelOperation:` is Close),
    so Escape and ⌘. close them when nothing inside took the key (P5, P6).
    The AI pane, and a key's rows (LanguageModels' `KeyRows`, in every `KeySettingsView`: TypeSafe's and OpenAI's panes), put the keyboard in the field as the
    pane appears when it's the window's first (`@FocusState`, `settingsPaneTakesFocus`),
    make Save the default action while the field has the keyboard (Return saves the key typed there), say each status as it changes (`KeySettings.announce`,
    an announcement; tests set it) and give the status line `statusHelp` as its accessibility hint; Tab goes down from one pane's field to the next.
  - `ToolPicker(editor:)` reads `registry.toolTip(for:)`; it takes no `help:` closure.
    It shows the tool lock on the selected segment ([keyboard](keyboard.md)), a segment a tool:
    a control of the tools in no kit and one for each kit on in the file ([kits](kits.md)).
    The app's window has it as `ToolPickerItems(editor:)`, toolbar content: the kits' tools are an item of their own, which gives way first in a narrow window.
  - The menu bar: `BoardMenus.make(appName:registry:editor:)` (the app's `BoardMenus.install(appName:registry:)`),
    the window's own items and the commands placed in it, each item carrying its command (`BoardMenus.command(of:)`),
    followed by a hidden item for each other key of its command held with ⌘ or ⌃ (`BoardMenus.addOtherKeys`: Go › Back's ⌃-),
    and sending `BoardWindowController.runCommand:`, the controller's one action for every command,
    whose one validation dims an item while `editor.canPerform` says no and while text has the keyboard for a `.whenIdle` command,
    and retitles it by `editor.menuTitle(of:)`, and checks it by `editor.isChecked(_:)` (File ▸ Kits' items, the core's command for each kit, [kits](kits.md)).
    An item whose command's plugin is in a kit that's off in the key window's file is hidden, not dimmed,
    with a line or a submenu left with nothing (`BoardMenus.showCommands(of:in:registry:)`, run by `install`,
    by a `BoardWindow` becoming key and closing (with no board's window left key, every kit off) and by its controller as its file's kits change).
    Edit's Undo, Redo, Cut, Copy, Paste, Delete and Select All are AppKit's own, run on the board as the commands that answer them
    (`editor.perform(answering:)`): the window's `undo:` and `redo:`, the controller's `cut:`, `copy:` and `paste:`,
    the canvas's `delete:` and `selectAll:` ([keyboard](keyboard.md)).
  - Panes (P1, P3 of [keyboard navigation](keyboard-navigation.md)).
    `HostSidebar.keyboardEntry` and `HostInspector.keyboardEntry` (optional, `registrar.hostSidebar(keyboardEntry:)` and
    `registrar.hostInspector(keyboardEntry:)`) are the views each says takes the keyboard now (the table of contents declares its outline,
    the detail panel its header's field).
    View › Focus Sidebar (⌥⌘S, `focusSidebar:`, enabled with a `hostSidebar`) shows a hidden sidebar and gives the keyboard to `sidebarKeyView()`:
    the declared entry, else by kind among the views on the sidebar's sheet; with nothing there to take it (an empty board's list) it leaves the keyboard where
    it is.
    View › Focus Inspector (⌥⌘I, `focusInspector:`) is enabled while `canToggle`, shows the inspector by the person's choice if the rule doesn't show it,
    and gives the keyboard to `inspectorKeyView()`: the declared entry, else by kind among the views on the inspector's sheet, never the sidebar's list,
    and when the panel has none at all (after the retries a just-shown inspector needs) to the window's hosting view, so Tab enters the loop:
    it never stops silently.
    By kind is `keyView(in:)`: of the window content's views that are shown, accept first responder,
    aren't scroll or clip views and are in that pane (`pane(of:markers:)`: a view whose middle is on a sheet's marker, the sheets lying over the canvas,
    is that sheet's; what the window puts over the canvas elsewhere, the path's crumbs, is the canvas's), a table (`NSTableView`),
    text field or text view before any other control, the topmost then the leftmost of its kind;
    both try again each 16 ms for up to 30 turns while a pane just shown has no views yet (`InspectorFocusStyle`, `editor.scheduler`).
    View › Focus Next Pane (F6) and Focus Previous Pane (⇧F6) are `BoardWindowController`'s (`focusNextPane:`, `focusPreviousPane:`,
    placed after the inspector tabs) and move the keyboard round the panes shown (`Pane`: `.canvas`, `.inspector`, `.toolbar`, `.sidebar`; `shownPanes()`:
    the canvas; the inspector while the rule shows it; the toolbar while it is visible and one of its items' views, or a view in one, takes the keyboard;
    the sidebar while it is shown and a host sidebar exists), so F6 goes canvas, inspector, toolbar, sidebar and round, and ⇧F6 is the exact inverse.
    `currentPane()` reads where the keyboard is by the first responder: the toolbar's views are the toolbar's pane; of the window's content,
    a view is in the pane its middle is in (`pane(of:markers:)`): on the sidebar's sheet the sidebar's and on the inspector's the inspector's (each sheet's
    `PaneMarkerView`, whose frame the window reads, since the canvas fills the window under them), else the canvas's (so a view the window puts over the canvas,
    the board path or Jump To's field, is the canvas's pane); the content (hosting) view itself, where Focus Inspector's last resort leaves it, the inspector's;
    nowhere, on the window itself: F6 then goes to the second pane, ⇧F6 to the last.
    A shape being edited ends first, and the way back to the canvas is `CanvasFocus.take`.
    Escape in the toolbar, which takes no text, or on the bare hosting view, gives the keyboard back to the canvas (`BoardWindow.escapeToCanvas`,
    the selection kept), with Caps Lock on too (`Modifiers(event.modifierFlags)`, the four that change a key).
    Ctrl-F6 is the system's floating-window key and F6 may need fn on a laptop, which is why the items name F6 in the window.
    The toolbar's item views exist only once the window is on screen, so CompositionTests' `inspectorFocusShippedTests` put a segmented control into the unshown
    toolbar's item view.
  - `BoardWindowController`'s own items, with no command: Edit › Copy as Image (⇧⌘C, `copyAsImage:`) is dimmed unless `registry.imageSource?.isAvailable` and
    otherwise draws `source.shapes(for:)` from the board's own file with `BoardPicture(file: editor.file, registry:, board: editor.board, showing:)` (the whole
    file in the picture's editor, as opening it reads it, so the file's own colors, the types notes are of and what mentions name are there to read,
    wherever they are; only those shapes drawn, the core's `editor.drawnShapes`, and fitted; a big file costs what opening it does;
    `picture.inset = ImageCopyStyle.inset`, 32 points of margin in all; `pngData(within: ImageCopyStyle.limit, scale: ImageCopyStyle.scale, appearance:)`:
    at most 2048 × 2048 points, 2 pixels to a point, in the window's `effectiveAppearance`,
    the PNG's resolution saying so) and writes the PNG to `BoardConfiguration.imagePasteboard` (`.general` in the app,
    so `BoardConfiguration(registry:imagePasteboard:content:)`; a test passes its own, as CompositionTests' `configureBoards(pasteboard:)` does,
    and no test reads or writes the general one); View › Show Sidebar (⌃⌘S, `toggleSidebarShown:`, titled Show or Hide Sidebar,
    enabled with a `hostSidebar`) and Focus Sidebar (⌥⌘S); View › Show Inspector (⌃⌘I, `toggleDetails:`), the rule's `toggle`,
    titled by `isShown` and enabled while `canToggle` (so dimmed with nothing selected and nothing wanting the inspector), and Focus Inspector (⌥⌘I),
    enabled likewise: how each gives the keyboard is the panes' above.
    Escape from the sidebar or the inspector gives the keyboard back to the canvas through the view's `onExit` ([detail panel](detail-panel.md),
    [table of contents](table-of-contents.md)).
  - `KeyboardShortcutsWindow(registry:menu:kits:autosaveName:)`: Help › Keyboard Shortcuts (⌥⌘/),
    `registry.keyboardHelp(kitsOn:)` (the kits the key window's file has on, none with no board's window: an off kit's keys left out,
    [kits](kits.md)) and the menu bar filed into sections (`KeyboardShortcutSection.sections(menu:rows:)`, [keyboard](keyboard.md)),
    made afresh each time it opens, as Settings is: its rows read again and its list a new view under an identity per opening (`KeyboardShortcutsView.opening`;
    a hosting controller keeps its root's state when the root is replaced), so nothing typed last time stays,
    and the search is given the keyboard again (AppKit does it only as a window is first shown).
    It opens with a search field focused (`KeyboardShortcutSection.filtered(_:by:)`: `FuzzyMatcher` over a row's title and each of its keys, best first,
    a section with no match gone); a row is one accessibility element reading "Title, keys" (`Row.spoken`) and a section title is a header;
    the rows are still generated, never written by hand (P6, P9).
  - `BoardConfiguration(registry:content:)` has no `coveredTop` or `boardName`: both come with the registry.
  - `CommandServer.Commands(registry:)` is `registry.hostCommands`, what the server runs beyond its own.
- **The app** (`Sources/InfiniteCanvas/InfiniteCanvasApp.swift`) imports Canvas and CanvasUI, and no plugin: it builds the registry from the product's list,
  each plugin made by its name (`Registry(plugins: ShippedList.plugins())`, [build](build.md), What ships), hands it to `BoardConfiguration`,
  `SettingsWindow(registry:)`, `KeyboardShortcutsWindow(registry:)`, `BoardMenus.install(appName:registry:)` and `CommandServer.Commands(registry:)`,
  opens a new, empty board when it's launched with nothing to open, and its `ContentView` is the canvas, the toolbar's `ToolPicker`, and `BoardChrome`.
- **Adding a slot**: a point in `HostSlots.swift` owned by `.core`, its sugar on `PluginRegistrar`, a public reader on `Registry`,
  and the window's use of it in CanvasUI.
  Never a module that imports both sides, and never a plugin's type in CanvasUI or the app.

## The window's look

- **Chrome** (`Sources/Chrome/Chrome.swift`, a core library on Palette, which knows no canvas,
  registry or plugin) is the look every surface around the board shares, so the two panes and what floats over the board read as one kind of thing (the owner's
  ask, 2026-11-01: the sidebar had been the system's floating glass and the inspector its flush sheet, rounded every which way).
  `ChromeStyle` (`@MainActor`, public): the panes' and the window's floats' surface (`surface`, one tone the board never wears: white 18.4% dark, 92.2% light),
  the `hairline` where a sheet meets the board and round what floats, the `shade` a sheet lays on the board along its inner edge (`shadeWidth`, 12),
  the float's shadow (`floatShadow`, `floatShadowY`, `floatShadowBlur`), the fill of the chosen item and of an item under the pointer (`selectedFill`,
  the system's unemphasized selection; `hoverFill`); one rule for every corner: an item (a row, a tab, a field, a button, a crumb) `itemCorner`, 6;
  what floats holds its items that far in, so `floatCorner`, 12, or a capsule where it's shorter than twice that (`floatCorner(height:)`); a sheet square,
  its one curve the window's own; a pane's header, the same in both panes (`headerHeight` 44, `headerInset` 16, `headerSymbolWidth` 20,
  `headerSymbol` 15 points, `headerTitle` and `headerTitleFont` 13 semibold, `headerSpacing` 6), and in the title bar's row the window's title's type,
  which a header there takes (`rowTitle` and `rowTitleFont` 15 semibold; over a subtitle, the title's two-line form,
  `rowTitleOverSubtitle` 13 bold over `rowSubtitle` 11), a row's highlight's inset from a pane's sides (`rowHighlightInset`, 8),
  how a pane comes and goes (`paneIn`, 0.2 s; `paneFade`, 0.15 s with Reduce Motion) and the grip a drag of its edge resizes it by (`resizeGrip`, 6).
  `floatingSurface(in:)`, a `View` extension, sets a view on that surface as the window's floats are: filled within a shape, a hairline round it,
  the float's shadow.
  `PlaceFold` (`Sources/Chrome/PlaceFold.swift`, pure, `Sendable` values, nonisolated) is the one fold every surface that says an address calls:
  given the steps of a place outermost first (`PlaceStep`: a name, whether it opens a board, whether it is untitled),
  the room in points and the width of text in the caller's fonts (a board's name measured as a board),
  `PlaceFold.line(for:room:measure:)` answers a `PlaceLine` (its `PlacePiece`s in order: a step's shown text and whether it was cut, which step it is,
  a separator, a "…"; its width; `isFolded`, `isCut`), the first of: the whole place; first › … › nearest with the middle put back (the original's own board
  first, then from the near end outward, two "…" at most); with the middle empty, first › … › m › nearest, the first name cut at its end never under 34 points;
  first › … › nearest with the first (and any middle) name cut; … › nearest, the nearest cut only if it doesn't fit alone, a path-like name keeping its leaf;
  and nothing under 24 points of room.
  A cut falls at a word when one is within 30% of the cut.
  The pill, the lists and the rows fold their places by it ([references](references.md)); ChromeTests hold it to the round-two rule's reference implementation
  on the owner's real addresses and a made-up ladder from one to seven levels.
  The title bar's row (`Sources/Chrome/TitleRow.swift`): `PaneTitleRow` (`height`, `leading`, `trailing`),
  which a pane's sheet hands what it holds through the environment (`EnvironmentValues.paneTitleRow`, nil elsewhere,
  where a header keeps its own height and insets); `TitleRow`, what a press in the row does where the app draws (`action(clickCount:underToolbar:setting:)`,
  `press(_:in:)`, `isUnderToolbar(_:in:)`, and `perform`, which a test replaces, since a drag of an unshown window would wait for a release);
  and `TitleRowDragArea`, an AppKit view a header puts behind what it shows in the row, whose press is the window's (hidden from assistive apps).
- Who reads it, each through its own style enum (which keeps only what's its own): CanvasUI (`PaneSheet`, the minimap's frame and the zoom,
  a card's and a popover's corners and shadow, which keep their own fill), TableOfContents (the list's pinned header and its rows' highlight),
  DetailPanel (the header, tabs and fields), Boards (the path's pill and a crumb's menu, through `floatingSurface`), JumpTo (its field, likewise),
  Find (its rows' corners) and TextEditing (the caret list's corners: its window keeps the menu's material).
  A surface added around the board reads it too, rather than numbers of its own.

## Testing

- CanvasUITests' `KeyboardShortcutsTests` (the search: matches on title and keys, the field focused and named, Escape closes both windows, ⌘. too;
  SwiftUI builds its accessibility tree only for an assistive app, so the rows' and headings' modifiers are not read in a test,
  and `spoken` is) and `CardViewTests` (below); LanguageModelsTests' `SettingsViewTests` (each way hosts;
  on the key's way the field has the keyboard and Return saves, and Tab walks the pane; on Claude Code's, signed out, Return signs in;
  a status change is announced).
- CanvasTests' `hostSlotsTests` (`HostSlotsTests.swift`; fixtures only: `Contributor`s of their own, CanvasTesting's tiles and pockets) hold the points:
  overlays in plugin order with their alignments and what they cover, the most covered per board and none with no overlay;
  a view made only when the window asks, handed the editor and `onExit`; the sidebar (none by default, made only when the window asks,
  its keyboard entry as given and none named, `host sidebar` in the report, a second a conflict); the inspector (none by default, `shownWhile`,
  `isRequested` and `onDismiss` as given, always having something to show and never requested by default, a second a conflict); the subtitle (nil without one,
  per board, a second a conflict); panes in order, made when asked, a title once; a tool's tip a plugin's or its label, a second a conflict;
  the Keyboard Shortcuts window's rows (a list's off the built registry, then the hints in plugin order, a row once, none with neither,
  a second list a conflict) and a command's title; the menu bar's commands and the menu keys slot are CanvasTests' `commandTests` (each command's section,
  place and keys, the first the one shown, none without a slot, a second a conflict, what the registry refuses of the sections and places, the report);
  the commands (no specs and `unknown_command` by default, a contributor's specs read off the built registry and its `run` handed the name,
  the params and the editor, a second a conflict); and each summary in the report.
- CanvasUITests' `chromeTests` (`ChromeTests.swift`) host a real `CanvasRepresentable` with `BoardChrome` in an unshown window,
  with fixture overlays (a `Marker` view found by identifier), a fixture sidebar and a fixture inspector that has something to show and is requested while an
  `@Observable` model says: each overlay where its alignment puts it over the canvas; no split view without a sidebar or an inspector;
  a sidebar over the canvas's leading edge at its width, the canvas filling the window and never moving as it shows and hides, the editor told what it covers;
  a pane as wide as the person left it within its slot's widest, and an overlay centered in the part left clear (`PaneWidth.clamped`);
  the inspector shown while the person has it shown and it has something to show; one wanted shown whatever the person chose, and back to their choice after;
  the person's toggle hiding what shows (dismissing what wanted it, the keyboard to the canvas), showing what doesn't,
  and `canToggle` false with nothing to show; the sidebar and the inspector over the canvas's two edges, the canvas the whole window,
  the editor's covered edges following the inspector going; and, in a window whose content runs under its title bar and toolbar,
  the canvas and the sheets' content under them too, from the window's top, each sheet handing its content the row (the sidebar's past the window's buttons,
  148, the inspector's ending 60 in; none without a title bar), what floats starting under the row,
  and the editor told how tall it is (the window's own `safeAreaInsets`).
  CanvasUITests' `titleRowTests` (`TitleRowTests.swift`) hold what a press in the row does (`TitleRow.action`: a drag, a double-click by the setting,
  nothing where the toolbar answers it) and a press on the board under the row reaching the window and no tool,
  with one under the row the board's (`TitleRow.perform` replaced for the test).
  The sheets' look itself (their surface, the shade, the slide) is seen in the app on screen,
  and in renders of the window's content (an unshown window draws the sheets, which are the app's own, but not the title bar's buttons).
  CanvasUITests' `menuBarTests` hold the View items (Show Sidebar and Focus Sidebar among the window's own, before Show Inspector).
  `toolPickerTests` hold the tips (a contributor's, and the label without one) and the lock.
- `hostSlotsTests` also hold the image source (asked apart from making the file, handed the board's editor, none without one, a second a conflict);
  CompositionTests' `copyAsImageShippedTests` (the item on a private pasteboard, `NestedWindow(pasteboard:)`) and `inspectorFocusShippedTests` ("Focus Inspector
  and Focus Sidebar, shipped": a real `BoardWindowController` over the nested file; with nothing selected ⌥⌘I dimmed and Focus Sidebar giving the list the
  keyboard, Escape back to the canvas; a selected note's title field and not the back button, the hidden inspector shown and focused by ⌥⌘I over a selection;
  the item dimmed with nothing selected; F6 over canvas, inspector and sidebar and round, ⇧F6 the inverse; hiding the inspector,
  or having nothing to show in it, takes it out of the cycle, and hiding the sidebar takes that out too; Escape from every pane; the declared entries,
  the panel's header field and the sidebar's list, never the inspector's) hold the window's own items.
- Each plugin's own tests hold what it gives: BoardsTests' `headingTests` (the path's alignment and covered height,
  the subtitle following a board shown and a rename), JumpToTests' `paletteTests` (its overlay after Boards'),
  DetailPanelTests' `takeoverTests` (the inspector with something to show while shapes are selected, requested while a takeover or a band is active,
  dismissed through the takeover's escape and then the band's cancel), TableOfContentsTests' `sidebarTests` (the plugin gives the window's sidebar its list),
  KeyboardTests (the tips), LanguageModelsTests' `pluginTests` (the pane with an Anthropic model over a temporary key store, none with a scripted one),
  DecisionModelsTests' `pluginTests` (the TypeSafe pane with Jev, none with any other model),
  AutomationTests' `registrationTests` (the server handed every command, the plugin's own and another's, each run by name, an unknown one refused).
- CompositionTests hold the shipped slots (ShippedTests: the three overlays in order, the covered height, the sidebar, the inspector, the subtitle,
  no pane with the scripted models and the AI, Rule checking and Measuring links panes with the app's, the toolbar's tips, the commands as the command line
  lists them,
  and the report's lines), the Settings window over the registry's panes with every key's file in a temporary directory
  (`settingsWindowTests`: one key's field, the keyboard in it, Space on Optional unfolding the other two, and Tab going down all three and back;
  the window the same size as it opens again), the window's behavior with Find (`findShippedTests`:
  ⌘F showing a hidden inspector without changing `showsDetails`, closing hiding it again; with nothing selected a shown inspector hiding once Find closes,
  over a selection staying; View › Hide Inspector while Find is open closing Find) and BoardDocumentTests the View items and keys (Show Sidebar ⌃⌘S,
  Focus Sidebar ⌥⌘S, Show and Hide Inspector dimmed with nothing selected, Show and Hide Sidebar,
  a view remembered before there was a sidebar reading as showing it).
  `InspectorHost(showsSidebar:)` applies `BoardChrome` as the app does; test windows open with the sidebar hidden unless a test is about it
  (`configureBoards(sidebar:)`), so the canvas starts at the window's left edge, where the tests' points take it.
