import Canvas
import Connections
import CoreGraphics
import Foundation
import LineRows
import Selection
import Titles
import Types

// What ⌘L's list offers to make from one of the kit's shapes or a row of one (`ConnectMakings`), and a drag from one let go on empty
// board: the next thing along a request, named before it's there. `RefundsService.create` is a class with that method, or that method
// of the class called so; `Stripe API.POST /v1/refunds` an API with that endpoint, or that endpoint of it; a name alone a table, a class,
// an API or a database, the likeliest first. That is a guess by the look of an English name: a class for a word with a capital, a table
// for a small one a table is called (plural, or with an underscore), an API for one that ends so, a database for one that says it is one
// (`orders db`, `Postgres`) and else last. What's there that a call or a name alone calls is said to the list (`ConnectCalled`), which
// puts it first, and which makings are the whole of what's typed (`ConnectMaking.isWhole`), which come next. Never what is there already
// by that name: the list has it, however a person's language says the call (`RefundsService::create()`, `self.create`). A class made is
// gone on in, at its method; a table gives the keyboard back, so the next thing a method does is typed from the method. From a state a
// name alone is the next state, whatever it looks like, and what's made is selected, so ⌘L names the one after it; one called so
// elsewhere is another machine's (`failed` of an order and of a refund), so only one beside it is what's there.

@MainActor
enum KitMakings {
    static func makings(_ typed: String, from source: ConnectEnd, in editor: CanvasEditor) -> [ConnectMaking] {
        guard let names = editor.service(KitNames.self) else { return [] }
        let from = editor.document[source.shape]?.kind
        guard let call = read(typed, from: from) else {
            // Nothing typed yet: one of each, named as it's put down.
            return Thing.shapes(from: from).sorted { rank($0, "", from: from) < rank($1, "", from: from) }.compactMap { shape($0, named: "", with: nil, in: editor) }
        }
        // Whose it is: the one called so, or, for a call with no name before it, the shape it's made from.
        func holder(_ kind: ShapeKind) -> ShapeID? {
            call.owner.isEmpty ? (from == kind ? source.shape : nil) : names.owner(called: call.owner, kind, near: source.shape)
        }
        // Its own rows are a row's to go on to: a shape as a whole isn't joined to one of them.
        func isItself(_ holder: ShapeID) -> Bool { holder == source.shape && source.part == nil }
        switch call.member {
        case .method(let method)?:
            if let holder = holder(CodeClass.kind) { return isItself(holder) ? [] : [row(method, of: holder, in: editor)].compactMap { $0 } }
            // `orders.total` of a table is a column, never a class's.
            guard !call.isOwn, call.owner.isEmpty || names.owner(called: call.owner, DatabaseTable.kind, near: source.shape) == nil else { return [] }
            return [shape(.code, named: call.owner, with: .method(method), from: from, in: editor)].compactMap { $0 }
        case .endpoint(let endpoint)?:
            if let holder = holder(API.kind), !isItself(holder) || !call.owner.isEmpty { return isItself(holder) ? [] : [row(endpoint, of: holder, in: editor)].compactMap { $0 } }
            return [shape(.api, named: call.owner, with: .endpoint(endpoint), from: from, in: editor)].compactMap { $0 }
        case nil:
            // A state's own name is the state itself, which the list has.
            if from == MachineState.kind, names.owner(called: call.owner, MachineState.kind, near: source.shape) == source.shape { return [] }
            // A database is offered for a name alone, never for nothing typed.
            return (Thing.shapes(from: from) + (call.owner.isEmpty ? [] : [.database]))
                .filter { names.owner(called: call.owner, $0.kind, near: source.shape) == nil }
                .sorted { rank($0, call.owner, from: from) < rank($1, call.owner, from: from) }.compactMap { shape($0, named: call.owner, with: nil, from: from, in: editor) }
        }
    }

    /// What `typed` says, from a shape of a kind. From a state, words are its next one's name, not a method's, where they have a space
    /// before what a method would take or give back (`shipped (partial)`, `on hold.`): no language's call does.
    private static func read(_ typed: String, from kind: ShapeKind?) -> CallWords? {
        guard let call = CallGrammar.read(typed), kind == MachineState.kind, case .method? = call.member else { return CallGrammar.read(typed) }
        let line = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var name = line[..<(line.firstIndex(of: "(") ?? line.endIndex)]
        if let gives = ["->", MethodGrammar.arrow].compactMap({ name.range(of: $0)?.lowerBound }).min() {
            name = name[..<gives]
            while name.last == " " { name.removeLast() }
        }
        return name.contains(" ") ? CallWords(owner: line) : call
    }

