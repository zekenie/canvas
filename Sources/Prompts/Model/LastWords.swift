import Canvas
import Foundation

// What a page's pulls said, kept on the page itself where nothing else could say it again: written in the step that deletes a note it names,
// and on a copy, which may land in a file without the note. Each is by its pull and its note, so one note's words are never another's, and a
// step of undo takes it back with what made it.

/// What a page's pulls last said, where the board can't say it (`lastWords`).
public enum LastWordsProperty: ShapeProperty {
    public static let key: PropertyKey = "lastWords"
    public static var defaultValue: LastWords? { nil }
    /// The app's own record: no script lists, reads or writes it.
    public static var keywords: PropertyKeywords<LastWords> { PropertyKeywords().unlisted() }
}

public struct LastWords: SchemaDefined, Equatable {
    public static let properties = Properties<LastWords> { Property("pulls", \.pulls) }
    public var pulls: [LastPull]

    public init(pulls: [LastPull]) { self.pulls = pulls }
    public init() { self.init(pulls: []) }

    /// What a pull said, by its id; setting nil forgets it.
    public subscript(pull: String) -> LastPull? {
        get { pulls.first { $0.id == pull } }
        set {
            let at = pulls.firstIndex { $0.id == pull }
            switch (at, newValue) {
            case (let at?, let said?): pulls[at] = said
            case (let at?, nil): pulls.remove(at: at)
            case (nil, let said?): pulls.append(said)
            case (nil, nil): break
            }
        }
    }
}

/// What one pull said.
public struct LastPull: SchemaDefined, Equatable {
    public static let properties = Properties<LastPull> {
        Property("id", \.id).required()
        Property("note", \.note)
        Property("name", \.name)
        Property("words", \.words)
        Property("lines", \.lines)
        Property("deleted", \.deleted)
    }
    /// The pull's, as its marker says it.
    public var id: String
    /// The note or frame whose words these are; nil for a formula's.
    public var note: ShapeID?
    /// What it was last called.
    public var name: String
    /// The note's own words, its lines as they were, however the page showed them: a new note of them is made of these.
    public var words: String
    public var lines: [PulledLine]
    /// The note was deleted in the file this was written in; else it went with a copy to where it may never have been.
    public var deleted: Bool

    public init(id: String, note: ShapeID? = nil, name: String = "", words: String = "", lines: [PulledLine] = [], deleted: Bool = false) {
        self.id = id
        self.note = note
        self.name = name
        self.words = words
        self.lines = lines
        self.deleted = deleted
    }
    public init() { self.init(id: "") }
}

extension LastWords: ShapeNaming {}
extension LastPull: ShapeNaming {}

extension AnyShapeRecord {
    /// What a pull of this page last said, if it's kept of that note; of no note, a formula's.
    public func lastSaid(_ pull: String, of note: ShapeID?) -> LastPull? {
        self[LastWordsProperty.self]?[pull].flatMap { $0.note == note ? $0 : nil }
    }
}

extension ShapeRecord where Props == SkillFile {
    public func lastSaid(_ pull: String, of note: ShapeID?) -> LastPull? { AnyShapeRecord(self).lastSaid(pull, of: note) }
}

extension Transaction {
    /// Keeps what a page's pulls said on the page, on any board; a nil forgets one.
    mutating func keep(_ said: [String: LastPull?], on page: ShapeID) {
        update(inFile: page) { record in
            var words = record[LastWordsProperty.self] ?? LastWords()
            for (pull, one) in said.sorted(by: { $0.key < $1.key }) { words[pull] = one }
            record[LastWordsProperty.self] = words.pulls.isEmpty ? nil : words
        }
    }
}
