import Adornments
import AppKit
import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CanvasUI
import DetailPanel
import Draw
import Drawings
import Foundation
import GitHub
import Selection
import SwiftUI
import TestKit

private let nothingNew: JSON = ["nothing new": true]

extension Agents {
    fileprivate func watch(_ id: ShapeID, every minutes: Int = 5, file: StaticString = #fileID, line: UInt = #line) throws -> JSON {
        try read("--watching", Self.id(id), "--every", "\(minutes)", file: file, line: line)
    }

    /// The pill at a card's top right that says nobody is watching it, if it shows one.
    fileprivate func pill(_ id: ShapeID) -> AdornmentLabel? {
        editor.adornmentFrames(of: id).map(\.label).first { ($0.text ?? $0.spokenName)?.hasPrefix("Nobody watching since ") == true }
    }

    /// Lets time go by, and whatever was being asked of GitHub come in.
    fileprivate func wait(minutes: Double) {
        clock.advance(minutes * 60)
        h.scheduler.advance(by: .seconds(minutes * 60))
        spinRunLoop(until: { !self.hub.isAsking })
    }

    /// The panel on this board, in a window that's never shown.
    fileprivate func panel() -> NSWindow {
        window(DetailPanelView(editor: editor, onExit: {}), size: CGSize(width: DetailStyle.idealWidth, height: 600))
    }

    /// A window that's never shown, with `view` in it.
    fileprivate func window(_ view: some View, size: CGSize) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: view)
        hosting.frame = CGRect(origin: .zero, size: size)
        window.contentView = hosting
        window.settle()
        return window
    }
}

@MainActor let watchingTests = Suite("canvas github, watching", [
    test("the first look reads the card; while nothing about it changes, the next say only that; a change reads it again") {
        let a = try Agents()
        a.github.put(readyPull { $0.asked = [ask("lena")] })
        let id = a.card("acme/shop#458")
        let first = try a.watch(id)
        expectEqual(first["cards"]?.arrayValue?.count, 1)
        expectEqual(first["groups"], nil)
        expectEqual(try a.watch(id), nothingNew)
        a.wait(minutes: 5)
        expectEqual(try a.watch(id), nothingNew, "an age that grew isn't news")
        a.editor.selectedShapeIDs = [id]
        expectEqual(try a.watch(id), nothingNew, "nor is what's selected")
        a.github.change(name("acme/shop#458")) { $0.checks = Checks(with(.failed, "e2e")) }
        a.wait(minutes: 5)
        expectEqual(try a.watch(id)["cards"]?.arrayValue?.first?["line"], "e2e failed")
        expectEqual(try a.watch(id), nothingNew)
    },
    test("what the person answers is news") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458")
        _ = try a.watch(id)
        for flag in ["--no", "--pause", "--forget"] {
            expectEqual(try a.watch(id), nothingNew, flag)
            try a.answer("github allow land", "--card", Agents.id(id), flag)
            let after = try a.watch(id)
            expect(after != nothingNew, flag)
        }
    },
    test("a yes to landing is told at every visit until it's used, as the last one's merge may not have gone through") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458")
        try a.answer("github allow land", "--card", Agents.id(id), "--at", "458@9c1d2ef")
        for _ in 0..<3 {
            expectEqual(try a.watch(id)["cards"]?.arrayValue?.first?["land"]?["number"], 458)
            a.wait(minutes: 5)
        }
        a.github.change(name("acme/shop#458")) { $0.queuedAt = a.clock.now }
        a.wait(minutes: 5)
        expectEqual(try a.watch(id)["cards"]?.arrayValue?.first?["land"], ["no": ["#458 is already set to merge"]])
        expectEqual(try a.watch(id), nothingNew)
    },
    test("a stale look is never nothing new") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458")
        _ = try a.watch(id)
        a.github.trouble = .offline
        a.wait(minutes: 5)
        let read = try a.watch(id)
        expectEqual(read["stale"], true)
        expectEqual(read["cards"]?.arrayValue?.count, 1)
        a.github.trouble = nil
        a.wait(minutes: 5)
        expectEqual(try a.watch(id), nothingNew, "what was told before the trouble still holds")
    },
    test("three visits late a pill says nobody is watching; looking again takes it away, and so does unwatch") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458")
        _ = try a.watch(id)
        expectEqual(a.pill(id), nil)
        a.wait(minutes: 14)
        expectEqual(a.pill(id), nil, "not late yet")
        a.wait(minutes: 2)
        let pill = try require(a.pill(id))
        expect(pill.text != nil, "its words are on it")
        _ = try a.watch(id)
        expectEqual(a.pill(id), nil)
        a.wait(minutes: 16)
        expect(a.pill(id) != nil)
        expectEqual(try a.answer("github unwatch", "--card", Agents.id(id)), ["watching": false])
        expectEqual(a.pill(id), nil)
    },
    test("\"What it changes\" keeps its place, and beside it the pill is its symbol, still named") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458", drawn: "9c1d2ef")
        a.editor.transact(on: BoardID(owner: id)) { $0.insert(ShapeRecord(Box(CGRect(x: 0, y: 0, width: 100, height: 100)))) }
        let drawing = DrawingRecord(board: BoardID(owner: id).description)
        a.editor.transact { $0.setFileValue(DrawingsProperty.self, to: DrawingRecords(drawings: ["pr": drawing])) }
        @MainActor func drawn() -> CGRect? { a.editor.adornmentFrames(of: id).first { $0.label.text == "What it changes" }?.rect }
        _ = try a.watch(id)
        let before = try require(drawn())
        a.wait(minutes: 20)
        let pill = try require(a.pill(id))
        expectEqual(pill.text, nil)
        expectEqual(pill.systemImage, "eye.slash")
        expectEqual(drawn(), before)
        let parts = a.editor.shapeParts(of: id).map(\.title)
        expect(parts.contains { $0.hasPrefix("Nobody watching since ") }, "\(parts)")
        expect(parts.contains("What it changes"), "\(parts)")
    },
    test("the pill goes once the card's pull requests have merged") {
        let a = try Agents()
        a.github.put(readyPull())
        let id = a.card("acme/shop#458")
        _ = try a.watch(id)
        a.wait(minutes: 20)
        expect(a.pill(id) != nil)
        a.github.change(name("acme/shop#458")) { $0.state = .merged }
        _ = try a.read()
        expectEqual(a.pill(id), nil)
    },
    test("with keys alone the pill is reached, named, and pressed to stop watching") {
        for press in [Chord.return, .space] {
            let a = try Agents()
            a.github.put(readyPull())
            let id = a.card("acme/shop#458")
            _ = try a.watch(id)
            a.wait(minutes: 20)
            a.editor.selectedShapeIDs = [id]
            let parts = a.editor.shapeParts(of: id).map(\.title)
            expect(parts.contains { $0.hasPrefix("Nobody watching since ") }, "\(parts)")
            for _ in 0..<parts.count where a.editor.focusedPart?.title.hasPrefix("Nobody") != true { a.h.key(Chord(Key.tab, .option)) }
            expect(a.editor.focusedPart?.title.hasPrefix("Nobody") == true, "\(a.editor.focusedPart?.title ?? "nothing")")
            expect(a.h.key(press))
            a.wait(minutes: 1)
            expectEqual(a.pill(id), nil, "\(press)")
            expectEqual(a.hub.visit(card: id), nil)
            expectEqual(a.editor.selectedShapeIDs, [id])
        }
    },
])

