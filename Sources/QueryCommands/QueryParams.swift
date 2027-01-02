import Automation
import Canvas
import CanvasRPC
import Foundation
import Queries
import QueryLanguage

/// What `canvas query` takes: a query, or a question for the app's model to write one for; how many
/// rows to list; and which of each row's attributes to show, if any.
struct QueryParams: SchemaDefined {
    static let properties = Properties<QueryParams>(title: "query") {
        Property("query", \.query).keywords(["x-stdin": true, "x-value-name": "query"])
            .description("What to find, in the query language (`\(RPC.commandName) query-guide`).")
        Property("ask", \.ask).maxLength(QueryParams.questionLength)
            .keywords(["x-stdin": true, "x-value-name": "question", "x-timeout": .number(QueryParams.askWait)])
            .description("A question in English instead: the app has a model write the query (with the key in Settings), runs it, and says what it wrote.")
        Property("keep", \.keep)
            .description("With --ask: a query to keep on the board (a reference's, what a place accepts), so it reads only the file, never what is selected or shown.")
        Property("limit", \.limit).minimum(1)
            .description("The most rows; count counts them all.")
        Property("count", \.count).description("Only how many match.")
        Property("brief", \.brief).description("Rows without their properties.")
        Property("fields", \.fields).keywords(["x-value-name": "attribute"])
            .description("Only these attributes in each row, whole. `computed` alone: each row's id, title and what formulas came to.")
        Property("by", \.by).keywords(["x-value-name": "attribute"])
            .description("Groups in place of rows: how many have each value of an attribute, or are of each kind, or inside each shape (`inside`). Again for groups within them.")
        Property("sum", \.sum).keywords(["x-value-name": "attribute"]).description("What an attribute adds up to, over all of them and in each group.")
        Property("avg", \.avg).keywords(["x-value-name": "attribute"]).description("The mean of an attribute.")
        Property("min", \.min).keywords(["x-value-name": "attribute"]).description("The least of an attribute: a number, or the earliest date.")
        Property("max", \.max).keywords(["x-value-name": "attribute"]).description("The most of an attribute: a number, or the latest date.")
    }

    /// The longest question `--ask` takes, in characters.
    static let questionLength = 2_000
    /// How long `canvas` waits for an `--ask`, in seconds: the command's own deadline
    /// (`AskStyle.deadline`), and time for the request's wait, the answer's JSON and the wire.
    static let askWait: Double = 60

    var query: String?
    var ask: String?
    var keep = false
    var limit = QueryBudget.rows
    var count = false
    var brief = false
    var fields: [String] = []
    var by: [String] = []
    var sum: [String] = []
    var avg: [String] = []
    var min: [String] = []
    var max: [String] = []

    /// How to put what matches together; nil for rows.
    var grouping: QueryGrouping? {
        let measures = [(QueryGrouping.Function.sum, sum), (.avg, avg), (.min, min), (.max, max)].flatMap { function, names in names.map { QueryGrouping.Measure(function, of: $0) } }
        return by.isEmpty && measures.isEmpty ? nil : QueryGrouping(by: by, measures)
    }

    /// What's asked: a query, or a question.
    enum Asked: Equatable {
        case query(String)
        case question(String)
    }

    /// The query or the question, exactly one of them given (and a question that isn't blank);
    /// refused as the params' fault otherwise, and for `--brief` with `--fields`.
    func asked() throws(AutomationError) -> Asked {
        let asked: Asked
        switch (query, ask.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }) {
        case (let text?, nil): asked = .query(text)
        case (nil, let question?) where !question.isEmpty: asked = .question(question)
        default: throw Self.invalid(#"Say what to find: a query, or --ask "…"."#)
        }
        if keep, case .query = asked {
            throw Self.invalid("--keep goes with --ask: it says what the query the app writes is for.", hint: "Leave it out: a query you write is checked where you keep it.")
        }
        if brief && !fields.isEmpty {
            throw Self.invalid("Give --brief or --fields, not both.", hint: "--brief leaves every attribute out; --fields lists only those it names.")
        }
        if grouping != nil, brief || !fields.isEmpty {
            throw Self.invalid("Groups list no rows, so there is nothing for \(brief ? "--brief" : "--fields") to say.",
                               hint: "Ask for a group's shapes with a query of their own: [status=done].")
        }
        return asked
    }

    /// Which attributes each row lists: none (`--brief`), those `--fields` names, whole, or all.
    func listing(in vocabulary: QueryVocabulary) -> QueryRequest.Properties {
        brief || memberOnly(in: vocabulary) != nil ? .none : fields.isEmpty ? .all : .only(fields)
    }

    /// The member of every row that says what formulas came to (`computed`, no attribute of a kind) when `--fields` asks for it alone:
    /// rows then say their id, title and that. Nil otherwise.
    func memberOnly(in vocabulary: QueryVocabulary) -> String? {
        vocabulary.shownMember.flatMap { fields == [$0] ? $0 : nil }
    }

    /// Refuses a field no kind of the vocabulary's has as an attribute (`unknown_attribute`), the
    /// params' fault, with the attribute like it: a shape of a kind without one lists none, but one no
    /// kind has is a mistake, which would list nothing anywhere. The member of rows that says what formulas came to is allowed.
    func checkFields(against vocabulary: QueryVocabulary) throws(AutomationError) {
        guard let unknown = fields.first(where: { !vocabulary.isAttribute($0) && $0 != vocabulary.shownMember }) else { return }
        throw AutomationError("No kind has an attribute \(unknown) for --fields to list.", reason: QueryError.Reason.unknownAttribute.rawValue,
                              hint: vocabulary.attribute(like: unknown).map { "Did you mean \($0)?" }
                                  ?? "`\(RPC.commandName) query-vocabulary` lists each kind's attributes.",
                              invalidParams: true)
    }

    private static func invalid(_ message: String, hint: String = "`\(RPC.commandName) help query` says what it takes.") -> AutomationError {
        AutomationError(message, reason: "invalid_params", hint: hint, invalidParams: true)
    }
}

/// What `canvas query-guide` takes: nothing.
struct GuideParams: SchemaDefined {
    static let properties = Properties<GuideParams>(title: "query-guide") {}
}

/// What `canvas query-guide` answers: how a query is written, as the model `--ask` asks is told.
struct GuideAnswer: Encodable, Sendable {
    let guide: String
}

/// What `canvas query-vocabulary` takes: nothing.
struct VocabularyParams: SchemaDefined {
    static let properties = Properties<VocabularyParams>(title: "query-vocabulary") {}
}
