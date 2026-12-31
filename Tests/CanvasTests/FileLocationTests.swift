@_spi(Host) import Canvas
import CanvasTesting
import Foundation
import TestKit

// Where the editor's file is (`editor.fileURL`): what the host says, and what services hear of it.

@MainActor private final class Heard {
    var places: [URL?] = []
}

private final class Listening: EditorService {
    let heard: Heard
    init(heard: Heard) { self.heard = heard }
    func fileLocationDidChange(in editor: CanvasEditor) { heard.places.append(editor.fileURL) }
}

@MainActor let fileLocationTests = Suite("The file's location", [
    test("a service hears each change of where the file is, and only a change") {
        let heard = Heard()
        let h = try EditorHarness(plugins: [FixturesPlugin(), Contributor(id: "listening") { r in r.service { _ in Listening(heard: heard) } }])
        expectEqual(h.editor.fileURL, nil)
        let first = URL(fileURLWithPath: "/tmp/a.canvasboard"), second = URL(fileURLWithPath: "/tmp/b.canvasboard")
        h.editor.fileLocationDidChange(to: nil)
        h.editor.fileLocationDidChange(to: first)
        h.editor.fileLocationDidChange(to: first)
        h.editor.fileLocationDidChange(to: second)
        h.editor.fileLocationDidChange(to: nil)
        expectEqual(heard.places, [first, second, nil])
        expectEqual(h.editor.fileURL, nil)
    },
    test("a rehearsal is nowhere") {
        let h = try EditorHarness(plugins: [FixturesPlugin()])
        h.editor.fileLocationDidChange(to: URL(fileURLWithPath: "/tmp/a.canvasboard"))
        expectEqual(h.editor.rehearsal().fileURL, nil)
    },
])
