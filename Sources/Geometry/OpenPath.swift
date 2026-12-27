import CoreGraphics

// MARK: - Open paths

extension CGPath {
    /// This open path (an arrow's line) less what of it is inside `area`, a closed path of one piece (the box its words are in):
    /// the stretches outside, in order, each a subpath drawn as it was, unbroken where `area` doesn't reach (a join stays one,
    /// and a dash runs on through it).
    ///
    /// In place of Core Graphics' `lineSubtracting(_:)`, which gets an open path wrong (macOS 26.6): a last straight stretch that
    /// `area` doesn't cut comes back running to the path's start, or not at all, and a path that starts inside `area` keeps some
    /// of what is in it.
    public func cuttingOut(_ area: CGPath) -> CGPath {
        // The area's edge, a rounded corner's curve in eight.
        var edge: [CGPoint] = []
        area.forEachPiece { piece, _ in edge += piece.isStraight ? [piece.end] : Array(piece.flattened(segments: 8).dropFirst()) }
        let box = CGRect(enclosing: edge), kept = CGMutablePath()
        // Whether the stretch before was kept, so the next goes on from its end.
        var goesOn = false
        forEachPiece { piece, startsSubpath in
            if startsSubpath { goesOn = false }
            // A curve never leaves the box round its ends and its controls.
            let isNear = CGRect(enclosing: [piece.start, piece.control1, piece.control2, piece.end]).touches(box)
            var from: CGFloat = 0
            for to in (isNear ? piece.intersections(withPolygon: edge) : []) + [1] where to > from {
                let stretch = piece.trimmed(from: from, to: to)
                from = to
                if isNear, polygonContains(edge, stretch.point(at: 0.5)) {
                    goesOn = false
                } else {
                    CubicChain(stretch).add(to: kept, continuing: goesOn)
                    goesOn = true
                }
            }
        }
        return kept
    }

    /// The stretches it is made of, each drawn on its own, as it was: an arrow's heads, one each.
    public var subpaths: [CGPath] {
        var paths: [CGMutablePath] = []
        applyWithBlock { element in
            let to = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint:
                let path = CGMutablePath()
                path.move(to: to[0])
                paths.append(path)
            case .addLineToPoint: paths.last?.addLine(to: to[0])
            case .addQuadCurveToPoint: paths.last?.addQuadCurve(to: to[1], control: to[0])
            case .addCurveToPoint: paths.last?.addCurve(to: to[2], control1: to[0], control2: to[1])
            case .closeSubpath: paths.last?.closeSubpath()
            @unknown default: break
            }
        }
        return paths
    }

    /// Where it starts; nil for one with nothing in it.
    public var startPoint: CGPoint? {
        var point: CGPoint?
        applyWithBlock { element in if point == nil, element.pointee.type != .closeSubpath { point = element.pointee.points[0] } }
        return point
    }

    /// Its pieces in order, each as a cubic (a straight one `CubicChain.line(from:to:)`), and whether it starts a subpath.
    public func forEachPiece(_ body: (_ piece: Cubic, _ startsSubpath: Bool) -> Void) {
        var start = CGPoint.zero, at = CGPoint.zero, startsSubpath = true
        applyWithBlock { element in
            let points = element.pointee.points
            let piece: Cubic
            switch element.pointee.type {
            case .moveToPoint:
                (start, at, startsSubpath) = (points[0], points[0], true)
                return
            case .addLineToPoint:
                piece = CubicChain.line(from: at, to: points[0])
            case .addQuadCurveToPoint:
                piece = Cubic(at, at + (points[0] - at) * (2.0 / 3), points[1] + (points[0] - points[1]) * (2.0 / 3), points[1])
            case .addCurveToPoint:
                piece = Cubic(at, points[0], points[1], points[2])
            case .closeSubpath:
                piece = CubicChain.line(from: at, to: start)
            @unknown default:
                return
            }
            body(piece, startsSubpath)
            (at, startsSubpath) = (piece.end, false)
        }
    }
}
