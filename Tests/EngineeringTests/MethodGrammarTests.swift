import Canvas
import Engineering
import Foundation
import TestKit

// The method grammar, pure: a class's method read from a line as people write one in Ruby, TypeScript, Python, Go, Kotlin and
// gRPC, its runs each where it is, printed back with no word lost; the name in a type's words; and the join by name.

/// What a line reads as, said short: name, arguments (nil: no brackets), what it gives back, unread words.
private func read(_ line: String) -> [String?] {
    guard let method = MethodGrammar.read(line) else { return [nil] }
    return [method.name, method.arguments.map { $0.map(MethodGrammar.print).joined(separator: "|") }, method.returns?.words, method.unread]
}

/// Lines as people write them.
@MainActor let methodLines = [
    "create", "create()", "create(order, amount)", "create(order, amount) → Refund", "create(dto: NewRefund): Promise<Refund>",
    "create!(order)", "valid?", "total=(value)", "[](key)", "self.find(id) → Order", ".find(id)", "#perform", "Refunds::Create.call(order)",
    "async run(id: string): Promise<Refund | null>", "get total(): Money", "total: Money", "def create(self, order: Order, *, amount: int = 0) -> Refund:",
    "def create(order:, amount: nil, **opts, &block)", "Create(ctx context.Context, req *Request) (*Refund, error)", "func (s *Service) Create(ctx, req)",
    "fun create(order: Order): Refund?", "func create(order: Order) async throws -> Refund", "public function create(Order $order): Refund",
    "Refund create(Order order, int amount) throws PaymentError", "rpc CreateRefund (NewRefund) returns (Refund);", "rpc Watch(Query) returns (stream Event) {}",
    "refund.created", "on(\"refund.created\", payload)", "@OnEvent('refund.created') handle(event: RefundCreated)", "find<T extends Entity>(id: ID, opts: Map<string, T>): T[]",
    "retry(on: [Timeout, Reset], times = 3)", "map(fn: (x) => y, xs: int[])", "compare(a <=> b)", "lt(a<b) → Bool", "before_action :authorize", "create order → Refund Request",
    "create(order, am", "create(order → Refund", "create(order) →", "create(order,)", "it's here (don't)", "→ Refund", "(order)", "create(order) {",
    "create(order, status = :pending)", "create(status: :pending, on = paid ? a : b)", "create(x: number = 3, cb: (a) => b)", "each(a == b: c)",
    "func (s *Service) Create(ctx context.Context, o Order) (*Refund, error)", "[HttpPost(\"{id}\")] public Refund Create(Order order)", "func (s *Service)",
    "@Post(':id')", "create(order) notify(user)",
    "list({ page, size }: Paging = {}) → Refund[]", "@Post(':id') @Roles('admin') create(@Body() dto: NewRefund)", "call(order) idempotent", "naïve(été) → 日本", "🙂(🙃: 🙂)",
]

