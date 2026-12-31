import AppKit
import Canvas
import Selection
import Titles

/// What a skill's foot presses.
private enum SkillButton: Hashable, Sendable {
    case copy, tryIt
}

extension PluginRegistrar {
    mutating func skillFoot() {
        cardPresses(on: Skill.self, named: "skill foot") { editor, skill in editor.skillKeeper?.footPresses(of: skill) ?? [] }
    }
}

extension SkillKeeper {
    /// Along the bottom: what its folder says of it, or that it's a plugin's and can be copied.
    private func foot(of skill: ShapeRecord<Skill>, in frame: CGRect, board: PromptBoard?) -> (piece: CardPiece, corner: CGPoint) {
        let id = skill.id, trying = tryButton(of: skill, in: frame).map { $0.piece.size.width + SkillStyle.footButtonsGap } ?? 0
        let width = max(0, frame.width - SkillSpace.inset * 2 - trying)
        var piece = CardPiece.words("", width: width)
        if let notice = board?.notice(of: id) {
            piece = CardPiece.notice(notice, width: width) { [weak board] choice, _ in board?.choose(choice, of: id) }
        } else if skill.props.origin != nil {
            let copy = CardPiece.button(SkillWords.copy).pressed(CardPress(SkillButton.copy, SkillWords.copy) { [weak self] _ in self?.makeCopy(of: id) })
            func words(beside button: CGFloat) -> CardPiece { .words(SkillWords.fromPlugin, color: PromptStyle.quiet, width: max(0, width - button)) }
            piece = !canMake ? words(beside: 0)
                : .line([words(beside: copy.size.width + SkillStyle.footButtonsGap), copy], height: PromptStyle.buttonHeight, gap: SkillStyle.footButtonsGap)
        }
        // More than a line of it goes up from where the line is.
        let y = frame.maxY - (SkillStyle.footHeight + min(piece.size.height, PromptStyle.buttonHeight)) / 2 - max(0, piece.size.height - PromptStyle.buttonHeight)
        return (piece, CGPoint(x: frame.minX + SkillSpace.inset, y: y.rounded()))
    }

    /// Try It, at the far end of the foot, once the skill has a name to be tried by: the first letters of one being typed aren't yet.
    private func tryButton(of skill: ShapeRecord<Skill>, in frame: CGRect) -> (piece: CardPiece, corner: CGPoint)? {
        let id = skill.id
        guard canMake, skill[TitleProperty.self] != nil, editor.editingShapeID != id || isNamed(id) else { return nil }
        let piece = CardPiece.button(SkillWords.tryIt, .go).pressed(CardPress(SkillButton.tryIt, SkillWords.tryIt) { [weak self] _ in
            self?.tryIt(id)
        })
        return (piece, CGPoint(x: frame.maxX - SkillSpace.inset - piece.size.width, y: (frame.maxY - (SkillStyle.footHeight + piece.size.height) / 2).rounded()))
    }

    /// Whether a skill's `SKILL.md` says its name, which it does once a first one is typed.
    private func isNamed(_ skill: ShapeID) -> Bool {
        SkillContents(of: skill, on: editor.document)?.main.flatMap { FrontMatter($0.props.text)?.name } != nil
    }

    /// Whether something may be put on the board by hand: the kit is on.
    var canMake: Bool { editor.isOn(SkillStyle.kit) && !editor.isBoardReadOnly }

    func footPresses(of skill: ShapeRecord<Skill>) -> [CardPress] {
        guard let frame = editor.shapeContext.frame(of: skill.id) else { return [] }
        let foot = foot(of: skill, in: frame, board: editor.promptBoard)
        return foot.piece.presses(at: foot.corner) + (tryButton(of: skill, in: frame).map { $0.piece.presses(at: $0.corner) } ?? [])
    }

    func drawFoot(of skill: ShapeRecord<Skill>) {
        guard let frame = editor.shapeContext.frame(of: skill.id) else { return }
        let foot = foot(of: skill, in: frame, board: editor.promptBoard)
        foot.piece.draw(at: foot.corner)
        if let button = tryButton(of: skill, in: frame) { button.piece.draw(at: button.corner) }
    }
}
