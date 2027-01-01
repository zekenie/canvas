import Canvas
import CanvasTesting
import CoreGraphics
import DetailPanel
import Keyboard
import SwiftUI
import TestKit
import Validation

/// A box with no size has three issues, from two rules, in no particular order of severity.
let emptyBoxRules = Contributor(id: "rules") { r in
    r.forEveryShape { scope in
        scope.validate { shape, _ in shape.box?.width == 0 ? [.warning("Odd."), .error("No width.")] : [] }
    }
    r.validate(Box.self) { box, _ in box.frame.height == 0 ? [.error("No height.")] : [] }
}

/// A tab every box has here, so there's a tab before Issues.
enum BoxTab {}
extension BoxTab: DetailTab { static var title: String { "Box" } }

let boxSections = Contributor(id: "box-sections") { r in
    r.detailsForEveryBox { DetailSection(in: BoxTab.self) { _ in Text("Box") } }
}

@MainActor func harness(_ plugins: [any CanvasPlugin]) throws -> EditorHarness {
    try EditorHarness(plugins: [KeyboardPlugin(), FixturesPlugin()] + plugins)
}

extension EditorHarness {
    func layout(_ id: ShapeID) throws -> DetailLayout {
        try require(editor.detailPanel).layout(for: require(editor.document[id]))
    }

    /// The lines of the shape's Issues tab.
    func issues(_ id: ShapeID) throws -> [DetailStatus] { try layout(id).statuses(in: .of(IssuesTab.self)) }

    func footer(_ id: ShapeID) throws -> [DetailStatus] {
        try require(editor.detailPanel).statuses(for: require(editor.document[id]))
    }
}

