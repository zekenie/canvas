"""The default lens: a codebase as a graph document, from the scan alone.

    from lenskit import default
    def digest(scan, repo):
        return default.digest(scan, repo)                       # or with overrides: default.digest(scan, repo, bands=[...])

The root holds the modules as cards in bands, a band a layer, the top layer first (each band's `rank`: rows or columns, as
the skill finds the view shows larger); a module's imports are edges between the cards. A module in `folder_boards` is in
parts: it holds a card for each part, whose board holds the part's files. What a board is, is said in its card's
`description` (shown in its panel). Which of the edges are drawn, and where each is said, is canvas-digest's.

Where the scan has `cards`, a module's board holds its files as frames of the type File (`layout.stands`), each holding its
class cards (`methods` a line a row), and the calls are arrows from a row to a row (channel `calls`); a file that uses another
and never calls it has a `quiet` link to it. Without cards (a scanner that says none, a module that has none, a document past
NOTES_MOST or CALLS_MOST), files are notes in frames (`groups`, else by folder), and which file uses which is an edge, as heavy
as the names it uses (`layout.weight`).

Where `roles` say what kind of module each is, each role is a type built on Module and a color. A module's card is of its role's type, so
in its color, and what is drawn for the module, or for anything in it, on another board has the color too (`layout.look`): the lines
that come out of its card on the root, and, at the sides of a board that has to do with it, its frame and its lines. The root says which
color is which in a row of titled frames under the bands. What has no role is gray, and with no roles given nothing is colored by module.

Every node is keyed by the code, the same from commit to commit, and titled by what the code calls it:

    module:<name>            a module's card              module:<module>/<part>     a part's card (`folder_boards`)
    dir:<path>               a folder's frame             file:<path>                a file's frame, or its note
    class:<path>#<type>      a class card                 class:<path>#functions     the card of a file's free functions
    files:<path>             a folder drawn as one note   band:<title>               a band of the root
    type:<Title>             File, Folder, Module, a role board:Code types           the board that holds them
    legend:<n>:<Role>        a role's name in its color, under the bands

Two `index.ts` in two folders are both titled `index.ts`. The overrides are the arguments:

    drawing          what the drawing is called                                (str; else the runner's)
    bands            the root's bands, top to bottom                            [(title, [module])]
    purposes         a module's purpose                                         {module: text}
    folder_purposes  a part's purpose                                           {"<module>/<part>": text}
    folder_boards    the parts of a module that get boards of their own         {module: [folder, or a file without its ending]}
    groups           a board's frames                                           {board: [(title, [file], [subgroup])]}
    by_module        files whose arrows point at modules, not files             [(module, file)]
    layer_names      how a layer tag reads                                      {tag: name}
    roles            what kind of module each is                                [(title, words, color, [module])]

Whatever they leave out, or name that the code lacks, is worked out (derive.py) and said in the document's `warnings`; none stops
the run. A document of over NOTES_MOST file notes draws a folder's files as one note, the deepest folders first (see `collapse`).
`build` gives the Graph before it is finished, for a lens that changes the picture (moves a card, adds types and things of its own)."""
import collections, copy, os

from . import derive
from .builder import Graph
from .text import as_text, declares, file_text, mention, whole

SUBBOARD, FRAME, NOTE, CLASS = 'subboard', 'frame', 'sticky-note', 'class'
TYPES_BOARD = "board:Code types"
FILE, FOLDER, MODULE = "type:File", "type:Folder", "type:Module"
ARGUMENTS = ('drawing', 'bands', 'purposes', 'folder_purposes', 'folder_boards', 'groups', 'by_module', 'layer_names', 'roles')

MAX_WEIGHT = 4          # an edge's weight is the names its file uses of the other, up to this
# what a document may have, past which files are notes and, past NOTES_MOST of those, folders are: one query lists at most
# 10,000 titles, a monorepo has many thousands of files, and a draw places every arrow
NOTES_MOST = 4000       # files and class cards together
CALLS_MOST = 40000
LISTED_MOST = 300       # files a collapsed folder's note lists

