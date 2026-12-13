import Automation
@_spi(Host) import Canvas
import CanvasRPC
import CanvasTesting
import CoreGraphics
import Draw
import TestKit

// Whether an edge whose statement says nothing of it goes through a stand-in, and `via: none`, which draws it straight.

@MainActor let drawFarTests = Suite("draw: an edge whose ends are far apart goes through a stand-in", [
    test("via: none is an edge drawn straight: never through a stand-in, the edge drawn through one left as it is, and refused across boards") {
        let h = Harbor(), editor = try h.editor()
        expectEqual(rows(try drawn(#"edge "Hub" -> "Dock" via: none"#, on: editor)), [["line": 1, "did": "connected", "kind": "link", "from": "Hub", "to": "Dock"]])
        expectEqual(editor.linkNames(), ["Hub -> Dock"])
        expectEqual(rows(try drawn(#"edge "Hub" -> "Dock" via: none"#, on: editor)).first?["did"], "unchanged")

        let away = try refused(#"edge "Hub" -> "Deep" via: none"#, on: editor)
        expectEqual(away.reason, "several_boards")
        expectEqual(away.hint, "an arrow can't leave its board: leave via: none out")
        expectEqual(try refused(#"edge "Deep" -> "Hub" via: none"#, on: editor).hint, away.hint, "either end")
        expectEqual(editor.relays().count, 0)

        // Drawn through one already, on two boards or on one: it's the edge, and stays.
        _ = try drawn(#"edge "Hub" -> "Deep""#, on: editor)
        expectEqual(rows(try drawn(#"edge "Hub" -> "Deep" via: none"#, on: editor)), [["line": 1, "did": "unchanged", "kind": "link", "from": "Hub", "to": "Deep", "via": "relay"]])
        _ = try drawn(#"edge "Gate" -> "Dock" via: relay"#, on: editor)
        expectEqual(rows(try drawn(#"edge "Gate" -> "Dock" via: none"#, on: editor)).first?["via"], "relay")
        expectEqual(editor.relays().count, 2)
    },
    test("via: none makes no stand-in, so it has none to share or to place") {
        let h = Harbor(), editor = try h.editor()
        for more in ["share: true", #"right of "Gate""#] {
            expectEqual(try refused(#"edge "Hub" -> "Dock" via: none \#(more)"#, on: editor).reason, "invalid_value", more)
        }
    },
])
