import Canvas
import Connections
import CoreGraphics
import LineRows
import Selection
import Titles
import Types

// What ⌘L's list offers to make from one of the kit's shapes or a row of one (`ConnectMakings`), and a drag from one let go on empty
// board: the next thing along a request, named before it's there. `RefundsService.create` is a class with that method, or that method
// of the class called so; `Stripe API.POST /v1/refunds` an API with that endpoint, or that endpoint of it; a name alone a table, a class
// or an API, the likeliest first. Never what is there already by that name: the list has it, however a person's language says the call
// (`RefundsService::create()`, `self.create`). A class made is gone on in, at its method; a table gives the keyboard back, so the next
// thing a method does is typed from the method.

@MainActor
enum KitMakings {
    static func makings(_ typed: String, from source: ConnectEnd, in editor: CanvasEditor) -> [ConnectMaking] {
        guard let names = editor.service(KitNames.self) else { return [] }
        let from = editor.document[source.shape]?.kind
        guard let call = CallGrammar.read(typed) else {
            // Nothing typed yet: one of each, named as it's put down.
            return [.code, .table, .api].sorted { rank($0, "", from: from) < rank($1, "", from: from) }.compactMap { shape($0, named: "", with: nil, in: editor) }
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
            return [shape(.code, named: call.owner, with: .method(method), in: editor)].compactMap { $0 }
        case .endpoint(let endpoint)?:
            if let holder = holder(API.kind), !isItself(holder) || !call.owner.isEmpty { return isItself(holder) ? [] : [row(endpoint, of: holder, in: editor)].compactMap { $0 } }
            return [shape(.api, named: call.owner, with: .endpoint(endpoint), in: editor)].compactMap { $0 }
        case nil:
            return [.code, .table, .api].filter { names.owner(called: call.owner, $0.kind, near: source.shape) == nil }
                .sorted { rank($0, call.owner, from: from) < rank($1, call.owner, from: from) }.compactMap { shape($0, named: call.owner, with: nil, in: editor) }
        }
    }

    /// What `typed` calls a method or an endpoint, as the list says one that's there: `RefundsService.create` for
    /// `RefundsService::create(order)`, and for `self.create(order)` typed in RefundsService. Nil for words that call none.
    static func called(_ typed: String, from source: ConnectEnd, in editor: CanvasEditor) -> String? {
        guard let call = CallGrammar.read(typed), let member = call.member else { return nil }
        let from = editor.document[source.shape]
        func owned(_ kind: ShapeKind) -> String? { call.owner.isEmpty ? from?.kind == kind ? from.flatMap(editor.registry.title(of:)) : nil : call.owner }
        return switch member {
        case .method(let method): [owned(CodeClass.kind), method.name].compactMap { $0 }.joined(separator: ".")
        case .endpoint(let endpoint): [owned(API.kind), APIGroups.fullName(method: endpoint.method, path: endpoint.path)].compactMap { $0 }.joined(separator: " ")
        }
    }

    /// What a shape made may be.
    private enum Thing {
        case code, table, api
        var kind: ShapeKind {
            switch self {
            case .code: CodeClass.kind
            case .table: DatabaseTable.kind
            case .api: API.kind
            }
        }
    }

    /// Where a kind of thing comes among the others for a name: an API for one that says so (`Stripe API`), a class for one with a
    /// capital, as a class is called, a table for any other, as a table is; and a table first from a table. With no name, from
    /// anything else, a class.
    private static func rank(_ thing: Thing, _ name: String, from: ShapeKind?) -> Int {
        let fromData = [DatabaseTable.kind, DatabaseEnum.kind, Database.kind].contains(from)
        let likeliest: Thing = name.lowercased().hasSuffix("api") ? .api : fromData ? .table : name.first.map(\.isLowercase) == true ? .table : .code
        if thing == likeliest { return 0 }
        return switch thing {
        case .code: 1
        case .table: 2
        case .api: 3
        }
    }

