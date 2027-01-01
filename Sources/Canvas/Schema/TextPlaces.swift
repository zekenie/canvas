import CanvasRPC

/// Where the text of a media type (`contentMediaType`: mention text's) is inside a property's values, as the kind's schema says: in the
/// value itself, in a list's items and in an object's members, at any depth, `$ref`s followed (a definition that holds itself is one place,
/// met again). Worked out once for a kind, so what reads a value of every shape walks the value alone and no schema.
public struct TextPlaces: Sendable {
    /// One schema's: its text, and where the schemas inside it are, by their place in `all`. Nothing for what holds no text.
    private struct Place: Sendable {
        var mediaType: String?
        var members: [String: Int] = [:]
        var others: Int?
        var first: [Int?] = []
        var items: Int?
    }

    private let all: [Place]
    /// The media types of the text in it, wherever in a value.
    public let mediaTypes: Set<String>

    fileprivate init?(_ declared: JSONValue, in schema: KindSchema) {
        var all: [Place] = [], byReference: [String: Int] = [:]
        func add(_ declared: JSONValue?) -> Int? {
            guard let declared, let object = declared.objectValue else { return nil }
            // Keywords beside a reference say more than its target, and none of them is where text is.
            let reference = object["$ref"]?.stringValue
            if let reference, let known = byReference[reference] { return known }
            let index = all.count
            all.append(Place())
            if let reference { byReference[reference] = index }
            let resolved = schema.resolved(declared)
            var place = Place(mediaType: resolved["contentMediaType"]?.stringValue)
            for (name, member) in resolved["properties"]?.objectValue ?? [:] { place.members[name] = add(member) }
            place.others = add(resolved["additionalProperties"])
            place.first = (resolved["prefixItems"]?.arrayValue ?? []).map(add)
            place.items = add(resolved["items"])
            all[index] = place
            return index
        }
        guard add(declared) != nil else { return nil }
        mediaTypes = Set(all.compactMap(\.mediaType))
        guard !mediaTypes.isEmpty else { return nil }
        self.all = all
    }

    /// `value` with each text in it as `read` has it, given the media type its schema says it is of; nil from `read` leaves it.
    public func mapping(_ value: JSONValue, _ read: (_ mediaType: String, _ text: String) -> String?) -> JSONValue {
        mapping(value, at: 0, read)
    }

    private func mapping(_ value: JSONValue, at index: Int, _ read: (String, String) -> String?) -> JSONValue {
        let place = all[index]
        switch value {
        case .string(let text):
            return place.mediaType.flatMap { read($0, text) }.map(JSONValue.string) ?? value
        case .array(let items):
            guard place.items != nil || !place.first.isEmpty else { return value }
            return .array(items.enumerated().map { at, item in
                (at < place.first.count ? place.first[at] : place.items).map { mapping(item, at: $0, read) } ?? item
            })
        case .object(var members):
            guard place.others != nil || !place.members.isEmpty else { return value }
            for (name, member) in members {
                if let inside = place.members[name] ?? place.others { members[name] = mapping(member, at: inside, read) }
            }
            return .object(members)
        default:
            return value
        }
    }
}

extension KindSchema {
    /// Where a property's values hold text of a media type; nil where they hold none, and for a property the kind hasn't.
    public func textPlaces(of property: String) -> TextPlaces? { properties[property].flatMap { TextPlaces($0, in: self) } }
}