    /// What `typed` calls that's there: the shapes a name alone is (`Stripe` of `Stripe API`, `orders`); for a method or an endpoint, the
    /// class or API it's of (the called one, or for `self.create(order)` the one it's typed in) and the row's name, whole once the call
    /// goes on past it, and the words the row is looked for by as the list says one that's there: `RefundsService.create` for
    /// `RefundsService::create(order)`. Nil for words that call nothing.
    static func called(_ typed: String, from source: ConnectEnd, in editor: CanvasEditor) -> ConnectCalled? {
        let from = editor.document[source.shape]
        guard let call = read(typed, from: from?.kind), let names = editor.service(KitNames.self) else { return nil }
        func owned(_ kind: ShapeKind) -> String? { call.owner.isEmpty ? from?.kind == kind ? from.flatMap(editor.registry.title(of:)) : nil : call.owner }
        func holders(_ kind: ShapeKind) -> [ShapeID] {
            (call.owner.isEmpty ? (from?.kind == kind ? source.shape : nil) : names.owner(called: call.owner, kind, near: source.shape)).map { [$0] } ?? []
        }
        guard let member = call.member else {
            guard !call.owner.isEmpty else { return nil }
            return ConnectCalled(shapes: names.owners(called: call.owner, near: source.shape))
        }
        switch member {
        case .method(let method):
            return ConnectCalled(words: [owned(CodeClass.kind), method.name].compactMap { $0 }.joined(separator: "."), owner: call.owner, shapes: holders(CodeClass.kind),
                                 row: method.name, isFinished: method.arguments != nil || method.returns != nil || !method.unread.isEmpty)
        case .endpoint(let endpoint):
            let name = APIGroups.fullName(method: endpoint.method, path: endpoint.path)
            return ConnectCalled(words: [owned(API.kind), name].compactMap { $0 }.joined(separator: " "), owner: call.owner, shapes: holders(API.kind), row: name)
        }
    }

    /// What a shape made may be.
    private enum Thing {
        case code, table, api, database, state

        /// What may be next whatever is typed: another state from a state alone.
        static func shapes(from kind: ShapeKind?) -> [Thing] { (kind == MachineState.kind ? [.state] : []) + [.code, .table, .api] }

        var kind: ShapeKind {
            switch self {
            case .code: CodeClass.kind
            case .table: DatabaseTable.kind
            case .api: API.kind
            case .database: Database.kind
            case .state: MachineState.kind
            }
        }
    }

    /// Whether a name is a table's: plural (an s that isn't ss, us or is), or with an underscore, or one of the plurals that aren't.
    private static func isTableName(_ name: String) -> Bool {
        let small = name.lowercased()
        return small.contains("_") || ["people", "children", "data", "media"].contains(small)
            || small.hasSuffix("s") && !["ss", "us", "is"].contains { small.hasSuffix($0) }
    }

    /// Whether a name says it's a database: one ("orders db", "Orders Database", "OrdersDB") or a well-known one ("Postgres").
    private static func isDatabaseName(_ name: String) -> Bool {
        let small = name.lowercased(), last = small.split { !$0.isLetter && !$0.isNumber }.last.map(String.init) ?? ""
        return ["db", "database"].contains(last) || name.hasSuffix("DB") || name.hasSuffix("Database") || name.hasSuffix("Db") && name.count > 2
            || ["postgres", "postgresql", "mysql", "mariadb", "sqlite", "mongo", "mongodb", "redis", "dynamodb", "cassandra"].contains(small)
    }

    /// Whether a kind is data's: a table or a database.
    private static func isData(_ kind: ShapeKind?) -> Bool { [DatabaseTable.kind, Database.kind].contains(kind) }

    /// What is likeliest for a name: from a state another, whatever it's called; an API for one that says so (`Stripe API`), a table from
    /// a table or a database, and else by the name's look: a class for a capital, a table for a small letter where it's a table's, a class for the rest.
    private static func likeliest(_ name: String, from: ShapeKind?) -> Thing {
        if from == MachineState.kind { return .state }
        if name.lowercased().hasSuffix("api") { return .api }
        if isData(from) { return .table }
        return name.first.map(\.isLowercase) == true && isTableName(name) ? .table : .code
    }

