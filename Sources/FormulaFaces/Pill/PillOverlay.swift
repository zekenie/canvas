import Adornments
import AppKit
import Canvas
import Formulas
import Palette
import Titles

/// What an answer rested on adds above the board: a ring round the title of each shape whose title was read, and the formula's pill. Drawn over the
/// shapes and their chips, and never dimmed.
struct FacesOverlay: CanvasOverlay {
    var space: OverlaySpace { .world }
    var followsRaisedShapes: Bool { true }

    func draw(in context: OverlayContext) {
        guard let looking = context.editor.formulaFaces, looking.isShowing else { return }
        drawTitleRings(of: looking, in: context)
        if context.isForBoard { drawPill(of: looking, in: context) }
    }

    // MARK: Titles

    /// A title that was read is a ring of the read look round its pill, as strong as it was read; a shape with no pill has none. A count reads the
    /// title of everything it counted, so only the shapes whose pill can show in what is drawn are asked where it is.
    private func drawTitleRings(of looking: FormulaLooking, in context: OverlayContext) {
        let titles = looking.showing.titles
        guard !context.drawsSkeletons, !titles.isEmpty else { return }
        let cg = context.cg, editor = context.editor
        let visible = context.visibleRect.insetBy(dx: -context.worldDrawingReach, dy: -context.worldDrawingReach)
        for record in context.paintOrder(in: AdornmentLayout.area(showing: visible, scale: AdornmentLayout.scale(atZoom: context.zoom))) {
            guard let title = titles[record.id], var rect = editor.titlePillRect(of: record.id) else { continue }
            let offset = context.worldDrawingOffset(of: record.id)
            rect = rect.offsetBy(dx: offset.x, dy: offset.y)
            let unit = max(rect.height / AdornmentLayout.rowHeight, .leastNormalMagnitude)
            let look = FormulaMarkLook(FormulaMark(.read, strength: title.content), onDark: NSAppearance.currentDrawing().isDark)
            cg.saveGState()
            cg.setAlpha(title.alpha)
            // The ring stands as far outside the pill as a lit value's box does outside its words.
            look.draw(around: rect.insetBy(dx: -FacesStyle.titleRing * unit, dy: -FacesStyle.titleRing * unit), corner: rect.height / 2 + FacesStyle.titleRing * unit, in: cg)
            cg.restoreGState()
        }
    }

    // MARK: The pill

    private func drawPill(of looking: FormulaLooking, in context: OverlayContext) {
        guard !context.drawsSkeletons, let pill = looking.pill else { return }
        let cg = context.cg, dark = NSAppearance.currentDrawing().isDark
        let layout = pill.layout, size = layout.size
        let opened = looking.pillOpening
        let shift = -FacesStyle.pillOpensFrom * (1 - opened) * pill.placement.unit
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.translateBy(x: pill.placement.rect.minX + shift, y: pill.placement.rect.minY)
        cg.scaleBy(x: pill.placement.unit, y: pill.placement.unit)
        cg.setAlpha(opened)
        let corner = min(FacesStyle.pillCorner, size.height / 2)
        let capsule = CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: corner, cornerHeight: corner, transform: nil)
        let wrong = pill.content.voice.isMessage
        let tint = pill.tint
        // An opaque ground first, so what it stands over doesn't show through its tint.
        cg.saveGState()
        // Core Graphics takes a shadow's offset with y up, in a flipped view too.
        cg.setShadow(offset: CGSize(width: 0, height: -FacesStyle.pillShadowDrop), blur: FacesStyle.pillShadowBlur, color: CGColor(gray: 0, alpha: FacesStyle.pillShadow[dark]))
        cg.addPath(capsule)
        cg.setFillColor(Swatch.canvas[dark: dark].cgColor)
        cg.fillPath()
        cg.restoreGState()
        let fill: NSColor, line: NSColor
        if wrong {
            (fill, line) = (FacesStyle.loop.fading(to: FacesStyle.wrongPillFill[dark]), FacesStyle.loop.fading(to: FacesStyle.wrongPillLine))
        } else if let tint {
            (fill, line) = (tint.lightFill, tint.lightLine)
        } else {
            (fill, line) = (NSColor.labelColor.fading(to: FacesStyle.plainPillFill), NSColor.labelColor.fading(to: FacesStyle.plainPillLine))
        }
        cg.addPath(capsule)
        cg.setFillColor(fill.cgColor)
        cg.fillPath()
        let half = FacesStyle.pillLineWidth / 2
        cg.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: half, dy: half), cornerWidth: corner - half, cornerHeight: corner - half, transform: nil))
        cg.setStrokeColor(line.cgColor)
        cg.setLineWidth(FacesStyle.pillLineWidth)
        cg.strokePath()
        // The keyboard is on it (a note's rows hold it; a shape's part is ringed by the selection).
        if looking.light?.pillFocused == true {
            let ring = FacesStyle.focusRingStandoff
            cg.addPath(CGPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: -ring, dy: -ring), cornerWidth: corner + ring, cornerHeight: corner + ring, transform: nil))
            cg.setStrokeColor(NSColor.controlAccentColor.cgColor)
            cg.setLineWidth(FacesStyle.focusRingWidth)
            cg.strokePath()
        }
        let ink = dark ? NSColor.white : (tint?.ink ?? NSColor.labelColor)
        for run in layout.runs { draw(run, ink: ink, only: pill.only, dark: dark, in: cg) }
    }

    private func draw(_ run: PillLayout.Run, ink: NSColor, only: Range<Int>?, dark: Bool, in cg: CGContext) {
        let away = run.name.map { name in only.map { !(name.lowerBound < $0.upperBound && name.upperBound > $0.lowerBound) } ?? false } ?? false
        let color: NSColor = switch run.kind {
        case .equals, .quiet, .also: ink.fading(to: FacesStyle.quietInk)
        case .words: ink.fading(to: FacesStyle.wordsInk)
        case .dot: run.tone.map { NSColor($0[dark: dark]) } ?? ink
        case .name: away ? ink.fading(to: FacesStyle.awayInk) : ink
        case .message: FacesStyle.message
        }
        (run.text as NSString).draw(at: run.origin, withAttributes: [.font: PillLayout.font, .foregroundColor: color])
        let trimmed = run.text.hasSuffix(" ") && !run.continues ? run.width - (" " as NSString).size(withAttributes: [.font: PillLayout.font]).width : run.width
        if run.kind == .name, !away {
            cg.setFillColor(FormulaMarkLook.color.cgColor)
            cg.fill(CGRect(x: run.origin.x, y: run.origin.y + FacesStyle.pillUnderlineDrop, width: trimmed, height: FacesStyle.pillUnderline))
        }
        if run.isWrong {
            wave(from: run.origin.x, width: trimmed, at: run.origin.y + FacesStyle.waveDrop, in: cg)
        }
    }

    /// A wavy red line under what is wrong.
    private func wave(from x: CGFloat, width: CGFloat, at y: CGFloat, in cg: CGContext) {
        guard width > 0 else { return }
        cg.saveGState()
        defer { cg.restoreGState() }
        cg.setStrokeColor(FacesStyle.loop.cgColor)
        cg.setLineWidth(1)
        cg.setLineJoin(.round)
        var along: CGFloat = 0, up = false
        cg.move(to: CGPoint(x: x, y: y))
        while along < width {
            along = min(width, along + FacesStyle.waveStep)
            up.toggle()
            cg.addLine(to: CGPoint(x: x + along, y: y + (up ? -FacesStyle.waveHeight : FacesStyle.waveHeight)))
        }
        cg.strokePath()
    }
}
