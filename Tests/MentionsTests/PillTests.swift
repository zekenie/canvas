import AppKit
@_spi(Host) import Canvas
import CanvasTesting
import Mentions
import TestKit

// The pill: its image and bounds in every state, and mention text to an attributed string and back.

@MainActor private let note = MentionTextStyle(font: .systemFont(ofSize: 16), color: NSColor(white: 0.12, alpha: 1), lineHeight: 19)
@MainActor private let neutral = MentionTextStyle(font: .systemFont(ofSize: 13), color: .labelColor, surface: .neutral)
@MainActor private let capsule = MentionTextStyle(font: .systemFont(ofSize: 13), color: .labelColor, lineHeight: 18, surface: .capsule)

private func live(_ label: String, symbol: String = "rectangle.fill", tint: NSColor? = nil) -> MentionResolution {
    .live(MentionAppearance(label: label, systemImage: symbol, kindName: "Plate", detail: "Plate", tint: tint))
}

/// The pill's image drawn on white, or `ground`, at `scale` pixels a point (in a light appearance, or `appearance`), its top-left
/// at the bitmap's.
@MainActor private func draw(_ pill: MentionAttachment, scale: CGFloat = 2, in appearance: NSAppearance.Name = .aqua,
                             on ground: NSColor = .white) -> NSBitmapImageRep {
    let size = pill.bounds.size
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(ceil(size.width * scale)), pixelsHigh: Int(ceil(size.height * scale)),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        ground.setFill()
        CGRect(origin: .zero, size: size).fill()
        pill.image?.draw(in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
    }
    return rep
}

/// The darkest channel of any pixel in the bitmap (0 black, 255 white).
@MainActor private func darkest(_ rep: NSBitmapImageRep) -> Int {
    var p = [Int](repeating: 0, count: 4), darkest = 255
    for y in 0..<rep.pixelsHigh {
        for x in 0..<rep.pixelsWide {
            rep.getPixel(&p, atX: x, y: y)
            darkest = min(darkest, p[0], p[1], p[2])
        }
    }
    return darkest
}

/// Whether some pixel in a rect of points is colored like `test` says.
@MainActor private func anyPixel(_ rep: NSBitmapImageRep, in rect: CGRect, _ test: ([Int]) -> Bool) -> Bool {
    stride(from: rect.minY, to: rect.maxY, by: 0.5).contains { y in
        stride(from: rect.minX, to: rect.maxX, by: 0.5).contains { x in test(pixel(rep, at: CGPoint(x: x, y: y))) }
    }
}

/// The pills in an attributed string, in order.
@MainActor private func pills(in string: NSAttributedString) -> [MentionAttachment] {
    var pills: [MentionAttachment] = []
    string.enumerateAttribute(.attachment, in: NSRange(location: 0, length: string.length)) { value, _, _ in
        if let pill = value as? MentionAttachment { pills.append(pill) }
    }
    return pills
}

/// How tall text is laid out `width` points wide, by string drawing.
@MainActor private func drawnHeight(_ string: NSAttributedString, width: CGFloat) -> CGFloat {
    string.boundingRect(with: CGSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin]).height
}

/// How tall a TextKit 2 text view lays text out, `width` points wide.
@MainActor private func editedHeight(_ string: NSAttributedString, width: CGFloat) -> CGFloat {
    let view = NSTextView(frame: CGRect(x: 0, y: 0, width: width, height: 400))
    view.textContainer?.lineFragmentPadding = 0
    view.textStorage?.setAttributedString(string)
    guard let layout = view.textLayoutManager else { return -1 }
    layout.ensureLayout(for: layout.documentRange)
    return layout.usageBoundsForTextContainer.height
}