    /// Whether a name alone is the whole of what the likeliest kind is called: a class's for a capital, a table's for a table's word in
    /// small letters, an API's for one ending so, a database's for one that says it is.
    private static func isWhole(_ thing: Thing, _ name: String, from: ShapeKind?) -> Bool {
        if thing == .database { return isDatabaseName(name) }
        guard !name.isEmpty, thing == likeliest(name, from: from) else { return false }
        return switch thing {
        case .api, .state: true
        case .table: name.first?.isLowercase == true && isTableName(name)
        case .code: name.first?.isUppercase == true
        case .database: false
        }
    }

    /// Where a kind of thing comes among the others for a name: the likeliest first (`likeliest`), a database first where the name says
    /// it is one and else last, the rest class, table, API.
    private static func rank(_ thing: Thing, _ name: String, from: ShapeKind?) -> Int {
        if thing == .database { return isDatabaseName(name) ? -1 : 4 }
        if thing == likeliest(name, from: from) { return 0 }
        return switch thing {
        case .code: 1
        case .table: 2
        case .api, .database, .state: 3
        }
    }

    /// A shape put down named `name`, with what the words say of it; nil for a name no title can be.
    private static func shape(_ thing: Thing, named name: String, with member: CallWords.Member?, from: ShapeKind? = nil, in editor: CanvasEditor) -> ConnectMaking? {
        let title = TitleProperty.folded(name)
        guard name.isEmpty || title != nil, var placement = editor.registry.placement(for: thing.kind) else { return nil }
        if let title { placement = placement.setting(TitleProperty.self, to: title) }
        // Edited on where there's more to say: at its name where it has none, else at the row the words gave, or its first.
        let goesOn: @MainActor (ConnectEnd, CanvasEditor) -> Void = { end, editor in
            if title != nil, let part = end.part, editor.service(LineRowsService.self)?.edit(part, of: end.shape, at: nil) == true { return }
            editor.selectedShapeIDs = [end.shape]
            editor.beginEditing(end.shape)
        }
        // A call on something named is the whole of what it makes, but not from a table's column, where `customers.email` is more likely a
        // column of a table than a method of a class; a name alone, where it's what such a thing is called.
        let whole = member != nil ? !name.isEmpty && !isData(from) : isWhole(thing, name, from: from)
        func making(_ words: String, _ detail: String?, _ symbol: String, _ step: String, at row: PartID?, goingOn: Bool = true) -> ConnectMaking {
            ConnectMaking(title: title.map { "\(words) \($0)" } ?? words, detail: detail.map { "with \($0)" }, symbol: symbol, step: step,
                          made: .shape(placement, at: row), isWhole: whole, goesOn: goingOn ? goesOn : nil)
        }
        switch thing {
        case .code:
            var methods: [ClassMethod] = []
            if case .method(let method)? = member { methods = [method] }
            let width = max(ClassStyle.width, min(MethodRow.wholeWidth(of: methods, types: editor.types), ClassStyle.mostWholeWidth))
            placement = placement.sized(CGSize(width: width, height: ClassRows.height(lines: methods.count))).holding(CodeClass.self) { $0.methods = methods }
            return making(KitStyle.newClass, methods.first?.name, ClassStyle.symbol, KitStyle.newClassStep, at: methods.first?.id)
        case .table:
            return making(KitStyle.newTable, nil, TableStyle.symbol, KitStyle.newTableStep, at: nil, goingOn: title == nil)
        case .state:
            placement = placement.sized(StateWords.cardSize(named: title))
            var next = making(KitStyle.newState, nil, StateStyle.symbol, KitStyle.newStateStep, at: nil, goingOn: title == nil)
            if title != nil { next.goesOn = { end, editor in editor.selectedShapeIDs = [end.shape] } }
            next.reach = StateStyle.besideGap
            next.staysWithSource = true
            return next
        case .database:
            return making(KitStyle.newDatabase, nil, DatabaseStyle.symbol, KitStyle.newDatabaseStep, at: nil, goingOn: title == nil)
        case .api:
            var rows: [APIRow] = []
            if case .endpoint(let endpoint)? = member { rows = [.endpoint(endpoint)] }
            let width = max(APIStyle.width, min(APIDrawing.wholeWidth(of: rows), APIStyle.mostWholeWidth))
            placement = placement.sized(CGSize(width: width, height: APIRows.height(lines: max(1, rows.count)))).holding(API.self) { $0.endpoints = rows }
            return making(KitStyle.newAPI, rows.first?.endpoint.map { APIGroups.fullName(method: $0.method, path: $0.path) }, APIStyle.symbol, KitStyle.newAPIStep, at: rows.first?.id)
        }
    }

