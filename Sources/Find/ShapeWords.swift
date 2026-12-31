import Canvas
import CoreGraphics
import Foundation
import FuzzyMatching
import Geometry

/// Words one shape shows, found (`CanvasEditor.findWords(_:on:)`): which of its texts, and where in it. A value to keep
/// for as long as something points at the words: `CanvasEditor.rects(of:)` says where they are drawn now, and follows them
/// as the shape changes.
public struct ShapeWords: Hashable, Sendable {
    public let shape: ShapeID
    /// The words as the shape has them: its own capitals, accents and spaces.
    public let words: String
    /// Which of the shape's texts they were found in (`FindableText.field`).
    public let field: String
    /// Where in that text, in UTF-16 units, covering whole characters.
    public let range: Range<Int>
    /// The name of the contribution that gives that text.
    let contribution: String
    /// Whether they stood as whole words, which they must still do to be taken for the same place.
    let isWholeWords: Bool
}

/// One of the texts a shape shows, whole (`CanvasEditor.shownTexts(of:)`).
public struct ShownText: Hashable, Sendable {
    public let text: String
    /// Whether it names the shape (its title).
    public let isName: Bool

    public init(text: String, isName: Bool) {
        self.text = text
        self.isName = isName
    }
}

extension CanvasEditor {
    /// The texts `id` shows, as Find has them (`FindableTexts`), each whole, in the order they're given; none for a shape that shows
    /// none, and without `FindPlugin`. `id` may be on any board of the file that can be shown.
    public func shownTexts(of id: ShapeID) -> [ShownText] { find?.shownTexts(of: id) ?? [] }

    /// The words of `id`'s texts, as Find has them (`FindableTexts`), that read as `words`; nil where it shows none that do,
    /// where `words` are blank, and without `FindPlugin`. `id` may be on any board of the file that can be shown.
    ///
    /// "Read as" is folded for case, diacritics and width, any run of white space one space, curly quotes and apostrophes
    /// straight ones, a no-break hyphen or an en dash a hyphen, and no typo forgiven. Of several places it's the first where
    /// they stand as whole words, in the order the shape's texts are given but a text that names the shape (its title) last;
    /// else the first place at all. Words that run from one text into another are not found.
    public func findWords(_ words: String, on id: ShapeID) -> ShapeWords? { find?.findWords(words, on: id) }

    /// Where the words are drawn now, a rect a line, in world units; empty where the shape doesn't show them now: it or the
    /// words are gone, it is on a board that isn't shown, or what draws them gives no place (folded away, say). Cheap to ask
    /// every frame: worked out again only after a commit, a layout or a zoom that could move them.
    public func rects(of words: ShapeWords) -> [CGRect] { find?.rects(of: words) ?? [] }

    /// Lines of `id`'s texts, the most like `words` first, at most `limit`: what to offer when `findWords(_:on:)` finds
    /// none. Empty for a shape that shows no text.
    public func texts(near words: String, on id: ShapeID, limit: Int) -> [String] {
        find?.texts(near: words, on: id, limit: limit) ?? []
    }
}

/// What was read and laid out for `ShapeWords`, until a commit or a layout could have changed it.
@MainActor
struct WordsKept {
    var revision = -1
    var layout = -1
    var texts: [ShapeID: [IndexedText]] = [:]
    var laid: [ShapeWords: LaidOutHits] = [:]

    mutating func forget() {
        texts = [:]
        laid = [:]
    }

    mutating func forget(_ ids: Set<ShapeID>) {
        for id in ids { texts[id] = nil }
        laid = laid.filter { !ids.contains($0.key.shape) }
    }
}

extension FindState {
    func findWords(_ words: String, on id: ShapeID) -> ShapeWords? {
        guard let phrase = ReadingPhrase(words), let record = editor.shape(inFile: id), !record.isOpaque else { return nil }
        return first(phrase, in: record)
    }

    func rects(of words: ShapeWords) -> [CGRect] {
        guard let record = editor.document[words.shape], !record.isOpaque,
              let geometry = editor.shapeContext.geometry(of: record.id), !geometry.bounds.isNull else { return [] }
        let origin = geometry.bounds.origin, zoom = editor.camera.zoom
        refreshWords()
        var laid = wordsKept.laid[words]
        if laid?.fits(geometry, zoom: zoom) != true {
            var lines: [CGRect] = []
            var followsZoom = false
            if let (found, source) = now(words, in: record), let contribution = index.contribution(source, of: record.kind) {
                followsZoom = contribution.followsZoom
                lines = contribution.rects(record, found.field, [found.range], FindContext(editor: editor)).first ?? []
            }
            laid = LaidOutHits(size: geometry.bounds.size, zoom: followsZoom ? zoom : nil, label: LaidOutHits.label(of: geometry),
                               rects: [[lines]], looks: [])
            wordsKept.laid[words] = laid
        }
        return (laid?.rects.first?.first ?? []).map { $0.offsetBy(dx: origin.x, dy: origin.y) }
    }

