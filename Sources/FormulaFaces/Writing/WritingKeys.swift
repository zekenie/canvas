import AppKit
import Canvas
import Formulas
import Types

// What a key does in the field. Return keeps, Escape comes out one level and loses nothing, Tab and ⇧Tab keep and go on; the rest is the
// text's. A list by the field has ↑ and ↓, and Return and Tab pick the row that is lit.

extension InPlaceWriting {
    func keyPressed(_ key: WritingKey, in session: WritingSession) -> Bool {
        if session.isList { return listKey(key, in: session) }
        if suggestingKey(key, in: session) { return true }
        if rowKey(key, in: session) { return true }
        return switch session.role {
        case .cell: cellKey(key, in: session)
        case .new: session.isInName ? nameKey(key, in: session) : valueKey(key, in: session)
        case .name: renameKey(key, in: session)
        case .list: false
        }
    }

    /// The list by a field that has the keyboard itself.
    private func rowKey(_ key: WritingKey, in session: WritingSession) -> Bool {
        guard let list = session.view.list, list.next(by: 1) != nil else { return false }
        switch key {
        case .up, .down:
            if let next = list.next(by: key == .down ? 1 : -1) { lightRow(next, in: session) }
        case .return, .tab:
            guard let lit = session.lit else { return false }
            pick(lit, in: session)
        case .escape, .backtab, .deleteInEmpty, .aim:
            return false
        }
        return true
    }

    /// What a key does where a name can be pointed at and words may be out: ⌥Tab goes over the values of the board and Return writes the
    /// one it is on, and Escape takes the pointing back, then a question out with the model, then shuts the list.
    private func suggestingKey(_ key: WritingKey, in session: WritingSession) -> Bool {
        switch key {
        case .aim(let back):
            return session.role == .cell || session.role == .new ? aimNext(back: back, in: session) : false
        case .return:
            return writePointedName(in: session)
        case .escape:
            if session.pointed?.isByKeys == true {
                clearAim(in: session)
                return true
            }
            if session.isAsking || session.askFailure != nil {
                takeBackQuestion(in: session)
                return true
            }
            guard session.choices.isEmpty, session.view.list?.next(by: 1) != nil, !session.isInName else { return false }
            putBack(session)
            session.lit = nil
            session.litWords = nil
            session.isListShut = true
            refresh(session)
            return true
        default:
            return false
        }
    }

    /// A list that is all there is.
    private func listKey(_ key: WritingKey, in session: WritingSession) -> Bool {
        switch key {
        case .up, .down:
            if let next = session.view.list?.next(by: key == .down ? 1 : -1) { lightRow(next, in: session) }
        case .return:
            if let lit = session.lit { pick(lit, in: session) }
        case .escape: finish(.escaped)
        case .tab: finish(.tabbed(back: false))
        case .backtab: finish(.tabbed(back: true))
        case .deleteInEmpty, .aim: return false
        }
        return true
    }

    private func cellKey(_ key: WritingKey, in session: WritingSession) -> Bool {
        switch key {
        case .return: returned(session)
        case .escape: finish(.escaped)
        case .tab: finish(.tabbed(back: false))
        case .backtab: finish(.tabbed(back: true))
        case .deleteInEmpty:
            guard session.isFormula, session.isFresh else { return false }
            makeValue(session)
        case .up, .down, .aim: return false
        }
        return true
    }

    private func renameKey(_ key: WritingKey, in session: WritingSession) -> Bool {
        switch key {
        case .return: renamed(session)
        case .escape: finish(.escaped)
        case .tab: finish(.tabbed(back: false))
        case .backtab: finish(.tabbed(back: true))
        case .up, .down, .deleteInEmpty, .aim: return false
        }
        return true
    }

    /// In the name of a next value.
    private func nameKey(_ key: WritingKey, in session: WritingSession) -> Bool {
        let hasNothing = session.name.trimmed.isEmpty && session.isEmpty
        switch key {
        case .return:
            if hasNothing || !session.isEmpty { returnedLine(session) } else { focusValue(in: session) }
        case .tab:
            if hasNothing { finish(.tabbed(back: false)) } else { focusValue(in: session) }
        case .escape: finish(.escaped)
        case .backtab: finish(.tabbed(back: true))
        case .up, .down, .deleteInEmpty, .aim: return false
        }
        return true
    }

    /// In what follows the name of a next value.
    private func valueKey(_ key: WritingKey, in session: WritingSession) -> Bool {
        switch key {
        case .return: returnedLine(session)
        case .tab: finish(.tabbed(back: false))
        case .escape: finish(.escaped)
        case .backtab: focusName(in: session)
        case .deleteInEmpty:
            if session.isFormula {
                makeValue(session)
                listKinds(session)
            } else if session.isChoosing {
                session.isChoosing = false
                listKinds(session)
            } else {
                focusName(in: session)
            }
        case .up, .down, .aim: return false
        }
        return true
    }
}
