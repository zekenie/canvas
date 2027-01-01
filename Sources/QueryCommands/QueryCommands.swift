import Automation
import Canvas
import CanvasRPC
import LanguageModels
import Queries
import QueryLanguage
import QueryTranslation

// QueryCommands: the command line's side of queries. `canvas query` answers a query (the query
// language, Queries' engine) about the whole file of the board it names, or, with --ask, a question
// in English that the app's language model writes the query for (QueryTranslation's translator); `canvas
// query-vocabulary` says what this app's queries can name.
//
// A language on Automation (its commands), Queries (the engine), QueryTranslation (--ask) and the
// wire, since the answer is built as the wire's JSON, off the main actor (QueryOutput). It declares
// no point, and knows no shipped kind: --ask's system prompt is QueryTranslationPlugin's (a text file
// of the product's, whose examples name the shipped kinds), and its help writes <kind> and <title>.

extension PluginID {
    public static let queryCommands: PluginID = "query-commands"
}

/// `canvas query` and `canvas query-vocabulary`. Every plugin list with it needs `AutomationPlugin`,
/// and `QueriesPlugin` (without it both answer `no_queries`); `--ask` needs `QueryTranslationPlugin`
/// and `LanguageModelsPlugin` too (without them, `no_model`).
public struct QueryCommandsPlugin: ListedPlugin {
    public init() {}

    public var id: PluginID { .queryCommands }

