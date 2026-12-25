"""The class cards and the calls between them, from what an index store says of each symbol (swift_index_read.py fills `Index`).

A card is a type in each file it is written in (`CanvasEditor`, and `CanvasEditor+Validation` where another file extends it);
a type inside a type is its outermost type's; a file's free functions are one card. A row is a method another card calls, or one
nothing of ours calls and that calls another card (the system calls it): an initializer is never called for this, building a
value being no question asked of it. A call says what a row ends up asking of another card's row, through its own card's helpers.
A call no row leads to (made in a property, an initializer or a deinit, or in a helper only those reach) is said from the card
itself (row None), so none is lost. A type with no rows and no such call has no card."""
import collections, os, re
from reading import first_sentence

# libIndexStore's symbol kinds
TYPE, EXTENSION = {5, 6, 7, 8}, 9                               # enum, struct, class, protocol
INIT, DEINIT = 22, 23
METHOD, PROPERTY = {12, 16, 17, 18, INIT}, {13, 19, 20, 21}     # functions and methods; variables and properties
DEPTH = 14                                                      # how far up a symbol's parents are followed
RETURN_MOST = 40


class Index:
    """What the store says: each symbol's name, kind, file (module, rel) and place, its parent, the type an extension extends,
    the property an accessor is of, and how often each symbol uses another."""

    def __init__(self):
        self.symbols, self.parent, self.extends, self.accessor = {}, {}, {}, {}
        self.uses = collections.Counter()                       # (user, used) -> sites

    def define(self, usr, name, kind, file, place):
        self.symbols.setdefault(usr, (name, kind, file, place))

    def kind(self, usr):
        found = self.symbols.get(usr)
        return found[1] if found else None


class Cards:
    def __init__(self, index, model, repo):
        self.index, self.repo = index, repo
        self.paths = {(f['module'], f['rel']): f['path'] for f in model['files']}
        tests = {m['name'] for m in model['modules'] if m['test']}
        self.drawn = {(f['module'], f['rel']) for f in model['files'] if f['module'] not in tests}
        self.sources, self.members, self.cards = {}, {}, {}
        self.extended = collections.defaultdict(list)          # (a type's symbol, a file) -> the lines its extensions there are on
        for extension, of in index.extends.items():
            if extension in index.symbols:
                _, _, file, (line, _) = index.symbols[extension]
                self.extended[of, file].append(line)

    def source(self, file):
        if file not in self.sources:
            with open(os.path.join(self.repo, self.paths[file]), encoding='utf-8', errors='replace') as f:
                self.sources[file] = f.read().split('\n')
        return self.sources[file]

    def ours(self, usr):
        found = self.index.symbols.get(usr)
        return found is not None and found[2] in self.drawn

    def member(self, usr):
        """A symbol as the member it stands for: an accessor is its property, a local the member that holds it. None for a type."""
        if usr not in self.members:
            index, u, found = self.index, usr, None
            for _ in range(DEPTH):
                if not u:
                    break
                if u in index.accessor:
                    u = index.accessor[u]
                    continue
                kind = index.kind(u)
                if kind in METHOD or kind in PROPERTY or kind == DEINIT:
                    if index.kind(index.parent.get(u)) in METHOD:
                        u = index.parent[u]
                        continue
                    found = u
                    break
                if kind in TYPE or kind == EXTENSION or kind is None:
                    break
                u = index.parent.get(u)
            self.members[usr] = found
        return self.members[usr]

    def card(self, usr):
        """(file, the outermost type's symbol, its name) of a member; (file, None, None) for a free function."""
        if usr not in self.cards:
            index = self.index
            outer = name = None
            p = index.parent.get(usr)
            for _ in range(DEPTH):
                if not p:
                    break
                kind = index.kind(p)
                if kind in TYPE:
                    outer, name = p, index.symbols[p][0]
                    p = index.parent.get(p)
                    continue
                if kind == EXTENSION or p in index.extends:
                    extended = index.extends.get(p)
                    own = index.symbols.get(p)
                    name = (index.symbols.get(extended) or own or (name,))[0] or name
                    outer = extended
                    p = index.parent.get(extended) if extended in index.symbols else None
                    continue
                p = index.parent.get(p)
            file = index.symbols[usr][2]
            self.cards[usr] = (file, outer, name) if name else (file, None, None)
        return self.cards[usr]

    def is_row(self, usr):
        """Something that can be asked of a card: a method or function, and no initializer."""
        kind = self.index.kind(usr)
        return kind in METHOD and kind != INIT and usr not in self.index.accessor

    def line(self, usr):
        """A row as the class shape writes a method: a property's name, `init(a, b)`, else the signature the source has."""
        name, kind, file, (at, column) = self.index.symbols[usr]
        if kind in PROPERTY:
            return name
        lines = self.source(file)[at - 1:at + 39]
        # a column counts UTF-8 bytes from 1
        lines[0] = lines[0].encode()[column - 1:].decode(errors='replace')
        return signature(name, '\n'.join(lines), returns=kind != INIT)

    def declared(self, file, outer, rows):
        """(the line the card's type or extension is written on, in its file; whether the type is declared there)."""
        index = self.index
        symbol = index.symbols.get(outer)
        if symbol and symbol[2] == file:
            return symbol[3][0], True
        return min(self.extended.get((outer, file)) or [index.symbols[u][3][0] for u in rows]), False

    def doc(self, file, line):
        """The first sentence of the `///` comment over line `line` of a file (attributes between them), or None."""
        lines, j, doc = self.source(file), line - 2, []
        while j >= 0 and (lines[j].lstrip().startswith('///') or lines[j].lstrip().startswith('@')):
            if lines[j].lstrip().startswith('///'):
                doc.append(lines[j].lstrip()[3:].strip())
            j -= 1
        return first_sentence(' '.join(reversed(doc))) if doc else None


