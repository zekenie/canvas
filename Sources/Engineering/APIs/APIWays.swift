import Canvas
import CanvasRPC
import Draw
import Foundation
import Types

// `canvas draw`'s words for an API: `server:` (its first line: `"api.shop.dev/v1 bearer"`) and `endpoints:` (lines in the endpoint
// grammar, each marked as its sign says, with whole paths, each put under the longest header it starts with, else at the top; a path alone a header; or JSON
// items, a header `{"header": "/orders"}`), joined onto what the API holds by method and full path, so a statement names only what
// it changes, the rows it leaves out stay, and a run again is `unchanged`. A body's or a response's type that names a type note of
// the file is bound to it, a pill, never an arrow (decided 24).

extension PluginRegistrar {
    /// The writers of an API's `server:` and `endpoints:`.
    mutating func apiDraw() {
        drawValueWriter(for: "server", describes: APIWords.serverText, write: { value, _ throws(DrawError) in
            try APIWords.server(written: value)
        }, merge: { written, _ in written })
        drawValueWriter(for: "endpoints", describes: APIWords.endpointLines, write: { value, context throws(DrawError) in
            try APIWords.endpoints(written: value, context)
        }, notes: { APIWords.unread(in: $0, held: $1) + APIWords.marks(in: $0, held: $1) }, merge: { written, held in
            APIWords.mergedEndpoints(written, onto: held)
        })
    }
}

/// What `canvas draw` says of an API.
enum APIWords {
    static let serverText = "a line (host[/path] [bearer | basic | apikey NAME | oauth2])"
    static let endpointLines = "lines ([+ | - | ~] METHOD /whole/path/{param} [(Body)] [→ [status] [Response]]; a path alone a header)"
    static let reason = "invalid_value"
    /// A JSON item's member that says its `responses` are all the endpoint has, so one the held endpoint has that they leave out is
    /// taken away (`true`), where draw's lines and items without it leave the rest as they are.
    static let wholeResponses = "wholeResponses"

    /// The words of an endpoint's lines that nothing reads and the endpoint doesn't hold already (said when they were written), a
    /// sentence for each such line with what to write for them, from the scan the line's editor draws them plain by.
    static func unread(in value: JSONValue, held: JSONValue?) -> [String] {
        guard case .string(let text) = value else { return [] }
        let held = held.flatMap { try? $0.decode([APIRow].self) } ?? []
        return DiffLines.lines(of: text).compactMap { line in
            let scan = EndpointGrammar.scan(DiffLines.apart(line).words)
            guard case .endpoint(let endpoint)? = scan.row, !endpoint.unread.isEmpty,
                  APIGroups.index(of: endpoint.method, endpoint.path, in: held).flatMap({ held[$0].endpoint })?.unread != endpoint.unread else { return nil }
            let name = APIGroups.fullName(method: endpoint.method, path: endpoint.path)
            return "\(name.isEmpty ? "" : name + ": ")\"\(endpoint.unread)\" isn't read\(hint(for: endpoint))"
        }
    }

    /// What its rows' signs say that likely isn't meant (`DiffLines.notes`), each row by its whole path; a line whose sign has no space after
    /// it isn't read at all (`unread`).
    static func marks(in value: JSONValue, held: JSONValue?) -> [String] {
        let had = held.flatMap { try? $0.decode([APIRow].self) }.map(APIGroups.names(of:))
        switch value {
        case .string(let text):
            let rows = EndpointGrammar.read(lines: text).map { WrittenRow(APIGroups.fullName(method: $0.endpoint?.method ?? "", path: $0.endpoint?.path ?? $0.header?.prefix ?? ""), $0) }
            return DiffLines.notes([], rows, had: had)
        case .array(let items):
            func name(_ item: JSONValue) -> String {
                let members = item.objectValue ?? [:]
                return APIGroups.fullName(method: members["method"]?.stringValue?.uppercased() ?? "", path: (members["path"] ?? members["header"])?.stringValue ?? "")
            }
            let unsigned = items.map { DiffLines.unsigned(DiffLines.unsigned($0, "method"), "header") }
            return DiffLines.notes(items.map(name), unsigned.map { WrittenRow(name($0), item: $0) }, had: had)
        default: return []
        }
    }

