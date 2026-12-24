import AppKit
import TestKit

// Driving views in an unshown window, which is enough for first responders, field editors and key
// events. SwiftUI applies changes, and the scheduler runs its actions, on the main run loop, so a
// test runs that loop: until the state it expects arrives (`spin(until:)`), or for a few turns
// (`settle()`) where there's nothing to see arrive, or the point is that nothing more happens.

extension NSWindow {
    /// Runs the main run loop, a turn at a time, until `done` holds; fails the test if it doesn't
    /// within `timeout` seconds. Always runs at least one turn.
    public func spin(until done: () -> Bool, timeout: TimeInterval = 2, file: StaticString = #fileID, line: UInt = #line) {
        let deadline = Date(timeIntervalSinceNow: timeout)
        repeat {
            guard Date() < deadline else {
                expect(false, "timed out after \(timeout) s", file: file, line: line)
                return
            }
            turn()
        } while !done()
    }

    /// A few turns of the main run loop: SwiftUI applies what's pending, and what that sets off (a
    /// focus change, an onChange, an action scheduled after zero) lands too.
    public func settle() {
        for _ in 0..<5 { turn() }
    }

    private func turn() {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.002))
        contentView?.layoutSubtreeIfNeeded()
    }

    /// A key typed, routed as NSApplication routes it (`KeyDriver`): the window's key equivalents,
    /// then the first responder. `code` 0 is the key the US layout types `characters` with (the
    /// key code of "a" when it types none).
    public func press(_ characters: String, code: UInt16 = 0, modifiers: NSEvent.ModifierFlags = []) {
        KeyDriver(self).deliver(keyEvent(characters, code: code, modifiers: modifiers))
    }

    /// A chord pressed, routed as NSApplication routes it (`KeyDriver`, with `menu` as the menu bar).
    @discardableResult
    public func press(_ chord: Chord, menu: NSMenu? = nil) -> Delivery { KeyDriver(self, menu: menu).send(chord) }

    /// A key-down event for this window. `ignoringModifiers` is what the key types without them, when
    /// that differs (⌃H types "\u{8}", ignoring ⌃ "h"). `code` 0: the key the US layout types the
    /// characters with, when one does.
    public func keyEvent(_ characters: String, ignoringModifiers: String? = nil, code: UInt16 = 0, modifiers: NSEvent.ModifierFlags = []) -> NSEvent {
        let ignoring = ignoringModifiers ?? characters
        let code = code != 0 ? code : Key.code(typing: ignoring) ?? 0
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 1, windowNumber: windowNumber, context: nil,
                                characters: characters, charactersIgnoringModifiers: ignoring, isARepeat: false, keyCode: code)!
    }

    public func type(_ text: String) {
        for character in text { press(String(character)) }
    }

    public func pressReturn() { press(.return) }
    public func pressEscape() { press(.escape) }
    public func pressDelete() { press(.delete) }

    /// ⌘., as the app hands a key with ⌘ on: to the window's key equivalents first, then, if none
    /// took it, to the window, which sends `cancelOperation:` up the responder chain from the first
    /// responder (no key down reaches it).
    public func pressCommandPeriod() { press(.commandPeriod) }

    /// Gives a field the keyboard, with its text selected, as a click does.
    public func focus(_ field: NSTextField) {
        makeFirstResponder(field)
        (firstResponder as? NSTextView)?.selectAll(nil)
        settle()
    }

    /// A mouse event at a point in the content view's top-left coordinates. Hand it to the view
    /// (`canvas.mouseDown(with:)`): `sendEvent` mouse-downs don't reach views in an unshown window.
    public func mouse(_ type: NSEvent.EventType, at point: CGPoint, clicks: Int = 1, modifiers: NSEvent.ModifierFlags = [],
                      time: TimeInterval) -> NSEvent {
        let height = contentView?.frame.height ?? frame.height
        return NSEvent.mouseEvent(with: type, location: CGPoint(x: point.x, y: height - point.y), modifierFlags: modifiers, timestamp: time,
                                  windowNumber: windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }
}

extension NSEvent {
    /// This mouse event (`window.mouse(.otherMouseDown, …)`) as button `number`'s, where it was: 2 is the middle
    /// button, 3 and 4 a mouse's Back and Forward. (Made through a Quartz event. Where that has no window, its
    /// location is put where the window's would be; where it keeps the window (macOS 27.3), it is right as it is,
    /// and writing it, even the same, takes the window from it. Hand it to the window or a view, never to `NSApp`.)
    @MainActor public func asButton(_ number: Int) throws -> NSEvent {
        let cg = try require(cgEvent)
        cg.setIntegerValueField(.mouseEventButtonNumber, value: Int64(number))
        // Quartz's y is down, so the Cocoa y it reads as goes up as it goes down.
        let off = try require(NSEvent(cgEvent: cg)).locationInWindow.y - locationInWindow.y
        if off != 0 { cg.location.y += off }
        let made = try require(NSEvent(cgEvent: cg))
        expectEqual(made.buttonNumber, number)
        expectEqual(made.locationInWindow, locationInWindow)
        return made
    }

    /// Which way a swipe between pages goes, as the HID system numbers them.
    public enum SwipeDirection: Int64 { case up = 1, down = 2, left = 4, right = 8 }

    /// A swipe between pages, as a trackpad or a mouse's own software sends it: a gesture (29) whose
    /// kind is a navigation swipe (16), in fields Quartz has no names for. To the left is Back's.
    @MainActor public static func swipe(_ direction: SwipeDirection) throws -> NSEvent {
        let cg = try require(CGEvent(source: nil))
        for (field, value) in [(55, 29), (110, 16), (115, direction.rawValue)] as [(UInt32, Int64)] {
            cg.setIntegerValueField(try require(CGEventField(rawValue: field)), value: value)
        }
        let made = try require(NSEvent(cgEvent: cg))
        expectEqual(made.type, .swipe)
        return made
    }
}

extension NSView {
    /// Every view under this one, depth first, in subview order.
    public var descendants: [NSView] { subviews.flatMap { [$0] + $0.descendants } }

    /// The views under this one of a class (controls are found by their public AppKit class).
    public func descendants<View: NSView>(_: View.Type) -> [View] { descendants.compactMap { $0 as? View } }
}

/// What the process wrote to standard error while `body` ran, which is where AppKit logs its
/// warnings (NSLog). It's written on to standard error after, so the run's output still shows it.
/// Tests that drive a list check AppKit didn't log `tableReentrancyWarning`.
public func standardError(during body: () throws -> Void) rethrows -> String {
    let path = NSTemporaryDirectory() + "standard-error-\(UUID().uuidString)"
    let file = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
    precondition(file >= 0, "can't make \(path)")
    let original = dup(STDERR_FILENO)
    dup2(file, STDERR_FILENO)
    close(file)
    var written = ""
    do {
        defer {
            dup2(original, STDERR_FILENO)
            close(original)
            written = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            unlink(path)
            FileHandle.standardError.write(Data(written.utf8))
        }
        try body()
    }
    return written
}

/// What AppKit logs when a table whose rows size themselves (a SwiftUI `List`'s) measures rows
/// from inside measuring them, as an update that brings rows in at several places at once can
/// make it do. AppKit says it will become an assert.
public let tableReentrancyWarning = "reentrant operation in its NSTableView delegate"
