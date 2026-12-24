"""What a board says of a pull request, held against its case and its diff. No model is asked here.

A case (`cases/<id>.json`) says what a good board can't leave out, in the marks a board has:

    "must":   ["+ [refunds]", "~ cancel", "- refund_note", "+ POST /orders/{id}/refunds | RefundsService.create"]
    "arrows": ["+ POST /orders/{id}/refunds -> create | RefundsService", "- cancel -> [orders]"]
    "not":    ["log_cancel"]

`[…]` is a card, `orders.refund_note` a row of that card, anything else a row wherever it is; ` | ` parts the names one thing may go by, since a
board may say it its own way.
"""
from __future__ import annotations

import re

MARKS = {"+": "added", "-": "removed", "~": "modified"}
ROWS = {"table": ("columns", "rules"), "class": ("methods",), "api": ("endpoints",)}
KIT = {*ROWS, "database", "arrow", "reference", "subboard"}   # a reference is the pill an arrow goes to in place of a card far off
MOST_CARDS = 12   # on one board, a subboard among them
ONE_BOARD = 8   # as many cards in all have no need of subboards
LONG = 12   # a name this long is itself wherever it stands
SQL = {"and", "are", "check", "default", "delete", "exists", "for", "foreign", "from", "index", "key", "not", "null", "only", "primary", "references", "set",
       "status", "the", "unique", "when", "where", "with"}


class Board:
    """The kit's cards, rows and arrows of a board and of its subboards' boards, from what `canvas query '*'` answers."""

    def __init__(self, shapes):
        self.cards, self.rows, self.arrows, self.parts, self.others = [], [], [], [], []
        for shape in shapes:
            held, kind, on = shape.get("properties") or {}, shape["kind"], shape.get("board") or "root"
            if kind == "subboard":
                self.parts.append({"id": shape["id"], "name": shape.get("title") or "", "at": shape.get("at"), "board": on, "says": held.get("description") or ""})
            elif kind == "arrow":
                ends = shape.get("connection") or {}
                self.arrows.append({"board": on, "from": ends.get("from") or {}, "to": ends.get("to") or {}, "mark": held.get("diff"),
                                    "channel": held.get("channel") or "none", "text": held.get("text") or ""})
            elif kind in ROWS:
                card = {"kind": kind, "name": shape.get("title") or "", "mark": held.get("diff"), "at": shape.get("at"), "board": on, "rows": []}
                self.cards.append(card)
                under = ""
                for row in (row for key in ROWS[kind] for row in held.get(key) or []):
                    if "header" in row:
                        under = row["header"].rstrip("/")
                        continue
                    path = (under + (row.get("path") or "")).rstrip("/") or "/"   # as an arrow's end says it
                    name = f"{row.get('method', '')} {path}" if kind == "api" else row.get("name") or row.get("text") or ""
                    whole = card["mark"] if card["mark"] in ("added", "removed") else None
                    card["rows"].append({"name": name, "mark": row.get("diff") or whole or ("modified" if row.get("deprecated") else None),
                                         "card": card, "was": row.get("was"), "rule": "text" in row, "whole": whole is not None, "says": said(row)})
                self.rows += card["rows"]
            elif kind not in KIT:
                self.others.append(kind)

    def boards(self):
        """The board, then each subboard's: its name (none for the first), its cards and the subboards on it."""
        return [(name, [card for card in self.cards if card["board"] == board], [part for part in self.parts if part["board"] == board], board)
                for name, board in [(None, "root"), *((part["name"], part["id"]) for part in self.parts)]]

    def lines(self):
        """The board as a few lines of text, for a judge and for a reader of the results, a subboard's after it."""
        return [line for name, cards, parts, board in self.boards()
                for line in ([f"On the subboard {name}:"] if name is not None else []) + self._lines(cards, parts, [arrow for arrow in self.arrows if arrow["board"] == board])]

    def _lines(self, cards, parts, arrows):
        sign = {mark: sign for sign, mark in MARKS.items()}
        lines = [f"  subboard {part['name']}" + (f": {part['says']}" if part["says"] else "") for part in parts]
        for card in cards:
            lines.append(f"{sign.get(card['mark'], ' ')} {card['kind']} {card['name']}")
            lines += [f"    {sign.get(row['mark'], ' ')} {row['name']}" + (f"   (was: {row['was']})" if row["was"] else "") for row in card["rows"]]
        for arrow in arrows:
            ends = [".".join(filter(None, (arrow[end].get("title"), arrow[end].get("row")))) or "?" for end in ("from", "to")]
            lines.append(f"{sign.get(arrow['mark'], ' ')} {ends[0]} -> {ends[1]}" + (f" ({arrow['channel']})" if arrow["channel"] != "none" else "")
                         + (f" \"{arrow['text']}\"" if arrow["text"] else ""))
        return lines