NEUTRAL = "gray"        # what no role colors, where roles color the rest: the app's own color for a card would read as a role's

INTEGER = {"type": "integer"}
STRING = {"type": "string"}
# The types of a drawing, as (title, words, color, fields, formulas). A card's formulas count and add up what is under it:
# the Files, and the folders drawn as one note, which have no File inside. A File is the yellow a note is, so a file looks like one as
# a frame of class cards, as a note, and as a pill on another board.
TYPES = {
    FILE: ("File", "A file of the code: its path and how many lines it has.", "yellow", {"path": STRING, "lines": INTEGER}, {}),
    FOLDER: ("Folder", "A folder of the code drawn as one note: its path, how many files it has and how many lines they come to.",
             None, {"path": STRING, "files": INTEGER, "lines": INTEGER}, {}),
    MODULE: ("Module", "A module of the code, or a folder of one that has a board of its own: how many files it has and how many lines they come to.",
             "indigo", {}, {"files": "count({:is-a('File'):inside(:scope)}) + sum({:is-a('Folder'):inside(:scope)}.files)",
                            "lines": "sum({:is-a('File'):inside(:scope)}.lines) + sum({:is-a('Folder'):inside(:scope)}.lines)"}),
}


def digest(scan, repo=None, **overrides):
    """The document of the scan (a lenskit Scan). `repo` (a Repo, or a folder's path) is where the drawing's name comes from
    when the scan has no name for the code."""
    return build(scan, repo, **overrides).finish()


def build(scan, repo=None, **overrides):
    """The same document before it is finished: the `lenskit.Graph` that `digest` calls `finish()` on. A lens that changes the
    picture (types its files, moves a card into a frame of its own) does it here, on the nodes, and finishes it itself."""
    unknown = sorted(set(overrides) - set(ARGUMENTS))
    if unknown:
        raise TypeError(f"default.digest() has no argument {', '.join(unknown)}: its arguments are {', '.join(ARGUMENTS)}")
    name = getattr(repo, 'name', None) or (os.path.basename(os.path.abspath(repo)) if isinstance(repo, str) else None)
    return _Build(scan, name, overrides).build()


def type_key(title):
    """The key of a type's note."""
    return f"type:{title}"


def colored(color):
    """What a schema says so its type's shapes are that color: nothing for none."""
    return {'$color': {'const': color}} if color else {}


def look(color):
    """The hint that what is drawn for a node, and for all it holds, on other boards is that color: None for none."""
    return {'look': {'frame': {'color': color}, 'edge': {'color': color}}} if color else None


def collapse(files, most=NOTES_MOST):
    """Which files are drawn as one note of their folder, when there are more than `most`: folders (a module's, and the
    folders in it, a folder's own files, not its subfolders') of two files or more are collapsed one at a time, the deepest
    first, then the one with the most files, then by path, until at most `most` notes are left. Returns {folder: [file]},
    each folder (module, path in the module; "" the module's own) with its files in order; nothing when `files` fit."""
    if len(files) <= most:
        return {}
    folders = collections.defaultdict(list)
    for k in sorted(files):
        folders[(k[0], k[1].rpartition('/')[0])].append(k)
    depth = lambda f: f[1].count('/') + 1 if f[1] else 0
    order = sorted((f for f, ks in folders.items() if len(ks) >= 2), key=lambda f: (-depth(f), -len(folders[f]), f))
    notes, out = len(files), {}
    for f in order:
        if notes <= most:
            break
        out[f] = folders[f]
        notes -= len(folders[f]) - 1
    return out