    public func register(into registrar: inout PluginRegistrar) {
        let canvas = RPC.commandName
        registrar.automationCommand(
            "query", "Find the shapes of a file that a query matches, or that a question in English asks for.",
            discussion: """
                A query selects shapes as a CSS selector selects elements: by kind, by title in double quotes, by id \
                (#<id>), by attribute ([<attribute>=<value>]), by what's inside what and by what connects to what. It's \
                answered about every board of the file, and lists the shapes that match in file order (each with its \
                id, kind, title, board and attributes) and how many there are; or, with --by, how many there are of each \
                value of an attribute, and what --sum, --avg, --min and --max make of others. It changes nothing. With --ask, the app \
                has Claude write the query from a question (signed in to Claude in Settings), runs it, and says what it \
                wrote: check it there. `\(canvas) query-guide` is how a query is written, as the app tells Claude, and \
                `\(canvas) query-vocabulary` lists what this app's queries can name. Queries hold \
                characters shells mangle: pass them on standard input (`\(canvas) query - <<'EOF'`).
                """,
            params: QueryParams.self, positionals: ["query"],
            // No kind by name: this plugin knows none, and the kinds are whatever's installed.
            examples: [
                CommandExample("\(canvas) query '<kind>'", "Every shape of a kind, on every board."),
                CommandExample(#"\#(canvas) query '"<title>" *'"#, "Every shape inside the one titled so, at any depth."),
                CommandExample("\(canvas) query --count '<kind>:top-level'", "How many of a kind are on the top board."),
                CommandExample("\(canvas) query '<kind>' --by <attribute> --sum <attribute>", "How many there are of each value, and what another adds up to."),
                CommandExample("\(canvas) query - < query.txt", "Read the query from standard input."),
                CommandExample(#"\#(canvas) query --ask "which <kind>s mention <title>?""#, "Have Claude write the query, and run it."),
                CommandExample(#"\#(canvas) query --keep --ask "everyone who said yes""#, "The same, for a query to keep on the board: give a reference these words and the query."),
            ],
            runAsync: { (params: QueryParams, context: AutomationContext) async throws(AutomationError) -> JSON in
                try await query(params, in: context)
            })
        registrar.automationCommand(
            "query-guide", "Say how a query is written: what the app tells Claude when it writes one.",
            discussion: """
                For writing a query by hand, or mending one: `\(canvas) query --ask` has the app write it. The guide is what the \
                app sends Claude, so it names what is sent with it: <vocabulary> is `\(canvas) query-vocabulary`'s \
                vocabulary, <titles> is `\(canvas) query --brief --limit 200 '[title]'`, <board> is \
                `\(canvas) query --brief ':selected'`, and <fields> is `\(canvas) query --fields schema '[schema]'`.
                """,
            params: GuideParams.self,
            examples: [CommandExample("\(canvas) query-guide", "How a query is written.")],
            run: { (_: GuideParams, context: AutomationContext) throws(AutomationError) -> GuideAnswer in
                guard let translator = try context.board().queryTranslator else { throw AutomationError(QueryTranslationError.noModel) }
                return GuideAnswer(guide: translator.system)
            })
        registrar.automationCommand(
            "query-vocabulary", "List what this app's queries can name: kinds and their attributes, edge types and words.",
            discussion: """
                Each kind, with what the app calls it, whether its shapes have titles (named, derived from what they \
                hold, or none), whether shapes can be inside its shapes (holdsShapes) and whether by a board of their \
                own (holdsBoard), and each attribute a query can test with what it takes; the edge types, each under \
                the one it's a kind of; and the pseudo-classes, the language's own and those this app's plugins add. \
                vocabulary is all of it as the block `\(canvas) query --ask` sends Claude.
                """,
            scope: .app, params: VocabularyParams.self,
            examples: [CommandExample("\(canvas) query-vocabulary", "Everything a query can name in this app.")],
            run: { (_: VocabularyParams, context: AutomationContext) throws(AutomationError) -> VocabularyAnswer in
                guard context.registry.answersQueries else { throw .noQueries }
                return VocabularyAnswer(QueryVocabulary(registry: context.registry))
            })
    }
}

// MARK: query

/// Runs `canvas query`: the query given, or the one the model writes for the question asked, on the
/// file of the board the request names, its answer built as JSON off the main actor.
@MainActor
func query(_ params: QueryParams, in context: AutomationContext) async throws(AutomationError) -> JSON {
    let asked = try params.asked()
    let editor = try context.board()
    guard let queries = editor.queries else { throw .noQueries }
    try params.checkFields(against: queries.vocabulary)
    let member = params.memberOnly(in: queries.vocabulary)
    switch asked {
    case .query(let text):
        var result = try await answer(text, with: queries, params)
        laidOut(&result, in: editor)
        return await QueryOutput.json(consume result, countOnly: params.count, onlyMember: member)
    case .question(let question):
        guard let translator = editor.queryTranslator else { throw AutomationError(QueryTranslationError.noModel) }
        var outcome: AskOutcome
        do throws(QueryTranslationError) {
            outcome = try await translator.ask(question, about: params.keep ? .stored() : .person, limit: params.limit, countOnly: params.count, properties: params.listing(in: queries.vocabulary),
                                                   grouping: params.grouping)
        } catch {
            throw AutomationError(error)
        }
        laidOut(&outcome.result, in: editor)
        return await QueryOutput.json(consume outcome, countOnly: params.count, onlyMember: member)
    }
}

/// Each row's `at` as the frame its shape is laid out in, as a draw's and an apply's rows say it, read on the main actor once the
/// engine has answered: the engine reads the file off it and says the stored box, which a kind laid out at another size than it
/// stores (a note with rows, a relationship type's pill about the middle of its box) is not drawn in. A row whose shape the file
/// no longer has keeps the box the engine read.
@MainActor
private func laidOut(_ result: inout QueryResult, in editor: CanvasEditor) {
    let registry = editor.registry
    for index in result.rows.indices where result.rows[index].at != nil && registry.isLaidOutBox(result.rows[index].kind) {
        if let frame = editor.frame(inFile: result.rows[index].id) { result.rows[index].at = frame }
    }
}

/// A query's answer, or why it can't be answered, said where in the query that is.
@MainActor
private func answer(_ text: String, with queries: QueryState, _ params: QueryParams) async throws(AutomationError) -> QueryResult {
    do throws(QueryError) {
        // Answers still arriving settle first (a stand-in's edges; the verdicts a word like :warned reads, for a query that
        // holds one): once they have come, or `settleWait` has passed.
        return try await queries.run(QueryRequest(text, limit: params.limit, countOnly: params.count, properties: params.listing(in: queries.vocabulary), grouping: params.grouping,
                                                  settle: QueryBudget.settleWait, deadline: QueryBudget.commandDeadline))
    } catch {
        throw AutomationError(error, in: text)
    }
}


extension AutomationError {
    /// A question's refusal as the command line reports it: the model's failures with a hint to save
    /// a key or try again, an unusable answer with where in the query it went wrong, and every other
    /// in its own reason and message.
    init(_ error: QueryTranslationError) {
        let yourself = "`\(RPC.commandName) query-guide`"
        switch error {
        case .noQueries:
            self.init(error.message, reason: error.reason)
        case .noModel:
            self.init(error.message, reason: error.reason,
                      hint: "Write the query yourself: \(yourself) is how.")
        case .model(let failure, _):
            if failure == .notSignedIn || failure == .unauthorized {
                self.init(error.message, reason: error.reason,
                          hint: "Sign in to Claude in Infinite Canvas › Settings… (⌘,), or write the query yourself: \(yourself).")
            } else {
                self.init(error.message, reason: error.reason,
                          hint: failure.isTransient ? "Try again in a moment, or write the query yourself." : "Write the query yourself.",
                          details: ["transient": .bool(failure.isTransient)])
            }
        case .declined, .cancelled:
            self.init(error.message, reason: error.reason)
        case .unanswerable:
            self.init(error.message, reason: error.reason,
                      hint: "Queries find shapes by what they are, what's inside what and what connects to what; not where they are or how they look. A sum or an average of an attribute over what a query finds is its `--sum` or `--avg`, in groups with `--by`; any number worked out for each shape is `canvas calculate '<query>' '<formula>'` (the canvas skill's reference/formulas.md).")
        case .unusable(_, let query, let refusal):
            let place = refusal.flatMap { $0.located(in: query, quoting: QueryOutput.quoted) }
            self.init(error.message, reason: error.reason, hint: "Ask more specifically, or write the query yourself.",
                      line: place?.line, column: place?.column, length: place?.length, statement: place?.statement,
                      details: ["query": .string(query)])
        case .tooSlow:
            self.init(error.message, reason: error.reason, hint: "Ask again, or write the query yourself.")
        case .refused(let refusal):
            self.init(refusal, in: nil)
        }
    }
}