@MainActor let validationDetailsTests = Suite("Validation details", [
    test("a shape's issues are the lines of its Issues tab, worst first, in their tones; ties keep the rules' order") {
        let h = try harness([ValidationPlugin(), DetailPanelPlugin(), ValidationDetailsPlugin(), emptyBoxRules])
        let box = h.add(Box(.zero))
        expectEqual(try h.issues(box), [
            DetailStatus("No height.", tone: .error),
            DetailStatus("No width.", tone: .error),
            DetailStatus("Odd.", tone: .warning),
        ])
        expectEqual(try h.footer(box), [], "nothing in the footer")
    },
    test("the Issues tab shows only while the shape has issues, after every other tab") {
        let h = try harness([ValidationPlugin(), DetailPanelPlugin(), ValidationDetailsPlugin(), emptyBoxRules, boxSections])
        let box = h.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        expectEqual(try h.layout(box).tabs.map(\.title), ["Box"])
        h.editor.transact { $0.update(box, as: Box.self) { $0.frame.size.height = 0 } }
        expectEqual(try h.layout(box).tabs.map(\.title), ["Box", "Issues"])
        expectEqual(try h.issues(box), [DetailStatus("No height.", tone: .error)])
        h.editor.transact { $0.update(box, as: Box.self) { $0.frame.size.height = 40 } }
        expectEqual(try h.layout(box).tabs.map(\.title), ["Box"])
    },
    test("the panel remembers Issues as the tab chosen for a kind: a shape with issues opens on it, one without on its first tab") {
        let h = try harness([ValidationPlugin(), DetailPanelPlugin(), ValidationDetailsPlugin(), emptyBoxRules, boxSections])
        let state = try require(h.editor.detailPanel)
        let flat = h.add(Box(CGRect(x: 0, y: 0, width: 40, height: 0)))
        let fine = h.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        expectEqual(state.currentTab(in: try h.layout(flat), for: Box.kind), .of(BoxTab.self), "the first tab, until one's chosen")
        state.choose(.of(IssuesTab.self), for: Box.kind)
        expectEqual(state.currentTab(in: try h.layout(flat), for: Box.kind), .of(IssuesTab.self))
        expectEqual(state.currentTab(in: try h.layout(fine), for: Box.kind), .of(BoxTab.self))
        h.editor.transact { $0.update(flat, as: Box.self) { $0.frame.size.height = 40 } }
        expectEqual(state.currentTab(in: try h.layout(flat), for: Box.kind), .of(BoxTab.self), "its issues fixed, the tab goes")
        h.editor.transact { $0.update(fine, as: Box.self) { $0.frame.size.height = 0 } }
        expectEqual(state.currentTab(in: try h.layout(fine), for: Box.kind), .of(IssuesTab.self), "and is back for the next shape with issues")
    },
    test("a kind without other tabs gets just Issues; a valid shape none") {
        let h = try harness([ValidationPlugin(), DetailPanelPlugin(), ValidationDetailsPlugin(), Contributor(id: "rules") { r in
            r.validate(Tag.self) { tag, _ in tag.props.target == nil ? [.warning("Points at nothing.")] : [] }
        }])
        let box = h.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        let tag = h.add(Tag(target: nil))
        expectEqual(try h.layout(tag).tabs.map(\.title), ["Issues"])
        expectEqual(try h.issues(tag), [DetailStatus("Points at nothing.", tone: .warning)])
        h.editor.transact { $0.update(tag, as: Tag.self) { $0.props.target = box } }
        expectEqual(try h.layout(tag).tabs, [])
    },
    test("the Rules tab is Validation's: it shows only where a plugin puts a section in it, before Style and Issues") {
        let h = try harness([ValidationPlugin(), DetailPanelPlugin(), ValidationDetailsPlugin(), emptyBoxRules, boxSections, Contributor(id: "rules-section") { r in
            r.detailsForEveryBox { DetailSection(in: StyleTab.self, id: "style") { _ in Text("Style") } }
            r.forEveryShape { every in
                every.details {
                    DetailSection<AnyShapeRecord>(in: RulesTab.self, id: "held") { _ in Text("Held") }
                        .shownWhile { shape, _ in shape.box?.width == 0 }
                }
            }
        }])
        let flat = h.add(Box(.zero))
        let fine = h.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        expectEqual(RulesTab.title, "Rules")
        expectEqual(try h.layout(flat).tabs.map(\.title), ["Box", "Rules", "Style", "Issues"])
        expectEqual(try h.layout(flat).sections(in: .of(RulesTab.self)).map(\.section), ["held"])
        expectEqual(try h.layout(fine).tabs.map(\.title), ["Box", "Style"], "no section in it, no tab")
    },
    test("without validation installed, there's no Issues tab") {
        let h = try harness([DetailPanelPlugin(), ValidationDetailsPlugin()])
        expectEqual(try h.layout(h.add(Box(.zero))).tabs, [])
    },
    test("without the panel installed, the Issues tab's plugin is refused") {
        expectThrows(RegistryError.ownerNotInstalled(point: "DetailStatuses", owner: .detailPanel, contributor: "validation-details")) {
            _ = try Registry(plugins: [FixturesPlugin(), ValidationPlugin(), ValidationDetailsPlugin()])
        }
    },
    test("the Issues tab's plugin is one line in the report, and contributes to Validation nothing") {
        let registry = try Registry(plugins: [KeyboardPlugin(), ValidationPlugin(), DetailPanelPlugin(), ValidationDetailsPlugin()])
        // Less Keyboard's own line, and the panel's keys (its commands, shortcuts and hints) after what it holds.
        let report = registry.report.split(separator: "\n").filter { !$0.hasPrefix("keyboard") }
            .map { $0.hasPrefix("detail-panel") ? String($0.prefix { $0 != "·" }) + "· host inspector" : String($0) }.joined(separator: "\n")
        expectEqual(report, """
        core                tool hand · command undo · command redo · command insertBeside first in InsertMenu.Shapes · command insertInside after insertBeside in InsertMenu.Shapes · command zoomIn in ViewMenu.Zoom · command zoomOut in ViewMenu.Zoom · command zoomToActualSize in ViewMenu.Zoom · command zoomToFit in ViewMenu.Zoom · command pageUp · command pageDown · command scrollToStart · command scrollToEnd
        validation          service ValidationEngine · overlay ValidationOverlay with raised shapes · marks shapes · ValidationRules → every shape · accessibility → every shape
        detail-panel        service DetailPanelState · host inspector
        validation-details  DetailStatuses in Issues after Style → every shape
        """)
    },
    test("an issue's actions are the buttons of its line: what they do is the issue's; two issues alike but for what their actions do are the same") {
        final class Pressed { var count = 0 }
        let pressed = Pressed()
        let rules = Contributor(id: "acting") { r in
            r.forEveryShape { scope in
                scope.validate { _, _ in [.warning("Odd.", actions: [IssueAction("Mend") { pressed.count += 1 }])] }
            }
        }
        let h = try harness([ValidationPlugin(), DetailPanelPlugin(), ValidationDetailsPlugin(), rules])
        let box = h.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        let line = try require(h.issues(box).first)
        expectEqual(line, DetailStatus("Odd.", tone: .warning, actions: [DetailStatusAction("Mend") {}]), "the same line: its text, tone and buttons' titles")
        expect(line != DetailStatus("Odd.", tone: .warning), "a line with a button is another line")
        line.actions.first?.perform()
        expectEqual(pressed.count, 1)
        expectEqual(ValidationIssue.warning("Odd.", actions: [IssueAction("Mend") {}]), ValidationIssue.warning("Odd.", actions: [IssueAction("Mend") { pressed.count += 1 }]))
        expect(ValidationIssue.warning("Odd.", actions: [IssueAction("Mend") {}]) != .warning("Odd."))
    },
    test("an issue carries its source and an action its role through validationIssues and the Issues tab; equality by title stays; an issue has none unless its rule says") {
        let source = IssueSource(plugin: "fixture", key: "k1")
        let rules = Contributor(id: "sourced") { r in
            r.forEveryShape { scope in
                scope.validate { _, _ in [.warning("Odd.", actions: [IssueAction("Ignore", role: .ignore) {}, IssueAction("Look") {}], source: source), .error("Plain.")] }
            }
        }
        let h = try harness([ValidationPlugin(), DetailPanelPlugin(), ValidationDetailsPlugin(), rules])
        let box = h.add(Box(CGRect(x: 0, y: 0, width: 40, height: 40)))
        let found = h.editor.registry.validationIssues(of: try require(h.editor.document[box]), in: h.editor.shapeContext)
        let odd = try require(found.first { $0.message == "Odd." })
        expectEqual(odd.source, source)
        expectEqual(odd.actions.map(\.role), [.ignore, nil])
        expectEqual(found.first { $0.message == "Plain." }?.source, nil, "no source unless said")
        expectEqual(try require(h.editor.validation?.result(for: box)).issues.first { $0.message == "Odd." }?.source, source, "the engine keeps it")
        expectEqual(try h.issues(box).count, 2)
        expectEqual(try h.issues(box).first { $0.text == "Odd." }?.actions.map(\.title), ["Ignore", "Look"])
        expectEqual(IssueAction("Ignore", role: .ignore) {}, IssueAction("Ignore") {}, "equal by title, whatever the role")
        expectEqual(ValidationIssue.warning("Odd.", source: source), ValidationIssue.warning("Odd.", source: source))
        expect(ValidationIssue.warning("Odd.", source: source) != .warning("Odd."), "the source is part of the issue")
        expect(IssueSource(plugin: "fixture", key: "k1") != IssueSource(plugin: "fixture", key: "k2"))
    },
])
