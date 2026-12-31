import Canvas
import Formulas
import Foundation
import os
import Topology

/// The places of a page that a hover tells apart (`PointedShape`), and what each points to: each heading, which stands for its
/// section and all under it, and each line that names a file or pulls a note, which stands for itself where the card shows it as a
/// line. Read from the page's record alone, on any thread.
struct PageRows {
    struct Row {
        let id: PartID
        /// Its line of the source.
        let line: Int
        /// Its index among the page's headings; nil for a line that is no heading.
        let heading: Int?
        let name: String
    }

    /// In reading order.
    let rows: [Row]
    let page: PageText
    private let byLine: [Int: PartID]

    init(_ page: PageText) {
        self.page = page
        let title = page.titleHeading
        var found: [Row] = [], byLine: [Int: PartID] = [:]
        for (index, heading) in page.headings.enumerated() where index != title {
            let line = Self.line(of: heading.line.lowerBound, in: page), id = Self.id(heading: heading.anchor)
            byLine[line] = id
            found.append(Row(id: id, line: line, heading: index, name: PullMarker.typed(in: heading.title)))
        }
        // What a line points from: a link, a path typed by hand, a pull.
        var places = page.links.map(\.range.lowerBound) + page.paths.map(\.range.lowerBound)
        places += PullMarker.all(in: page.source).map(\.range.lowerBound)
        let links = Dictionary(grouping: page.links) { Self.line(of: $0.range.lowerBound, in: page) }
        var said: [String: Int] = [:]
        for line in Set(places.map { Self.line(of: $0, in: page) }).sorted() where byLine[line] == nil {
            let words = page.lines[line], count = said[words, default: 0]
            said[words] = count + 1
            let id = Self.id("line \(count) \(words)")
            byLine[line] = id
            // As it reads on the card: a link by its label.
            let start = page.paragraphs[line].range.lowerBound, shown = NSMutableString(string: words)
            for link in (links[line] ?? []).sorted(by: { $0.range.lowerBound > $1.range.lowerBound }) {
                shown.replaceCharacters(in: NSRange(location: link.range.lowerBound - start, length: link.range.count), with: link.label)
            }
            found.append(Row(id: id, line: line, heading: nil, name: PullMarker.typed(in: (shown as String).trimmingCharacters(in: .whitespaces))))
        }
        rows = found.sorted { $0.line < $1.line }
        self.byLine = byLine
    }

    /// The places an offset of the source is in: its line's, where the line is one, and every section round it.
    func parts(at offset: Int) -> [PartID] {
        let line = Self.line(of: offset, in: page), title = page.titleHeading
        let sections = page.headings.enumerated().filter { $0.offset != title && $0.element.section.contains(offset) }.map { Self.id(heading: $0.element.anchor) }
        return byLine[line].map { sections.contains($0) ? sections : sections + [$0] } ?? sections
    }

    /// Whether a page of these words has a place. A query asks it of one page's places one after another, so the pages asked about are kept.
    static func has(_ id: PartID, in text: String) -> Bool {
        // Two spellings of one word are equal, and their ids aren't.
        if let kept = asked.withLock({ $0[text] }), kept.length == text.utf8.count { return kept.places.contains(id) }
        let places = Set(PageRows(PageText(text)).rows.map(\.id))
        asked.withLock { pages in
            if pages.count >= rememberedPages { pages.removeAll(keepingCapacity: true) }
            pages[text] = (text.utf8.count, places)
        }
        return places.contains(id)
    }

    /// By a page's words: how long they are, in UTF-8, and its places.
    private static let asked = OSAllocatedUnfairLock<[String: (length: Int, places: Set<PartID>)]>(initialState: [:])
    private static let rememberedPages = 200

    /// A heading's place, by the anchor a link names it by: the same in whatever page, so a link says it of a page it hasn't read.
    static func id(heading anchor: String) -> PartID { id("#\(anchor)") }

    /// A part's id from what it says, so the same words are found again: FNV-1a, run twice over for sixteen bytes.
    private static func id(_ words: String) -> PartID {
        func hash(_ seed: UInt64) -> UInt64 { words.utf8.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 } }
        var (high, low) = (hash(0xCBF2_9CE4_8422_2325).bigEndian, hash(0x6C62_272E_07BB_0142).bigEndian)
        return withUnsafeBytes(of: &high) { high in
            withUnsafeBytes(of: &low) { low in
                PartID(NSUUID(uuidBytes: Array(high) + Array(low)) as UUID)
            }
        }
    }

    private static func line(of offset: Int, in page: PageText) -> Int {
        var low = 0, high = page.paragraphs.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if page.paragraphs[middle].range.lowerBound <= offset { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// What a page's words point to, each as an edge from every place it is said in: a link's file, at the heading it names; and the
    /// notes and cards a pull's formula names.
    static func emit(_ file: ShapeRecord<SkillFile>, formulas: ShapeFormulas?, into sink: inout EdgeSink) {
        guard file.props.isPage else { return }
        let markers = PullMarker.all(in: file.props.text)
        guard !file.props.links.isEmpty || !markers.isEmpty else { return }
        let rows = PageRows(PageText(file.props.text))
        func say(_ target: ShapeID, at offset: Int, anchor: String? = nil) {
            for part in rows.parts(at: offset) {
                sink.emit(LinkEdge.id, from: file.id, to: target, slot: "links", fromPart: part, toPart: anchor.map(id(heading:)))
            }
        }
        var targets: [String: PageLink] = [:]
        for link in file.props.links { targets["\(link.path)#\(link.anchor ?? "")"] = link }
        func follow(_ path: String, _ anchor: String?, at offset: Int) {
            guard let target = targets["\(path)#\(anchor ?? "")"]?.target, target != file.id || anchor != nil else { return }
            say(target, at: offset, anchor: anchor)
        }
        for link in rows.page.links { follow(link.path, link.anchor, at: link.range.lowerBound) }
        for path in rows.page.paths { follow(path.path, nil, at: path.range.lowerBound) }
        for marker in markers {
            let names = formulas?.bySlot[PullMarker.slot(marker.id)]?.formula?.names ?? [:]
            for target in Set(names.values).sorted(by: { $0.description < $1.description }) { say(target, at: marker.range.lowerBound) }
        }
    }
}
