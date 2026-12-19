import CanvasRPC
import Foundation
import Geometry

// Checking shapes against their kinds' schemas: what a shape is, as one JSON object, where it
// breaks the schema that describes it, and a shape made from one.

extension AnyShapeRecord {
    /// Its properties, own and added, side by side in one object, each as a board writes it, those a board
    /// leaves out, at their default, too: what its kind's schema describes (`Registry.schema(for:)`), and what
    /// `Registry.schemaViolations(of:)` checks. Nil for a shape kept aside, which the app can't read.
    public var propertiesJSON: JSONObject? {
        let encoder = JSONValueEncoder()
        guard !isOpaque, case .object(var object)? = try? encoder.encode(props) else { return nil }
        for key in added.keys {
            guard let value = added[key] else { continue }
            let own = (value as? any Unboxing)?.unboxed ?? value
            if let json = try? encoder.encode(own) { object[key.rawValue] = json }
        }
        return object
    }
}

/// An added value's own value, so it's encoded as what it is (a title as a string) without an
/// encoder for the box around it: a note has three.
private protocol Unboxing {
    var unboxed: any Encodable { get }
}

extension Boxed: Unboxing {
    fileprivate var unboxed: any Encodable { value }
}

extension Registry {
    /// Where a shape breaks its kind's schema (`schema(for:)`): its properties, own and added, checked
    /// as one object (`propertiesJSON`), in the order the schema lists them. Empty when it holds up,
    /// and for a shape kept aside, or of a kind no plugin registers. Typed props always have the
    /// schema's shape, so what a shape the app holds can break are the bounds its properties declare
    /// (`maxLength`, `minimum`, `pattern`), and a number that isn't finite.
    public func schemaViolations(of shape: AnyShapeRecord) -> [SchemaViolation] {
        guard let validator = schemaValidators[shape.kind], let json = shape.propertiesJSON else { return [] }
        return validator.violations(of: .object(json))
    }

    /// Where some of a kind's properties, own and added, side by side in one object (as
    /// `AnyShapeRecord.propertiesJSON` writes them), break its schema (`schema(for:)`), with the
    /// kind's schema compiled once, as `schemaViolations(of:)` has it. Before they're read: what
    /// reading drops without a word shows here (a member its type doesn't have, JSON Schema's
    /// `additionalProperties`). The object needn't be whole, so the required properties it leaves out
    /// are among what it finds. Empty for a kind no plugin registers.
    public func schemaViolations(of properties: JSONObject, kind: ShapeKind) -> [SchemaViolation] {
        guard let validator = schemaValidators[kind] else { return [] }
        return validator.violations(of: .object(properties))
    }

    /// A shape from its properties, own and added, side by side in one object: what its kind's
    /// schema describes (`schema(for:)`), as `AnyShapeRecord.propertiesJSON` writes it, at today's
    /// versions. For what writes shapes as JSON (the command line). A property the object leaves
    /// out, or gives as null, is as the kind has it (its `init()`, or an added property's default),
    /// unless it's required; and so is an added property given a value that's none (a blank title,
    /// `ShapeProperty.isNone`). It throws for a kind no plugin registers, a property the kind doesn't
    /// have, and a value that doesn't read as its property's type; one that breaks only its schema's
    /// bounds reads (`schemaViolations(of:)` finds it). A kind whose props hold something that
    /// follows from the rest puts it in step (`DerivedProps`: a note's height), so the shape
    /// may differ there from what the object says. The shape is in no document yet.
    public func shape(_ kind: ShapeKind, properties: JSONObject, id: ShapeID = ShapeID()) throws(ShapePropertiesError) -> AnyShapeRecord {
        guard let definition = definition(for: kind) else { throw .unknownKind(kind) }
        let own = Set(definition.ownPropertyNames), added = Set(self.properties(for: kind))
        var ownJSON: JSONObject = [:]
        var addedJSON: [PropertyKey: JSONValue] = [:]
        for (name, value) in properties {
            if own.contains(name) {
                ownJSON[name] = value
            } else if added.contains(PropertyKey(rawValue: name)) {
                if value != .null { addedJSON[PropertyKey(rawValue: name)] = value }
            } else {
                throw .unknownProperty(name, kind: kind)
            }
        }
        let encoder = BoardCodec.makeEncoder()
        var record: AnyShapeRecord
        do {
            record = AnyShapeRecord(id: id, kind: kind, props: try definition.kindCodec.decodeData(encoder.encode(JSONValue.object(ownJSON)), nil),
                                    stackingKey: nil)
        } catch {
            throw .unreadable(BoardCodec.describe(error))
        }
        if let derived = definition as? any DerivedProps { derived.erasedDerive(&record) }
        // As a board's: a shape whose frame isn't finite could never be saved, so it never gets in.
        guard record.box?.isFinite ?? true else { throw .unreadable("its frame isn't finite") }
        for (key, value) in addedJSON {
            guard let codec = propertyTable.codecs[key] else { continue }
            do {
                let read = try codec.decodeData(encoder.encode(value), nil)
                record.added[key] = codec.isNone(read) ? nil : read
            } catch {
                let why = BoardCodec.describe(error)
                throw .unreadable(why.isEmpty ? key.rawValue : "\(key): \(why)")
            }
        }
        return propertyTable.normalized(record)
    }