    /// A method put last in a class that's there; nil where it has one called so (another that takes something else is written in the
    /// class), or takes none.
    private static func row(_ method: ClassMethod, of id: ShapeID, in editor: CanvasEditor) -> ConnectMaking? {
        guard let code = editor.shape(inFile: id)?.typed(as: CodeClass.self), !editor.isReadOnly(inFile: id), !method.name.isEmpty,
              !code.props.methods.contains(where: { $0.name == method.name }) else { return nil }
        return ConnectMaking(title: "\(KitStyle.newMethod) \(method.name)", detail: "in \(editor.registry.title(of: AnyShapeRecord(code)) ?? ClassStyle.placeholder)",
                             symbol: ClassStyle.symbol, step: KitStyle.newMethodStep, made: .row(method.id, of: id) { [weak editor] record in
            record.modify(as: CodeClass.self) { $0.props.methods.append(method) }
            record.widenToReadWhole(editor)
        }, isWhole: true, goesOn: goesOnHere)
    }

    /// An endpoint put in an API that's there, under the header its path goes under; nil where it has one, or takes none.
    private static func row(_ endpoint: Endpoint, of id: ShapeID, in editor: CanvasEditor) -> ConnectMaking? {
        guard let api = editor.shape(inFile: id)?.typed(as: API.self), !editor.isReadOnly(inFile: id),
              APIGroups.index(of: endpoint.method, endpoint.path, in: api.props.endpoints) == nil else { return nil }
        return ConnectMaking(title: "\(KitStyle.newEndpoint) \(APIGroups.fullName(method: endpoint.method, path: endpoint.path))",
                             detail: "in \(editor.registry.title(of: AnyShapeRecord(api)) ?? APIStyle.placeholder)",
                             symbol: APIStyle.symbol, step: KitStyle.newEndpointStep, made: .row(endpoint.id, of: id) { [weak editor] record in
            record.modify(as: API.self) { shape in
                let (at, path) = APIGroups.place(endpoint.path, in: shape.props.endpoints)
                var placed = endpoint
                placed.path = path
                shape.props.endpoints.insert(.endpoint(placed), at: at)
            }
            record.widenToReadWhole(editor)
        }, isWhole: true, goesOn: goesOnHere)
    }

    /// Edited on at the row, where its shape is on the board shown; the person stays where they are for one on another board.
    private static let goesOnHere: @MainActor (ConnectEnd, CanvasEditor) -> Void = { end, editor in
        guard let part = end.part, editor.document[end.shape] != nil else { return }
        editor.service(LineRowsService.self)?.edit(part, of: end.shape, at: nil)
    }
}

extension AnyShapeRecord {
    /// This record as wide as what it holds reads whole (`ReadsWhole`), where it's narrower: a row put in by a pick, on the board it's on.
    @MainActor
    fileprivate mutating func widenToReadWhole(_ editor: CanvasEditor?) {
        if let editor, let wider = editor.registry.widened(toReadWhole: self, in: editor.shapeContext) { self = wider }
    }
}

extension Placement {
    /// The same placement, with each shape's props changed by `change` as it's made.
    @MainActor
    fileprivate func holding<P: ShapeProps>(_: P.Type, _ change: @escaping @MainActor (inout P) -> Void) -> Placement {
        mapping { record in
            var made = record
            made.modify(as: P.self) { change(&$0.props) }
            return made
        }
    }
}

extension KitStyle {
    /// What ⌘L's list calls what it offers to make, and the steps that make them.
    nonisolated static let newClass = "New class"
    nonisolated static let newTable = "New table"
    nonisolated static let newAPI = "New API"
    nonisolated static let newDatabase = "New database"
    nonisolated static let newState = "New state"
    nonisolated static let newMethod = "New method"
    nonisolated static let newEndpoint = "New endpoint"
    nonisolated static let newClassStep = "New Class"
    nonisolated static let newTableStep = "New Table"
    nonisolated static let newAPIStep = "New API"
    nonisolated static let newDatabaseStep = "New Database"
    nonisolated static let newStateStep = "New State"
    nonisolated static let newMethodStep = "New Method"
    nonisolated static let newEndpointStep = "New Endpoint"
}
