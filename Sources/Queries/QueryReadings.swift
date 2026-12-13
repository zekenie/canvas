import Canvas
import CanvasRPC

// How an attribute reads where what is kept is more than anybody writes: its owner says it (`formulas` is kept with the shapes its
// names mean, and reads as the text of each). Tests, `:contains` and rows' `properties` all go by what it reads as.

/// How one attribute reads, whatever kind holds it. Only the sugar makes one (`registrar.queryReading`).
public struct QueryReading: Sendable {
    let attribute: String
    let read: @Sendable (JSONValue) -> JSONValue?
}

/// How attributes read that aren't read as they are kept: one plugin an attribute.
public enum QueryReadings {}

extension QueryReadings: KeyedExtensionPoint {
    public typealias Contribution = QueryReading
    public static var owner: PluginID { .queries }
    public static func uniqueKeys(of reading: QueryReading, for _: ShapeTarget) -> [AnyHashable] {
        [QueryPointKey(name: "query reading \(reading.attribute)")]
    }
    public static func summary(of reading: QueryReading, for _: ShapeTarget) -> String { "query reading \(reading.attribute)" }
}

extension PluginRegistrar {
    /// How `attribute` reads in queries and in rows: `read` makes it of what a shape keeps, both as JSON of the kind the attribute's
    /// schema says (an object stays an object), anywhere; nil where there is nothing to say. One plugin an attribute.
    public mutating func queryReading(of attribute: String, _ read: @escaping @Sendable (JSONValue) -> JSONValue?) {
        contribute(QueryReading(attribute: attribute, read: read), to: QueryReadings.self)
    }
}
