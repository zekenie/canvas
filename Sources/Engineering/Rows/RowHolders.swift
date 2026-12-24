import Canvas
import Foundation

// Two things about the kit's shapes that each reader of them used to try the kinds one by one for, named on their props: a shape
// that holds endpoints (an API its rows, an endpoint standing alone its one), and a shape whose rows name types (those two, a class's
// methods and a type's fields). A reader asks the props, so a kind that holds either is read by every reader that wants it.

/// Props that hold endpoints: an API's rows, an endpoint standing alone's one.
protocol HoldsEndpoints: ShapeProps {
    /// Its endpoints, in order, as their rows say them but for the path, which is whole: an API's under its header's prefix
    /// (`/orders` and `/{id}` is `/orders/{id}`), an endpoint standing alone's as it is.
    var wholeEndpoints: [Endpoint] { get }
}

extension API: HoldsEndpoints {
    var wholeEndpoints: [Endpoint] {
        let paths = APIGroups.fullPaths(in: endpoints)
        return endpoints.enumerated().compactMap { index, row in
            guard var endpoint = row.endpoint else { return nil }
            endpoint.write(path: paths[index])
            return endpoint
        }
    }
}

extension StandaloneEndpoint: HoldsEndpoints {
    var wholeEndpoints: [Endpoint] { [endpoint] }
}

extension AnyShapeRecord {
    /// The endpoints it holds, whole, if its kind holds any (even none).
    var wholeEndpoints: [Endpoint]? { (props as? any HoldsEndpoints)?.wholeEndpoints }
}

/// Props whose rows name type notes: an endpoint's body and responses, what a class's method takes and gives back.
protocol NamesRowTypes: ShapeProps {
    /// The types its rows name, each with its row, in order.
    var rowTypes: [(row: PartID, ref: TypeRef)] { get }
}

extension Endpoint {
    /// The types it names: its body, then its responses'.
    var namedTypes: [TypeRef] { ([body] + responses.map(\.type)).compactMap { $0 } }
}

extension API: NamesRowTypes {
    var rowTypes: [(row: PartID, ref: TypeRef)] { endpoints.compactMap(\.endpoint).flatMap { endpoint in endpoint.namedTypes.map { (endpoint.id, $0) } } }
}

extension StandaloneEndpoint: NamesRowTypes {
    var rowTypes: [(row: PartID, ref: TypeRef)] { endpoint.namedTypes.map { (endpoint.id, $0) } }
}

extension CodeClass: NamesRowTypes {
    var rowTypes: [(row: PartID, ref: TypeRef)] {
        methods.flatMap { method in ((method.arguments ?? []).map(\.type) + [method.returns]).compactMap { $0.map { (method.id, $0) } } }
    }
}

extension TypeCard: NamesRowTypes {
    var rowTypes: [(row: PartID, ref: TypeRef)] {
        fields.flatMap { field in
            TypeExpression.names(in: field.type, known: field.names.map(\.words)).map { range in
                let words = (field.type as NSString).substring(with: range)
                return (field.id, field.names.first { $0.words == words } ?? TypeRef(words))
            }
        }
    }
}
