import Canvas
import CoreGraphics
import Geometry

/// The view on its way to something, from when it left: where it is headed, when it gets there, and the view left while that slides away or
/// fades out over the view ahead.
@MainActor
struct ViewTravel {
    let to: Camera
    let began: Duration
    /// Milliseconds.
    let duration: Double
    var seam: ViewSeam?

    var ends: Duration { began + .milliseconds(duration) }

    func draw(at now: Duration, in cg: CGContext) {
        seam?.draw(at: CGFloat((now - began).milliseconds / max(duration, 1)), in: cg)
    }
}
