import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import CanvasUI
import Engineering
import FullPage
import LanguageModels
import LineRows
import ShippedTesting
import SwiftUI
import TestKit
import Titles

// A very large API's full page: opened, scrolled a step at a time to its end, gone down by its list, filtered and typed in. Only the
// forms in view are made, so a scroll costs what comes into view, never the API.

extension Budget {
    /// A page of 2,000 endpoints opened: its list, how tall every row is, the forms in view, laid out and drawn. Once, on ⌘↓. The
    /// thread's CPU, release.
    static let pageOpen = 200.0
    /// A step of a scroll of that page, as far as a fast flick goes in a frame (120 points): the forms come into view made, laid out and drawn. The median
    /// is within a frame; the slowest, within two.
    static let pageScroll = 16.0
    /// ↓ in its list: the next endpoint brought to the top, the whole window drawn (some 7 of it, which the screen draws only the changed
    /// part of).
    static let pageStep = 24.0
    /// A letter in its filter: every endpoint's words looked through, the list made again.
    static let pageFilter = 50.0
    /// A word written in one of its endpoints: the commit, the page and its list read again.
    static let pageWrite = 90.0
}

private struct PageHost: View {
    let editor: CanvasEditor
    let focus: CanvasFocus
    @State private var sidebar = false
    @State private var inspector = false

    var body: some View {
        CanvasRepresentable(editor: editor, focus: focus)
            .modifier(BoardChrome(editor: editor, showsSidebar: $sidebar, showsInspector: $inspector, onExit: focus.take))
            .transaction { $0.disablesAnimations = true }
    }
}

@MainActor private func largeAPI(_ endpoints: Int) -> API {
    var rows: [APIRow] = []
    for index in 0..<endpoints {
        if index % 20 == 0 { rows.append(.header(PathHeader(prefix: "/things\(index / 20)"))) }
        var endpoint = Endpoint(method: ["GET", "POST", "PATCH", "DELETE"][index % 4], path: index % 2 == 0 ? "/" : "/{id}/part\(index)")
        endpoint.name = "operation\(index)"
        endpoint.summary = "What the endpoint numbered \(index) is for, in a sentence"
        endpoint.responses = ["200", "404"].map { EndpointResponse(status: $0, type: TypeRef("Thing\(index % 7)")) }
        rows.append(.endpoint(endpoint))
    }
    return API(frame: CGRect(x: 0, y: 0, width: 300, height: 200), endpoints: rows)
}

@MainActor let pageBenchmarks = Suite("Full page benchmarks", [
    test("a page of thousands of endpoints opens at once and scrolls, steps, filters and is written in within a frame or two") {
        for count in [200, 2_000] {
            let editor = CanvasEditor(registry: try ShippedPlugins.registry(model: ScriptedLanguageModel()), file: CanvasFile(), scheduler: ManualScheduler())
            editor.turn(EngineeringKit.self, on: true)
            let api = editor.add(largeAPI(count))
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
            let hosting = NSHostingView(rootView: PageHost(editor: editor, focus: CanvasFocus()))
            hosting.frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
            window.contentView = hosting
            window.settle()
            @MainActor func draw() {
                hosting.layoutSubtreeIfNeeded()
                if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) { hosting.cacheDisplay(in: hosting.bounds, to: rep) }
            }
            draw()
            let open = median(runs: 3, debugRuns: 1, prepare: { editor.closePage(); window.settle(); draw() }, onThread: true) {
                editor.openPage(api)
                window.settle()
                draw()
            }
            let document = try require(hosting.descendants(NSView.self).first { String(describing: type(of: $0)) == "LinePageDocument" })
            let scroll = try require(document.enclosingScrollView), list = try require(window.firstResponder as? NSTableView)
            var steps: [Double] = []
            for step in 1...measuredRuns(60, debugRuns: 5) {
                steps.append(median(runs: 1, onThread: true) {
                    scroll.contentView.scroll(to: CGPoint(x: 0, y: CGFloat(step) * 120))
                    scroll.reflectScrolledClipView(scroll.contentView)
                    draw()
                })
            }
            steps.sort()
            let driver = KeyDriver(window)
            window.makeFirstResponder(list)
            let still = median(runs: 9, onThread: true) { draw() }
            let down = median(runs: 21, onThread: true) {
                driver.send(.down)
                draw()
            }
            let forms = document.subviews.count
            // A letter more each time, all of them found in every endpoint.
            var letters = Array("numbered")
            driver.send(Chord(letters.removeFirst()))
            window.settle()
            let filter = median(runs: letters.count, onThread: true) {
                driver.send(Chord(letters.removeFirst()))
                window.settle()
                draw()
            }
            driver.send(.escape)
            window.settle()
            var name = 0
            let write = median(runs: 9, onThread: true) {
                name += 1
                editor.transact("Change Endpoint") { transaction in
                    transaction.update(api, as: API.self) { record in
                        guard case .endpoint(var endpoint) = record.props.endpoints[3] else { return }
                        endpoint.name = "renamed\(name)"
                        record.props.endpoints[3] = .endpoint(endpoint)
                    }
                }
                window.settle()
                draw()
            }
            let slowest = steps.last ?? 0, middle = steps[steps.count / 2]
            report(String(format: "%6d endpoints' page: opened %5.1f ms (budget %.0f), a scroll's frame %5.2f (budget %.0f, slowest %5.2f), a frame as it stands %5.2f, down the list %5.2f (budget %.0f), a letter in its filter %5.1f (budget %.0f), a word written %5.1f (budget %.0f)",
                          count, open, Budget.pageOpen, middle, Budget.pageScroll, slowest, still, down, Budget.pageStep, filter, Budget.pageFilter, write, Budget.pageWrite))
            expect(forms < 40, "\(forms) forms made for a page of \(count)")
            if holdsToBudgets {
                expect(open < Budget.pageOpen, "\(open) ms to open")
                expect(middle < Budget.pageScroll && slowest < Budget.pageScroll * 2, "a scroll's step: \(middle) ms, at most \(slowest)")
                expect(down < Budget.pageStep, "\(down) ms down the list")
                expect(filter < Budget.pageFilter, "\(filter) ms a letter")
                expect(write < Budget.pageWrite, "\(write) ms a word written")
            }
        }
    },
])