@MainActor let pillTests = Suite("Pills", [
    test("a live pill is 17 points tall for 16-point text, its bottom half a point above the descender; symbol then label") {
        let pill = MentionAttachment(target: PartAddress(idA), storedLabel: "Old", resolution: live("Groceries"), style: note)
        expectEqual(pill.bounds.height, 17)
        expectClose(pill.bounds.minY, note.font.descender + 0.5, within: 0.001)
        expectEqual(pill.bounds.minX, 0)
        expectEqual(pill.shownLabel, "Groceries")
        expectEqual(pill.writtenLabel, "Groceries")
        expectEqual(pill.help, nil)
        let missing = MentionAttachment(target: PartAddress(idA), storedLabel: "Groceries", resolution: .missing, style: note)
        expect(pill.bounds.width - missing.bounds.width > 10, "the symbol takes room: \(pill.bounds.width) vs \(missing.bounds.width)")
        expectEqual(missing.bounds.height, 17)
        let small = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("Groceries"), style: neutral)
        expectEqual(small.bounds.height, (13 * 17.0 / 16).rounded())
    },

    test("no wider than 16 em, or the text it's in; a longer label is cut") {
        let long = String(repeating: "Very long name ", count: 10)
        let pill = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live(long), style: note)
        expectEqual(pill.bounds.width, 256)
        let narrow = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live(long), style: note, width: 100)
        expectEqual(narrow.bounds.width, 100)
        let short = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("A"), style: note, width: 100)
        expect(short.bounds.width < 40, "\(short.bounds.width)")
    },

    test("a live pill's symbol is centered in a slot an em wide, so a pill is as wide whatever its symbol; a wider one is drawn smaller, within it") {
        // 9 to 18 points wide at 0.7 em, and one that isn't a symbol.
        let symbols = ["rectangle.fill", "note.text", "square.dashed", "curlybraces", "ellipsis.curlybraces", "no.such.symbol"]
        for style in [note, neutral, capsule] {
            let widths = symbols.map { MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("Groceries", symbol: $0), style: style).bounds.width }
            expectEqual(Set(widths).count, 1, "\(widths)")
        }
        // 0.3 em at each end, the slot's em, and 0.2 em before the label: 28.8 at 16.
        let wide = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("", symbol: "ellipsis.curlybraces"), style: note)
        expectEqual(wide.bounds.width, 29)
        let rep = draw(wide)
        expect(anyPixel(rep, in: CGRect(x: 5, y: 0, width: 15, height: wide.bounds.height)) { $0[0] < 160 }, "the symbol, in its slot")
        expect(!anyPixel(rep, in: CGRect(x: 21.5, y: 0, width: wide.bounds.width - 21.5, height: wide.bounds.height)) { $0[0] < 200 },
               "none of it past the slot, 4.8 to 20.8")
    },

    test("text measured from itself alone: each mention a live pill by the name it holds, as wide as one drawn live while its shape is called that, whatever its kind; a missing one is narrower") {
        let text = MentionText([.text("Ask "), .mention(idA, label: "Groceries"), .text(" and "), .mention(idB, label: "Milk"), .text(" or "),
                                .mention(idA, label: "Food")])
        for style in [note, neutral, capsule] {
            let measured = style.measuredString(text, width: 200)
            var shown = [live("Groceries", symbol: "note.text"), live("Milk", symbol: "rectangle.dashed"), live("Food", symbol: "square.dashed")]
                .makeIterator()
            let drawn = style.attributedString(text, width: 200) { _ in shown.next()! }
            expectEqual(measured.string, drawn.string)
            expectEqual(pills(in: measured).map(\.bounds), pills(in: drawn).map(\.bounds))
            expectEqual(pills(in: measured).map(\.shownLabel), ["Groceries", "Milk", "Food"])
            expectEqual(pills(in: measured).map(\.target.shape), [idA, idB, idA])
            let missing = style.attributedString(text, width: 200) { _ in .missing }
            expect(zip(pills(in: missing), pills(in: measured)).allSatisfy { $0.bounds.width < $1.bounds.width }, "no symbol")
        }
        // A long name breaks where a drawn one does.
        let name = String(repeating: "Very long name ", count: 5), long = MentionText([.mention(idA, label: name)])
        for width: CGFloat? in [100, 168, nil] {
            let measured = note.measuredString(long, width: width), drawn = note.attributedString(long, width: width) { _ in live(name) }
            expectEqual(measured.string, drawn.string)
            expect(measured.length > 1, "in pieces")
            expectEqual(ceil(drawnHeight(measured, width: width ?? 10_000)), ceil(drawnHeight(drawn, width: width ?? 10_000)))
        }
        // So a text of many mentions is as tall measured as drawn, where measuring each as missing
        // (as notes made by draw were) left lines out.
        let many = MentionText((0..<24).flatMap { place -> [MentionRun] in
            [.text(place == 0 ? "See " : " and "), .mention(place % 2 == 0 ? idA : idB, label: "Milk")]
        })
        let width: CGFloat = 168
        let drawn = note.attributedString(many, width: width) { _ in live("Milk", symbol: "note.text") }
        expectEqual(drawnHeight(note.measuredString(many, width: width), width: width), drawnHeight(drawn, width: width))
        expect(drawnHeight(note.attributedString(many, width: width) { _ in .missing }, width: width) < drawnHeight(drawn, width: width))
    },

    test("missing and unavailable: the name held, or what's wrong when it holds none, and a tooltip") {
        let missing = MentionAttachment(target: PartAddress(idA), storedLabel: "Groceries", resolution: .missing, style: note)
        expectEqual(missing.shownLabel, "Groceries")
        expectEqual(missing.writtenLabel, "Groceries")
        expectEqual(missing.help, "Deleted")
        let unavailable = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: .unavailable, style: note)
        expectEqual(unavailable.shownLabel, "Not available")
        expectEqual(unavailable.writtenLabel, "")
        expectEqual(unavailable.help, "Not available")
        expectEqual(MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: .missing, style: note).shownLabel, "Deleted")
    },

    test("update: a new look makes a new image and bounds; the same look keeps them") {
        let pill = MentionAttachment(target: PartAddress(idA), storedLabel: "G", resolution: live("Groceries"), style: note)
        let image = pill.image
        pill.update(live("Groceries"))
        expect(pill.image === image)
        pill.update(live("Groceries and more"))
        expect(pill.image !== image)
        expect(pill.bounds.width > 100)
        pill.update(.missing)
        expectEqual(pill.shownLabel, "G")
        expectEqual(pill.resolution, .missing)
    },

    test("colors: on a shape, the text's color at 10%; missing, no fill; selected, the selection's; on a neutral surface, the tint") {
        let pill = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("Groceries"), style: note)
        let padding = CGPoint(x: pill.bounds.width - 3, y: pill.bounds.height / 2)
        let fill = pixel(draw(pill), at: padding)
        expect((215...245).contains(fill[0]) && fill[0] == fill[2], "a light gray fill: \(fill)")
        expect(darkest(draw(pill)) < 100, "the label, in the text's color")
        let missing = MentionAttachment(target: PartAddress(idA), storedLabel: "Groceries", resolution: .missing, style: note)
        expect(pixel(draw(missing), at: CGPoint(x: missing.bounds.width - 3, y: missing.bounds.height / 2))[0] > 250, "no fill")
        expect(anyPixel(draw(missing), in: CGRect(x: 0, y: 0, width: 1, height: missing.bounds.height)) { $0[0] < 230 }, "a dashed outline")
        // The name it holds is all that's left of what was mentioned: at about two thirds of the
        // text's strength, 4.6:1 on a note's yellow, not half (3:1). On white, the text's 31 at
        // 65% is about 109.
        expect((95...125).contains(darkest(draw(missing))), "its label, at about two thirds: \(darkest(draw(missing)))")
        pill.isSelected = true
        let selected = pixel(draw(pill), at: padding)
        expect(selected[2] > selected[0], "the selection's blue: \(selected)")
        let tinted = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("Groceries", symbol: "circle.fill", tint: .systemRed),
                                       style: neutral)
        expect(anyPixel(draw(tinted), in: CGRect(x: 0, y: 0, width: 16, height: tinted.bounds.height)) { $0[0] > 180 && $0[1] < 120 },
               "a red symbol")
        let untinted = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("Groceries", symbol: "circle.fill"), style: note)
        expect(!anyPixel(draw(untinted), in: CGRect(x: 0, y: 0, width: 16, height: untinted.bounds.height)) { $0[0] > 180 && $0[1] < 120 },
               "monochrome on a shape")
    },

    test("a pill in an ink that follows the appearance takes its colors from the appearance it's drawn in, not the one it was made in") {
        // A prompt's words are in the label color on a card that's white or near black: the only shape surface whose ink changes.
        let style = MentionTextStyle(font: .systemFont(ofSize: 14), color: .labelColor, lineHeight: 19)
        for (made, drawn, ground) in [(NSAppearance.Name.darkAqua, NSAppearance.Name.aqua, NSColor.white),
                                      (.aqua, .darkAqua, NSColor(white: 0.12, alpha: 1))] {
            var pill: MentionAttachment!, missing: MentionAttachment!
            NSAppearance(named: made)!.performAsCurrentDrawingAppearance {
                pill = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("Groceries", symbol: "circle.fill"), style: style)
                missing = MentionAttachment(target: PartAddress(idA), storedLabel: "Groceries", resolution: .missing, style: style)
            }
            let picture = draw(pill, in: drawn, on: ground), size = pill.bounds.size
            // How far a pixel stands off the ground, toward the ink: darker on a light ground, lighter on a dark one.
            let clear = pixel(draw(MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: .missing, style: style), in: drawn, on: ground),
                              at: CGPoint(x: 1, y: 1))[0]
            let off = { (p: [Int]) in (drawn == .aqua ? clear - p[0] : p[0] - clear) }
            let fill = off(pixel(picture, at: CGPoint(x: size.width - 3, y: size.height / 2)))
            expect((10...45).contains(fill), "a fill a tenth of the way to the ink, made \(made.rawValue): \(fill)")
            var most = 0
            _ = anyPixel(picture, in: CGRect(x: 2, y: 0, width: 14, height: size.height)) { most = max(most, off($0)); return false }
            expect((60...150).contains(most), "its symbol, quieter than the name, made \(made.rawValue): \(most)")
            expect(anyPixel(draw(missing, in: drawn, on: ground), in: CGRect(origin: .zero, size: missing.bounds.size)) { off($0) > 90 },
                   "a missing one's name, made \(made.rawValue)")
        }
    },

    test("on a card of capsules a pill is one: its ends fully round, its symbol in the text's color, and its line as tall as with none") {
        let pill = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("Groceries", symbol: "circle.fill"), style: capsule)
        let size = pill.bounds.size, middle = size.height / 2
        expectEqual(size.height, 16)
        expectClose(pill.bounds.minY, capsule.font.descender, within: 0.001)
        let shape = MentionTextStyle(font: .systemFont(ofSize: 13), color: .labelColor, lineHeight: 18)
        let square = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("Groceries", symbol: "circle.fill"), style: shape)
        for (appearance, ground) in [(NSAppearance.Name.aqua, NSColor.white), (.darkAqua, NSColor(white: 0.12, alpha: 1))] {
            let picture = draw(pill, in: appearance, on: ground), other = draw(square, in: appearance, on: ground)
            @MainActor func strongest(_ rep: NSBitmapImageRep, _ rect: CGRect) -> Int {
                var most = 0
                let clear = Int((ground.usingColorSpace(.deviceRGB)?.redComponent ?? 1) * 255)
                _ = anyPixel(rep, in: rect) { most = max(most, abs($0[0] - clear)); return false }
                return most
            }
            for x in [0, size.width - 2] {
                expect(strongest(picture, CGRect(x: x, y: 0, width: 1.5, height: 2)) < 6, "nothing in its corners, \(appearance.rawValue)")
                expect(strongest(picture, CGRect(x: x, y: middle, width: 1.5, height: 1)) > 20, "its ends come to the middle, \(appearance.rawValue)")
            }
            let symbol = strongest(picture, CGRect(x: 8, y: 2, width: 10, height: 12)), label = strongest(picture, CGRect(x: 24, y: 2, width: size.width - 34, height: 12))
            expect(symbol > label * 4 / 5, "as dark as the name, \(appearance.rawValue): \(symbol), \(label)")
            expect(strongest(other, CGRect(x: 3, y: 1, width: 14, height: 12)) < symbol - 25, "a text pill's is quieter, \(appearance.rawValue)")
        }
        // Pills on lines of their own and among words: every line is as tall as one of words, drawn and typed, and those of two lines don't touch.
        let text = MentionText([.text("Ask "), .mention(idA, label: "Milk"), .text("\n"), .mention(idB, label: "Bread"), .text("\nagain")])
        let string = capsule.attributedString(text, width: 200) { _ in live("Milk") }
        expectEqual(drawnHeight(string, width: 200), 54)
        expectEqual(editedHeight(string, width: 200), 54)
        expect(size.height < 18)
        // Gone, it's dashed as on any surface.
        let missing = MentionAttachment(target: PartAddress(idA), storedLabel: "Groceries", resolution: .missing, style: capsule)
        expect(missing.bounds.width < size.width, "no symbol")
        expect(pixel(draw(missing), at: CGPoint(x: missing.bounds.width - 5, y: middle))[0] > 250, "no fill")
    },

    test("below 25% zoom only the fill draws") {
        let pill = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live("Groceries"), style: note)
        expect(darkest(draw(pill, scale: 1)) < 120)
        expect(darkest(draw(pill, scale: 0.2)) > 200, "\(darkest(draw(pill, scale: 0.2)))")
    },

    test("mention text as an attributed string: text with the style's attributes, each mention one pill; and back, canonically") {
        let text = MentionText(stored: "Ask @[Groceries](shape:\(idA.rawValue.uuidString.lowercased())) and @[Gone](shape:\(idB)) now")
        let string = note.attributedString(text) { $0.shape == idA ? live("Food") : .missing }
        expectEqual(string.string, "Ask \u{FFFC} and \u{FFFC} now")
        var pills: [MentionAttachment] = []
        string.enumerateAttribute(.attachment, in: NSRange(location: 0, length: string.length)) { value, _, _ in
            if let pill = value as? MentionAttachment { pills.append(pill) }
        }
        expectEqual(pills.map(\.target.shape), [idA, idB])
        expectEqual(pills.map(\.shownLabel), ["Food", "Gone"])
        expectEqual(string.attribute(.toolTip, at: 10, effectiveRange: nil) as? String, "Deleted")
        expect(string.attribute(.toolTip, at: 4, effectiveRange: nil) == nil)
        expectEqual(string.attribute(.font, at: 4, effectiveRange: nil) as? NSFont, note.font, "a pill keeps the text's attributes")
        let back: MentionText = MentionTextStyle.mentionText(from: string)
        expectEqual(back.runs, [.text("Ask "), .mention(idA, label: "Food"), .text(" and "), .mention(idB, label: "Gone"), .text(" now")])
        expectEqual(back.stored, "Ask @[Food](shape:\(idA)) and @[Gone](shape:\(idB)) now", "canonical: uppercase ids, live names")
        let scoped: ScopedMentionText<Only<Plate>> = MentionTextStyle.mentionText(from: string)
        expectEqual(scoped.stored, back.stored)
    },

    test("text without mentions is one plain run with the style's attributes; an attachment that isn't a pill is dropped") {
        let plain = note.attributedString(MentionText(plain: "Just @[text]")) { _ in .missing }
        expectEqual(plain.string, "Just @[text]")
        var runs = 0
        plain.enumerateAttributes(in: NSRange(location: 0, length: plain.length)) { attributes, _, _ in
            runs += 1
            expectEqual(attributes[.font] as? NSFont, note.font)
            expectEqual(attributes[.foregroundColor] as? NSColor, note.color)
            let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle
            expectEqual(paragraph?.minimumLineHeight, 19)
            expectEqual(paragraph?.maximumLineHeight, 19)
            expect(attributes[.attachment] == nil)
        }
        expectEqual(runs, 1)
        let mixed = NSMutableAttributedString(string: "A ")
        mixed.append(NSAttributedString(attachment: NSTextAttachment()))
        mixed.append(NSAttributedString(string: " B"))
        let back: MentionText = MentionTextStyle.mentionText(from: mixed)
        expectEqual(back.runs, [.text("A  B")])
        let empty: MentionText = MentionTextStyle.mentionText(from: note.attributedString(MentionText(plain: "")) { _ in .missing })
        expectEqual(empty.stored, "")
    },

    test("a pill never changes a line's height, in string drawing or TextKit 2, with a fixed line height or the font's") {
        let plainNote = MentionTextStyle(font: .systemFont(ofSize: 16), color: .black)
        for style in [note, plainNote] {
            let words = MentionText(plain: "First line\nAsk Groceries now\nThird Groceries\nlast")
            let pills = MentionText([.text("First line\nAsk "), .mention(idA, label: ""), .text(" now\nThird "), .mention(idB, label: "Gone"),
                                     .text("\nlast")])
            let a = style.attributedString(words) { _ in .missing }
            let b = style.attributedString(pills) { $0.shape == idA ? live("Groceries") : .missing }
            expectEqual(drawnHeight(b, width: 400), drawnHeight(a, width: 400))
            expectEqual(editedHeight(b, width: 400), editedHeight(a, width: 400))
            expect(drawnHeight(a, width: 400) > 3 * 18, "four lines")
        }
    },

    test("string drawing draws the pill where the text puts it") {
        let pills = MentionText([.mention(idA, label: "")])
        let string = note.attributedString(pills) { _ in live("Groceries") }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 300, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            let context = NSGraphicsContext(bitmapImageRep: rep)!
            context.cgContext.translateBy(x: 0, y: 40)
            context.cgContext.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
            NSColor.white.setFill()
            CGRect(x: 0, y: 0, width: 300, height: 40).fill()
            string.draw(with: CGRect(x: 0, y: 0, width: 300, height: 40), options: [.usesLineFragmentOrigin])
            NSGraphicsContext.restoreGraphicsState()
        }
        expect(anyPixel(rep, in: CGRect(x: 0, y: 0, width: 100, height: 19)) { $0[0] < 100 }, "the label")
        expect(!anyPixel(rep, in: CGRect(x: 120, y: 0, width: 180, height: 40)) { $0[0] < 250 }, "nothing past it")
    },

    test("styles are equal when their font, color, line height and surface are") {
        let same = MentionTextStyle(font: .systemFont(ofSize: 16), color: NSColor(white: 0.12, alpha: 1), lineHeight: 19)
        expect(same == note)
        expectEqual(same.hashValue, note.hashValue)
        expect(MentionTextStyle(font: .systemFont(ofSize: 16), color: NSColor(white: 0.12, alpha: 1), lineHeight: 19, surface: .neutral) != note)
        expect(MentionTextStyle(font: .systemFont(ofSize: 16), color: NSColor(white: 0.12, alpha: 1)) != note)
    },

    test("a style whose pills go by headline shows what else a shape is called, writes its label, and says one name once it's given") {
        let style = MentionTextStyle(font: .systemFont(ofSize: 16), color: .black, lineHeight: 19, naming: .headline)
        let pull = MentionResolution.live(MentionAppearance(label: "acme/app#7", systemImage: "circle", kindName: "Pull Request", detail: "Keep the zoom", detailIsName: true))
        let pill = MentionAttachment(target: PartAddress(idA), storedLabel: "old", resolution: pull, style: style)
        expectEqual(pill.shownLabel, "Keep the zoom")
        expectEqual(pill.layout.label, "Keep the zoom")
        expectEqual(pill.readsAs, "Keep the zoom", "what Find is given")
        expectEqual(pill.writtenLabel, "acme/app#7", "a board holds the label, whatever shows it")
        expectEqual(MentionAttachment(target: PartAddress(idA), storedLabel: "old", resolution: pull, style: note).shownLabel, "acme/app#7")
        pill.update(live("Groceries"))
        expectEqual(pill.shownLabel, "Groceries", "its kind's name is no name of its own")
        pill.update(pull.called("As it was"))
        expectEqual(pill.shownLabel, "As it was")
        pill.update(.missing)
        expectEqual(pill.shownLabel, "old")
        expect(style != MentionTextStyle(font: .systemFont(ofSize: 16), color: .black, lineHeight: 19))
        // A headline is a sentence: it has more room than a name before it's cut, and no more than its line.
        let long = MentionResolution.live(MentionAppearance(label: "acme/app#7", systemImage: "circle", kindName: "", detail: String(repeating: "Keep the zoom ", count: 9), detailIsName: true))
        @MainActor func width(_ style: MentionTextStyle, in line: CGFloat? = nil) -> CGFloat { MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: long, style: style, width: line).bounds.width }
        expectEqual(width(style), 24 * 16)
        expectEqual(width(style, in: 200), 200)
        let named = MentionAttachment(target: PartAddress(idA), storedLabel: "", resolution: live(String(repeating: "Groceries ", count: 9)), style: note)
        expectEqual(named.bounds.width, 16 * 16)
    },

    test("a text's opening letters are in their own font as it's drawn, measured and typed; a pill after them and the rest are in the text's") {
        let mono = NSFont.monospacedSystemFont(ofSize: 15, weight: .regular), style = note.opening(with: MentionOpening(letters: 5, font: mono))
        expect(style != note && style.opening(with: nil) == note)
        let text = MentionText([.text("/name then "), .mention(idA, label: "Groceries")])
        @MainActor func fonts(_ string: NSAttributedString) -> [NSFont?] { [0, 4, 5, 11].map { string.attribute(.font, at: $0, effectiveRange: nil) as? NSFont } }
        expectEqual(fonts(style.attributedString(text) { _ in live("Groceries") }), [mono, mono, note.font, note.font])
        expectEqual(fonts(style.measuredString(text, width: nil)), [mono, mono, note.font, note.font])
        expectEqual(style.measuredString("/na" as MentionText, width: nil).attribute(.font, at: 2, effectiveRange: nil) as? NSFont, mono, "a text with fewer")
        let view = MentionTextView<AnyMentionable>(frame: CGRect(x: 0, y: 0, width: 300, height: 100), text: text, style: note, owner: idB, mentions: nil)
        view.restyle(style)
        expectEqual(fonts(try require(view.textStorage)), [mono, mono, note.font, note.font])
        expectEqual(view.typingAttributes[.font] as? NSFont, note.font)
        // What's kept clear after them goes as they do, and nothing else's does.
        let roomy = note.opening(with: MentionOpening(letters: 5, font: mono, room: 3))
        @MainActor func kerns(_ string: NSAttributedString) -> [CGFloat?] { [3, 4, 5].map { string.attribute(.kern, at: $0, effectiveRange: nil) as? CGFloat } }
        expectEqual(kerns(roomy.attributedString(text) { _ in live("Groceries") }), [nil, 3, nil])
        expectEqual(kerns(roomy.measuredString(text, width: nil)), [nil, 3, nil])
        view.restyle(roomy)
        expectEqual(kerns(try require(view.textStorage)), [nil, 3, nil])
        view.restyle(note)
        expectEqual(fonts(try require(view.textStorage)), Array(repeating: note.font, count: 4))
        expectEqual(kerns(try require(view.textStorage)), [nil, nil, nil])
    },

    test("the jot: its editor shows its pills, a point on one selects it, typing writes back canonically; its render draws them") {
        let h = try mentionHarness()
        let plate = h.editor.add(Plate(CGRect(x: 300, y: 0, width: 120, height: 80)), titled: "Groceries")
        let lower = plate.rawValue.uuidString.lowercased()
        let jot = h.add(Jot(CGRect(x: 0, y: 0, width: 200, height: 200), text: MentionText(stored: "@[Old](shape:\(lower)) and more")))
        let before = renderBitmap(h.editor, size: CGSize(width: 200, height: 200))
        expect(anyPixel(before, in: CGRect(x: 16, y: 16, width: 60, height: 17)) { $0[0] < 100 }, "the pill's label, drawn")
        expect(h.editor.beginEditing(jot))
        let editing = try require(h.editor.makeEditingView())
        let view = try require(editing.firstResponder as? MentionTextView<AnyMentionable>)
        expectEqual(view.mentionText.stored, "@[Groceries](shape:\(plate)) and more", "live names, uppercase ids")
        expectEqual(view.string, "\u{FFFC} and more")
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless], backing: .buffered, defer: true)
        editing.view.frame = CGRect(x: 0, y: 0, width: 200, height: 200)
        window.contentView = editing.view
        expect(view.selectPill(at: CGPoint(x: 26, y: 24)))
        expectEqual(view.selectedRange(), NSRange(location: 0, length: 1))
        expect(!view.selectPill(at: CGPoint(x: 150, y: 150)))
        view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
        view.insertText("!", replacementRange: view.selectedRange())
        expectEqual(h.editor.document[jot]?.typed(as: Jot.self)?.props.text.stored, "@[Groceries](shape:\(plate)) and more!")
        window.contentView = nil
    },
])
