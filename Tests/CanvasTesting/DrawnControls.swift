import AppKit
import ObjectiveC
import TestKit

// The controls SwiftUI draws: a checkbox, a pop-up, a bordered button. Since macOS 27.3 there is no NSButton behind
// one, only a view for its focus ring, so a test finds it, reads it and presses it as VoiceOver does. The controls
// that are still AppKit's (a borderless button, a stepper, a text field) are found by their class (`descendants(_:)`).

/// A control of a view's accessibility tree, read as it is now.
@MainActor
public struct DrawnControl {
    private let element: NSObject
    private let host: NSView

    fileprivate init(_ element: NSObject, in host: NSView) {
        self.element = element
        self.host = host
    }

    /// What VoiceOver calls it.
    public var label: String? { element.accessibility("accessibilityLabel") as? String }
    /// A pop-up's chosen item, as it shows.
    public var title: String? { element.accessibility("accessibilityValue") as? String }
    public var isEnabled: Bool { (element.accessibility("accessibilityEnabled") as? NSNumber)?.boolValue ?? false }
    /// A checkbox's.
    public var state: NSControl.StateValue? {
        (element.accessibility("accessibilityValue") as? NSNumber).map { NSControl.StateValue(rawValue: $0.intValue) }
    }
    /// With its label, when it draws one; in the coordinates of the view it was asked of.
    public var frame: CGRect {
        guard let window = host.window, let frame = (element.accessibility("accessibilityFrame") as? NSValue)?.rectValue else { return .zero }
        return host.convert(window.convertFromScreen(frame), from: nil)
    }

    /// A checkbox's own box, at the leading end of its frame, without the label it may draw after it.
    public var box: CGRect {
        let whole = frame
        return CGRect(x: whole.minX, y: whole.minY, width: 16, height: whole.height)
    }

    /// Presses it, as a click does: what it's bound to is written.
    public func press() {
        _ = element.perform(NSSelectorFromString("accessibilityPerformPress"))
        host.window?.settle()
    }

    /// The menu a press on this pop-up opens, which is read and chosen from (`NSMenu.choose`) and never shown.
    public func menu(file: StaticString = #fileID, line: UInt = #line) throws -> NSMenu {
        try require(MenuCatcher.menu(openedBy: press), "a press opened no menu", file: file, line: line)
    }
}

extension NSView {
    /// The controls of a role in this view, top to bottom (`.checkBox`, `.popUpButton`, `.button`).
    public func controls(_ role: NSAccessibility.Role) -> [DrawnControl] {
        // SwiftUI makes its elements once something that reads them is about, which says so with this.
        _ = NSApp.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        var found: [DrawnControl] = []
        func visit(_ element: NSObject) {
            for case let child as NSObject in element.accessibility("accessibilityChildren") as? [Any] ?? [] {
                if child.accessibility("accessibilityRole") as? String == role.rawValue { found.append(DrawnControl(child, in: self)) }
                visit(child)
            }
        }
        visit(self)
        return found.map { ($0, $0.frame) }.sorted { ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) }.map(\.0)
    }
}

extension NSObject {
    /// What it answers for one of accessibility's properties, nil when it has none. By name: SwiftUI's elements answer
    /// them without conforming to `NSAccessibilityProtocol`.
    fileprivate func accessibility(_ name: String) -> Any? {
        let getters = [name, "is" + name.prefix(1).uppercased() + name.dropFirst()]
        return getters.contains { responds(to: NSSelectorFromString($0)) } ? value(forKey: name) : nil
    }
}

/// Catches the menu a SwiftUI pop-up opens. A menu on screen is modal, and tests put none there; and SwiftUI makes
/// the menu as it opens, so there is no reading it before.
@MainActor
private enum MenuCatcher {
    private static var caught: NSMenu?
    private static var isCatching = false

    static func menu(openedBy press: () -> Void) -> NSMenu? {
        _ = installed
        caught = nil
        isCatching = true
        // Should macOS open it some other way, it is closed as it shows, and the test fails for want of a menu.
        let shown = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { note in
            nonisolated(unsafe) let menu = note.object as? NSMenu
            MainActor.assumeIsolated { menu?.cancelTracking() }
        }
        defer {
            NotificationCenter.default.removeObserver(shown)
            isCatching = false
            caught = nil
        }
        press()
        return caught
    }

    /// AppKit's own way of putting up a pop-up's menu, which SwiftUI's calls, made to hand the menu over while one is
    /// being caught, and as it was otherwise.
    private static let installed: Void = {
        typealias PopUp = @convention(c) @Sendable (NSMenu, Selector, CGRect, NSView?, CGFloat, UInt64, AnyObject?) -> Void
        let selector = NSSelectorFromString("_popUpMenuRelativeToRect:inView:width:flags:selectedItemIndexProvider:")
        guard let method = class_getInstanceMethod(NSMenu.self, selector) else { return }
        let original = unsafeBitCast(method_getImplementation(method), to: PopUp.self)
        let catching: @convention(block) (NSMenu, CGRect, NSView?, CGFloat, UInt64, AnyObject?) -> Void = { menu, rect, view, width, flags, provider in
            nonisolated(unsafe) let menu = menu, provider = provider
            MainActor.assumeIsolated {
                if isCatching { caught = menu } else { original(menu, selector, rect, view, width, flags, provider) }
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(catching))
    }()
}