def labels_of(name):
    """`put(_:value:)` is `['_', 'value']`."""
    return name.partition('(')[2][:-1].split(':')[:-1] if '(' in name else []


# a comment, or a string literal (its interpolations among its contents)
NOT_CODE = re.compile(r'//[^\n]*|/\*.*?\*/|(#*)(""\"|")(?:\\.|(?!\2\1)[^\\])*?\2\1', re.S)


def parameter_list(base, code):
    """(where the parameter list of the declaration that begins `code`, at its name, opens; where it closes), or None."""
    i = len(base) + 2 if code.startswith('`') else len(base)
    while i < len(code) and (code[i].isspace() or code[i] in '?!' and base == 'init'):
        i += 1
    if code[i:i + 1] == '<':                                    # generic parameters
        depth = 0
        while i < len(code):
            if code[i] == '<':
                depth += 1
            elif code[i] == '>' and code[i - 1] != '-':
                depth -= 1
                if depth == 0:
                    i += 1
                    break
            i += 1
        while i < len(code) and code[i].isspace():
            i += 1
    if code[i:i + 1] != '(':
        return None
    depth = 0
    for k in range(i, len(code)):
        if code[k] in '([{':
            depth += 1
        elif code[k] in ')]}':
            depth -= 1
            if depth == 0:
                return i, k
    return None


def parameters(inside):
    """What each parameter of a list is written before its `:`: the list cut at its commas, those in a bracket or a type's
    `<>` aside (a `<` in a default compares, and an arrow's `>` closes nothing)."""
    heads, depth, angles, head, colon, default = [], 0, 0, '', False, False
    for i, ch in enumerate(inside + ','):
        top = depth == 0 and angles == 0
        if ch in '([{':
            depth += 1
        elif ch in ')]}':
            depth -= 1
        elif ch == '<' and not default:
            angles += 1
        elif ch == '>' and not default and inside[i - 1:i] != '-':
            angles -= 1
        elif ch == '=' and top:
            default = True
        elif ch == ':' and top:
            colon = True
        elif ch == ',' and top:
            if head.strip():
                heads.append(head)
            head, colon, default = '', False, False
            continue
        if not colon:
            head += ch
    return heads


def said_labels(name, inside):
    """A method's parameters as its row says them: the labels of the symbol's name, and for each `_` the parameter's own name,
    where the source's list (`inside`, or None) reads as that name has it."""
    labels = labels_of(name)
    written = [re.sub(r'@[\w.]+(<.*>)?(\([^)]*\))?', ' ', head).replace('`', '').split() for head in parameters(inside or '')]
    # an operator's parameters have no labels, so its list writes their names alone
    operator = not (name[:1].isalpha() or name[:1] in '_`')
    if len(written) != len(labels) or not all(w and (w[0] == label or operator and label == '_') for w, label in zip(written, labels)):
        return labels
    return [w[-1] if label == '_' else label for w, label in zip(written, labels)]


def signature(name, text, returns=True):
    """`name(label, label) → Return`: the labels are the symbol's name's, what an unlabeled parameter is called and the return
    type are read from the source, `text` beginning at the declaration's name."""
    base = name.partition('(')[0]
    code = NOT_CODE.sub(lambda m: ' ' * len(m.group()), text)  # what is in them opens and closes nothing
    found = parameter_list(base, code)
    said = f"{base}({', '.join(said_labels(name, code[found[0] + 1:found[1]] if found else None))})"
    if not found or not returns:
        return said
    k = found[1]
    m = re.match(r'\s*(?:async\s*)?(?:throws(?:\([^)]*\))?\s*|rethrows\s*)?->\s*([^{};\n]+?)\s*(?:where\b[^{};\n]*)?(?=[{};\n]|$)', code[k + 1:k + 200])
    result = f" → {m.group(1)}" if m else ''
    if len(result) > RETURN_MOST:
        result = result[:RETURN_MOST - 2].rstrip() + '…'
    return said + result


