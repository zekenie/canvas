import Canvas
import Colors
import Constraints
import CoreGraphics
import DetailPanel
import Keyboard
import LanguageRules
import Mentions
import Palette
import Selection
import SwiftUI
import TableOfContents
import Titles
import Transform
import Types

extension PluginID {
    public static let inboxes: PluginID = "inboxes"
}

/// A place to put things down before anybody knows where they go: whatever is in it stands in one column, the newest on top, and it's as
/// big as that. Its props are only its frame, which the core keeps to the column (`ShapeContaining.contentLine`); what it's called is
/// Titles', and what it holds, and in what order, is each held shape's `container` and place in the stack, the core's.
public struct Inbox: BoxShapeProps {
    public static let kind: ShapeKind = "inbox"
    public static let properties = Properties<Inbox>(title: "Inbox") {
        Property("frame", \.frame).required()
    }

    public var frame: CGRect

    public init(frame: CGRect) { self.frame = frame }
    public init() { self.init(frame: .zero) }
}

extension Inbox {
    /// The column, and what is round it but the lip along its foot, which is its `contentInsets`.
    public static let column = ContentLine(gap: 16, edges: ContentInsets(top: 28, left: 20, bottom: 16, right: 20), width: 260, leastHeight: 32)
    /// As big as it is with nothing in it: what the Inbox tool places, and the least it is.
    public static let emptySize = column.laidOut([], inside: ContentInsets(bottom: InboxLip.height)).container
    /// What it's called while it has no title, in its row and its panel's header, and dimmed in its tab.
    static let placeholder = "Untitled Inbox"
    static let tabPlaceholder = "Inbox"
    static let systemImage = "tray"
}

/// Inboxes: the Inbox tool (I) and the inbox, a column things are dropped into and taken out of. How the column keeps itself, where what's
/// let go on it lands, ↑ and ↓ along it and ⌘↩'s new note are the core's and Selection's, for any container that keeps a line; this says
/// how far apart its things stand and draws it. It opts into what a frame does: Titles (its name, in a tab on its top edge), Colors,
/// Mentions, the table of contents, the detail panel, Transform (through the container channel, into a subboard), Types, and
/// Constraints (what it accepts). Not into resizing: it's as big as what is in it.
public struct InboxesPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .inboxes }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.shape(InboxDefinition()) { inbox in
            inbox.tool(label: "Inbox", systemImage: Inbox.systemImage, shortcut: "i",
                       placing: inbox.editingPlacement(size: Inbox.emptySize, minimumSize: Inbox.emptySize) { Inbox() })
            inbox.colorable()
            inbox.tint(InboxStyle.tint)
            inbox.title(placeholderInPill: Inbox.tabPlaceholder)
            inbox.titleTab { shape, context in                               // the tab is the well's, so the two read as one
                InboxStyle.tab(of: context.service(ColorBook.self)?.color(\.solid, of: shape))
            }
            inbox.mentionable()
            inbox.contentsRow { inbox, context in
                ContentsLabel("", placeholder: Inbox.placeholder, systemImage: Inbox.systemImage, color: context.color(of: inbox))
            }
            inbox.details(header: { $inbox in
                TitleHeader($inbox, placeholder: Inbox.placeholder, systemImage: Inbox.systemImage)
            }) {}
            inbox.turnable(through: ContainerChannel.self)
            inbox.typeable(fillsFromWords: false)
            inbox.checkedByRules()
            inbox.constrainable()
            inbox.accessibility { inbox, editor in                           // "3 shapes"
                editor.document[inbox.id] == nil ? nil : AccessibleTraits(value: InboxStyle.accessibleContents(editor.shapeContext.contents(of: inbox.id).count))
            }
        }
    }
}
