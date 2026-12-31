import AppKit
import Canvas
import Connections
import ContextMenus
import Keyboard
import Selection
import Titles

extension CanvasCommand {
    /// A prompt joined to the skill, ready to type.
    public static let trySkill: CanvasCommand = "trySkill"
    /// A new file in the skill, its name ready to type.
    static let newSkillFile: CanvasCommand = "newSkillFile"
    /// The person's own copy of a plugin's skill, to write in.
    static let copySkill: CanvasCommand = "copySkill"
}

extension PluginRegistrar {
    /// What's made from one skill: Try It, its key ⌘↩, a file in it, and a copy of one that's only read.
    mutating func skillCommands() {
        /// The one prompt selected with skills, and they; a skill alone has no prompt.
        @MainActor func trying(_ subject: CommandSubject) -> (prompt: ShapeID?, skills: [ShapeID])? {
            let editor = subject.editor
            let prompts = subject.shapes.filter { editor.document[$0]?.kind == PromptCard.kind }
            let skills = subject.shapes.filter { editor.document[$0]?.kind == Skill.kind }
            guard !editor.isBoardReadOnly, !skills.isEmpty, prompts.count + skills.count == subject.shapes.count,
                  prompts.isEmpty ? skills.count == 1 : prompts.count == 1 && !editor.isReadOnly(prompts[0]) else { return nil }
            return (prompts.first, skills)
        }
        command(.trySkill, title: SkillWords.tryIt, runs: .whenIdle, isEnabled: { trying($0) != nil }) { subject in
            guard let found = trying(subject) else { return }
            guard let prompt = found.prompt else {
                subject.editor.skillKeeper?.tryIt(found.skills[0])
                return
            }
            // Selected with a prompt, they're joined to it.
            let registry = subject.editor.registry
            subject.editor.transact(SkillWords.tryIt) { transaction in found.skills.forEach { _ = transaction.join(prompt, to: $0, by: registry) } }
        }
        // ⌘↩ is a prompt's Run, which a skill isn't.
        shortcut(KeyChord(KeyChord.return.key, .command), SkillWords.tryIt, joining: [.trySkill])
        /// The skill a file is made in: the one asked of, or that of the file asked of.
        @MainActor func home(of subject: CommandSubject) -> ShapeID? {
            let editor = subject.editor
            guard subject.shapes.count == 1, let record = editor.document[subject.shapes[0]] else { return nil }
            let skill = record.kind == SkillFile.kind ? record.container : record.id
            guard let skill, editor.document[skill]?.kind == Skill.kind, !editor.isReadOnly(skill) else { return nil }
            return skill
        }
        command(.newSkillFile, title: SkillWords.newFile, runs: .whenIdle, isEnabled: { home(of: $0) != nil }) { subject in
            if let skill = home(of: subject) { subject.editor.skillKeeper?.newFile(in: skill) }
        }
        contextMenu(SkillFile.self) { MenuItem(command: .newSkillFile) }
        command(.copySkill, title: SkillWords.copy, runs: .whenIdle, isEnabled: { subject in
            !subject.editor.isBoardReadOnly && subject.shapes.count == 1
                && subject.editor.document[subject.shapes[0]]?.typed(as: Skill.self)?.props.origin != nil
        }) { subject in
            subject.editor.skillKeeper?.makeCopy(of: subject.shapes[0])
        }
    }
}

extension SkillKeeper {
    /// Puts a new prompt beside a skill, joined to it, and types in it.
    func tryIt(_ skill: ShapeID) {
        guard let placement = editor.registry.placement(for: PromptCard.kind), let box = editor.shapeContext.frame(of: skill),
              // As tall as it's drawn, its rows under its words.
              let size = editor.shapeContext.frame(of: placement.shape(at: .zero))?.size else { return }
        let spot = PromptPlacing(editor: editor, ends: [skill]).place(right(of: box, size: size), rightOf: box)
        var made: ShapeID?
        editor.undoHistory.group(SkillWords.tryIt) {
            made = editor.place(placement, in: spot)
            guard let made else { return }
            editor.transact { _ = $0.join(made, to: skill, by: editor.registry) }
        }
        guard let made else { return }
        editor.selection = made
        if editor.editingShapeID != made { editor.beginEditing(made) }
        editor.revealIfOffscreen([made])
    }

    /// Puts down a copy beside a skill, with its files where they are in it, by the next number and saved nowhere.
    func makeCopy(of skill: ShapeID) {
        guard let contents = SkillContents(of: skill, on: editor.document), let box = editor.shapeContext.frame(of: skill) else { return }
        let spot = editor.clearSpot(right(of: box, size: box.size), around: box)
        var copy = ShapeRecord(Skill(frame: spot))
        copy[TitleProperty.self] = editor.document[skill]?[TitleProperty.self]
        let id = copy.id
        editor.transact(SkillWords.copy) { transaction in
            transaction.insert(copy)
            for file in contents.files {
                var props = file.props
                props.frame = props.frame.offsetBy(dx: spot.minX - box.minX, dy: spot.minY - box.minY)
                transaction.addFile(props, at: file.path, to: id)
            }
        }
        guard editor.document[id] != nil else { return }
        editor.selection = id
        editor.revealIfOffscreen([id])
    }

    /// Right of a skill, level with its top.
    private func right(of skill: CGRect, size: CGSize) -> CGRect {
        CGRect(origin: CGPoint(x: skill.maxX + SkillStyle.promptGap, y: skill.minY), size: size)
    }

    /// What the dot on a skill's edge makes where it's let go on nothing: a prompt that tries it.
    func makings(from skill: ShapeID) -> [ConnectMaking] {
        guard editor.document[skill]?.kind == Skill.kind, canMake,
              let placement = editor.registry.placement(for: PromptCard.kind) else { return [] }
        // Typed in at once, as one Try It makes is.
        return [ConnectMaking(title: SkillWords.tryIt, symbol: "play", step: SkillWords.tryIt, made: .shape(placement, at: nil), isMadeAtOnce: true) { made, editor in
            editor.selection = made.shape
            if editor.editingShapeID != made.shape { editor.beginEditing(made.shape) }
        }]
    }
}
