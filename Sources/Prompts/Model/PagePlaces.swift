import Canvas

/// A part of a run's page.
enum RunPart: Hashable, Sendable {
    /// A turn's two halves, one of its answers by its place; what's being written, and what would be sent with it.
    case you(PartID), answer(PartID, Int), prompt, sent
    /// A file as it was read, and one of those that changed since an answer read it, by what the page calls it.
    case file(String), changed(String)
}

/// A pull's lines, to open a file's page at.
struct PullPlace: Hashable, Sendable { let pull: String }