    /// A shape put down named `name`, with what the words say of it; nil for a name no title can be.
    private static func shape(_ thing: Thing, named name: String, with member: CallWords.Member?, in editor: CanvasEditor) -> ConnectMaking? {
        let title = TitleProperty.folded(name)
        guard name.isEmpty || title != nil, var placement = editor.registry.placement(for: thing.kind) else { return nil }
        if let title { placement = placement.setting(TitleProperty.self, to: title) }
        // Edited on where there's more to say: at its name where it has none, else at the row the words gave, or its first.
        let goesOn: @MainActor (ConnectEnd, CanvasEditor) -> Void = { end, editor in
            if title != nil, let part = end.part, editor.service(LineRowsService.self)?.edit(part, of: end.shape, at: nil) == true { return }
            editor.selectedShapeIDs = [end.shape]
            editor.beginEditing(end.shape)
        }
        func making(_ words: String, _ detail: String?, _ symbol: String, _ step: String, at row: PartID?, goingOn: Bool = true) -> ConnectMaking {
            ConnectMaking(title: title.map { "\(words) \($0)" } ?? words, detail: detail.map { "with \($0)" }, symbol: symbol, step: step,
                          made: .shape(placement, at: row), goesOn: goingOn ? goesOn : nil)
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
        let types = editor.types
        return ConnectMaking(title: "\(KitStyle.newMethod) \(method.name)", detail: "in \(editor.registry.title(of: AnyShapeRecord(code)) ?? ClassStyle.placeholder)",
                             symbol: ClassStyle.symbol, step: KitStyle.newMethodStep, made: .row(method.id, of: id) { record in
            record.modify(as: CodeClass.self) { shape in
                shape.props.methods.append(method)
                shape.props.frame.size.width = max(shape.props.frame.width, min(MethodRow.wholeWidth(of: shape.props.methods, types: types), ClassStyle.mostWholeWidth))
            }
        }, goesOn: goesOnHere)
    }

    /// An endpoint put in an API that's there, under the header its path goes under; nil where it has one, or takes none.
    private static func row(_ endpoint: Endpoint, of id: ShapeID, in editor: CanvasEditor) -> ConnectMaking? {
        guard let api = editor.shape(inFile: id)?.typed(as: API.self), !editor.isReadOnly(inFile: id),
              APIGroups.index(of: endpoint.method, endpoint.path, in: api.props.endpoints) == nil else { return nil }
        return ConnectMaking(title: "\(KitStyle.newEndpoint) \(APIGroups.fullName(method: endpoint.method, path: endpoint.path))",
                             detail: "in \(editor.registry.title(of: AnyShapeRecord(api)) ?? APIStyle.placeholder)",
                             symbol: APIStyle.symbol, step: KitStyle.newEndpointStep, made: .row(endpoint.id, of: id) { record in
            record.modify(as: API.self) { shape in
                let (at, path) = APIGroups.place(endpoint.path, in: shape.props.endpoints)
                var placed = endpoint
                placed.path = path
                shape.props.endpoints.insert(.endpoint(placed), at: at)
                shape.props.frame.size.width = max(shape.props.frame.width, min(APIDrawing.wholeWidth(of: shape.props.endpoints), APIStyle.mostWholeWidth))
            }
        }, goesOn: goesOnHere)
    }

    /// Edited on at the row, where its shape is on the board shown; the person stays where they are for one on another board.
    private static let goesOnHere: @MainActor (ConnectEnd, CanvasEditor) -> Void = { end, editor in
        guard let part = end.part, editor.document[end.shape] != nil else { return }
        editor.service(LineRowsService.self)?.edit(part, of: end.shape, at: nil)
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
    nonisolated static let newMethod = "New method"
    nonisolated static let newEndpoint = "New endpoint"
    nonisolated static let newClassStep = "New Class"
    nonisolated static let newTableStep = "New Table"
    nonisolated static let newAPIStep = "New API"
    nonisolated static let newMethodStep = "New Method"
    nonisolated static let newEndpointStep = "New Endpoint"
}