def said(row):
    """The words a row says it takes and gives: a body, a response, arguments, what it returns."""
    words = []

    def read(what):
        for held in what.values() if isinstance(what, dict) else what if isinstance(what, list) else ():
            words.append(held) if isinstance(held, str) else read(held)

    read([row.get(key) for key in ("parameters", "body", "responses", "arguments", "returns")])
    return {plain(word) for word in re.findall(r"\w+", " ".join(words))}


class Diff:
    """The words of a diff's added lines, of its removed ones, and of all of it. `whole(side, path)` gives a file as it was
    ("before") or is ("after"): what changed is also what a changed line stands under, however far below its name."""

    def __init__(self, text, whole=lambda side, path: ""):
        self.sides, files, at = {"added": [], "removed": [], "modified": [text]}, {}, None
        for line in text.split("\n"):
            side, mark = ("after", "added") if line.startswith("+") else ("before", "removed") if line.startswith("-") else (None, None)
            hunk = re.match(r"@@ -(\d+)(?:,\d+)? \+(\d+)", line)
            if line.startswith("diff --git "):
                files, at = {}, None
            elif hunk:
                if not at and len(files) == 1:   # a file made or deleted: its name is one too
                    self.sides["added" if "after" in files else "removed"] += [name for name, _ in files.values()]
                at, least = {"before": int(hunk[1]) - 1, "after": int(hunk[2]) - 1}, None
            elif not at:
                moved, named = re.match(r"rename (from|to) (.+)", line), re.match(r"(?:---|\+\+\+) [ab]/(.+)", line)
                if moved:
                    self.sides["removed" if moved[1] == "from" else "added"].append(moved[2])
                elif named:
                    files[side] = named[1], whole(side, named[1]).split("\n")
            elif side:
                self.sides[mark].append(line[1:])
                if line[1:].strip() and (least is None or indent(line[1:]) < least):   # the rest of a run stands under the same
                    least = indent(line[1:])
                    self.sides["modified"] += over(files[side][1] if side in files else [], at[side], least)
                at[side] += 1
            elif line.startswith(" "):
                at, least = {side: number + 1 for side, number in at.items()}, None
        self.sides = {side: plain("\n".join(lines)) for side, lines in self.sides.items()}

    def has(self, name, mark, several=False, was=None):
        """Whether the diff has a name on the side its mark says, or anywhere for one that changed. A name of `several` words (a
        rule, a card called by a phrase) is there when half of them are. None when it can't be told: what an endpoint gives back,
        or a row that shows what it `was`, may have changed in a file that never names it."""
        words = [plain(word) for word in (re.findall(r"[A-Za-z_][A-Za-z0-9_]{2,}", name) if several else [own(name)]) if word.lower() not in SQL and plain(word)]
        if not words:
            return None
        found = sum(any(form in self.sides[mark] for form in forms(word)) for word in words) * 2 >= len(words)
        return None if not found and mark == "modified" and (was or is_endpoint(name)) else found


def indent(line):
    return len(line) - len(line.lstrip())


