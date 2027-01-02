import AppKit
import Canvas
import SwiftUI

/// The Settings window: one for the app (Infinite Canvas › Settings…, ⌘,, which the app's delegate
/// answers with `show()`), hosting `content`: for the app, the panes its plugins gave
/// (`init(registry:)`). Made afresh each time it opens: what a status said (a test that worked) was
/// about a moment that's past, a file a pane reads may have changed since, and what was typed and
/// left shouldn't wait in a hidden window. It opens where it was left.
@MainActor
public final class SettingsWindow {
    private let content: @MainActor () -> AnyView
    private let autosaveName: String?
    private var window: NSWindow?
    private let asked: AskedPane

    /// `content` is made each time the window opens. AppKit keeps where the window was left under
    /// `autosaveName` (nil: nowhere, as in tests).
    public convenience init<Content: View>(autosaveName: String? = "Settings", content: @escaping @MainActor () -> Content) {
        self.init(autosaveName: autosaveName, asked: AskedPane()) { AnyView(content()) }
    }

    private init(autosaveName: String?, asked: AskedPane, content: @escaping @MainActor () -> AnyView) {
        self.content = content
        self.autosaveName = autosaveName
        self.asked = asked
    }

    /// The app's Settings: the panes the registry's plugins gave (`registrar.settingsPane`), one
    /// under another in plugin order.
    public convenience init(registry: Registry, autosaveName: String? = "Settings") {
        let asked = AskedPane()
        self.init(autosaveName: autosaveName, asked: asked) { AnyView(SettingsPanesView(panes: registry.settingsPanes, asked: asked)) }
    }

    /// Brings the window forward, `prepare`d for `pane`.
    public func show(pane: String? = nil) {
        prepare(pane: pane).makeKeyAndOrderFront(nil)
    }

    /// The window as `show` brings it forward, not yet in front: made the first time; after, while
    /// it's closed, with its content made afresh; while it's open, as it is. Asked for a pane by its title, that one has the
    /// keyboard as it appears, and isn't folded away.
    @discardableResult
    public func prepare(pane: String? = nil) -> NSWindow {
        asked.title = pane
        guard let window else {
            let window = SecondaryWindow(contentViewController: hosting())
            window.title = "Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            if let autosaveName { window.setFrameAutosaveName(autosaveName) }
            self.window = window
            return window
        }
        if !window.isVisible { window.contentViewController = hosting() }
        return window
    }

    /// The content, sized before it goes in: a controller's view of no size would shrink the window
    /// to none, keeping its top edge, and SwiftUI would then grow it back from its bottom edge, so
    /// each time it opened it would be higher, until it met the top of the screen.
    private func hosting() -> NSViewController {
        let controller = NSHostingController(rootView: content())
        controller.view.setFrameSize(controller.view.fittingSize)
        return controller
    }
}

/// The pane the window was opened for, by its title; nil for none.
@MainActor
@Observable
final class AskedPane {
    var title: String? { didSet { times += 1 } }
    /// How often one was asked for: the same one again unfolds it again.
    private(set) var times = 0
}

/// The Settings window's panes, one under another, each as its plugin made it: a pane says what it
/// is itself (its section's heading), so none is headed here. The first takes the keyboard as the
/// window opens (`settingsPaneTakesFocus`), and Tab goes on down from it. The optional ones are folded
/// away under "Optional", below the rest, until it's pressed or one of them is what the window was opened for: made then, so what one reads isn't read before.
struct SettingsPanesView: View {
    let panes: [SettingsPane]
    let optional: [SettingsPane]
    let asked: AskedPane
    @State private var showsOptional: Bool

    init(panes: [SettingsPane], asked: AskedPane) {
        self.panes = panes.filter { !$0.isOptional }
        optional = panes.filter(\.isOptional)
        self.asked = asked
        _showsOptional = State(initialValue: panes.contains { $0.isOptional && $0.title == asked.title })
    }

    /// Whether the keyboard goes to `pane`: the one asked for, else the first.
    private func takesFocus(_ pane: SettingsPane) -> Bool {
        let all = panes + optional
        return pane.title == (all.first { $0.title == asked.title } ?? all.first)?.title
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(panes.indices, id: \.self) { panes[$0].view().environment(\.settingsPaneTakesFocus, takesFocus(panes[$0])) }
            if !optional.isEmpty {
                Button { showsOptional.toggle() } label: {
                    HStack(spacing: SettingsPanesStyle.spacing) {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .rotationEffect(.degrees(showsOptional ? 90 : 0))
                        Text(SettingsPanesStyle.optional)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityValue(showsOptional ? "Expanded" : "Collapsed")
                .padding(.horizontal, SettingsPanesStyle.inset)
                .padding(.bottom, showsOptional ? 0 : SettingsPanesStyle.inset)
                if showsOptional {
                    ForEach(optional.indices, id: \.self) { optional[$0].view().environment(\.settingsPaneTakesFocus, takesFocus(optional[$0])) }
                }
            }
        }
        .onChange(of: asked.times) { if optional.contains(where: { $0.title == asked.title }) { showsOptional = true } }
    }
}

@MainActor
enum SettingsPanesStyle {
    static let optional = "Optional"
    /// From the window's edges: where a pane's section starts.
    static let inset: CGFloat = 20
    static let spacing: CGFloat = 6
}