    /// The shape with some of its properties, own and added, set from one object, each read as
    /// `shape(_:properties:)` reads it; null puts one back to its default (its `init()`'s, or an
    /// added property's), and is refused for a required one, and so does a value that's none (a
    /// blank title). For what changes shapes as JSON (the command line). A property it names is
    /// replaced whole: an object value (a struct's members) or a list is read afresh, and the
    /// members it leaves out take their defaults, not the shape's. Everything the object doesn't
    /// name stays exactly as it was (it isn't written out and read back, so a date keeps its
    /// fractions of a second), but for what the kind derives from what's set (`DerivedProps`: a
    /// note's height, put in step when any of its own properties is set); and so do the
    /// shape's id, its place in the stack, its metadata and its values kept aside
    /// (`keptProperties`), which can't be set. It throws as `shape(_:properties:)` does, and for a
    /// shape kept aside (`isOpaque`) or a value kept aside (`unreadable`); nothing changes in any
    /// document until the shape is put in one (`transaction.update(id) { $0 = shape }`).
    public func shape(_ record: AnyShapeRecord, setting properties: JSONObject) throws(ShapePropertiesError) -> AnyShapeRecord {
        guard !record.isOpaque else { throw .unreadable("the shape is kept aside: this app can't read its props, so it doesn't change them") }
        guard let definition = definition(for: record.kind) else { throw .unknownKind(record.kind) }
        let own = Set(definition.ownPropertyNames), added = Set(self.properties(for: record.kind))
        var ownJSON: JSONObject = [:]
        var addedJSON: [(PropertyKey, JSONValue)] = []
        // By name, so the same object always throws the same error.
        for name in properties.keys.sorted() {
            let value = properties[name]!, key = PropertyKey(rawValue: name)
            if own.contains(name) {
                ownJSON[name] = value
            } else if added.contains(key) {
                guard record.added.kept[key] == nil else {
                    throw .unreadable("\(key): the shape's value is one this app can't read, kept as it was, so it can't be set")
                }
                addedJSON.append((key, value))
            } else {
                throw .unknownProperty(name, kind: record.kind)
            }
        }
        let encoder = BoardCodec.makeEncoder()
        var record = record
        if !ownJSON.isEmpty {
            do {
                record.props = try definition.kindCodec.patchData(record.props, encoder.encode(JSONValue.object(ownJSON)))
            } catch {
                throw .unreadable(BoardCodec.describe(error))
            }
            if let derived = definition as? any DerivedProps { derived.erasedDerive(&record) }
            guard record.box?.isFinite ?? true else { throw .unreadable("its frame isn't finite") }
        }
        for (key, value) in addedJSON {
            guard let codec = propertyTable.codecs[key] else { continue }
            guard value != .null else {
                record.added[key] = codec.defaultValue
                continue
            }
            do {
                // One that's none is no value, as a board reads it: the default, which `normalized` fills.
                let read = try codec.decodeData(encoder.encode(value), nil)
                record.added[key] = codec.isNone(read) ? nil : read
            } catch {
                let why = BoardCodec.describe(error)
                throw .unreadable(why.isEmpty ? key.rawValue : "\(key): \(why)")
            }
        }
        return propertyTable.normalized(record)
    }

    /// The shape with what its kind works out from the rest of its props put in step
    /// (`DerivedProps`: a note's height, from its text at its width), as setting any of its own
    /// properties leaves it; as it is for a kind that works nothing out, and for one kept aside. For
    /// what changes a shape's frame and wants what follows from it: `canvas draw`'s width alone
    /// (`size: 300x`), which may set no property at all.
    public func derived(_ record: AnyShapeRecord) -> AnyShapeRecord {
        guard !record.isOpaque, let derived = definition(for: record.kind) as? any DerivedProps else { return record }
        var record = record
        derived.erasedDerive(&record)
        return record
    }
}

/// Why `Registry.shape(_:properties:)` or `shape(_:setting:)` made no shape.
public enum ShapePropertiesError: Error, Equatable, CustomStringConvertible {
    /// No installed plugin registers the kind.
    case unknownKind(ShapeKind)
    /// The kind has no such property of its own, and doesn't opt into one of that name.
    case unknownProperty(String, kind: ShapeKind)
    /// A value doesn't read as its property's type, or a required one is missing: where, and why.
    case unreadable(String)

    public var description: String {
        switch self {
        case .unknownKind(let kind): "no installed plugin defines \(kind) shapes"
        case .unknownProperty(let name, let kind): "\(kind) shapes have no property \(name)"
        case .unreadable(let why): why
        }
    }
}