    /// What to write for an endpoint's unread words, where a line or an item has a place for them. A response is one word, and a line
    /// has one.
    private static func hint(for endpoint: Endpoint) -> String {
        // `+GET /orders`, as a diff is written.
        if endpoint.method.isEmpty, endpoint.path.isEmpty, let spaced = DiffLines.spaced(endpoint.unread) { return " (put a space after its sign: \(spaced))" }
        if endpoint.method.isEmpty || endpoint.path.isEmpty { return " (an endpoint is METHOD /path)" }
        if endpoint.unread.hasPrefix("(") { return "" }
        guard let response = endpoint.responses.first else { return " (a response follows \(EndpointGrammar.arrow))" }
        let type = response.type?.words ?? "", words = (type + " " + endpoint.unread).split(separator: " ")
        if words.contains(where: { $0 == EndpointGrammar.arrow || EndpointGrammar.isStatus($0.trimmingCharacters(in: .punctuationCharacters)) }) {
            return " (a line has one response; a JSON item takes more)"
        }
        let status = response.status.isEmpty ? "" : response.status + " "
        return " (a response of several words is quoted: \(EndpointGrammar.arrow) \(status)\(EndpointGrammar.written(type + " " + endpoint.unread)))"
    }

    /// The server a script wrote: its line read, or its JSON as given.
    static func server(written value: JSONValue) throws(DrawError) -> JSONValue {
        guard case .string(let text) = value else { return value }
        return (try? JSONValue(encoding: ServerGrammar.read(text) ?? APIServer())) ?? value
    }

    /// The rows a script wrote, each as the object a row is coded as, its path whole: its lines read (an endpoint's members its line
    /// says, a body it doesn't give written null, and a mark with no sign, so a restated endpoint loses it; a header `{"id", "header"}`), or its JSON items as
    /// given (an id given to each with none, a type given as words `{"words": …}`, a method in capitals), each type that names a type
    /// note bound to it. A name two type notes answer to is refused, as any ambiguous name is.
    @MainActor
    static func endpoints(written value: JSONValue, _ context: DrawTextContext) throws(DrawError) -> JSONValue {
        var items: [[String: JSONValue]]
        switch value {
        case .string(let text):
            items = EndpointGrammar.read(lines: text).map { row in
                var members = ((try? JSONValue(encoding: row))?.objectValue ?? [:]).merging(DiffLines.members(of: row)) { $1 }
                guard row.endpoint != nil else { return members }
                // What only the card says stays the endpoint's: the line says none of it.
                for card in ["name", "summary", "authScope", "parameters", "deprecated"] { members[card] = nil }
                if members["body"] == nil { members["body"] = .null }
                if members["responses"]?.arrayValue?.isEmpty ?? true { members["responses"] = nil }
                return members
            }
        case .array(let given):
            items = try given.map { item throws(DrawError) in try normalized(item) }
        default: return value
        }
        for index in items.indices where items[index]["header"] == nil {
            if let body = items[index]["body"]?.objectValue { items[index]["body"] = .object(try bound(body, context)) }
            if let responses = items[index]["responses"]?.arrayValue {
                var bound: [JSONValue] = []
                for case .object(var response) in responses {
                    if let type = response["type"]?.objectValue { response["type"] = .object(try Self.bound(type, context)) }
                    bound.append(.object(response))
                }
                items[index]["responses"] = .array(bound)
            }
        }
        return .array(items.map(JSONValue.object))
    }

    /// A row written as JSON: an id given where it has none, a type written as words made a type's, a method in capitals. It must
    /// read as a row.
    private static func normalized(_ item: JSONValue) throws(DrawError) -> [String: JSONValue] {
        guard case .object(var members) = DiffLines.unsigned(DiffLines.unsigned(item, "method"), "header") else { throw DrawError("\(item.compactText) isn't a row it takes", reason: reason) }
        if members["id"] == nil { members["id"] = .string(UUID().uuidString) }
        if let method = members["method"]?.stringValue { members["method"] = .string(method.uppercased()) }
        // A path (a header's prefix too) is written from its leading slash, as a line reads one (`orders` is `/orders`), so it reads
        // back and groups as one.
        for key in ["path", "header"] {
            if let path = members[key]?.stringValue, !path.isEmpty, !path.hasPrefix("/") { members[key] = .string("/" + path) }
        }
        if let body = members["body"]?.stringValue { members["body"] = .object(["words": .string(body)]) }
        if let responses = members["responses"]?.arrayValue {
            members["responses"] = .array(responses.map { response in
                guard case .object(var fields) = response else { return response }
                if let type = fields["type"]?.stringValue { fields["type"] = .object(["words": .string(type)]) }
                if let status = fields["status"], status.stringValue == nil, let number = status.numberValue { fields["status"] = .string(String(Int(number))) }
                return .object(fields)
            })
        }
        guard (try? JSONValue.object(members).decode(APIRow.self)) != nil else {
            throw DrawError("\(item.compactText) isn't a row it takes", reason: reason)
        }
        return members
    }