def cards_and_calls(index, model, repo):
    """The scan's `cards` and `calls` (reference/scan.md has their format)."""
    c = Cards(index, model, repo)
    direct = collections.defaultdict(collections.Counter)      # a member: the members it uses, and at how many sites
    for (a, b), sites in index.uses.items():
        ma, mb = c.member(a), c.member(b)
        if ma and mb and ma != mb and c.ours(ma) and c.ours(mb):
            direct[ma][mb] += sites
    members = set(direct) | {b for used in direct.values() for b in used}
    called_out, called_inside = set(), set()
    for a, used in direct.items():
        for b in used:
            if c.card(a) == c.card(b):
                called_inside.add(b)
            elif c.is_row(b):
                called_out.add(b)

    def interface(u):
        """A member that shows as a row if it has anything to say: another card calls it, or nothing of ours does and it is
        a method, a view's `body` or an initializer (the system calls it)."""
        if u in index.accessor or not (index.kind(u) in METHOD or index.kind(u) in PROPERTY):
            return False
        if u in called_out:
            return True
        return u not in called_inside and (index.kind(u) in METHOD or index.symbols[u][0] == 'body')

    interfaces = {u for u in members if interface(u)}

    said = set()                                              # (a member, a row) of another card that some row leads to

    def asks(u):
        """What `u` ends up asking of other cards' rows, through its own card's helpers: {row: call sites}."""
        out, seen, todo = collections.Counter(), {u}, [u]
        while todo:
            x = todo.pop()
            for b, sites in sorted(direct.get(x, {}).items()):
                if c.card(b) != c.card(u):
                    if c.is_row(b):
                        out[b] += sites
                        said.add((x, b))
                elif b not in seen and b not in interfaces:
                    seen.add(b)
                    todo.append(b)
        return out

    asked = {u: found for u in interfaces for found in [asks(u)] if found}
    rows = collections.defaultdict(list)
    for u in interfaces:
        if u in called_out or u in asked:
            rows[c.card(u)].append(u)

    # the calls no row leads to, said from their card: {(card, a row): call sites}, and who makes them
    loose, callers = collections.Counter(), collections.defaultdict(set)
    for a, used in direct.items():
        for b, sites in used.items():
            if c.card(a) != c.card(b) and c.is_row(b) and (a, b) not in said:
                loose[c.card(a), b] += sites
                callers[c.card(a)].add(a)

    # every method a card has, rows or not: rows of one name are numbered over them all, so that a row keeps its name when
    # another of them becomes a row
    methods = collections.defaultdict(set)
    for u, (_, kind, _, _) in index.symbols.items():
        if kind in METHOD and u not in index.accessor and c.ours(u):
            methods[c.card(u)].add(u)

    def place_of(u):
        return (index.symbols[u][3], u)

    cards = []
    for key in set(rows) | set(callers):
        (module, rel), outer, name = key
        file = (module, rel)
        us = sorted(rows.get(key, ()), key=place_of)
        known = us or sorted(callers[key], key=place_of)
        stem = os.path.basename(rel).rsplit('.', 1)[0]
        if name is None:
            title, kind, line, doc = f'{stem} functions', 'functions', min(index.symbols[u][3][0] for u in known), None
        else:
            line, here = c.declared(file, outer, known)
            title = name if here else stem if stem.startswith(name + '+') else f'{name}+{stem}'
            kind, doc = 'type' if here else 'extension', c.doc(file, line)
        seen, names = collections.Counter(), {}
        for u in sorted(methods.get(key, set()) | set(us), key=place_of):
            base = index.symbols[u][0].partition('(')[0]
            seen[base] += 1
            # rows of one name are told apart, by a mark that takes no room
            names[u] = base + '\u200b' * (seen[base] - 1)
        written = []
        for u in us:
            text = c.line(u)
            written.append({'name': names[u], 'line': names[u] + text[len(text.split('(')[0]):]})
        cards.append(({'file': [module, rel], 'name': name, 'title': title, 'kind': kind, 'line': line, 'doc': doc, 'rows': written},
                      outer or '', key, {u: names[u] for u in us}))
    cards.sort(key=lambda x: (x[0]['file'], x[0]['title'], x[1]))

    number = {key: i for i, (_, _, key, _) in enumerate(cards)}
    place = {u: (i, row) for i, (_, _, _, names) in enumerate(cards) for u, row in names.items()}
    calls = [(place[a], place[b], sites) for a, found in asked.items() for b, sites in found.items()]
    calls += [((number[key], None), place[b], sites) for (key, b), sites in loose.items()]
    calls.sort(key=lambda x: (x[0][0], x[0][1] or '', x[1], x[2]))
    return [x[0] for x in cards], [{'from': list(a), 'to': list(b), 'count': n} for a, b, n in calls]