def over(lines, at, depth):
    """The lines that line `at` of a file stands under, by how far in each begins: its method's first line, its class's."""
    found, closing = [], False
    for line in reversed(lines[:at]):
        if line.strip() and (indent(line) < depth or closing and indent(line) == depth):
            found.append(line)
            depth, closing = indent(line), line.lstrip()[0] in ")]}"   # `): string {` ends what a line further up began
        if not depth and not closing:
            break
    return found


def plain(name):
    """A name as it's compared: `is_pinned`, `isPinned` and `is-pinned` are one."""
    return re.sub(r"[^a-z0-9\n]", "", name.lower())


def forms(word):
    """What the code may say for a name: a framework makes `order_id` of `references :order`, and two columns of `timestamps`."""
    return [word] + ([word[:-2]] if word.endswith("id") and len(word) > 4 else []) + (["timestamps"] if word in ("createdat", "updatedat") else [])


def own(name):
    """The part of a name that's its own: a path's last fixed step, a method's name without its class and arguments."""
    if is_endpoint(name):
        return next((step for step in reversed(steps(name)[1]) if step != "{}"), "")
    return re.split(r"::|[.#/\s]", re.sub(r"\(.*", "", name, flags=re.S).strip())[-1]


def before(name):
    """What a row's name says before its own, as a card for all of a router has them: `rule` of `rule.create`."""
    return "" if is_endpoint(name) else re.sub(r"\(.*", "", name, flags=re.S).strip().rpartition(".")[0]


def title(name):
    """A card's own name: without its module, its file's ending, what kind of thing it is, or what's said of it in brackets. One of
    several words is all of them: "Closed to the orders" isn't `orders`."""
    kinds = r"type|table|class|enum|input|interface|model|module|component"
    name = re.sub(r"\(.*?\)|\.(vue|tsx?|jsx?|rb|py|go|swift|ya?ml|json)$", "", name).strip()
    return re.split(r"::|[.#/]", re.sub(rf"^({kinds})\s+|\s+({kinds})$", "", name, flags=re.I))[-1].strip()


def is_endpoint(name):
    return bool(re.match(r"(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)\s", name))


def steps(endpoint):
    method, _, path = endpoint.partition(" ")
    path = re.sub(r"\{[^}]*\}|:[A-Za-z_]+|\[[^\]]*\]|<[^>]*>", "{}", path.strip().split("?")[0].split(" ")[0])
    path = re.sub(r"^/?(api/)?(v\d+(-\w+)?/)?", "", path.lower())   # where every one of an API's paths begins says nothing of one
    return method, [step for step in path.split("/") if step]


def same(board, case):
    """Whether a row of the board goes by a name of the case. A path may be written from any of its steps on."""
    if is_endpoint(board) or is_endpoint(case):
        if not (is_endpoint(board) and is_endpoint(case)):
            return False
        (method, a), (other, b) = steps(board), steps(case)
        short = min(len(a), len(b))
        return method == other and short > 0 and a[-short:] == b[-short:] and (short > 1 or len(a) == len(b))
    return alike(own(board), own(case), board) and agree(board, case)


def same_card(board, case):
    return alike(title(board), title(case), board) and agree(board, case)


def agree(board, case):
    """Whether two names could be one by the modules they say, which either may leave out: `Invoices::SyncService` isn't `Refunds::SyncService`."""
    a, b = ([plain(module) for module in re.sub(r"\(.*", "", name, flags=re.S).split("::")[:-1]] for name in (board, case))
    within = lambda some, rest: all(module in rest for module in some)   # `rest` is walked once, so in order
    return within(a, iter(b)) or within(b, iter(a))


def listed(row, case):
    """Whether a row is a class, a job or a component the case has as a card: one card may list several, `RefundJob(order)` or
    `RefundJob.perform` a row. A row in small letters, `refund.create`, is no more than a method's."""
    return not is_endpoint(row) and agree(row, case) and any(name[:1].isupper() and plain(name) == plain(title(case)) for name in (own(row), title(before(row))))


