import Canvas
import SwiftUI
import TableOfContents

// A prompt's row in the sidebar says how it stands: it has no name, so its first words and this mark are all a row says of it. Nothing of a
// run is committed until it ends, so the board says when the standing changes and only that row is made again.

/// The kinds whose rows say how they stand.
protocol PromptStandingMarked {}
extension PromptCardDefinition: PromptStandingMarked {}

/// Has the sidebar make a prompt's row again as its standing changes.
@MainActor
final class PromptRows {
    init(editor: CanvasEditor) {
        editor.promptBoard?.whenSaid { [weak editor] prompt, said in
            if said == .standing { editor?.contentsDidChange(for: [prompt]) }
        }
    }
}

extension PromptRows: EditorService {
    /// Another board's rows are kept as they were left, so what stood or fell while it was away is read again.
    func boardDidSettle(_ change: BoardChange, in editor: CanvasEditor) {
        let prompts = editor.document.shapes.filter { $0.kind == PromptCard.kind }.map(\.id)
        if !prompts.isEmpty { editor.contentsDidChange(for: Set(prompts)) }
    }
}

extension PromptStanding {
    /// Nothing for one that's not run, or that was stopped by the person, who knows.
    var mark: ContentsMark? {
        switch self {
        case .running: ContentsMark(symbol: "ellipsis.circle", color: .accentColor, help: "Running")
        case .finished: ContentsMark(symbol: "checkmark.circle", color: .green, help: "Finished")
        case .failed: ContentsMark(symbol: "exclamationmark.circle", color: .red, help: "Failed")
        case .notRun, .stopped: nil
        }
    }
}

extension PluginRegistrar {
    mutating func promptRows() {
        service { PromptRows(editor: $0) }
        forShapes(adopting: (any PromptStandingMarked).self) { prompts in
            prompts.contentsMark { shape, context in context.service(PromptBoard.self)?.standing(of: shape.id).mark }
        }
    }
}
