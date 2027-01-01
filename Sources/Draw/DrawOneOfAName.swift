import Canvas
import CanvasRPC
import CoreGraphics
import DrawScript

// The kinds whose name is which thing in the world a shape stands for (`DrawNaming.isOneOnBoard`): a board has one shape of a
// name, whatever its case unless the kind keeps it (`keepsCase`). A script that says it again says that shape, where it is; one on another board of the file is no obstacle.

extension Drawing {
    /// Whether a board has one shape of a name of this kind.
    func isOneOnBoard(_ kind: ShapeKind) -> Bool { naming?.isOneOnBoard(kind, registry) == true }

    /// The board's shape of this kind and name, if it has one. A person's copies can make two: the one in the frame `in` names, else
    /// refused as any two of a name are.
    func oneShape(called title: String, of kind: ShapeKind, in container: ShapeName?, _ statement: Statement) throws(DrawError) -> AnyShapeRecord? {
        let found = boardShapes(called: title).compactMap { target.document[$0] }.filter { $0.kind == kind }
        if found.count < 2 || options.naming == .nearest { return found.first }
        if let frame = container.flatMap(frame(named:)) {
            let inside = Set(boardShapes(called: title, inside: frame))
            let there = found.filter { inside.contains($0.id) }
            if there.count == 1 { return there[0] }
        }
        throw ambiguous(quoted(title), found.map(ShapeItem.Found.shape), statement)
    }

    /// Whether the board's shape is already where `in` says: inside that frame, or on the board it names.
    func isAlready(_ record: AnyShapeRecord, in container: ShapeName) -> Bool {
        if let frame = frame(named: container) {
            return target.document.containers(of: record.id, containingKinds: registry.containingKinds).contains(frame)
        }
        return !draws(container)
    }

    /// A shape that stays where it is takes no placement: the first that doesn't hold where it is now is kept for the warning.
    mutating func stay(_ index: Int) {
        let item = items[index]
        if item.staysThough == nil, let existing = item.existing, let box = target.shapes.solidBounds(of: existing.id) {
            items[index].staysThough = zip(item.shape.clauses, item.targets).first { !holds($0, against: $1, box) }?.0.written
        }
        items[index].shape.clauses = []
        items[index].targets = []
    }

    /// Whether `box` is where the placement says, near enough to have nothing to say about it.
    private func holds(_ clause: Clause, against targets: [ShapeItem.Found], _ box: CGRect) -> Bool {
        var named = CGRect.null
        for found in targets {
            let rect: CGRect?
            switch found {
            case .item(let index): rect = items[index].existing.flatMap { target.shapes.solidBounds(of: $0.id) }
            case .shape(let record): rect = target.shapes.solidBounds(of: record.id)
            case .view: rect = view
            case .origin: rect = CGRect(origin: .zero, size: .zero)
            // Every shape, this one among them.
            case .board: return true
            }
            guard let rect else { return false }
            named = named.union(rect)
        }
        switch clause.relation {
        case .direction, .outside:
            guard let direction = clause.direction else { return !box.intersects(named) }
            let across = direction.horizontal, down = direction.vertical
            return (across == 0 || (across > 0 ? box.minX >= named.maxX : box.maxX <= named.minX))
                && (down == 0 || (down > 0 ? box.minY >= named.maxY : box.maxY <= named.minY))
        case .level(let side):
            let line: (CGRect) -> CGFloat = switch side {
            case .center: \.midY
            case .top: \.minY
            case .bottom: \.maxY
            case .left: \.minX
            case .right: \.maxX
            }
            return abs(line(box) - line(named)) < 1
        case .inside: return named.contains(box)
        case .on: return box.intersects(named.insetBy(dx: -1, dy: -1))
        }
    }

    // MARK: Names, whatever their case

    /// What a kind calls a shape that's given this name: the name a board has it under.
    static func called(_ title: String, by kind: ShapeKind, _ naming: DrawNaming, in registry: Registry) -> String {
        guard let property = naming.namingProperty(kind, registry), let placement = registry.placement(for: kind),
              let record = try? registry.shape(placement.shape(at: .zero), setting: [property: .string(title)]) else { return title }
        return naming.name(record, registry).flatMap(naming.fold) ?? title
    }

