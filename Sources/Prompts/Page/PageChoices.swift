import AppKit
import Canvas
import Selection

/// What a missing link offers when its pill is pressed: make the file it names, name another, or take the link out.
extension CanvasEditor {
    /// The menu under a missing link's pill, on its card or, with `show` to put it up, elsewhere; false for one that isn't missing.
    func offerChoices(for pill: PagePill, on page: ShapeID, show: (@MainActor (NSMenu) -> Void)? = nil) -> Bool {
        guard pill.isMissing, let path = pill.path, !isReadOnly(inFile: page), let record = document[page]?.typed(as: SkillFile.self),
              let frame = shapeContext.frame(of: AnyShapeRecord(record)) else { return false }
        let sheet = PageSheet.of(record, reading: shapeContext.layoutInput(PageReading.key, of: record), looks: service(PageLooks.self))
        let rect = sheet.pills.first { $0.pill == pill }?.rect.offsetBy(dx: frame.minX, dy: frame.minY) ?? frame
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: PageChoiceStyle.make) { [weak self] in self?.makeFile(at: path, for: page) })
        let put = show ?? { [weak self] menu in self?.popUpMenu(menu, below: rect, highlighting: menu.items.first) }
        menu.addItem(NSMenuItem(title: PageChoiceStyle.pick) { [weak self] in self?.offerFiles(instead: path, on: page, show: put) })
        menu.addItem(NSMenuItem(title: PageChoiceStyle.remove) { [weak self] in self?.removeLinks(to: path, from: page) })
        put(menu)
        return true
    }

    /// The file a missing link names, made beside its page.
    func makeFile(at written: String, for page: ShapeID) {
        guard let skill = document[page]?.container, let contents = SkillContents(of: skill, on: document),
              let path = (contents[page]?.path ?? .main).following(written), contents[path] == nil else { return }
        transact(PageChoiceStyle.makeStep) { transaction in
            let size = CGSize(width: SkillFileStyle.width, height: PromptStyle.lineHeight * 3)
            guard let spot = transaction.freeSpot(for: size, in: skill, beside: page) else { return }
            transaction.addFile(SkillFile(frame: spot), at: path, to: skill)
        }
    }

    /// The skill's other pages and files, to be named in a missing one's place.
    private func offerFiles(instead written: String, on page: ShapeID, show: @MainActor (NSMenu) -> Void) {
        guard let skill = document[page]?.container, let contents = SkillContents(of: skill, on: document) else { return }
        let menu = NSMenu()
        for file in contents.files where file.id != page {
            guard let path = file.path else { continue }
            menu.addItem(NSMenuItem(title: path.text) { [weak self] in self?.point(written, on: page, to: path) })
        }
        guard !menu.items.isEmpty else { return }
        show(menu)
    }

    /// Writes every link of a page to `written` as a link to `path`.
    func point(_ written: String, on page: ShapeID, to path: FilePath) {
        guard let record = document[page]?.typed(as: SkillFile.self) else { return }
        let from = record.path ?? .main, text = record.props.text, new = path.written(from: from)
        let words = NSMutableString(string: text)
        for link in PageText(text).links.filter({ $0.path == written }).reversed() {
            words.replaceCharacters(in: NSRange(link.range), with: PageLinkEdits.link(link.label == written ? nil : link.label, to: new, anchor: link.anchor))
        }
        transact(PageChoiceStyle.pickStep) { $0.update(page, as: SkillFile.self) { $0.props.text = words as String } }
    }

    /// Takes every link of a page to `written` out, their words left.
    func removeLinks(to written: String, from page: ShapeID) {
        guard let text = document[page]?.typed(as: SkillFile.self)?.props.text else { return }
        let removed = PageLinkEdits.removing(PageText(text).links.filter { $0.path == written }.map(\.range), from: text)
        transact(PageArrowStyle.removeLink) { $0.update(page, as: SkillFile.self) { $0.props.text = removed } }
    }
}

@MainActor
enum PageChoiceStyle {
    static let make = "Make This File"
    static let pick = "Pick Another…"
    static let remove = "Remove Link"
    static let makeStep = "Make File"
    static let pickStep = "Change Link"
}
