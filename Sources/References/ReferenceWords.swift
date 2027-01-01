import Canvas
import CanvasRPC
import Draw
import Queries

// A reference's words and its query in `canvas draw`. The words are what the pill says and the query is what it stands for, so a
// script gives both: `canvas query --ask` is where words become a query, and nothing here asks a model. What's kept is that the two
// never disagree unseen: words need a query to say, and a query given alone takes off words that were for another one.

extension PluginID {
    public static let referenceWords: PluginID = "reference-words"
}

/// `words:` and `query:` of a reference in `canvas draw`. After the draw engine, whose point it fills.
public struct ReferenceWordsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .referenceWords }

    public func register(into registrar: inout PluginRegistrar) {
        let key = PropertyKey.init(rawValue:)
        registrar.drawAttribute(ReferenceWords.words, writing: key(ReferenceWords.words), key(ReferenceWords.query), of: Reference.kind,
                                schema: ["type": "string", "maxLength": .number(Double(Reference.wordsLength)), "description": "What the pill says, for what its query finds."],
                                describes: "what the pill says, with a query:") { value, context throws(DrawError) in
            try ReferenceWords.writing(words: value, context)
        }
        registrar.drawAttribute(ReferenceWords.query, writing: key(ReferenceWords.query), key(ReferenceWords.words), of: Reference.kind,
                                schema: ["type": "string", "maxLength": .number(Double(Reference.queryLength)), "format": "x-canvas-query",
                                         "description": "Finds what it stands for, in the query language."],
                                describes: "a query; given alone, it takes off the words") { value, context in
            ReferenceWords.writing(query: value, context)
        }
    }
}

@MainActor
enum ReferenceWords {
    /// The two properties, the kind's own, by name.
    static let words = "words"
    static let query = "query"
    private static func key(_ name: String) -> PropertyKey { PropertyKey(rawValue: name) }

    /// The words as a pill says them, on one line.
    static func folded(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    /// The words written, over the query the statement gives or the pill has. None (`""`, `null`) leaves the pill to say its query.
    static func writing(words value: JSONValue, _ context: DrawAttributeContext) throws(DrawError) -> DrawAttributeWritten {
        let said = folded(value.stringValue ?? "")
        // A query the statement writes, `null` for none, is the one it will have, whichever is written first.
        let given = context.written(key(query)) ?? context.held(key(query))
        guard said.isEmpty || given?.stringValue.map({ !ReferenceEdits.isBlank($0) }) == true else {
            throw DrawError("\(words): needs a \(query): beside it, which finds what the words mean", reason: "invalid_value",
                            hint: "`\(RPC.commandName) query --keep --ask \"…\"` writes one from words: check what it found, and give it here as \(query):")
        }
        // The same words, spaced as a person typed them, are no change.
        if let held = context.before(key(words))?.stringValue, folded(held) == said { return DrawAttributeWritten([key(words): .string(held)]) }
        return DrawAttributeWritten([key(words): .string(said)])
    }

    /// The query written. Alone and in place of another (`null`, none at all, too), the pill's words go, which were for the old one, and the
    /// run says so. The one it has, only spaced another way, is no change.
    static func writing(query value: JSONValue, _ context: DrawAttributeContext) -> DrawAttributeWritten {
        guard let was = context.before(key(query))?.stringValue else { return DrawAttributeWritten([key(query): value]) }
        if let now = value.stringValue, meaning(now, context) == meaning(was, context) { return DrawAttributeWritten([key(query): .string(was)]) }
        guard context.written(key(words)) == nil, let old = context.before(key(words))?.stringValue, !ReferenceEdits.isBlank(old) else {
            return DrawAttributeWritten([key(query): value])
        }
        return DrawAttributeWritten([key(query): value, key(words): .string("")], warnings: [
            DrawIssue("it said “\(old)”, words for the query it had, so they came off", field: query, hint: "say what it finds now with \(words):"),
        ])
    }

    /// The query as the engine writes it, so one only spaced another way is the same; as written where it can't be read.
    private static func meaning(_ text: String, _ context: DrawAttributeContext) -> String {
        (try? context.editor.queries?.checkStored(text).canonical) ?? text
    }
}
