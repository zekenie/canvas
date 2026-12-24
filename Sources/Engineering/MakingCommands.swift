import Canvas
import SlashCommands
import Titles

// The kit's shapes made from the command bar, one way for all: `/table`, `/api`, `/class`, `/state`, `/database` and `/type`, each with a
// name after it or none, as its tool makes it. With nothing selected they head what `/` lists (`makingNew()`), in the toolbar's
// order. All of them are the kit's, gone from a file with it off.

extension PluginRegistrar {
    /// The kit's commands that make a shape.
    mutating func makingCommands() {
        making("table", DatabaseTable.kind, step: TableStyle.addStep)
        // With no name it's the board's: `/api` on shop's board is shop API.
        making("api", API.kind, step: APIStyle.addStep) { editor in
            editor.accessibleBoardName.flatMap { TitleProperty.folded($0 + APIStyle.boardSuffix) }
        }
        // A class stands for whatever the person calls theirs, so it's found by what they type for it, listed as `class`.
        making("class", CodeClass.kind, step: ClassStyle.addStep,
               otherWords: ["service", "controller", "model", "job", "worker", "repository", "handler"])
        making("state", MachineState.kind, step: StateStyle.addStep, otherWords: ["status", "step", "phase", "stage"])
        // A database holds what's there, so it goes round the selection, as Create Database does, and with nothing selected round
        // every shape on the board, the bar's rule; an empty one in view on an empty board.
        selectionSlashCommand(.atOnce("database", argument: KitCommands.name, step: DatabaseStyle.createStep, when: KitCommands.canMake,
                                      accepts: { _ in true }) { target, arguments, editor in
            editor.createDatabase(named: TitleProperty.folded(arguments.text), around: KitCommands.around(target, in: editor))
        }.makingNew())
    }

    /// `/type`, found by whatever a language calls the shape of data.
    mutating func makingType() {
        making("type", TypeCard.kind, step: TypeCardStyle.addStep, otherWords: ["interface", "struct", "schema", "dto", "enum", "record", "object", "payload"])
    }

    /// `/<name> NAME`: one of `kind`, what its tool places, called NAME and put down beside the selection, or in view, edited at its
    /// first row; with no name, called what `unnamed` says, or with its own typed first. One step, `step`. Found too by `otherWords`.
    /// It's about the board it's put on and none of the shapes there, so with nothing selected the bar says the board.
    private mutating func making(_ name: String, _ kind: ShapeKind, step: String, otherWords: [String] = [],
                                 unnamed: @escaping @MainActor (CanvasEditor) -> String? = { _ in nil }) {
        selectionSlashCommand(.atOnce(name, argument: KitCommands.name, step: step, when: KitCommands.canMake,
                                      accepts: { _ in true }) { target, arguments, editor in
            guard let placement = editor.registry.placement(for: kind) else { return }
            let beside: [ShapeID] = if case .selection(let ids) = target { ids } else { [] }
            let title = TitleProperty.folded(arguments.text) ?? unnamed(editor)
            editor.insert(title.map { placement.setting(TitleProperty.self, to: $0) } ?? placement, named: step, beside: beside)
        }.makingNew().otherWords(otherWords).naming(everything: { $0.accessibleBoardName ?? "" }))
    }
}

/// What the kit's commands that make a shape share.
@MainActor
private enum KitCommands {
    /// The hint beside them in the list: what they take.
    static let name = "name"

    /// On any board that can change.
    static func canMake(_ target: SlashTarget, in editor: CanvasEditor) -> Bool { !editor.isBoardReadOnly }

    /// The shapes `/database` goes around: those selected; with nothing selected, every shape on the board that's in no
    /// container (what a frame holds goes in with it); none on an empty board.
    static func around(_ target: SlashTarget, in editor: CanvasEditor) -> [ShapeID] {
        switch target {
        case .selection(let ids): ids
        case .everything(let ids): ids.filter { editor.document[$0]?.container == nil }
        case .text: []
        }
    }
}