    func texts(near words: String, on id: ShapeID, limit: Int) -> [String] {
        guard limit > 0, let record = editor.shape(inFile: id), !record.isOpaque else { return [] }
        let phrase = ReadingPhrase(words)
        var seen: Set<String> = []
        var lines: [(line: String, likeness: Double, place: Int)] = []
        for text in titleLast(shownTexts(of: record), of: record.kind) {
            for part in text.text.split(whereSeparator: \.isNewline) {
                let line = part.trimmingCharacters(in: .whitespaces)
                guard !line.isEmpty, seen.insert(line).inserted else { continue }
                lines.append((line, phrase?.likeness(to: FoldedText(line)) ?? 0, lines.count))
            }
        }
        lines.sort { ($1.likeness, $0.place) < ($0.likeness, $1.place) }
        return lines.prefix(limit).map(\.line)
    }

    func shownTexts(of id: ShapeID) -> [ShownText] {
        guard let record = editor.shape(inFile: id), !record.isOpaque else { return [] }
        return shownTexts(of: record).map { ShownText(text: $0.text, isName: index.contribution($0.source, of: record.kind)?.names == true) }
    }

    /// Drops what was kept if a commit or a layout came since.
    private func refreshWords() {
        guard wordsKept.revision != editor.revision || wordsKept.layout != editor.layoutRevision else { return }
        wordsKept.forget()
        wordsKept.revision = editor.revision
        wordsKept.layout = editor.layoutRevision
    }

    /// The shape's texts, read as the index reads them, whether or not it has been built.
    private func shownTexts(of record: AnyShapeRecord) -> [IndexedText] {
        refreshWords()
        if let kept = wordsKept.texts[record.id] { return kept }
        let texts = editor.withoutObservingDocument { index.texts(of: record) }
        wordsKept.texts[record.id] = texts
        return texts
    }

    /// In the order they're given, those that name the shape last.
    private func titleLast(_ texts: [IndexedText], of kind: ShapeKind) -> [IndexedText] {
        func names(_ text: IndexedText) -> Bool { index.contribution(text.source, of: kind)?.names == true }
        return texts.filter { !names($0) } + texts.filter(names)
    }

    private func first(_ phrase: ReadingPhrase, in record: AnyShapeRecord) -> ShapeWords? {
        var inside: ShapeWords?
        for text in titleLast(shownTexts(of: record), of: record.kind) {
            guard let name = index.contribution(text.source, of: record.kind)?.name else { continue }
            for place in phrase.places(in: text.folded, of: text.text) where place.isWholeWords || inside == nil {
                let utf16 = text.text.utf16
                let start = utf16.index(utf16.startIndex, offsetBy: place.range.lowerBound)
                let end = utf16.index(start, offsetBy: place.range.count)
                let found = ShapeWords(shape: record.id, words: String(text.text[start..<end]), field: text.field, range: place.range,
                                       contribution: name, isWholeWords: place.isWholeWords)
                if place.isWholeWords { return found }
                inside = found
            }
        }
        return inside
    }

    /// The words where they are now, and whose text that is (the contribution's place in the kind's list): where they were,
    /// while that still reads the same, else wherever they are found again.
    private func now(_ words: ShapeWords, in record: AnyShapeRecord) -> (ShapeWords, Int)? {
        guard let phrase = ReadingPhrase(words.words) else { return nil }
        let texts = shownTexts(of: record)
        func source(of found: ShapeWords) -> Int? {
            texts.first { $0.field == found.field && index.contribution($0.source, of: record.kind)?.name == found.contribution }?.source
        }
        if let kept = texts.first(where: { $0.field == words.field && index.contribution($0.source, of: record.kind)?.name == words.contribution }),
           phrase.places(in: kept.folded, of: kept.text).contains(where: { $0.range == words.range && ($0.isWholeWords || !words.isWholeWords) }) {
            return (words, kept.source)
        }
        guard let found = first(phrase, in: record), let source = source(of: found) else { return nil }
        return (found, source)
    }
}
