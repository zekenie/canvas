// What each formula lights, as a table: worked out apart from the app, over the same boards, by the rules resting on an answer goes by.
// A shape is its number and how strongly it is lit, `out` where it was turned away or had nothing to give and `apart` where no arrow
// led there; an arrow the same after `→`; a value is its shape, its slot, what it is lit as and how strongly.

struct Lit {
    let board: String
    let shape: Int
    let slot: String
    /// One of the shape's own in the slot; nil for what the board has there.
    let formula: String?
    /// The name of it asked about alone.
    let only: Range<Int>?
    let lines: Set<String>

    init(_ board: String, _ shape: Int, _ slot: String, _ formula: String? = nil, only: Range<Int>? = nil, lights lines: Set<String>) {
        (self.board, self.shape, self.slot, self.formula, self.only, self.lines) = (board, shape, slot, formula, only, lines)
    }
}

let litTable: [Lit] = [
    Lit("orders", 11, "averageOrder", lights: ["11 1", "11.averageOrder answer 1", "21 1", "21.total read 1", "22 1", "22.total read 1", "→30 1", "→31 1"]),
    Lit("orders", 12, "averageOrder", lights: ["12 1", "12.averageOrder answer 1", "23 1", "23.total read 1", "24 1", "24.total read 1", "25 1", "25.total read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 13, "averageOrder", lights: ["13 1", "13.averageOrder answer 1"]),
    Lit("orders", 12, "x", "sum(orders[paid].total)", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 0.62 out", "24.paid left 1", "25 0.62 out", "25.paid left 1", "→32 1", "→33 1 out", "→34 1 out"]),
    Lit("orders", 12, "x", "sum(orders[not paid].total)", lights: ["12 1", "12.x answer 1", "23 0.62 out", "23.paid left 1", "24 1", "24.total read 1", "25 1", "25.total read 1", "→32 1 out", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "count(orders[total > 60])", lights: ["12 1", "12.x answer 1", "23 1", "23.$title read 1", "24 1", "24.$title read 1", "25 0.62 out", "25.total left 1", "→32 1", "→33 1", "→34 1 out"]),
    Lit("orders", 12, "x", "max(orders.placed)", lights: ["12 1", "12.x answer 1", "23 0.3", "23.placed read 0.3", "24 0.3", "24.placed read 0.3", "25 1", "25.placed read 1", "→32 0.3", "→33 0.3", "→34 1"]),
    Lit("orders", 12, "x", "today - max(orders.placed)", lights: ["12 1", "12.x answer 1", "23 0.3", "23.placed read 0.3", "24 0.3", "24.placed read 0.3", "25 1", "25.placed read 1", "→32 0.3", "→33 0.3", "→34 1"]),
    Lit("orders", 12, "x", "sum(orders.(total * 2))", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 1", "24.total read 1", "25 1", "25.total read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "join(orders.title)", lights: ["12 1", "12.x answer 1", "23 1", "23.$title read 1", "24 1", "24.$title read 1", "25 1", "25.$title read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "count(orders[paid]) / count(orders)", lights: ["12 1", "12.x answer 1", "23 1", "23.$title read 1", "24 1", "24.$title read 1", "24.paid left 1", "25 1", "25.$title read 1", "25.paid left 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "count(orders[paid]) / count(orders)", only: 6..<18, lights: ["12 1", "12.x answer 1", "23 1", "23.$title read 1", "24 0.62 out", "24.$title read 0.3", "24.paid left 1", "25 0.62 out", "25.$title read 0.3", "25.paid left 1", "→32 1", "→33 1 out", "→34 1 out"]),
    Lit("orders", 12, "x", "count(orders[paid]) / count(orders)", only: 28..<34, lights: ["12 1", "12.x answer 1", "23 1", "23.$title read 1", "24 1", "24.$title read 1", "24.paid left 0.3", "25 1", "25.$title read 1", "25.paid left 0.3", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "sum(orders[paid].total) / sum(orders.total)", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 1", "24.paid left 1", "24.total read 1", "25 1", "25.paid left 1", "25.total read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "sum(orders[paid].total) / sum(orders.total)", only: 4..<22, lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 0.62 out", "24.paid left 1", "24.total read 0.3", "25 0.62 out", "25.paid left 1", "25.total read 0.3", "→32 1", "→33 1 out", "→34 1 out"]),
    Lit("orders", 12, "x", "sum(orders[paid].total) / sum(orders.total)", only: 30..<42, lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 1", "24.paid left 0.3", "24.total read 1", "25 1", "25.paid left 0.3", "25.total read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "max(orders.total)", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 0.3", "24.total read 0.3", "25 0.3", "25.total read 0.3", "→32 1", "→33 0.3", "→34 0.3"]),
    Lit("orders", 12, "x", "min(orders.total, 65)", lights: ["12 1", "12.x answer 1", "23 0.3", "23.total read 0.3", "24 0.3", "24.total read 0.3", "25 1", "25.total read 1", "→32 0.3", "→33 0.3", "→34 1"]),
    Lit("orders", 12, "x", "first(orders.total)", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 0.3", "24.total read 0.3", "25 0.3", "25.total read 0.3", "→32 1", "→33 0.3", "→34 0.3"]),
    Lit("orders", 12, "x", "last(orders.total)", lights: ["12 1", "12.x answer 1", "23 0.3", "23.total read 0.3", "24 0.3", "24.total read 0.3", "25 1", "25.total read 1", "→32 0.3", "→33 0.3", "→34 1"]),
    Lit("orders", 12, "x", "sum(take(orders.total, 2))", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 1", "24.total read 1", "25 0.3", "25.total read 0.3", "→32 1", "→33 1", "→34 0.3"]),
    Lit("orders", 12, "x", "sum(take(orders.total, 9))", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 1", "24.total read 1", "25 1", "25.total read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "join(sort(orders, total).title)", lights: ["12 1", "12.x answer 1", "23 1", "23.$title read 1", "24 1", "24.$title read 1", "25 1", "25.$title read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "any(orders.paid)", lights: ["12 1", "12.x answer 1", "23 1", "23.paid read 1", "24 1", "24.paid read 1", "25 1", "25.paid read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "all(orders.paid)", lights: ["12 1", "12.x answer 1", "23 1", "23.paid read 1", "24 1", "24.paid read 1", "25 1", "25.paid read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "max(orders[paid].total, 200)", lights: ["12 1", "12.x answer 1", "23 0.3", "23.total read 0.3", "24 0.62 out", "24.paid left 1", "25 0.62 out", "25.paid left 1", "→32 0.3", "→33 1 out", "→34 1 out"]),
    Lit("orders", 12, "x", "sum(incoming.total)", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 1", "24.total read 1", "25 1", "25.total read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "averageOrder * 2", lights: ["12 1", "12.averageOrder read 1", "12.x answer 1"]),
    Lit("orders", 12, "x", "if(averageOrder > 50, \"green\")", lights: ["12 1", "12.averageOrder read 1", "12.x answer 1"]),
    Lit("orders", 12, "x", "count(orders.total)", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 1", "24.total read 1", "25 1", "25.total read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "sum(orders.total) - max(orders.total)", lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 1", "24.total read 1", "25 1", "25.total read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "sum(orders.total) - max(orders.total)", only: 4..<16, lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 1", "24.total read 1", "25 1", "25.total read 1", "→32 1", "→33 1", "→34 1"]),
    Lit("orders", 12, "x", "sum(orders.total) - max(orders.total)", only: 24..<36, lights: ["12 1", "12.x answer 1", "23 1", "23.total read 1", "24 0.3", "24.total read 0.3", "25 0.3", "25.total read 0.3", "→32 1", "→33 0.3", "→34 0.3"]),
    Lit("orders", 21, "x", "placedBy.averageOrder", lights: ["11 1", "11.averageOrder read 1", "21 1", "21.total read 0.85", "21.x answer 1", "22 0.85", "22.total read 0.85", "→30 1", "→31 0.85"]),
    Lit("orders", 21, "x", "total / sum(placedBy.orders.total)", lights: ["21 1", "21.total read 1", "21.x answer 1", "22 1", "22.total read 1", "→30 1", "→31 1"]),
    Lit("orders", 21, "x", "total / sum(placedBy.orders.total)", only: 0..<5, lights: ["21 1", "21.total read 1", "21.x answer 1", "22 0.3", "22.total read 0.3", "→30 0.3", "→31 0.3"]),
    Lit("orders", 21, "x", "total / sum(placedBy.orders.total)", only: 12..<33, lights: ["21 1", "21.total read 1", "21.x answer 1", "22 1", "22.total read 1", "→30 1", "→31 1"]),
    Lit("plan", 10, "ends", lights: ["10 1", "10.days read 1", "10.ends answer 1"]),
    Lit("plan", 10, "ends", only: 4..<14, lights: ["10 1", "10.days read 0.3", "10.ends answer 1"]),
    Lit("plan", 10, "ends", only: 21..<25, lights: ["10 1", "10.days read 1", "10.ends answer 1"]),
    Lit("plan", 11, "ends", lights: ["10 1", "10.ends read 1", "11 1", "11.days read 1", "11.ends answer 1", "→30 1"]),
    Lit("plan", 11, "ends", only: 4..<14, lights: ["10 1", "10.ends read 1", "11 1", "11.days read 0.3", "11.ends answer 1", "→30 1"]),
    Lit("plan", 11, "ends", only: 21..<25, lights: ["10 0.3", "10.ends read 0.3", "11 1", "11.days read 1", "11.ends answer 1", "→30 0.3"]),
    Lit("plan", 12, "ends", lights: ["10 1", "10.ends read 1", "12 1", "12.days read 1", "12.ends answer 1", "→31 1"]),
    Lit("plan", 12, "ends", only: 4..<14, lights: ["10 1", "10.ends read 1", "12 1", "12.days read 0.3", "12.ends answer 1", "→31 1"]),
    Lit("plan", 12, "ends", only: 21..<25, lights: ["10 0.3", "10.ends read 0.3", "12 1", "12.days read 1", "12.ends answer 1", "→31 0.3"]),
    Lit("plan", 13, "ends", lights: ["10 0.85", "10.ends read 0.85", "11 1", "11.ends read 1", "12 0.3", "12.ends read 0.3", "13 1", "13.days read 1", "13.ends answer 1", "→30 0.85", "→32 1", "→33 0.3"]),
    Lit("plan", 13, "ends", only: 4..<14, lights: ["10 0.85", "10.ends read 0.85", "11 1", "11.ends read 1", "12 0.3", "12.ends read 0.3", "13 1", "13.days read 0.3", "13.ends answer 1", "→30 0.85", "→32 1", "→33 0.3"]),
    Lit("plan", 13, "ends", only: 21..<25, lights: ["10 0.255", "10.ends read 0.255", "11 0.3", "11.ends read 0.3", "12 0.09", "12.ends read 0.09", "13 1", "13.days read 1", "13.ends answer 1", "→30 0.255", "→32 0.3", "→33 0.09"]),
    Lit("plan", 14, "ends", lights: ["10 0.7225", "10.ends read 0.7225", "11 0.85", "11.ends read 0.85", "12 0.255", "12.ends read 0.255", "13 1", "13.ends read 1", "14 1", "14.days read 1", "14.ends answer 1", "→30 0.7225", "→32 0.85", "→33 0.255", "→34 1"]),
    Lit("plan", 14, "ends", only: 4..<14, lights: ["10 0.7225", "10.ends read 0.7225", "11 0.85", "11.ends read 0.85", "12 0.255", "12.ends read 0.255", "13 1", "13.ends read 1", "14 1", "14.days read 0.3", "14.ends answer 1", "→30 0.7225", "→32 0.85", "→33 0.255", "→34 1"]),
    Lit("plan", 14, "ends", only: 21..<25, lights: ["10 0.2168", "10.ends read 0.2168", "11 0.255", "11.ends read 0.255", "12 0.0765", "12.ends read 0.0765", "13 0.3", "13.ends read 0.3", "14 1", "14.days read 1", "14.ends answer 1", "→30 0.2168", "→32 0.255", "→33 0.0765", "→34 0.3"]),
    Lit("plan", 14, "x", "sum(after.after.days) + after.days", lights: ["11 1", "11.days read 1", "12 1", "12.days read 1", "13 1", "13.days read 1", "14 1", "14.x answer 1", "→32 1", "→33 1", "→34 1"]),
    Lit("plan", 14, "x", "sum(after.after.days) + after.days", only: 4..<20, lights: ["11 1", "11.days read 1", "12 1", "12.days read 1", "13 0.3", "13.days read 0.3", "14 1", "14.x answer 1", "→32 1", "→33 1", "→34 0.3"]),
    Lit("plan", 14, "x", "sum(after.after.days) + after.days", only: 24..<34, lights: ["11 0.3", "11.days read 0.3", "12 0.3", "12.days read 0.3", "13 1", "13.days read 1", "14 1", "14.x answer 1", "→32 0.3", "→33 0.3", "→34 1"]),
    Lit("plan", 13, "x", "sum(after.ends) * 2", lights: ["10 0.85", "10.ends read 0.85", "11 1", "11.ends read 1", "12 1", "12.ends read 1", "13 1", "13.x answer 1", "→30 0.85", "→31 0.85", "→32 1", "→33 1"]),
    Lit("plan", 13, "x", "min(after.ends)", lights: ["10 0.85", "10.ends read 0.85", "11 0.3", "11.ends read 0.3", "12 1", "12.ends read 1", "13 1", "13.x answer 1", "→31 0.85", "→32 0.3", "→33 1"]),
    Lit("trip", 15, "cost", lights: ["11 1", "11.cost read 1", "12 1", "12.cost read 1", "13 1", "13.cost read 1", "14 0.62 out", "15 1", "15.cost answer 1", "→30 1", "→31 1", "→32 1", "→33 1 out"]),
    Lit("trip", 16, "cost", lights: ["11 0.85", "11.cost read 0.85", "12 0.85", "12.cost read 0.85", "13 0.85", "13.cost read 0.85", "14 0.527 out", "15 1", "15.cost read 1", "16 1", "16.cost answer 1", "→30 0.85", "→31 0.85", "→32 0.85", "→33 0.85 out", "→34 1"]),
    Lit("trip", 12, "cost", lights: ["12 1", "12.cost answer 1"]),
    Lit("trip", 15, "x", "max(incoming.cost)", lights: ["11 1", "11.cost read 1", "12 0.3", "12.cost read 0.3", "13 0.3", "13.cost read 0.3", "14 0.62 out", "15 1", "15.x answer 1", "→30 1", "→31 0.3", "→32 0.3", "→33 1 out"]),
    Lit("trip", 15, "x", "join(sort(incoming, cost).title)", lights: ["11 1", "11.$title read 1", "12 1", "12.$title read 1", "13 1", "13.$title read 1", "14 1", "14.$title read 1", "15 1", "15.x answer 1", "→30 1", "→31 1", "→32 1", "→33 1"]),
    Lit("trip", 15, "x", "count(incoming)", lights: ["11 1", "11.$title read 1", "12 1", "12.$title read 1", "13 1", "13.$title read 1", "14 1", "14.$title read 1", "15 1", "15.x answer 1", "→30 1", "→31 1", "→32 1", "→33 1"]),
    Lit("trip", 15, "x", "count(incoming.cost)", lights: ["11 1", "11.cost read 1", "12 1", "12.cost read 1", "13 1", "13.cost read 1", "14 0.62 out", "15 1", "15.x answer 1", "→30 1", "→31 1", "→32 1", "→33 1 out"]),
    Lit("trip", 16, "x", "sum(incoming.incoming.cost)", lights: ["11 1", "11.cost read 1", "12 1", "12.cost read 1", "13 1", "13.cost read 1", "14 0.62 out", "16 1", "16.x answer 1", "→30 1", "→31 1", "→32 1", "→33 1 out", "→34 1"]),
    Lit("sprint", 40, "points", lights: ["40 1", "40.points answer 1", "51 1", "51.points read 1", "52 1", "52.points read 1", "53 1", "53.points read 1", "54 1", "54.points read 1", "55 1", "55.points read 1"]),
    Lit("sprint", 41, "points", lights: ["41 1", "41.points answer 1", "56 1", "56.points read 1", "57 1", "57.points read 1"]),
    Lit("sprint", 55, "points", lights: ["55 1", "55.points answer 1", "55.severity read 1"]),
    Lit("sprint", 40, "x", "count(inside)", lights: ["40 1", "40.x answer 1", "51 1", "51.$title read 1", "52 1", "52.$title read 1", "53 1", "53.$title read 1", "54 1", "54.$title read 1", "55 1", "55.$title read 1"]),
    Lit("sprint", 40, "x", "count(inside[done]) / count(inside)", lights: ["40 1", "40.x answer 1", "51 1", "51.$title read 1", "51.done left 1", "52 1", "52.$title read 1", "52.done left 1", "53 1", "53.$title read 1", "53.done left 1", "54 1", "54.$title read 1", "55 1", "55.$title read 1", "55.done left 1"]),
    Lit("sprint", 40, "x", "count(inside[done]) / count(inside)", only: 6..<18, lights: ["40 1", "40.x answer 1", "51 0.62 out", "51.$title read 0.3", "51.done left 1", "52 0.62 out", "52.$title read 0.3", "52.done left 1", "53 0.62 out", "53.$title read 0.3", "53.done left 1", "54 1", "54.$title read 1", "55 0.62 out", "55.$title read 0.3", "55.done left 1"]),
    Lit("sprint", 40, "x", "count(inside[done]) / count(inside)", only: 28..<34, lights: ["40 1", "40.x answer 1", "51 1", "51.$title read 1", "51.done left 0.3", "52 1", "52.$title read 1", "52.done left 0.3", "53 1", "53.$title read 1", "53.done left 0.3", "54 1", "54.$title read 1", "55 1", "55.$title read 1", "55.done left 0.3"]),
    Lit("sprint", 40, "x", "avg(inside.severity)", lights: ["40 1", "40.x answer 1", "51 0.62 out apart", "52 0.62 out apart", "53 0.62 out apart", "54 0.62 out apart", "55 1", "55.severity read 1"]),
    Lit("sprint", 40, "x", "max(inside.points)", lights: ["40 1", "40.x answer 1", "51 0.3", "51.points read 0.3", "52 0.3", "52.points read 0.3", "53 1", "53.points read 1", "54 0.3", "54.points read 0.3", "55 0.3", "55.points read 0.3"]),
    Lit("sprint", 40, "x", "capacity - points", lights: ["40 1", "40.capacity read 1", "40.points read 1", "40.x answer 1"]),
    Lit("sprint", 40, "x", "capacity - points", only: 0..<8, lights: ["40 1", "40.capacity read 1", "40.points read 0.3", "40.x answer 1"]),
    Lit("sprint", 40, "x", "capacity - points", only: 11..<17, lights: ["40 1", "40.capacity read 0.3", "40.points read 1", "40.x answer 1"]),
    Lit("sprint", 40, "x", "sum(inside.points) <= capacity", lights: ["40 1", "40.capacity read 1", "40.x answer 1", "51 1", "51.points read 1", "52 1", "52.points read 1", "53 1", "53.points read 1", "54 1", "54.points read 1", "55 1", "55.points read 1"]),
    Lit("sprint", 40, "x", "sum(inside.points) <= capacity", only: 4..<17, lights: ["40 1", "40.capacity read 0.3", "40.x answer 1", "51 1", "51.points read 1", "52 1", "52.points read 1", "53 1", "53.points read 1", "54 1", "54.points read 1", "55 1", "55.points read 1"]),
    Lit("sprint", 40, "x", "sum(inside.points) <= capacity", only: 22..<30, lights: ["40 1", "40.capacity read 1", "40.x answer 1", "51 0.3", "51.points read 0.3", "52 0.3", "52.points read 0.3", "53 0.3", "53.points read 0.3", "54 0.3", "54.points read 0.3", "55 0.3", "55.points read 0.3"]),
    Lit("sprint", 40, "x", "sum(inside[not done].points)", lights: ["40 1", "40.x answer 1", "51 1", "51.points read 1", "52 1", "52.points read 1", "53 1", "53.points read 1", "54 0.62 out", "54.done left 1", "55 1", "55.points read 1"]),
    Lit("sprint", 40, "x", "all(inside.done)", lights: ["40 1", "40.x answer 1", "51 1", "51.done read 1", "52 1", "52.done read 1", "53 1", "53.done read 1", "54 1", "54.done read 1", "55 1", "55.done read 1"]),
]
