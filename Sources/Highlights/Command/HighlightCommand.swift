import Automation
import Canvas
import CanvasRPC
import Draw
import Neighbors

/// What `canvas highlight` takes.
struct HighlightParams: SchemaDefined {
    static let properties = Properties<HighlightParams>(title: "highlight") {
        Property("what", \.what).keywords(["x-value-name": "what"])
            .description("""
                What to point out: a shape's title, or a row, words, an arrow or a path, as above. Give several to point them out together, or for \
                the pointer to go to in that order.
                """)
        Property("style", \.style).description("How it looks.")
        Property("say", \.say).keywords(["x-value-name": "words"])
            .description("""
                A few words to stand beside it, in any style: what it is, or why you are showing it. Of several they stand beside one, so say what \
                holds for all.
                """)
        Property("downstream", \.downstream).keywords(["x-value-name": "steps"])
            .description("Light what its arrows lead to as well, such as what it uses: this many steps along, or all.")
        Property("upstream", \.upstream).keywords(["x-value-name": "steps"])
            .description("Light what has arrows leading to it as well, such as what uses it: this many steps back, or all.")
        Property("off", \.off).description("Take down what is highlighted now.")
    }

    var what: [String] = []
    var style = HighlightStyle.usual
    var say: String?
    /// A count, or `all`.
    var downstream: String?
    var upstream: String?
    var off = false
}

@MainActor
enum HighlightCommand {
    static func register(into registrar: inout PluginRegistrar) {
        let canvas = RPC.commandName
        registrar.automationCommand(
            "highlight", "Point something out to the person for a moment: the view goes to it, and it is marked.",
            discussion: """
                Name what to point out by its title. "orders".total is a row, "Refund policy"."within 30 days" words as they read, \
                "orders" -> "customers" the arrow between two shapes, "Backend" > "API" a shape inside another, #<id> any shape. Quote the whole \
                in the shell. It may be on any board of the file: that board is shown, or of several the first one's.

                With --upstream or --downstream what the arrows lead to is lit with it, each way in its own color; the answer counts it and lists \
                the nearest. What is on another board has a label at the view's edge.

                It is for them to see: to find out where something is yourself, ask \(canvas) query, which leaves their view alone. It selects \
                nothing and changes nothing. It goes after a minute, or sooner with your next one, Escape, or their next click or edit; your own \
                edits leave it up. Run one after another, each is seen before the next takes over. Run it whenever you like: while they are \
                typing or dragging, the view stays where it is, and a label at its edge leads there.
                """,
            params: HighlightParams.self, positionals: ["what"],
            examples: [
                CommandExample(#"\#(canvas) highlight '"Refunds"."markPaid"' --say "Marks it paid, once Stripe says so""#,
                               "Answer a question with the one row that does it."),
                CommandExample("\(canvas) highlight orders customers", "Point out two shapes together."),
                CommandExample(#"\#(canvas) highlight '"orders" -> "customers"'"#, "Point out an arrow."),
                CommandExample("\(canvas) highlight payments --upstream all", "A table, and everything that leads to it."),
                CommandExample("\(canvas) highlight --off", "Take it down."),
            ]
        ) { (params: HighlightParams, context: AutomationContext) async throws(AutomationError) -> HighlightAnswer in
            try await run(params, in: context)
        }
    }

    static func run(_ params: HighlightParams, in context: AutomationContext) async throws(AutomationError) -> HighlightAnswer {
        let editor = try context.board()
        guard let highlights = editor.highlights else { throw AutomationError("nothing here highlights", reason: "unavailable") }
        let downstream = try steps(params.downstream, of: "downstream"), upstream = try steps(params.upstream, of: "upstream")
        if params.off {
            guard params.what.isEmpty, downstream == nil, upstream == nil else {
                throw AutomationError("--off takes down what is highlighted, and names nothing", reason: "invalid_params", invalidParams: true)
            }
            return await HighlightAnswer(highlights.dismiss(), nil, in: editor)
        }
        guard !params.what.isEmpty else {
            throw AutomationError("say what to highlight", reason: "invalid_params", hint: "a shape's title, or --off to take down what is highlighted",
                                  invalidParams: true)
        }
        let targets = try await HighlightNames(context).targets(params.what)
        let words = params.say.flatMap { $0.allSatisfy(\.isWhitespace) ? nil : $0 }
        // Asked before anything moves, so the view makes room for it.
        let reach = downstream == nil && upstream == nil ? nil : try await reach(of: targets, downstream, upstream, in: editor)
        let highlight = Highlight(targets, style: params.style, words: words, reach: reach)
        return await HighlightAnswer(highlight, highlights.show(highlight), in: editor)
    }

    /// How many steps are asked for: `Int.max` for all of them, nil where nothing is.
    private static func steps(_ written: String?, of way: String) throws(AutomationError) -> Int? {
        guard let written else { return nil }
        let said = written.filter { !$0.isWhitespace }.lowercased()
        if said == "all" { return .max }
        guard let steps = Int(said), steps > 0 else {
            throw AutomationError("--\(way) takes a number of steps, or all, not \(quoted(written))", reason: "invalid_params",
                                  hint: "--\(way) 1 lights what is next to it", invalidParams: true)
        }
        return steps
    }

    private static func reach(of targets: [HighlightTarget], _ downstream: Int?, _ upstream: Int?, in editor: CanvasEditor) async throws(AutomationError) -> ToldReach {
        // An arrow leads nowhere of itself: what it is between does.
        let subjects = targets.filter { editor.arrow($0.shape) == nil }.map(\.address)
        guard !subjects.isEmpty else {
            throw AutomationError("only shapes and their rows lead anywhere, not an arrow", reason: "invalid_params", hint: "name what is at the end of it",
                                  invalidParams: true)
        }
        guard let reach = try? await editor.reach?.reach(of: subjects, downstream: downstream, upstream: upstream) else {
            throw AutomationError("what it leads to can't be found here", reason: "unavailable", hint: "highlight it without --downstream and --upstream")
        }
        return reach
    }
}
