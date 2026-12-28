import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Chrome
import Geometry
import Observation
import SwiftUI
import TestKit

// A page in place of the board (`registrar.hostPage`), a plugin of the tests' own giving it: what the window shows then, what it
// doesn't, and where the keyboard goes.

@Observable @MainActor private final class CoverModel {
    var page = false
    var sidebar = true
    var inspector = true
    @ObservationIgnored var ran: [CanvasCommand] = []
}

private struct CoverHost: View {
    let editor: CanvasEditor
    let focus: CanvasFocus
    @Bindable var model: CoverModel

    var body: some View {
        CanvasRepresentable(editor: editor, focus: focus)
            .modifier(BoardChrome(editor: editor, showsSidebar: $model.sidebar, showsInspector: $model.inspector, onExit: focus.take))
            .transaction { $0.disablesAnimations = true }
    }
}

private struct Named: NSViewRepresentable {
    let name: String
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.identifier = NSUserInterfaceItemIdentifier(name)
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

extension CanvasCommand {
    fileprivate static let onBoard = CanvasCommand("onBoard"), anywhere = CanvasCommand("anywhere")
}

@MainActor private final class CoverWindow {
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1000, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
    let model = CoverModel()
    let editor: CanvasEditor
    let hosting: NSView

    init(_ more: [any CanvasPlugin] = []) throws {
        let model = model
        let around = Contributor(id: "around") {
            $0.hostSidebar { _, _ in Named(name: "Sidebar") }
            $0.hostInspector { _, _ in Named(name: "Inspector") }
            $0.hostOverlay(alignment: .top) { _, _ in Named(name: "Overlay").frame(width: 40, height: 20) }
            $0.command(.onBoard, title: "On Board") { _ in model.ran.append(.onBoard) }
            $0.command(.anywhere, title: "Anywhere", whileCovered: true) { _ in model.ran.append(.anywhere) }
        }
        let page = Contributor(id: "page") {
            $0.hostPage(isShown: { _ in model.page }, keyboardEntry: { _, _ in nil }) { _ in Named(name: "Page") }
        }
        editor = CanvasEditor(registry: try Registry(plugins: [around, page] + more), file: CanvasFile(), scheduler: TaskScheduler())
        hosting = NSHostingView(rootView: CoverHost(editor: editor, focus: CanvasFocus(), model: model))
        hosting.frame = CGRect(x: 0, y: 0, width: 1000, height: 500)
        window.contentView = hosting
        window.settle()
    }

    var canvas: CanvasView? { hosting.descendants(CanvasView.self).first }
    var shown: Set<String> {
        Set(hosting.descendants(NSView.self).filter { !$0.isHiddenOrHasHiddenAncestor }.compactMap { $0.identifier?.rawValue }).intersection(["Sidebar", "Inspector", "Overlay", "Page"])
    }

    func cover(_ covered: Bool) {
        model.page = covered
        window.settle()
        window.settle()
    }
}

@MainActor let coverTests = Suite("A page over the board", [
    test("while it shows it is all there is: the canvas out of sight, nothing around it, and all of it back as it goes") {
        let w = try CoverWindow()
        expectEqual(w.shown, ["Sidebar", "Inspector", "Overlay"])
        w.cover(true)
        expect(w.editor.isBoardCovered)
        expectEqual(w.shown, ["Page"])
        let page = try require(w.hosting.descendants(NSView.self).first { $0.identifier?.rawValue == "Page" })
        expectEqual(w.hosting.convert(page.bounds, from: page).size, w.hosting.bounds.size, "over the whole window")
        expect(try require(w.canvas).isHidden)
        w.cover(false)
        expectEqual(w.shown, ["Sidebar", "Inspector", "Overlay"])
        expect(!(try require(w.canvas).isHiddenOrHasHiddenAncestor))
        expect(w.window.firstResponder === w.canvas, "the keyboard back on the canvas")
    },
    test("the canvas is the same view, and the board the same board: its camera and what covers its edges") {
        let w = try CoverWindow([FixturesPlugin()])
        w.editor.add(Box(CGRect(x: 10, y: 10, width: 80, height: 80)))
        w.editor.camera.zoom = 1.5
        let canvas = w.canvas, camera = w.editor.camera, covered = w.editor.coveredEdges
        w.cover(true)
        w.cover(false)
        expect(w.canvas === canvas)
        expectEqual(w.editor.camera, camera)
        expectEqual(w.editor.coveredEdges, covered)
    },
    test("a command runs while it shows only if it says it may; the rest again once it's gone") {
        let w = try CoverWindow()
        w.cover(true)
        expect(!w.editor.canPerform(.onBoard))
        expect(!w.editor.perform(.onBoard))
        expect(w.editor.perform(.anywhere))
        w.cover(false)
        expect(w.editor.perform(.onBoard))
        expectEqual(w.model.ran, [.anywhere, .onBoard])
        expectEqual(w.editor.registry.commandsWhileCovered, [.undo, .redo, .anywhere])
    },
    test("two plugins that each give one are refused, and a list with none only ever shows its board") {
        let other = Contributor(id: "other") { $0.hostPage(isShown: { _ in true }, keyboardEntry: { _, _ in nil }) { _ in EmptyView() } }
        do {
            _ = try CoverWindow([other])
            expect(false, "a conflict")
        } catch { expect(error is RegistryError, "\(error)") }
        expect(!CanvasEditor(registry: try Registry(plugins: []), file: CanvasFile(), scheduler: ManualScheduler()).isBoardCovered)
    },
])
