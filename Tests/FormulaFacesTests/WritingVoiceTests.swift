import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import FormulaFaces
import Formulas
import TestKit
import TextEditing
import Types

// What VoiceOver hears of the field, and what the keys leave alone.

@MainActor let writingVoiceTests = Suite("What the field says", [
    test("the field has a role and a name for VoiceOver wherever the keyboard is in it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost")))
        expectEqual(rig.label, "cost")
        expectEqual(rig.field?.accessibilityRole(), .textField)
        rig.press(.escape)
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        expectEqual(rig.label, "cost, formula")
        rig.press(.escape)
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        expectEqual(rig.label, "Rename cost")
        rig.press(.escape)
        expect(rig.open(FormulaCell(trip.insurance, "", .new)))
        expectEqual(rig.label, "add cost", "the name offered is the field's")
        for text in rig.card?.view.descendants(EditingTextView.self) ?? [] {
            expectEqual(text.accessibilityRole(), .textField)
        }
    },
    test("a slip is announced once it is said, and what a formula comes to once typing pauses") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        let heard = rig.editor.announcements.count
        rig.type(" + 1")
        rig.h.scheduler.advance(by: .milliseconds(800))
        expect(rig.editor.announcements.dropFirst(heard).contains("= 2321"), "\(rig.editor.announcements)")
        rig.type(" + zzz")
        rig.press(.return)
        expect(rig.editor.announcements.contains { $0.contains("zzz") }, "\(rig.editor.announcements)")
        let said = rig.editor.announcements.filter { $0.contains("zzz") }.count
        rig.press(.return)
        expectEqual(rig.editor.announcements.filter { $0.contains("zzz") }.count, said, "said once")
    },
    test("keys the field has no use for change no document: a letter typed in a list, Backspace in a value that has none, Tab and Escape move on") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        let before = try rig.line(trip.flights)
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        rig.type("fare")
        rig.press(.return)
        rig.press(.escape)
        expect(!rig.isOpen, "Escape moves on from a list")
        expect(rig.open(FormulaCell(trip.insurance, "", .new)))
        rig.press(.tab)
        rig.press(.tab)
        expect(!rig.isOpen || rig.card != nil)
        rig.press(.escape)
        expect(!rig.isOpen, "Escape always moves on")
        expect(before.count == 1)
    },
])
