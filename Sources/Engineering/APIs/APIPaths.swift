import Canvas
import LineRows

/// Where each row of an API is and what header it is under, read once for as long as its rows are the same: a page of an API asks for
/// every endpoint's whole path, and going over the rows for each would cost their number squared.
@MainActor
struct APIPaths {
    let rows: [APIRow]
    private let places: [PartID: Int]
    private let headers: [Int?]

    /// Those of the API a line is of, as it is in the file now.
    static func of(_ context: LineContext) -> APIPaths {
        let rows = context.editor.document[context.shape]?.typed(as: API.self)?.props.endpoints ?? []
        // The same array, most often, which is told at once.
        if let last, last.rows == rows { return last }
        let made = APIPaths(rows)
        last = made
        return made
    }

    private static var last: APIPaths?

    private init(_ rows: [APIRow]) {
        self.rows = rows
        var places: [PartID: Int] = [:], headers: [Int?] = [], header: Int?
        places.reserveCapacity(rows.count)
        headers.reserveCapacity(rows.count)
        for (index, row) in rows.enumerated() {
            places[row.id] = index
            headers.append(row.header == nil ? header : nil)
            if row.header != nil { header = index }
        }
        self.places = places
        self.headers = headers
    }

    func index(of row: PartID) -> Int? { places[row] }

    /// The header a row is under; nil for one under none, a header, or a row that isn't held.
    func header(of row: PartID) -> PathHeader? { places[row].flatMap { headers[$0] }.flatMap { rows[$0].header } }

    /// `path`, of the row `row`, with the prefix it is under.
    func whole(_ path: String, of row: PartID) -> String { APIGroups.joined(header(of: row)?.prefix ?? "", path) }

    /// A row's path, whole: a header's, its prefix.
    func path(of row: APIRow) -> String { row.header?.prefix ?? whole(row.endpoint?.path ?? "", of: row.id) }

    /// A row's method and its path, whole.
    func name(of row: APIRow) -> String { APIGroups.fullName(method: row.endpoint?.method ?? "", path: path(of: row)) }
}