def alike(name, wanted, whole):
    name, wanted = plain(name), plain(wanted)
    return wanted != "" and (name == wanted or len(wanted) >= LONG and wanted in plain(whole))   # `RefundJob.perform` is a row for RefundJob


class Wanted:
    """One line of a case: its mark, and the names it may go by, `[card]` or a row."""

    def __init__(self, line):
        self.line, self.mark = line, MARKS[line[0]]
        self.names = [name.strip() for name in line[1:].split(" | ")]

    def on(self, board):
        """The marks the board gives it, under any of its names: none when it isn't there."""
        marks = []
        for name in self.names:
            if name.startswith("["):
                for card in board.cards:
                    if same_card(card["name"], name[1:-1]):   # one that stays is changed where any of its rows is
                        marks.append(card["mark"] or ("modified" if self.mark == "modified" and any(row["mark"] for row in card["rows"]) else None))
                marks += [row["mark"] for row in board.rows if row["card"]["kind"] == "class" and listed(row["name"], name[1:-1])]
                continue
            card, _, row = name.rpartition(".") if not is_endpoint(name) else ("", "", name)
            rows = [held for held in board.rows if not card or same_card(held["card"]["name"], card) or same_card(before(held["name"]), card)]
            marks += [held["mark"] for held in rows if (plain(own(row)) in plain(held["name"]) if held["rule"] else same(held["name"], row))]
            for held in rows:   # a value a status may have now, or no longer, is in what its rule says and said
                if held["rule"] and held["was"] and plain(own(row)):
                    now, then = (plain(own(row)) in plain(text) for text in (held["name"], held["was"]))
                    marks += ["added"] * (now and not then) + ["removed"] * (then and not now)
            if not card and row[:1].isupper() and not is_endpoint(row):   # a type is there where a row says it now takes or gives it
                marks += ["added" for held in rows if held["mark"] in ("added", "modified") and plain(row) in held["says"] and plain(row) not in plain(held["was"] or "")]
        return marks

    def met(self, board):
        marks = self.on(board)
        # What changed may be said as the old line taken out and the new one put in.
        return self.mark in marks or self.mark == "modified" and {"added", "removed"} <= set(marks)


def end_is(end, names):
    card, row = end.get("title") or "", end.get("row") or ""
    return any(same_card(card, name[1:-1]) or listed(row, name[1:-1]) if name.startswith("[") else same(row, name) or same_card(card, name) for name in names)


def arrow_met(line, board):
    """Whether an arrow of the case is on the board, between the same two things, cut where the case says it's cut."""
    cut = line.startswith("- ")
    ends = [[name.strip() for name in side.split(" | ")] for side in line[2:].split(" -> ")]
    rows = {(row["card"]["name"], row["name"]): row["mark"] for row in board.rows}
    cards = {card["name"]: card["mark"] for card in board.cards}

    def removed(arrow):
        marks = [arrow["mark"]] + [mark for end in ("from", "to") for mark in (cards.get(arrow[end].get("title")), rows.get((arrow[end].get("title"), arrow[end].get("row"))))]
        return "removed" in marks

    def starts(end):
        """An arrow from a class as a whole is every row's of it: a card that lists callers has one for them all."""
        listed = [] if end.get("row") else [row for row in board.rows if row["card"]["kind"] == "class" and row["card"]["name"] == end.get("title")]
        return [end, *({"row": row["name"]} for row in listed)]

    def lands(end, text):
        """An arrow into a part goes to its subboard: what it reaches in there is what its words name."""
        words, parts = {plain(word) for word in re.split(r"[\s.,:()/#]+", text)}, [part["id"] for part in board.parts if part["name"] == end.get("title")]
        cards = [card for card in board.cards if card["board"] in parts]
        return [end, *({"title": card["name"]} for card in cards if plain(title(card["name"])) in words),
                *({"row": row["name"]} for card in cards for row in card["rows"] if plain(own(row["name"])) in words)]

    return any(any(end_is(end, ends[0]) for end in starts(arrow["from"])) and any(end_is(end, ends[1]) for end in lands(arrow["to"], arrow["text"])) and removed(arrow) == cut
               for arrow in board.arrows)


