import Canvas

/// Which files of a skill name which: every link of every page, by the file it goes to now. Read from the pages' text alone, so it's right
/// whoever wrote it, and may be read off the main thread.
public struct SkillLinks: Sendable, Equatable {
    public struct Link: Sendable, Hashable {
        public let from: ShapeID
        /// As the page's text says it.
        public let path: String
        public let anchor: String?
        /// Where it is in the page's text, UTF-16.
        public let range: Range<Int>
        /// The file it goes to; nil for one that's missing, or in another skill.
        public let target: ShapeID?
    }

    /// A page's links, and what they were read from: the same while its words, its path and what's at every path are.
    private struct Page: Equatable {
        let text: String
        let path: FilePath
        let links: [Link]
    }

    /// Page by page as they're read, each page's in the order it says them.
    public let links: [Link]
    private let pages: [ShapeID: Page]
    private let places: [String: ShapeID]
    /// The pages Claude would never find: no page it comes to from `SKILL.md` names them. A file that isn't a page is never one.
    public let unlinked: Set<ShapeID>

    public init(_ contents: SkillContents) { self.init(contents, since: nil) }

    /// `last` is the skill's links as they were: only a page that changed since is read again.
    public init(_ contents: SkillContents, since last: SkillLinks?) {
        var links: [Link] = [], pages: [ShapeID: Page] = [:]
        let places = Dictionary(contents.files.compactMap { file in file.path.map { ($0.key, file.id) } }, uniquingKeysWith: { first, _ in first })
        let kept = last?.places == places ? last?.pages ?? [:] : [:]
        for file in contents.files where file.props.isPage {
            let from = file.path ?? .main
            // Two spellings of one word are equal and not as long, so what comes after them has moved.
            if let page = kept[file.id], page.path == from, page.text == file.props.text, page.text.utf8.count == file.props.text.utf8.count {
                pages[file.id] = page
                links += page.links
                continue
            }
            let page = PageText(file.props.text)
            func target(_ path: String) -> ShapeID? { from.following(path).flatMap { contents[$0]?.id } }
            // A path typed by hand is a link where there's a file at it, and else only words.
            let named = page.links.map { Link(from: file.id, path: $0.path, anchor: $0.anchor, range: $0.range, target: $0.path.isEmpty ? file.id : target($0.path)) }
                + page.paths.compactMap { path in target(path.path).map { Link(from: file.id, path: path.path, anchor: nil, range: path.range, target: $0) } }
            let read = Page(text: file.props.text, path: from, links: named.sorted { $0.range.lowerBound < $1.range.lowerBound })
            pages[file.id] = read
            links += read.links
        }
        self.links = links
        self.pages = pages
        self.places = places
        var found: Set<ShapeID> = [], coming = contents.main.map { [$0.id] } ?? []
        while let page = coming.popLast() {
            if found.insert(page).inserted { coming += pages[page]?.links.compactMap(\.target) ?? [] }
        }
        unlinked = Set(contents.files.lazy.filter { $0.props.isPage && !found.contains($0.id) }.map(\.id))
    }

    /// The links a page's text has.
    public func links(from page: ShapeID) -> [Link] { pages[page]?.links ?? [] }
    /// The links that go to a file.
    public func links(to file: ShapeID) -> [Link] { links.filter { $0.target == file } }
}
