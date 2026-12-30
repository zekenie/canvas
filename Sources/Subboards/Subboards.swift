import Boards
import Canvas
import Colors
import Connections
import Constraints
import CoreGraphics
import Keyboard
import LanguageRules
import Mentions
import Moving
import Palette
import Scheduling
import TableOfContents
import Titles
import Transform
import Types

extension PluginID {
    public static let subboards: PluginID = "subboards"
}

/// A board inside the board: a card on the canvas that holds a board of its own, which opening it
/// shows. Its props are its frame and its description. What it's called is the title Titles adds
/// to it, and its board is the core's, kept under its id (`BoardID(owner:)`), so nothing about
/// either is here.
public struct Subboard: BoxShapeProps {
    public static let kind: ShapeKind = "subboard"
    public static let migrations: [Migration] = [
        // From when an addition took a step. It keeps its place, since boards record the count.
        Migration("description") { _ in },
    ]
    public static let properties = Properties<Subboard>(title: "Subboard") {
        Property("frame", \.frame).required()
        Property("description", \.description).description("What the subboard is for, with mentions of other shapes.")
    }
    public static let defaultSize = CGSize(width: 240, height: 160)

    public var frame: CGRect
    /// What it's for, edited in its panel and drawn nowhere on the canvas, with mentions of other
    /// shapes, as a note's text has.
    public var description: MentionText

    public init(frame: CGRect, description: MentionText = "") {
        self.frame = frame
        self.description = description
    }
    public init() { self.init(frame: .zero) }
}

extension Subboard {
    /// What a subboard, and its board, is called while it has no title: its row, its panel's
    /// header and the path.
    static let placeholder = "Untitled Subboard"
    /// Its symbol, on its tool, title's pill, card (while its board is empty), row, header and crumb.
    static let systemImage = "rectangle.stack"
}

/// Subboards: the Subboard tool (B), which places a card that opens onto a board of its own. It
/// opts into Boards (opening it: a double-click, Return, ⌘↓, Open in its menu), Titles (its name,
/// in a pill above the card after the kind's symbol), Mentions (by its name; following a mention
/// enters it; its description is mention text, so it mentions shapes as a note's text does), the
/// table of contents (a row Titles names), the detail panel (a header that renames it, and its
/// description in a tab of its own), Types (it can be of types, its description its words, its
/// values in the panel) and ports (a link on a channel of its own, `SubboardLink`, and
/// on every other: anything with ports connects to a subboard, and a subboard to anything). Going
/// back up, and the path, are Boards'. It can have a time on a board with a day's hours (Scheduling), and its card says what's on its
/// board there, a line each (the table of contents'). It takes Transform's container channel: a shape that holds
/// shapes (a frame) can be turned into a subboard, a subboard's size at its top-left corner,
/// holding on its board what the shape held.
public struct SubboardsPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .subboards }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.shape(SubboardDefinition()) { sub in
            // Its name is typed in its pill as it lands (`NamedAsPlaced`).
            let place = sub.editingPlacement(size: Subboard.defaultSize) { Subboard() }
            sub.tool(label: "Subboard", systemImage: Subboard.systemImage, shortcut: "b", placing: place)
            sub.tint(SubboardStyle.border)                 // its indigo, wherever it's listed by its kind
            sub.title(symbolInPill: true, coverSurface: SubboardStyle.cardFill)  // Titles keeps its name, in a pill after the symbol
            sub.titleCoverSurface { shape, context in          // a colored card's cover is drawn over its own surface
                context.service(ColorBook.self)?.color(\.surface, of: shape)
            }
            sub.opensBoard(placeholder: Subboard.placeholder, systemImage: Subboard.systemImage)
            sub.takesDrops()                               // a drag let go over it goes on its board
            sub.colorable(default: .indigo)                // the card's border, symbol and fill, indigo until it has a color
            sub.mentionable(following: .opens)             // by its name, else "Untitled Subboard"; followed, it's entered
            sub.subboardRow()                              // the table of contents, named by Titles
            sub.subboardPanel()                            // renamed in the panel's header; its description in a tab
            sub.subboardLinks()                            // and ports: arrows to and from a subboard, on its channel and every other
            sub.typeWords(\.description, drawnIn: { _ in nil })   // its description is its words, drawn nowhere: what a type's fields fill from
            sub.typeable()                                 // and it can be of types: chips above it, its values in the panel's Types tab
            // and its card says them along its foot, under its picture; in a slot, where the lines of what's on its board leave room
            sub.valuesFoot(edge: SubboardStyle.borderWidth) { sub, editor in
                let card = editor.shapeContext.frame(of: sub)
                guard sub[SlotProperty.self] != nil else { return card }
                let count = editor.tableOfContents?.lines(of: BoardID(owner: sub.id), most: 0).count ?? 0
                return SlotLayout.hasFoot(under: count, in: card.height) ? card : nil
            }
            sub.checkedByRules()                           // and it is checked against its types' rules
            sub.constrainable()                            // and its board can say what it accepts: its funnel chip, its Rules tab
            sub.schedulable()                              // and be put on a day's hours: as long as its time, saying what's on its board
            sub.madeOnHours(place)                         // where a drag, a double-click or a note let go makes one
            sub.titlePillLook { sub, _ in                  // there its card says its name, and a pill would lie over the slot above
                sub[SlotProperty.self] == nil ? nil : TitlePillLook(hidesPill: true)
            }
            sub.accessibility { sub, editor in             // VoiceOver reads what its board holds as its value, as its card says it: "3 shapes"
                if let slot = sub[SlotProperty.self] {     // and in a slot, its times and its lines
                    let room = SlotLayout.room(in: HourScale.size(of: slot).height)
                    return AccessibleTraits(value: SlotCard.spoken(slot, editor.tableOfContents?.lines(of: BoardID(owner: sub.id), most: room) ?? ContentsLines([], of: 0)))
                }
                return AccessibleTraits(value: SubboardStyle.caption(of: editor.file[BoardID(owner: sub.id)].shapes.count))
            }
        }
        registrar.service { SlotCovers(editor: $0) }
        registrar.channel(SubboardLink.self)               // which this plugin declares
        // Shapes that hold shapes (a frame) turn into a subboard: one a subboard's size at their top-left
        // corner, holding on its board what they held. Turn into Subboard in their menu, and /turn-into-subboard.
        registrar.turnable(into: Subboard.self, through: ContainerChannel.self) { container, transaction in
            // A refused turn leaves the shape as it was, which owns no board to move onto.
            guard transaction.turn(container.id, into: Subboard(frame: CGRect(origin: container.frame.origin, size: Subboard.defaultSize))) else { return }
            transaction.move(container.inside, toBoardOwnedBy: container.id)
        }
    }
}