def share(met, of):
    return met / of if of else 1.0


def grade(case, shapes, diff, flagged=0):
    """The grades that need no model: [{name, score, passed, explanation}]."""
    board = Board(shapes)
    if not case["draws"]:
        return [{"name": "nothing_drawn", "score": float(not shapes), "passed": not shapes,
                 "explanation": "The pull request changes no contract, and nothing is drawn." if not shapes else f"Nothing should be drawn. Drawn:\n" + "\n".join(board.lines())}]
    grades = []

    def add(name, score, passed, explanation):
        grades.append({"name": name, "score": round(score, 3), "passed": passed, "explanation": explanation})

    wanted = [Wanted(line) for line in case["must"]]
    missing = [f"{want.line}" + (f"   (marked {', '.join(sorted({mark or 'nothing' for mark in want.on(board)}))})" if want.on(board) else "   (not there)")
               for want in wanted if not want.met(board)]
    score = share(len(wanted) - len(missing), len(wanted))
    add("contracts", score, score >= 0.8, f"{len(wanted) - len(missing)} of {len(wanted)} there, marked right." + "".join(f"\n{line}" for line in missing))

    marked = [(row["name"], row["mark"], row["rule"], row["was"]) for row in board.rows if row["mark"] and not (row["whole"] and row["rule"])]
    marked += [(title(card["name"]), card["mark"], " " in title(card["name"])) for card in board.cards if card["mark"]]
    wrong = [f"{mark} {name}: the diff has it on no such line" for name, mark, *more in marked if diff.has(name, mark, *more) is False]
    private = [f"{row['name']}: private, or no part of the change" for row in board.rows if row["mark"] and plain(own(row["name"])) in {plain(name) for name in case.get("not", [])}]
    score = max(0.0, 1 - share(len(wrong) + len(private), len(marked))) if marked else 0.0
    add("marks", score, score >= 0.95 and not private, f"{len(marked)} marks, {len(wrong) + len(private)} wrong." + "".join(f"\n{line}" for line in wrong + private))

    missing = [line for line in case.get("arrows", []) if not arrow_met(line, board)]
    if case.get("arrows"):
        score = share(len(case["arrows"]) - len(missing), len(case["arrows"]))
        add("arrows", score, score >= 0.6, f"{len(case['arrows']) - len(missing)} of {len(case['arrows'])} there." + "".join(f"\n{line}" for line in missing))

    untidy = [f"a {kind}" for kind in board.others]
    if board.parts and len(board.cards) <= ONE_BOARD:
        untidy.append(f"subboards for {len(board.cards)} cards in all, which one board holds")
    if flagged:
        untidy.append(f"{flagged} shapes with an error or a warning")
    for name, cards, parts, _ in board.boards():
        here, where = cards + parts, f" on {name}" if name is not None else ""
        if name is not None and not here:
            untidy.append(f"nothing{where}")
        if len(here) > MOST_CARDS:
            untidy.append(f"{len(here)} cards{where}, over {MOST_CARDS}")
        untidy += [f"{a['name']} and {b['name']} overlap{where}" for number, a in enumerate(here) for b in here[number + 1:] if overlap(a["at"], b["at"])]
    add("tidy", 0.0 if untidy else 1.0, not untidy, "; ".join(untidy) or f"{len(board.cards)} cards and {len(board.arrows)} arrows"
        + (f" on {len(board.parts) + 1} boards" if board.parts else "") + ", nothing else.")
    return grades


def overlap(a, b):
    if not a or not b:
        return False
    return all(a[0][axis] < b[0][axis] + b[1][axis] and b[0][axis] < a[0][axis] + a[1][axis] for axis in (0, 1))