@MainActor let methodGrammarTests = Suite("A class's method as a line", [
    test("its name is everything before the brackets, what it takes is split at their commas, and what it gives back follows → or a colon") {
        expectEqual(read("create"), ["create", nil, nil, ""])
        expectEqual(read("create()"), ["create", "", nil, ""])
        expectEqual(read("create(order, amount) → Refund"), ["create", "order|amount", "Refund", ""])
        expectEqual(read("create(order, amount) -> Refund"), ["create", "order|amount", "Refund", ""])
        expectEqual(read("create(dto: NewRefund): Promise<Refund>"), ["create", "dto: NewRefund", "Promise<Refund>", ""])
        expectEqual(read("async run(id: string)"), ["async run", "id: string", nil, ""])
        expectEqual(read("create order → Refund Request"), ["create order", nil, "Refund Request", ""])
        expectEqual(read(""), [nil])
        expectEqual(read("   "), [nil])
    },
    test("each language's own spelling is kept: Ruby's marks and keywords, generics, defaults, decorators, a gRPC service") {
        expectEqual(read("create!(order)"), ["create!", "order", nil, ""])
        expectEqual(read("valid?"), ["valid?", nil, nil, ""])
        expectEqual(read("Refunds::Create.call(order)"), ["Refunds::Create.call", "order", nil, ""])
        expectEqual(read("def create(order:, amount: nil, **opts, &block)"), ["def create", "order:|amount: nil|**opts|&block", nil, ""])
        expectEqual(read("find<T>(id: ID, opts: Map<string, T>): T[]"), ["find<T>", "id: ID|opts: Map<string, T>", "T[]", ""])
        expectEqual(read("retry(on: [Timeout, Reset], times = 3)"), ["retry", "on: [Timeout, Reset]|times = 3", nil, ""])
        expectEqual(read("on(\"a, b\", payload)"), ["on", "\"a, b\"|payload", nil, ""])
        // A bracket of something before the name is no method's: a decorator's, an attribute's, a Go method's receiver.
        expectEqual(read("@Post(':id') @Roles('admin') create(@Body() dto: NewRefund)"), ["@Post(':id') @Roles('admin') create", "@Body() dto: NewRefund", nil, ""])
        expectEqual(read("[HttpPost(\"{id}\")] public Refund Create(Order order)"), ["[HttpPost(\"{id}\")] public Refund Create", "Order order", nil, ""])
        expectEqual(read("func (s *Service) Create(ctx, o Order) (*Refund, error)"), ["func (s *Service) Create", "ctx|o Order", nil, "(*Refund, error)"])
        expectEqual(read("@Post(':id')"), ["@Post", "':id'", nil, ""], "with no other, its own")
        expectEqual(read("create(order) notify(user)"), ["create", "order", nil, "notify(user)"])
        // A colon after a default is the default's own.
        expectEqual(read("create(order, status = :pending)"), ["create", "order|status = :pending", nil, ""])
        expectEqual(read("create(status: :pending, on = paid ? a : b)"), ["create", "status: :pending|on = paid ? a : b", nil, ""])
        expectEqual(read("create(x: number = 3)"), ["create", "x: number = 3", nil, ""])
        expectEqual(read("rpc CreateRefund (NewRefund) returns (Refund);"), ["rpc CreateRefund", "NewRefund", "Refund", ""])
        expectEqual(read("rpc Watch(Query) returns (stream Event) {}"), ["rpc Watch", "Query", "stream Event", ""])
        expectEqual(read("refund.created"), ["refund.created", nil, nil, ""])
        expectEqual(read("before_action :authorize"), ["before_action :authorize", nil, nil, ""])
        expectEqual(read("total: Money"), ["total", nil, "Money", ""])
        expectEqual(read("lt(a<b) → Bool"), ["lt", "a<b", "Bool", ""], "a < that never closes is no bracket")
        expectEqual(read("map(fn: (x) => y, xs: int[])"), ["map", "fn: (x) => y|xs: int[]", nil, ""])
    },
    test("words between the brackets and the arrow stay where they were, and the punctuation a declaration ends with goes") {
        expectEqual(read("func create(order: Order) async throws -> Refund"), ["func create", "order: Order", "Refund", "async throws"])
        expectEqual(read("Refund create(Order order) throws PaymentError"), ["Refund create", "Order order", nil, "throws PaymentError"])
        expectEqual(read("create(order): Refund {"), ["create", "order", "Refund", ""])
        expectEqual(read("def create(self, order) -> Refund:"), ["def create", "self|order", "Refund", ""])
        expectEqual(read("create(order) {"), ["create", "order", nil, ""])
        expectEqual(read("create(order) →"), ["create", "order", nil, ""], "an arrow with nothing after it says nothing yet")
        expectEqual(read("create(order,)"), ["create", "order", nil, ""])
        expectEqual(read("create() → {}"), ["create", "", "{}", ""])
    },
    test("a bracket not closed yet runs to the arrow or the line's end, as it's typed") {
        expectEqual(read("create(order, am"), ["create", "order|am", nil, ""])
        expectEqual(read("create("), ["create", "", nil, ""])
        expectEqual(read("create(order → Ref"), ["create", "order", "Ref", ""])
        expectEqual(read("list(opts: Map<string, "), ["list", "opts: Map<string,", nil, ""])
    },
    test("each run is where it is in the line, in UTF-16, whatever its letters take") {
        let line = "🙂(é: Ünï, b) now → Refund"
        let words = MethodGrammar.scan(line).words
        expectEqual(words.map(\.role), [.name, .mark, .argument, .mark, .argumentType, .mark, .argument, .mark, .unread, .arrow, .returns])
        expectEqual(words.map(\.text), ["🙂", "(", "é", ":", "Ünï", ",", "b", ")", "now", "→", "Refund"])
        for word in words { expectEqual((line as NSString).substring(with: word.range), word.text) }
    },
    test("printing what was read reads back as the same method, over the corpus, and a method printed is a line that stays as it is") {
        for line in methodLines {
            let id = PartID()
            guard let method = MethodGrammar.read(line, id: id) else { expect(false, "\(line) says nothing"); continue }
            let printed = MethodGrammar.print(method)
            expectEqual(MethodGrammar.read(printed, id: id), method, "\(line) printed as \(printed)")
            expectEqual(MethodGrammar.read(printed, id: id).map(MethodGrammar.print), printed, line)
            expectEqual(MethodGrammar.normalized(method), method, line)
            // Every letter and digit of it is there, in order: only the marks it's written with may change.
            func letters(_ text: String) -> String { String(text.filter { $0.isLetter || $0.isNumber }) }
            let lost = line.contains(" returns ") ? letters(line).replacingOccurrences(of: "returns", with: "") : letters(line)
            expectEqual(letters(printed), lost, "\(line) printed as \(printed)")
        }
    },
    test("a method written by anything but a line is kept as its line reads it, its id, its summary and the types it names with it") {
        let type = ShapeID()
        let odd = ClassMethod(name: "create(order)", returns: TypeRef("Refund", shape: type), summary: "Gives money back")
        let kept = MethodGrammar.normalized(odd)
        expectEqual(kept, ClassMethod(id: odd.id, name: "create", arguments: [MethodArgument("order")], returns: TypeRef("Refund", shape: type), summary: "Gives money back"))
        let typed = ClassMethod(name: "create", arguments: [MethodArgument("dto", type: TypeRef("NewRefund", shape: type))])
        expectEqual(MethodGrammar.normalized(typed), typed)
        let bare = ClassMethod(name: "create", unread: "throws")
        expectEqual(MethodGrammar.print(MethodGrammar.normalized(bare)), "create() throws", "words nothing reads come after brackets, or they'd be its name")
    },
    test("the name in a type's words is what a note is called, whatever wraps it, and a rename is written where it was") {
        for (words, name) in [("Refund", "Refund"), ("Refund[]", "Refund"), ("[]Refund", "Refund"), ("[Refund]", "Refund"), ("Refund?", "Refund"), ("*Refund", "Refund"),
                              ("[]*Refund", "Refund"), ("Promise<Refund>", "Refund"), ("Promise<Refund[]>", "Refund"), ("Promise<Refund | null>", "Refund"),
                              ("Refund | undefined", "Refund"), ("List[Refund]", "Refund"), ("Optional[List[Refund]]", "Refund"), ("Refund Request[]", "Refund Request"),
                              ("Result [v2]", "Result [v2]"), ("Map<string, Refund>", "Map<string, Refund>"), ("Refund | Problem", "Refund | Problem"), ("(*Refund, error)", "(*Refund, error)"),
                              ("ActiveRecord::Relation", "ActiveRecord::Relation"), ("{}", "{}"), ("[]", "[]"), ("", "")] {
            expectEqual(TypeWords.name(of: words), name, words)
        }
        expectEqual(TypeWords.renaming("Promise<Refund[] | null>", to: "Repayment"), "Promise<Repayment[] | null>")
        expectEqual(TypeWords.renaming("Refund", to: "Refund Request"), "Refund Request")
        expectEqual(TypeWords.name(in: " Refund[] "), NSRange(location: 1, length: 6))
    },
    test("methods written onto a class join by name: one it has keeps its id and the types it names, a new one goes by its neighbors, one left out stays") {
        let type = ShapeID()
        let create = ClassMethod(name: "create", arguments: [MethodArgument("order")], returns: TypeRef("Refund", shape: type))
        let cancel = ClassMethod(name: "cancel"), list = ClassMethod(name: "list")
        let merged = MethodGrammar.merge(MethodGrammar.read(lines: "create(order) → Refund\nretry(refund)\nlist(order) → Refund[]"), onto: [create, cancel, list])
        expectEqual(merged.map(\.name), ["create", "retry", "cancel", "list"])
        expectEqual(merged[0], create, "its id and the type its words name are kept")
        expectEqual(merged[3].id, list.id)
        expectEqual(merged[3].returns?.words, "Refund[]")
        let before = MethodGrammar.merge(MethodGrammar.read(lines: "verify\ncancel"), onto: [create, cancel])
        expectEqual(before.map(\.name), ["create", "verify", "cancel"])
        let overloads = MethodGrammar.merge(MethodGrammar.read(lines: "find(id)\nfind(name)"), onto: [ClassMethod(name: "find"), ClassMethod(name: "find")])
        expectEqual(overloads.map(MethodGrammar.print), ["find(id)", "find(name)"])
        expectEqual(MethodGrammar.merge([], onto: [create]), [create])
        // One written by its id is that one, whatever name another was written by before it.
        let first = ClassMethod(name: "find"), second = ClassMethod(name: "find")
        let byID = MethodGrammar.merge([ClassMethod(name: "find", summary: "new"), ClassMethod(id: first.id, name: "find", summary: "by id")], onto: [first, second])
        expectEqual(byID.map(\.id), [first.id, second.id])
        expectEqual(byID.map(\.summary), ["by id", "new"])
    },
])