class _Build:
    """One run of the default lens: the scan, the settled overrides, and the structure of the boards."""

    def __init__(self, scan, repo_name, overrides):
        self.scan = scan
        self.g = Graph()
        self.spec = derive.complete(overrides, scan, repo_name, self.g.warn)
        self.g.drawing = self.spec.DRAWING
        self.FILES, self.MODS, self.PROD, self.USES = scan.files, scan.modules, scan.production, scan.uses
        # the class cards, by their file, and the modules that have any: their files are frames that hold them
        self.cards = collections.defaultdict(list)
        cards, calls = len(scan.cards or ()), len(scan.calls)
        if cards and (len(self.FILES) + cards > NOTES_MOST or calls > CALLS_MOST):
            self.g.warn(f"files are drawn as notes, with no class cards: {len(self.FILES):,} files, {cards:,} cards and {calls:,} calls are more "
                        f"than the {NOTES_MOST:,} files and cards, and {CALLS_MOST:,} calls, a document may have")
        elif cards:
            for i, c in enumerate(scan.cards):
                self.cards[tuple(c['file'])].append((i, c))
        self.carded = {m for m, _ in self.cards}
        self.given_groups = 'groups' in overrides
        # A module's board holds its files, or, for a module in FOLDER_BOARDS, a card for each of those folders (each
        # a board of its own, named "<module>/<folder>") and the files outside them.
        self.BOARDS = {}             # a board's name: (its module, its folder or None)
        for m in self.PROD:
            self.BOARDS[m] = (m, None)
            for folder in sorted(self.spec.FOLDER_BOARDS.get(m, [])):      # a part before the parts in it
                self.BOARDS[f"{m}/{folder}"] = (m, folder)
        self.on_board = collections.defaultdict(list)
        for k in sorted(self.FILES):
            self.on_board[self.board_of(k)].append(k)
        # indexed once, so no board looks at every file, or every module, to find its own
        self.leaving = collections.defaultdict(collections.Counter)    # a folder board: the boards of its module its files use
        for a, b, _ in self.USES:
            if a[0] == b[0] and a in self.FILES and b in self.FILES:
                here, there = self.board_of(a), self.board_of(b)
                if here != there and self.BOARDS.get(here, (None,))[0] == a[0]:
                    self.leaving[here][there] += 1

    # ---- boards ----------------------------------------------------------------------------------------------

    def board_of(self, key):
        m, rel = key
        part = derive.part_of(rel, self.spec.FOLDER_BOARDS.get(m, ()))
        return f"{m}/{part}" if part else m

    def holder(self, board):
        """The board whose card holds a board's: the deepest part it is in, else its module's."""
        m, part = self.BOARDS[board]
        above = part.rpartition('/')[0]
        while above and above not in self.spec.FOLDER_BOARDS[m]:
            above = above.rpartition('/')[0]
        return f"{m}/{above}" if above else m

    def board_files(self, board):
        return list(self.on_board.get(board, []))

    def key_in(self, board, name):
        """A file of a board by its name in the groups: its path inside the board's folder (or module). None, and a
        warning, when the board has no such file."""
        m, folder = self.BOARDS[board]
        k = (m, f"{folder}/{name}" if folder else name)
        if k not in self.FILES and folder:      # the part that is one file
            k = (m, f"{folder.rpartition('/')[0]}/{name}".lstrip('/'))
        if k not in self.FILES:
            self.g.warn(f"groups name {name} on {board}, which has no such file: left out")
            return None
        if self.board_of(k) != board:
            self.g.warn(f"groups name {name} on {board}, but it is on {self.board_of(k)}'s board: left out of that frame")
            return None
        return k

    def free(self, key):
        """The key, else (a key two things came to) the key with a number after it."""
        if key not in self.g.by_key:
            return key
        n = 2
        while f"{key}#{n}" in self.g.by_key:
            n += 1
        return f"{key}#{n}"

    # ---- what a note says ------------------------------------------------------------------------------------

    def about_text(self, board, key):
        """What a board is, for its card's description: what it is, and for a part's board the boards it uses,
        each mentioned by its card's key (`key`: a board's name to its card's key). A module's imports aren't mentioned: they are
        the arrows between the cards, and a mention of each would crowd the card's mentions, which a hover shows (⌃⌥), with what
        its arrows already show."""
        spec, FILES, MODS = self.spec, self.FILES, self.MODS
        m, folder = self.BOARDS[board]
        if folder:
            uses = self.leaving.get(board, {})
            held = self.on_board.get(board, ())            # a file, only if it is all the board holds
            whole_file = len(held) == 1 and os.path.splitext(held[0][1])[0] == folder \
                and not any(self.BOARDS[b][0] == m and self.holder(b) == board for b in self.BOARDS if self.BOARDS[b][1])
            return f"{as_text(board)}: a {'file' if whole_file else 'folder'} of {mention(key[self.holder(board)])}\n{as_text(spec.FOLDER_PURPOSES.get(board, ''))}\n\n" + (
                'Uses ' + ' '.join(mention(key[u]) for u in sorted(uses)) if uses else 'Uses nothing else of its module')
        purpose = spec.PURPOSES.get(board, '')
        t = f"{as_text(board)}: {as_text(spec.LAYER_PHRASE[board])}" + (f"\n{as_text(purpose)}" if purpose else '')
        if board in spec.FOLDER_BOARDS:
            t += '\n\nIts parts are subboards here.'
        return t

    def folder_text(self, keys):
        """The note of a collapsed folder: each file with what it declares."""
        files = [self.FILES[k] for k in keys]
        lines = [whole(f"{f['rel'].rpartition('/')[2]}: {declares(f)}" if declares(f) else f['rel'].rpartition('/')[2]) for f in files[:LISTED_MOST]]
        if len(files) > LISTED_MOST:
            lines.append(f"+{len(files) - LISTED_MOST} more files")
        return '\n'.join(lines)

    # ---- the document ----------------------------------------------------------------------------------------

    def build(self):
        g, spec, FILES, MODS, PROD, USES = self.g, self.spec, self.FILES, self.MODS, self.PROD, self.USES
        BOARDS, board_of, board_files = self.BOARDS, self.board_of, self.board_files
        GROUPS, BY_MODULE = spec.GROUPS, spec.BY_MODULE

        # what the overrides name that isn't there: said, and passed over
        for board in GROUPS:
            if board not in BOARDS:
                g.warn(f"groups name a board the code lacks, passed over: {board}")
        for m, folders in spec.FOLDER_BOARDS.items():
            for folder in folders:
                if not board_files(f"{m}/{folder}"):
                    g.warn(f"folder_boards give {m}/{folder} a board, and it has no files")
        for k in sorted(BY_MODULE):
            if k not in FILES:
                g.warn(f"by_module names {k[0]}/{k[1]}, which the code lacks: passed over")

        # a document with too many file notes draws folders as one note (never one with cards: those are within NOTES_MOST)
        folders = {} if self.cards else collapse(FILES)
        rep = {k: ks[0] for ks in folders.values() for k in ks}         # a collapsed file: the first of its folder's, which stands for them
        notes = len(FILES) - sum(len(ks) - 1 for ks in folders.values())
        if folders:
            g.warn(f"{len(folders)} folders were collapsed, each into one note that lists its files ({len(FILES) - notes + len(folders)} files "
                   f"in {len(folders)} notes): a document may have at most {NOTES_MOST:,} file notes, and this one has {len(FILES):,} files")
            if notes > NOTES_MOST:
                g.warn(f"{notes:,} file notes are left, since no folder with two files is left to collapse")

        # the nodes, in the order the document lists them: the root's bands, each with the cards of its modules (a card's description
        # says what the module is), the folders' cards, then the frames and the notes
        card = {}                                              # a board's name: its card's node
        key = {board: f"module:{whole(board)}" for board in BOARDS}      # a board's name: its card's key (a module's name is its own; a folder board's is "<module>/<folder>")
        role = {m: (type_key(title), color) for title, _, color, mods in spec.ROLES for m in mods}      # a module: its role's type and color
        for rank, (band, mods) in enumerate(spec.BANDS):
            frame = g.node(self.free(f"band:{whole(band)}"), FRAME, {'title': whole(band)}, layout={'rank': rank})
            for m in mods:
                kind, color = role.get(m, (MODULE, None))
                card[m] = g.node(key[m], SUBBOARD, {'title': whole(m), 'description': self.about_text(m, key), 'is': [kind]}, in_=frame, layout=look(color))
        for board, (m, folder) in BOARDS.items():
            if folder:                                         # a part has its module's color, and isn't one of its role
                props = {'title': whole(folder.rpartition('/')[2]), 'description': self.about_text(board, key), 'is': [MODULE], **({'color': role[m][1]} if m in role else {})}
                card[board] = g.node(key[board], SUBBOARD, props, in_=card[self.holder(board)])

        frame_of = {}                                          # a file's frame
        said = []                                              # what is said of a frame once all are made

        def add_group(group, board, parent, trail):
            title, names, subs = group[:3]
            where = f"{trail}/{title}"
            frame = g.node(self.free(whole(group[3]) if len(group) > 3 else f"group:{whole(where)}"), FRAME, {'title': whole(title)}, in_=parent)
            for name in names:
                k = self.key_in(board, name)
                if k is None:
                    continue
                if k in frame_of:
                    said.append(lambda name=name, board=board, first=frame_of[k]:
                                g.warn(f"groups put {name} on {board} in two frames: it stays in \"{first['props']['title']}\""))
                    continue
                frame_of[k] = frame
            for sub in subs:
                add_group(sub, board, frame, where)

        for board in BOARDS:
            # where files are frames themselves, only a lens's own groups frame them
            groups = GROUPS.get(board) if self.given_groups or BOARDS[board][0] not in self.carded else None
            for group in groups or []:
                add_group(group, board, card[board], board)
            files = board_files(board)
            if groups:
                loose = [k for k in files if k not in frame_of]
                if loose:
                    # the files the groups don't name: in a frame of their own, never dropped
                    m, folder = BOARDS[board]
                    frame = g.node(self.free(derive.dir_key(derive.base(MODS[m], m), folder or '')), FRAME, {'title': whole(folder or m)}, in_=card[board])
                    for k in loose:
                        frame_of[k] = frame
                    said.append(lambda board=board, loose=loose, frame=frame:
                                g.warn(f"groups for {board} leave out {', '.join(k[1] for k in loose)}: they go in the frame \"{frame['props']['title']}\""))

        members = {ks[0]: ks for ks in folders.values()}
        note_of = {}
        self.card_of = {}                                      # a class card's node, by its place in the scan's cards
        for k in sorted(FILES):
            if k in rep and rep[k] != k:
                continue
            f = FILES[k]
            if k in members:
                frame = next((frame_of[j] for j in members[k] if j in frame_of), None)
                m, path = k[0], k[1].rpartition('/')[0]
                where = derive.dir_key(derive.base(MODS[m], m), path)[len('dir:'):]
                props = {'title': whole(f"{path.rpartition('/')[2] or m}/"), 'text': as_text(self.folder_text(members[k])), 'is': [FOLDER],
                         'fieldValues': {'path': as_text(whole(where)), 'files': len(members[k]), 'lines': sum(FILES[j]['lines'] for j in members[k])}}
                note_of[k] = g.node(self.free(f"files:{whole(where)}"), NOTE, props, in_=frame or card[board_of(k)])
            else:
                path = f.get('path') or f'{k[0]}/{k[1]}'
                props = {'title': whole(k[1].rpartition('/')[2]), 'is': [FILE], 'fieldValues': {'path': as_text(whole(path)), 'lines': f['lines']}}
                holder = frame_of.get(k) or card[board_of(k)]
                if k[0] in self.carded:
                    note_of[k] = g.node(self.free(f"file:{whole(path)}"), FRAME, props, in_=holder, layout={'stands': True})
                    self.add_cards(path, note_of[k], k)
                    continue
                text = as_text(file_text(f, self.scan.language, length=False))
                if text:
                    props['text'] = text
                note_of[k] = g.node(self.free(f"file:{whole(path)}"), NOTE, props, in_=holder)
        for say in said:
            say()

        # the types, on a board of their own, its card under every band (an "Other modules" too): notes among the bands would leave the
        # modules' cards, which the root is for, less of the window
        below = 1 + max((n.get('layout', {}).get('rank', -1) for n in g.nodes if n['kind'] == FRAME and 'in' not in n), default=-1)
        types = g.node(TYPES_BOARD, SUBBOARD, {'title': 'Code types', 'description': 'The types of everything drawn here.', **({'color': NEUTRAL} if spec.ROLES else {})},
                       layout={'rank': below})
        for kind, (title, words, color, fields, formulas) in TYPES.items():
            schema = {'type': 'object', 'properties': {**colored(NEUTRAL if kind != FILE and spec.ROLES else color), **fields}}
            props = {'title': title, 'text': words, 'schema': schema, **({'formulas': formulas} if formulas else {})}
            g.node(kind, NOTE, copy.deepcopy(props), in_=types)            # a copy: a lens that changes a type's nodes leaves TYPES as it was
        # the roles: each a type of Module, and its name in its color beside the types' card (what nothing joins stands in the order of its key)
        for i, (title, words, color, _) in enumerate(spec.ROLES):
            g.node(type_key(title), NOTE, {'title': title, 'text': words, 'is': [MODULE], 'schema': {'type': 'object', 'properties': colored(color)}}, in_=types)
            g.node(f"legend:{i:02}:{title}", FRAME, {'title': title, 'color': color}, layout={'rank': below})

        # the edges: a module's imports on the root, the calls between class cards, and which file uses which (a BY_MODULE file's
        # calls and uses point at the modules); the edges of the files of a collapsed folder are the folder note's, their weights
        # added up
        for m in PROD:
            for dep in MODS[m]['deps']:
                g.edge(card[m], card[dep])
        called, seen = set(), set()
        for (a, a_row), (b, b_row), _ in self.scan.calls if self.cards else ():
            a_file, b_file = tuple(self.scan.cards[a]['file']), tuple(self.scan.cards[b]['file'])
            called.add((a_file, b_file))
            to, to_row = self.card_of[b], b_row
            if a_file in BY_MODULE:
                if b_file[0] == a_file[0]:
                    continue
                to, to_row = card[b_file[0]], None
            edge = (self.card_of[a]['key'], a_row, to['key'], to_row)
            if edge not in seen:
                seen.add(edge)
                g.edge(self.card_of[a], to, {'channel': 'calls'}, from_row=a_row, to_row=to_row)
        by_module = collections.defaultdict(set)
        weights, quiet = {}, {}
        for a, b, names in USES:
            if a not in FILES or b not in FILES or a == b:
                continue
            if a in BY_MODULE:
                if b[0] != a[0]:
                    by_module[rep.get(a, a)].add(b[0])
                continue
            pair = (rep.get(a, a), rep.get(b, b))
            if pair[0] == pair[1]:
                continue
            if a[0] in self.carded and b[0] in self.carded:
                if (a, b) not in called:
                    quiet[pair] = True
                continue
            weights[pair] = min(MAX_WEIGHT, weights.get(pair, 0) + min(MAX_WEIGHT, max(1, len(names))))
        for (a, b), weight in weights.items():
            # a file that is a frame and one that is a note share no channel
            apart = (note_of[a]['kind'] == FRAME) != (note_of[b]['kind'] == FRAME)
            g.edge(note_of[a], note_of[b], {'channel': 'none'} if apart else None, layout={'weight': weight})
        for a, b in quiet:
            g.edge(note_of[a], note_of[b], layout={'quiet': True})
        for a in sorted(by_module):
            for m in sorted(by_module[a]):
                g.edge(note_of[a], card[m])
        return g

    def add_cards(self, path, frame, key):
        """A file's class cards, in its frame."""
        for i, c in self.cards.get(key, ()):
            methods = '\n'.join(whole(r['line']) for r in c['rows'])
            props = {'title': whole(c['title']), **({'methods': methods} if methods else {})}
            self.card_of[i] = self.g.node(self.free(f"class:{whole(path)}#{whole(c['name'] or 'functions')}"), CLASS, props, in_=frame)
