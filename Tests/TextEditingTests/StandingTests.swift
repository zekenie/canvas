import AppKit
import CanvasTesting
import TestKit
import TextEditing

// What stands in an empty text view (`EditingTextView.standing`), text typed as keyed (`typeAsKeyed`), and a view that takes the keyboard
// as it comes into its window (`takeKeyboard`).

@MainActor private func redInk(of view: NSView) throws -> Bool {
    let rep = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: rep)
    for x in 0..<rep.pixelsWide {
        for y in 0..<rep.pixelsHigh {
            guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
            if color.alphaComponent > 0.5, color.redComponent > 0.8, color.greenComponent < 0.4 { return true }
        }
    }
    return false
}

@MainActor let standingTests = Suite("What stands in an empty text view", [
    test("it is drawn in its own ink in the placeholder's place, and not once there is text") {
        let view = EditingTextView(frame: CGRect(x: 0, y: 0, width: 120, height: 24))
        view.placeholder = "a value"
        expect(try !redInk(of: view))
        view.standing = NSAttributedString(string: "MMMM", attributes: [.foregroundColor: NSColor.red, .font: NSFont.boldSystemFont(ofSize: 16)])
        expect(try redInk(of: view))
        view.string = "7"
        expect(try !redInk(of: view))
        view.string = ""
        view.standing = nil
        expect(try !redInk(of: view))
    },
    test("a view typed as keyed changes and marks nothing that is typed") {
        let view = EditingTextView(frame: CGRect(x: 0, y: 0, width: 120, height: 24))
        view.typeAsKeyed()
        expect(!view.isAutomaticQuoteSubstitutionEnabled && !view.isAutomaticDashSubstitutionEnabled && !view.isAutomaticTextReplacementEnabled)
        expect(!view.isAutomaticSpellingCorrectionEnabled && !view.isContinuousSpellCheckingEnabled && !view.isGrammarCheckingEnabled)
        expect(!view.smartInsertDeleteEnabled)
        expectEqual(view.inlinePredictionType, .no)
    },
    test("a view told to take the keyboard before it is in a window takes it once it is, the caret at the end of its text") {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let view = EditingTextView(frame: CGRect(x: 0, y: 0, width: 120, height: 24))
        view.string = "cost"
        view.takeKeyboard()
        window.contentView?.addSubview(view)
        window.spin { window.firstResponder === view }
        expectEqual(view.selectedRange(), NSRange(location: 4, length: 0))
        window.makeFirstResponder(nil)
        window.settle()
        expect(window.firstResponder !== view, "once")
    },
])
