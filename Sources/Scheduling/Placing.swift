import Canvas
import CoreGraphics

extension Transaction {
    /// Writes where `hours` puts every shape in a slot on `board` (`Hours.places`), those whose origin differs, as the board's own doing
    /// (`arrange`: one pushed aside by another's time was put nowhere, and keeps its own): what changes what is
    /// on a board's hours (a meeting that moved) calls in the same transaction, once it has, with the hours as it leaves them. A shape
    /// that can't change stays where it is, and the others go beside it, but for one this step moved all the same (`continuing`).
    public mutating func placeScheduled(on board: BoardID, in hours: Hours) {
        var hours = hours, placed: [Hours.Placed] = []
        for record in contents(of: board).shapes {
            guard let slot = record[SlotProperty.self], let box = record.box else { continue }
            if isReadOnly(record.id, on: board), !continuing.contains(record.id) {
                hours.taken.append(.init(slot: slot, maxX: box.minX + HourScale.lane))
            } else {
                placed.append(.init(id: record.id, slot: slot, x: box.minX, y: box.minY))
            }
        }
        arrange(hours.places(of: placed), on: board)
    }
}
