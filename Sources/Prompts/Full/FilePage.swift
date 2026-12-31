import AppKit
import Canvas
import FullPage

/// A file of a skill, filling the window: its headings down the side, its text beside them.
@MainActor
struct FilePage: DetailPage {
    func parts(of file: ShapeRecord<SkillFile>, in editor: CanvasEditor) -> [PagePart] {
        guard file.props.isPage else { return [] }
        let page = PageSheet.read(file.props.text), shown = editor.shownPulls
        return page.headings.enumerated().map { index, heading in
            // What's over the first heading is found with it.
            let start = index == 0 ? 0 : heading.line.lowerBound
            let end = page.headings.indices.contains(index + 1) ? page.headings[index + 1].line.lowerBound : heading.section.upperBound
            return PagePart(id: PartID.heading(heading.anchor), label: PageLabel(shown.said(heading.title, of: file.id)), depth: heading.level - 1,
                            searchText: shown.writtenOut(page[start..<end], of: file.id).components(separatedBy: "\n").filter { !$0.isEmpty })
        }
    }

    func makeBody(of file: ShapeRecord<SkillFile>, in editor: CanvasEditor) -> any PageBody { FileBody(file.id, editor: editor) }

    func summary(of file: ShapeRecord<SkillFile>, in editor: CanvasEditor) -> String? {
        let count = parts(of: file, in: editor).count
        return count == 0 ? nil : count == 1 ? "1 heading" : "\(count) headings"
    }
}