@MainActor let allowMenuTests = Suite("Land When Green and Re-run Flaky Checks", [
    test("a stack's card has both; choosing Land When Green says yes to the commits it shows, choosing it again takes it back, and ⌘Z undoes each") {
        let a = try Agents()
        let id = a.loginStack()
        _ = try a.read()
        expectEqual(try a.allowances(id), ["Land When Green", "Re-run Flaky Checks"])
        try a.menu([id]).choose("Land When Green")
        expectEqual(try a.land(id), ["yes #450"])
        expectEqual(try a.allowances(id), ["✓ Land When Green", "Re-run Flaky Checks"])
        expectEqual(a.editor.undoHistory.undoName, "Land When Green")
        a.editor.undo()
        expectEqual(try a.land(id), ["not allowed yet"])
        a.editor.redo()
        expectEqual(try a.land(id), ["yes #450"])
        try a.menu([id]).choose("Land When Green")
        expectEqual(try a.land(id), ["not allowed yet"])
        try a.menu([id]).choose("Re-run Flaky Checks")
        expectEqual(try a.allowances(id), ["Land When Green", "✓ Re-run Flaky Checks"])
        expectEqual(try a.read()["mayRerun"], ["acme/shop": "yes"])
    },
    test("an agent's pause shows on their yes, and choosing it again is a yes again; an agent's pause after that pauses it") {
        let a = try Agents()
        let id = a.loginStack()
        _ = try a.read()
        try a.menu([id]).choose("Land When Green")
        try a.answer("github allow land", "--card", Agents.id(id), "--pause")
        expectEqual(try a.land(id), ["paused until you say yes again"])
        expectEqual(try a.allowances(id).first, "Land When Green (Paused)")
        try a.menu([id]).choose("Land When Green (Paused)")
        expectEqual(try a.land(id), ["yes #450"])
        try a.answer("github allow land", "--card", Agents.id(id), "--pause")
        expectEqual(try a.land(id), ["paused until you say yes again"])
        try a.menu([id]).choose("Re-run Flaky Checks")
        try a.answer("github allow rerun", "--pause")
        expectEqual(try a.allowances(id).last, "Re-run Flaky Checks (Paused)")
    },
    test("something pushed since their yes is said on the item, which covers it when chosen") {
        let a = try Agents()
        let id = a.loginStack()
        _ = try a.read()
        try a.menu([id]).choose("Land When Green")
        a.github.change(name("acme/shop#450")) { $0.head = commit("03be7a1") }
        a.wait(minutes: 2)
        _ = try a.read()
        expectEqual(try a.allowances(id).first, "Land When Green (New Commits)")
        try a.menu([id]).choose("Land When Green (New Commits)")
        expectEqual(try a.land(id), ["yes #450"])
    },
    test("with something pushed above the next one it stays checked, as the next still lands, and choosing it takes the yes back") {
        let a = try Agents()
        let id = a.loginStack()
        _ = try a.read()
        try a.menu([id]).choose("Land When Green")
        a.github.change(name("acme/shop#451")) { $0.head = commit("03be7a1") }
        a.wait(minutes: 2)
        expectEqual(try a.land(id), ["yes #450"])
        expectEqual(try a.allowances(id).first, "✓ Land When Green (New Commits)")
        try a.menu([id]).choose("Land When Green (New Commits)")
        expectEqual(try a.land(id), ["not allowed yet"])
        expectEqual(try a.allowances(id).first, "Land When Green")
    },
    test("Land When Green is for their own: a teammate's card, a row of a stack and a repository have only the re-run") {
        let a = try Agents()
        a.loginStack()
        a.github.put(pull("acme/shop#431"))
        a.github.put(shop())
        let theirs = a.card("acme/shop#431"), row = a.card("acme/shop#450"), repository = a.repositoryCard("acme/shop")
        _ = try a.read()
        for id in [theirs, row, repository] { expectEqual(try a.allowances(id), ["Re-run Flaky Checks"]) }
        let box = a.group("Plans", around: [])
        expectEqual(try a.allowances(box), [])
    },
    test("by keys, the card's menu opens with both in it") {
        let a = try Agents()
        let id = a.loginStack()
        _ = try a.read()
        a.editor.selectedShapeIDs = [id]
        expect(a.h.key(Chord(Key.return, .control)))
        let menu = try require(a.editor.menuToPopUp).menu
        try menu.choose("Land When Green")
        expectEqual(try a.land(id), ["yes #450"])
    },
    test("the panel has both as checkboxes, which read and write the same answers") {
        let a = try Agents()
        let id = a.loginStack()
        _ = try a.read()
        a.editor.selectedShapeIDs = [id]
        let window = a.panel()
        defer { window.close() }
        @MainActor func box(_ label: String) throws -> DrawnControl {
            let view = try require(window.contentView)
            return try require(view.controls(.checkBox).first { $0.label == label }, "no \(label) in \(view.controls(.checkBox).compactMap(\.label))")
        }
        // The stack's own tab is first.
        let tabs = window.contentView?.controls(.button) ?? []
        try require(tabs.first { $0.label == "Agent" || $0.title == "Agent" }, "no Agent tab in \(tabs.map { $0.label ?? $0.title ?? "" })").press()
        window.settle()
        expectEqual(try box("Land When Green").state, .off)
        try box("Land When Green").press()
        expectEqual(try a.land(id), ["yes #450"])
        window.settle()
        expectEqual(try box("Land When Green").state, .on)
        try a.answer("github allow land", "--card", Agents.id(id), "--forget")
        window.settle()
        expectEqual(try box("Land When Green").state, .off)
    },
    test("every standing answer is listed in the kit's Settings pane, and taken back there") {
        let a = try Agents()
        let id = a.loginStack()
        try a.allowLogin(id)
        try a.answer("github allow rerun", "--repo", "acme/shop")
        let pane = try require(a.editor.registry.settingsPanes.first { $0.title == GitHubKit.title })
        let window = a.window(pane.view(), size: CGSize(width: 500, height: 600))
        defer { window.close() }
        @MainActor func buttons() -> [DrawnControl] {
            (window.contentView?.controls(.button) ?? []).filter { $0.label?.hasPrefix("Take Back") == true }
        }
        let labels = buttons().compactMap(\.label).sorted()
        expectEqual(labels, ["Take Back, Land acme/shop#447 stack, Yes · Untitled · zed",
                             "Take Back, Re-run checks in acme/shop, Yes · Untitled · zed"])
        for _ in labels {
            try require(buttons().first).press()
            window.settle()
        }
        expectEqual(buttons().count, 0)
        expectEqual(try a.land(id), ["not allowed yet"])
        expectEqual(try a.read()["mayRerun"], ["acme/shop": "never asked"])
        expectEqual(a.hub.answers.all().count, 0)
    },
])
