import Canvas
import CanvasRPC
import CoreGraphics
import Foundation

// A class as it's kept: a name and its methods, a row each, with an id the class keeps, so an arrow, a pill or a mention can be
// of one method. It stands for whatever holds methods other code calls: a controller, a service, a model, a job, a module, a
// gRPC service, an event's handlers; the board doesn't say which, since the name does. It holds no fields: a class's data is a
// table's or a type's. A method's line is read by the method grammar (`MethodGrammar`), which keeps every word of it.

/// A class: its methods, in order. Its name is Titles' (`title`); only its frame's width is its own, its height laid out from
/// its methods, as a table's is from its columns.
public struct CodeClass: BoxShapeProps {
    public static let kind: ShapeKind = "class"
    public static let properties = Properties<CodeClass>(title: "Class") {
        Property("frame", \.frame).required()
        Property("methods", \.methods).description("Its methods, in order.")
    }
    public var frame: CGRect
    public var methods: [ClassMethod]

    public init(frame: CGRect = .zero, methods: [ClassMethod] = []) {
        self.frame = frame
        self.methods = methods
    }

    public init() { self.init(frame: .zero) }
}

/// One method of a class: a row, its id the class's own. What its line says (its name, what it takes, what it gives back, words no
/// part reads), and what only its card shows (a summary).
public struct ClassMethod: SchemaDefined, Hashable, Sendable {
    public static let properties = Properties<ClassMethod>(definition: "class-method", readsAs: "name") {
        Property("id", \.id).required()
        Property("name", \.name).description("What it's called, with any words written before it: create, self.find, async run.")
        Property("arguments", \.arguments).description("What it takes, in order; none written (no brackets) where it's absent.")
        Property("returns", \.returns).description("What it gives back, as written; the type note it names, once one is called so.")
        Property("summary", \.summary).description("What it does, in a line.")
        Property("unread", \.unread).description("Words between its brackets and its arrow, kept as written: throws, async.")
        Property("diff", \.diff).description("What is to become of it: added, removed or modified; none for one that stays as it is.")
        Property("was", \.was).description("What its line said before it was modified, as written.")
    }
    public var id: PartID
    public var name: String
    /// Nil where its line writes no brackets (`create`), empty where it writes them with nothing in them (`create()`).
    public var arguments: [MethodArgument]?
    public var returns: TypeRef?
    public var summary: String
    public var unread: String
    /// What is to become of it, and what its line said before.
    public var diff: Diff?
    public var was: String?

    public init(id: PartID = PartID(), name: String, arguments: [MethodArgument]? = nil, returns: TypeRef? = nil, summary: String = "", unread: String = "",
                diff: Diff? = nil, was: String? = nil) {
        self.id = id
        self.name = name
        self.arguments = arguments
        self.returns = returns
        self.summary = summary
        self.unread = unread
        self.diff = diff
        self.was = was
    }

    public init() { self.init(name: "") }
}

/// What it takes and gives back may name type notes, which a copy renames.
extension ClassMethod: ShapeNaming {}

/// One thing a method takes: its name, and its type where one is written after a colon.
public struct MethodArgument: SchemaDefined, Hashable, Sendable {
    public static let properties = Properties<MethodArgument>(definition: "method-argument", readsAs: "name") {
        Property("name", \.name).description("As written: order, amount = 0, *args.")
        Property("type", \.type).description("Its type, as written after a colon; the type note it names, once one is called so.")
    }
    public var name: String
    public var type: TypeRef?

    public init(_ name: String, type: TypeRef? = nil) {
        self.name = name
        self.type = type
    }

    public init() { self.init("") }
}

extension MethodArgument: ShapeNaming {}