    /// A type as written, bound to the type note its words name, if one does (`RowTypes.drawn`).
    @MainActor
    private static func bound(_ type: [String: JSONValue], _ context: DrawTextContext) throws(DrawError) -> [String: JSONValue] {
        guard type["shape"] == nil, let words = type["words"]?.stringValue, let note = try RowTypes.drawn(words, context) else { return type }
        var bound = type
        bound["shape"] = .string(note.description)
        return bound
    }

    /// The rows `written` says (paths whole) joined onto `held` (paths under their headers): a header by its prefix, kept where it
    /// is, a new one put among the headers as it is written, with the endpoints it covers (`APIGroups.adding`); an endpoint by its
    /// method and full path, read over the one held (a member it leaves out stays; its responses replace the held ones in order, the
    /// rest kept, unless the item says `wholeResponses`), or put under the longest header its path starts with, its path written
    /// relative to it, else at the top (`APIGroups.place`). A new row whose id another holds is given one of its own.
    static func mergedEndpoints(_ written: JSONValue, onto held: JSONValue?) -> JSONValue {
        guard case .array(let items) = written else { return written }
        var rows = held.flatMap { try? $0.decode([APIRow].self) } ?? []
        let listed: [(method: String, path: String)] = items.compactMap { item in
            item.objectValue.flatMap { given in given["header"] == nil ? (given["method"]?.stringValue ?? "", given["path"]?.stringValue ?? "") : nil }
        }
        let headers = items.compactMap { $0.objectValue?["header"]?.stringValue }
        var previous: (method: String, path: String)?, previousHeader: String?
        for case .object(let given) in items {
            if let prefix = given["header"]?.stringValue {
                defer { previousHeader = prefix }
                var header = PathHeader(prefix: prefix)
                header.diff = given["diff"].flatMap { try? $0.decode(Diff.self) }
                header.was = given["was"]?.stringValue
                if let at = rows.firstIndex(where: { $0.header?.prefix == prefix }), let held = rows[at].header {
                    if given["diff"] != nil {
                        header.id = held.id
                        header.was = given["was"] == nil ? held.was : header.was
                        rows[at] = .header(DiffLines.marked(header, over: held, by: given))
                    }
                    continue
                }
                if let id = given["id"].flatMap({ try? $0.decode(PartID.self) }), !rows.contains(where: { $0.id == id }) { header.id = id }
                rows = APIGroups.adding(header, to: rows, after: previousHeader, before: Array(headers.drop { $0 != prefix }.dropFirst()))
                continue
            }
            let method = given["method"]?.stringValue ?? "", path = given["path"]?.stringValue ?? ""
            let later = Array(listed.drop { $0 != (method, path) }.dropFirst())
            defer { previous = (method, path) }
            if let at = APIGroups.index(of: method, path, in: rows), let old = rows[at].endpoint {
                var members = (try? JSONValue(encoding: old).objectValue) ?? [:]
                for (key, member) in given where !["id", "path", "responses", wholeResponses].contains(key) { members[key] = member == .null ? nil : member }
                guard var endpoint = try? JSONValue.object(members).decode(Endpoint.self) else { continue }
                if let responses = given["responses"].flatMap({ try? $0.decode([EndpointResponse].self) }) {
                    // Its responses replace the held ones in order and the rest are kept, unless the item says its list is the whole
                    // of them (a paste of a document, which says every response there is).
                    endpoint.responses = responses + (given[wholeResponses] == .bool(true) ? [] : old.responses.dropFirst(responses.count))
                }
                // What it was, written with its whole path, as its row writes it: under its header.
                if given["was"]?.stringValue != nil {
                    endpoint.path = path
                    endpoint.write(path: old.path)
                }
                rows[at] = .endpoint(DiffLines.marked(endpoint, over: old, by: given))
                continue
            }
            var members = given
            for (key, member) in given where member == .null { members[key] = nil }
            guard var endpoint = try? JSONValue.object(members).decode(Endpoint.self) else { continue }
            let (index, relative) = APIGroups.place(path, in: rows, after: previous, before: later)
            endpoint.write(path: relative)
            if rows.contains(where: { $0.id == endpoint.id }) { endpoint.id = PartID() }
            rows.insert(.endpoint(endpoint), at: index)
        }
        return (try? JSONValue(encoding: rows)) ?? written
    }
}
