import AppKit
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
@_spi(Host) import CanvasUI
import FormulaFaces
import Formulas
import Foundation
import TestKit
import Types

// The field and what it says, drawn as the app draws it over the tests' own kinds: written where `WRITING_PICTURES` says, in both
// appearances, round the shape each is about (the approved pictures are the ones to lay them beside), and drawn in memory otherwise, so
// that the drawing is held to run.

let writingPicturesDirectory: URL? = ProcessInfo.processInfo.environment["WRITING_PICTURES"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0, isDirectory: true) }

extension WritingRig {
    /// The window drawn in an appearance, cut to `area` (view points) if given, at twice its size.
    func picture(dark: Bool, area: CGRect? = nil) throws -> NSBitmapImageRep {
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        canvas.layoutSubtreeIfNeeded()
        let bounds = canvas.bounds, scale: CGFloat = 2
        let whole = try require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * scale), pixelsHigh: Int(bounds.height * scale), bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        whole.size = bounds.size
        canvas.cacheDisplay(in: bounds, to: whole)
        guard let area, let image = whole.cgImage?.cropping(to: CGRect(x: area.minX * scale, y: area.minY * scale, width: area.width * scale, height: area.height * scale)
            .intersection(CGRect(x: 0, y: 0, width: bounds.width * scale, height: bounds.height * scale))) else { return whole }
        return NSBitmapImageRep(cgImage: image)
    }

    /// Writes the window round a shape, in both appearances; with no directory, draws it in memory.
    func shoot(_ name: String, around shape: ShapeID, margin: CGFloat = 70) throws {
        let frame = editor.shapeContext.frame(of: shape) ?? .zero
        let area = frame.insetBy(dx: -margin, dy: -margin).offsetBy(dx: 0, dy: 0)
        guard let directory = writingPicturesDirectory else {
            for dark in [false, true] { _ = try picture(dark: dark, area: area) }
            return
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for dark in [false, true] {
            let data = try require(try picture(dark: dark, area: area).representation(using: .png, properties: [:]), "\(name) has no PNG")
            try data.write(to: directory.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
        }
    }
}

@MainActor let writingPictureTests = Suite("Pictures of writing", [
    test("the faint line, a value opened over its answer, a formula with its answer and a slip said") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        rig.hover(trip.insurance)
        try rig.shoot("w-faint", around: trip.insurance)
        expect(rig.open(FormulaCell(trip.total, "cost")))
        try rig.shoot("w-value", around: trip.total)
        rig.press(.escape)
        expect(rig.open(FormulaCell(trip.total, "cost"), part: .formula))
        rig.type(" + 1")
        try rig.shoot("w-formula", around: trip.total)
        rig.type(" + zzz")
        rig.press(.return)
        try rig.shoot("w-slip", around: trip.total)
        rig.press(.escape)
    },
    test("the next value: the likely name, a line typed, a name that can't be had, a nameless draft") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.insurance, "", .new)))
        try rig.shoot("w-open", around: trip.insurance)
        rig.type("180")
        try rig.shoot("w-value-typed", around: trip.insurance)
        rig.press(.escape)
        expect(rig.open(FormulaCell(trip.flights, "", .new)))
        rig.type("cost")
        rig.press(.return)
        rig.type("5")
        try rig.shoot("w-taken", around: trip.flights)
        rig.press(.escape)
    },
    test("a name typed over, the list of the others, and the shapes typed over a type's formula") {
        let rig = try WritingRig()
        defer { rig.close() }
        let trip = rig.trip()
        expect(rig.open(FormulaCell(trip.flights, "cost", .name)))
        rig.type("fare")
        try rig.shoot("w-name", around: trip.flights)
        rig.press(.return)
        try rig.shoot("w-rename-list", around: trip.flights, margin: 90)
        rig.press(.escape)
        let board = try WritingRig()
        defer { board.close() }
        let sprints = board.sprints()
        for (sprint, value) in [(sprints.twelve, "50"), (sprints.thirteen, "70")] {
            expect(board.open(FormulaCell(sprint, "points")))
            board.type(value)
            if sprint == sprints.twelve { try board.shoot("w-tab", around: sprint, margin: 40) }
            board.press(.return)
        }
        expect(board.open(FormulaCell(sprints.sprint, "points", .overs)))
        try board.shoot("w-overs", around: sprints.sprint, margin: 120)
        board.press(.escape)
    },
    test("the next field of a type, its kinds, and a formula for it") {
        let rig = try WritingRig()
        defer { rig.close() }
        let board = rig.sprints()
        expect(rig.open(FormulaCell(board.sprint, "", .new)))
        rig.type("left")
        rig.press(.return)
        try rig.shoot("w-kinds", around: board.sprint, margin: 90)
        rig.type("=")
        rig.type("capacity - points")
        try rig.shoot("w-type-formula", around: board.sprint, margin: 90)
        rig.press(.escape)
    },
])
