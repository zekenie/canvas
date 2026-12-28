import Adornments
import Canvas
import CanvasRPC
import ContextMenus
import DetailPanel
import Draw
import Keyboard
import Selection
import SwiftUI

// What a group shows: the chip that says how many are missing, the panel's row that says what it asks, and the menus' items.

extension CanvasCommand {
    public static let addFromGitHub: CanvasCommand = "add-from-github"
    public static let clearFinished: CanvasCommand = "clear-finished"
}

/// The words of groups and of clearing.
enum GroupWords {
    static func more(_ count: Int) -> String { "\(count) more" }
    static func add(_ count: Int) -> String { "Add \(count) from GitHub" }
    static func asks(_ question: GroupQuestion) -> String {
        switch question.what {
        case .reviews: "Reviews for \(question.login)"
        case .mine: "Open by \(question.login)"
        case .query(let query): query
        }
    }
    static let clear = "Clear"
    static let clearName = "Stop asking GitHub"
    // What keeps a finished card.
    static let locked = "it's locked"
    static let lockedInside = "something inside it is locked"
    static let arrow = "an arrow points to it"
    static let mentioned = "something mentions it"
    static let referenced = "a reference points to it"
    static let pointed = "something points to it"
    static let lying = "something is on it"
    static let wrote = "you wrote inside it"
    static let heading = "you wrote its heading"
    static let unchecked = "it can't be checked"
}

@MainActor
enum GroupStyle {
    static let addStep = "Add from GitHub"
    static let clearStep = "Clear Finished"
    static let stopStep = "Stop Asking GitHub"
    static let addTitle = "Add from GitHub"
    static let clearTitle = "Clear Finished"
    /// In the menu bar, where nothing round it says what of.
    static let clearMenuTitle = "Clear Finished Pull Requests"
    static let symbol = "plus"
    static let rowSpacing: CGFloat = 8
}

/// How many a group is missing, on its top edge at the right: a press adds them.
public enum GroupMoreChip {}

extension GroupMoreChip: Adornment {
    public static var placement: AdornmentPlacement { .onTopRightCorner }
}

extension GroupMoreChip: ClickableAdornment {
    public static func click(_ click: AdornmentClick, in editor: CanvasEditor) {
        guard let groups = editor.gitHubGroups else { return }
        groups.addMissing(to: click.shape)
    }

    public static func help(for click: AdornmentClick, in editor: CanvasEditor) -> String? {
        editor.gitHubGroups?.missing(from: click.shape).flatMap { $0.isEmpty ? nil : GroupWords.add(min($0.count, GitHubGroups.most)) }
    }
}

extension GitHubGroups {
    func chip(of group: ShapeID) -> AdornmentLabel? {
        guard let count = missing(from: group)?.count, count > 0 else { return nil }
        return AdornmentLabel(GroupWords.more(count), systemImage: GroupStyle.symbol).spoken(GroupWords.add(min(count, Self.most)))
    }

    /// The chip's press: as many of the missing as are added at once. A locked group shakes.
    func addMissing(to group: ShapeID) {
        guard let missing = missing(from: group), !missing.isEmpty else { return }
        _ = try? add(missing.prefix(Self.most).map(Item.pull), to: group)
    }

    /// The group no longer asks.
    func stopAsking(_ group: ShapeID) {
        editor?.transact(GroupStyle.stopStep) { transaction in transaction.update(inFile: group) { $0[GroupAsks.self] = nil } }
    }
}

/// The group's tab in the panel, there only where it asks something.
enum GroupTab {}

extension GroupTab: DetailTab {
    static var title: String { "GitHub" }
}

private struct GroupRow: View {
    let question: GroupQuestion
    let stop: () -> Void

    var body: some View {
        HStack(spacing: GroupStyle.rowSpacing) {
            Text(GroupWords.asks(question))
            Spacer(minLength: 0)
            Button(GroupWords.clear, action: stop).accessibilityLabel(GroupWords.clearName)
        }
    }
}

enum GroupMenuGroup {}

extension GroupMenuGroup: MenuGroup {}

/// The group a command acts on: the one shape it's for, where that holds others; nil is the board.
@MainActor
private func group(of shapes: [ShapeID], in editor: CanvasEditor) -> ShapeID? {
    guard shapes.count == 1, let record = editor.document[shapes[0]], editor.registry.containingKinds.contains(record.kind) else { return nil }
    return record.id
}

extension PluginRegistrar {
    /// Groups that ask, what's remembered as cards come off, and Clear Finished.
    mutating func groups() {
        declare(GroupAsks.self)
        optInEveryShape(to: GroupAsks.self, where: { $0 is any ShapeContaining })
        declare(file: GitHubRemoved.self)
        service { GitHubGroups(editor: $0) }
        willDelete { ids, transaction in Removals.record(ids, &transaction) }
        // A question this app can't ask is refused as it's written, with what's wrong with it.
        drawValueWriter(for: GroupAsks.key, write: { value, context throws(DrawError) in
            if let question = value.stringValue.flatMap(GroupQuestion.init), let why = context.service(GitHubGroups.self)?.refusal(of: question) {
                throw DrawError("\(GroupAsks.key): \(why)", reason: "invalid_value")
            }
            return value
        }, merge: { written, _ in written })
        forShapes(holding: GroupAsks.self) { groups in
            groups.adornment(GroupMoreChip.self) { shape, context in context.service(GitHubGroups.self)?.chip(of: shape.id) }
        }
        details(of: GroupAsks.self) {
            DetailSection(in: GroupTab.self) { $question in
                GroupRow(question: question) { [groups = $question.service(GitHubGroups.self), id = $question.shapeID] in groups?.stopAsking(id) }
            }
        }
        // In a group's own menu alone: the menu bar is every file's, the ones that hold nothing of GitHub's too.
        command(.addFromGitHub, title: GroupStyle.addTitle, runs: .whenIdle, isEnabled: { subject in
            group(of: subject.shapes, in: subject.editor).flatMap { subject.editor.gitHubGroups?.missing(from: $0) }?.isEmpty == false
        }) { subject in
            if let group = group(of: subject.shapes, in: subject.editor) { subject.editor.gitHubGroups?.addMissing(to: group) }
        }
        // In the menu bar too: with nothing selected no key opens the board's own menu.
        command(.clearFinished, title: GroupStyle.clearTitle, in: EditMenu.CutCopyPaste.self, placed: .after(.selectAll), runs: .whenIdle,
                menuTitle: { _ in GroupStyle.clearMenuTitle },
                isEnabled: { subject in subject.editor.gitHubGroups?.canClear(in: group(of: subject.shapes, in: subject.editor)) == true }) { subject in
            subject.editor.gitHubGroups?.clear(in: group(of: subject.shapes, in: subject.editor))
        }
        contextMenuForCanvas {
            MenuItem(command: .addFromGitHub, in: GroupMenuGroup.self)
            // On the canvas and on a group, not on whatever else was pressed.
            MenuItem(command: .clearFinished, in: GroupMenuGroup.self,
                     when: { $0.shapes.isEmpty || group(of: $0.shapes, in: $0.editor) != nil })
        }
    }
}