    /// `script` with each name that differs only in case from a one-on-board shape's (the file's, else the first a statement of
    /// such a kind writes) written as that one is, so every later lookup is by the name as it stands. A name some other shape has
    /// exactly is left as written, and so are the names of a kind that keeps their case.
    /// A statement of such a kind may write something else than its kind calls the shape (a stack's `acme/shop#447`, called
    /// `acme/shop#447 stack`; a day's `2027-06-13`, called `Sun 13 Jun`): it's written as it's called, and so is what else the script says by
    /// the name written, where nothing else is called that. What was written is kept (`ShapeStatement.given`), to make a new one with.
    static func respelled(_ script: Script, in editor: CanvasEditor) -> Script {
        let registry = editor.registry
        guard let naming = registry.drawNaming else { return script }
        let kinds = Set(registry.kinds.filter { naming.isOneOnBoard($0, registry) && !naming.keepsCase($0, registry) })
        guard !kinds.isEmpty, script.mentionsTitles || script.statements.contains(where: \.isContained) else { return script }
        let names = FileNames(editor, naming: naming)
        func caseless(_ title: String) -> String? { naming.fold(title)?.lowercased() }

        // The file's, the board shown's first.
        var filed: [String: [(spelling: String, board: BoardID)]] = [:]
        for board in names.boards() {
            for record in editor.file[board].shapes where kinds.contains(record.kind) && !record.isOpaque {
                guard let name = naming.name(record, registry), let key = caseless(name) else { continue }
                filed[key, default: []].append((name, board))
            }
        }
        func called(_ title: String, by kind: ShapeKind) -> String { Self.called(title, by: kind, naming, in: registry) }

        // The script's own: what its statements of these kinds write, and what its other statements call their shapes. `short` is
        // what a statement wrote where its kind calls the shape more.
        var written: [String: String] = [:], others: Set<String> = [], short: [String: String] = [:]
        for statement in script.statements {
            guard case .shape(let shape) = statement.body, let title = shape.name?.lastTitle, let folded = naming.fold(title) else { continue }
            let kind = ShapeKind(rawValue: shape.word)
            if kinds.contains(kind) {
                let name = called(folded, by: kind)
                if written[name.lowercased()] == nil { written[name.lowercased()] = name }
                if name.lowercased() != folded.lowercased() { short[folded.lowercased()] = name }
            } else {
                others.insert(folded)
            }
        }

        /// `own`: the kind of a statement of such a kind whose name this is, which is no other shape's to have.
        func spelled(_ title: String, own: ShapeKind? = nil) -> String {
            guard let folded = naming.fold(title) else { return title }
            let name = own.map { called(folded, by: $0) } ?? folded
            let found = filed[name.lowercased()] ?? []
            let shown = found.filter { $0.board == editor.board }
            let filedAs = shown.contains { $0.spelling == name } ? name
                : shown.first?.spelling ?? (found.contains { $0.spelling == name } ? name : found.first?.spelling)
            let spelling = filedAs ?? written[name.lowercased()] ?? short[name.lowercased()].map { spelled($0) } ?? name
            guard spelling != folded else { return title }
            if own == nil, others.contains(folded) || names.places[folded] != nil { return title }
            return spelling
        }
        func respelled(_ name: ShapeName, own: ShapeKind? = nil) -> ShapeName {
            switch name {
            case .title(let title): return .title(spelled(title, own: own))
            case .id: return name
            case .path(var path):
                if case .title(let title) = path.head { path.head = .title(spelled(title)) }
                path.rest = path.rest.indices.map { spelled(path.rest[$0], own: $0 == path.rest.count - 1 ? own : nil) }
                return .path(path)
            }
        }
        func respelled(_ clauses: [Clause]) -> [Clause] {
            clauses.map { clause in
                var clause = clause
                clause.targets = clause.targets.map { target in
                    var target = target
                    switch target.box {
                    case .title(let title): target.box = .title(spelled(title))
                    case .path(let path): if case .path(let path) = respelled(.path(path)) { target.box = .path(path) }
                    case .id, .board, .view, .origin: break
                    }
                    return target
                }
                return clause
            }
        }

        var script = script
        for index in script.statements.indices {
            switch script.statements[index].body {
            case .shape(var shape):
                let kind = ShapeKind(rawValue: shape.word), isOne = kinds.contains(kind), said = shape.name?.lastTitle.flatMap(naming.fold)
                shape.name = shape.name.map { respelled($0, own: isOne ? kind : nil) }
                // A name in full may not say all that the short one did (a day's has no year), so a new one is made with what was written.
                if isOne, let said, caseless(said) != shape.name?.lastTitle.flatMap(caseless) { shape.given = said }
                shape.container = shape.container.map { respelled($0) }
                shape.clauses = respelled(shape.clauses)
                script.statements[index].body = .shape(shape)
            case .edge(var edge):
                edge.from = respelled(edge.from)
                edge.to = respelled(edge.to)
                edge.container = edge.container.map { respelled($0) }
                edge.clauses = respelled(edge.clauses)
                if case .beside(let name) = edge.share { edge.share = .beside(respelled(name)) }
                script.statements[index].body = .edge(edge)
            case .delete(let delete):
                switch delete {
                case .shape(let name): script.statements[index].body = .delete(.shape(respelled(name)))
                case .row(let name, let row): script.statements[index].body = .delete(.row(respelled(name), row: row))
                case .edges(let from, let to, let eitherWay, let attributes, let fromRow, let toRow):
                    script.statements[index].body = .delete(.edges(from: respelled(from), to: respelled(to), eitherWay: eitherWay,
                                                                   attributes: attributes, fromRow: fromRow, toRow: toRow))
                }
            case .group(var group):
                group.shapes = group.shapes.map { respelled($0) }
                script.statements[index].body = .group(group)
            case .ungroup(var group):
                group.shapes = group.shapes.map { respelled($0) }
                script.statements[index].body = .ungroup(group)
            }
        }
        return script
    }
}
