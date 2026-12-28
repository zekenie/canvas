"""The pretend `canvas`: the `github` commands as the app answers them, over the made-up board, and enough of `draw` and `query` for what the
stories ask. A shape is a dictionary; nothing is placed, so there are no positions and `capture` has no screen."""
import copy
import json
import re

import github

KINDS = ["sticky-note", "frame", "subboard", "table", "api", "class", "database", "state", "type", "reference", "github-search", *github.CARDS]
ROW_KEYS = ("columns", "endpoints", "methods")
TEXT = r'"(?:\\.|[^"\\])*"'
NAME = rf"(?:{TEXT}|#[0-9A-Fa-f-]+)"
PATH = rf"{NAME}(?:\s*>\s*{TEXT})*"
HELP = """canvas github [--card ID]... [--plate] [--watching ID --every MINUTES]
canvas github add NAME... [--to GROUP]      NAME: "acme/shop#431", "acme/shop#447 stack", "acme/shop"
canvas github search "SEARCH"               GitHub's own words
canvas github clear [--in GROUP]
canvas github allow rerun [--repo O/R] [--no | --pause | --forget]
canvas github allow land --card ID (--at "TOKEN TOKEN" | --no | --pause | --forget)
canvas github unwatch --card ID
canvas highlight WHAT... [--style marker|pointer|lift] [--say WORDS] · canvas highlight --off
canvas draw [-] [--dry-run] [--drawing NAME] · canvas query QUERY · canvas kinds · canvas status · canvas boards"""


class Refused(Exception):
    def __init__(self, reason, message, hint=None):
        super().__init__(message)
        self.body = {"error": {"reason": reason, "message": message, **({"hint": hint} if hint else {})}}


def take(words, name):
    """The value of a flag, taken out of the words, else None."""
    for index, word in enumerate(words):
        if word == name and index + 1 < len(words):
            value = words[index + 1]
            del words[index:index + 2]
            return value
        if word.startswith(name + "="):
            del words[index]
            return word[len(name) + 1:]
    return None


def flag(words, name):
    if name in words:
        words.remove(name)
        return True
    return False


def find(world, name, kind=None):
    """A shape by its id or its title, without case."""
    if name.startswith("#"):
        return next((s for s in world["board"] if s["id"].lower() == name.lower()), None)
    title = json.loads(name) if name.startswith('"') else name
    return next((s for s in world["board"]
                 if (s.get("title") or "").lower() == title.lower() and (not kind or s["kind"] == kind)), None)


def card(world, words):
    given = take(words, "--card")
    found = find(world, given) if given else None
    if not found or found["kind"] not in github.CARDS:
        raise Refused("unknown_id", f"no card has the id {given}", "canvas github says each card's")
    return found


def new_id(world):
    world["shapes"] += 1
    text = github.pretend_commit(f"shape {world['shapes']}").upper()
    return f"#{text[:8]}-{text[8:12]}-4{text[13:16]}-A{text[17:20]}-{text[20:32]}"


# canvas draw -------------------------------------------------------------------------------------------------------

def delete(world, name, line):
    shape = find(world, name)
    if not shape:
        raise Refused("unknown_title", f"line {line}: nothing is called {name}")
    world["board"].remove(shape)
    world["edges"] = [e for e in world["edges"] if shape["id"] not in (e["from"], e["to"])]
    for other in world["board"]:
        if other.get("in") == shape["id"]:
            other.pop("in")
    if shape["by"] == "person":
        world["lost"].append(shape.get("title") or shape.get("text") or shape["kind"])
    if shape["kind"] == "pull-request" and world["pulls"][shape["title"]]["state"] == "open":
        world["removed"].append({"name": shape["title"], "at": world["now"]})
    return {"line": line, "did": "deleted", "kind": shape["kind"], "title": shape.get("title")}


def connect(world, match, line):
    ends = []
    for path in (match[1], match[4]):
        name = re.split(r"\s*>\s*", path)[-1]
        shape = find(world, name)
        if not shape:
            raise Refused("unknown_title", f"line {line}: nothing is called {name}")
        ends.append(shape["id"])
    world["edges"].append({"from": ends[0], "to": ends[1], "by": "agent"})
    return {"line": line, "did": "connected", "kind": "edge"}


def attributes(rest):
    found = {}
    for key, value in re.findall(rf"(\w+):\s*({TEXT}|[^\s()]+)", rest):
        if key not in ("gap", "size"):
            found[key] = json.loads(value) if value.startswith('"') else None if value == "null" else value
    return found


def check(kind, given, line):
    """What a card or a group refuses."""
    if "headline" in given:
        raise Refused("read_only", f"line {line}: headline is filled in by the app")
    if given.get("says") and len(given["says"]) > 48:
        raise Refused("invalid_value", f"line {line}: says is {len(given['says'])} characters; a card has room for 48")
    about = given.get("saysAbout")
    if about and not re.fullmatch(rf"{github.ABOUT}(?: {github.ABOUT}){{0,2}}", about):
        raise Refused("invalid_value", f"line {line}: saysAbout is not a token", "Copy the card's `about` from canvas github")
    if given.get("asks") and not re.fullmatch(r"(reviews|mine) for [\w-]+", given["asks"]):
        raise Refused("invalid_value", f'line {line}: asks is "reviews for <login>" or "mine for <login>"')
    if kind == "frame" and any(key in given for key in ("says", "drawn")):
        raise Refused("unknown_attribute", f"line {line}: a frame has no such key")


def make(world, kind, title, line):
    """A new shape; a card's name is checked against GitHub."""
    shape = {"id": new_id(world), "kind": kind, "title": title, "by": "agent"}
    if kind == "pull-request":
        one = github.pull(world, title or "")
        if not one:
            raise Refused("invalid_value", f"line {line}: GitHub has no {title}, or you can't see it")
        shape["title"] = one["name"]
    elif kind == "stack":
        of = str(title).lower().replace(" stack", "")
        key = github.stack_of(world, of)
        if not key:
            raise Refused("invalid_value", f"line {line}: {title} is in no stack")
        shape.update(of=key, title=key + " stack")
    elif kind == "repository" and title not in world["repos"]:
        raise Refused("invalid_value", f"line {line}: GitHub has no {title}, or you can't see it")
    world["board"].append(shape)
    return shape


def statement(world, text, line, drawing):
    removing = re.match(rf"delete ({PATH})$", text)
    if removing:
        return delete(world, re.split(r"\s*>\s*", removing[1])[-1], line)
    if text.startswith("delete "):
        return {"line": line, "did": "deleted", "kind": "row or edge"}
    edge = re.match(rf"edge\s+({PATH})(\.(?:{TEXT}|\w+))?\s*(<->|->|<-)\s*({PATH})(\.(?:{TEXT}|\w+))?(.*)$", text)
    if edge:
        return connect(world, edge, line)
    match = re.match(rf"([a-z][a-z-]*)\s*({PATH})?(.*)$", text)
    if not match:
        raise Refused("syntax", f"line {line}: can't read {text!r}")
    kind, path, rest = match[1], match[2], match[3]
    if kind not in KINDS:
        raise Refused("unknown_kind", f"line {line}: there is no kind called {kind}", "canvas kinds")
    given = attributes(rest)
    check(kind, given, line)
    held = re.search(rf"\bin\s+({NAME})", re.sub(rf"\w+:\s*{TEXT}", "", rest))
    parts = re.split(r"\s*>\s*", path) if path else []
    container = find(world, held[1]) if held else find(world, parts[-2]) if len(parts) > 1 else None
    if (held or len(parts) > 1) and not container:
        raise Refused("unknown_title", f"line {line}: nothing is called {held[1] if held else parts[-2]}", "Draw it first")
    leaf = parts[-1] if parts else None
    shape = find(world, leaf, None if leaf.startswith("#") else kind) if leaf else None
    if leaf and leaf.startswith("#") and not shape:
        raise Refused("unknown_id", f"line {line}: no shape has the id {leaf}")
    if shape and shape["kind"] != kind:
        raise Refused("wrong_kind", f"line {line}: {leaf} is a {shape['kind']}")
    if shape and len(parts) > 1 and shape.get("in") != container["id"]:
        shape = None
    made = shape is None
    if made:
        if kind in github.CARDS and not leaf:
            raise Refused("needs_name", f"line {line}: a {kind} is named by what it is")
        shape = make(world, kind, json.loads(leaf) if leaf else None, line)
        if container:
            shape["in"] = container["id"]
        if drawing:
            shape["drawing"] = drawing
    changed = False
    for key, value in given.items():
        if value is None:
            changed |= shape.pop(key, None) is not None
        elif shape.get(key) != value:
            shape[key] = shape[key] + "\n" + value if key in ROW_KEYS and shape.get(key) else value
            changed = True
    did = "created" if made else "updated" if changed else "unchanged"
    return {"line": line, "did": did, "kind": kind, "title": shape.get("title"), "id": shape["id"]}


def draw(world, script, drawing=None):
    """Applies a script in one step, or not at all."""
    after = copy.deepcopy(world)
    changes = [statement(after, line.strip(), index, drawing)
               for index, line in enumerate(script.split("\n"), 1) if line.strip() and not line.strip().startswith("//")]
    world.clear()
    world.update(after)
    return changes


# canvas github -----------------------------------------------------------------------------------------------------

def add(world, words):
    to = take(words, "--to")
    group = find(world, to) if to else None
    if to and not group:
        raise Refused("unknown_title", f"nothing is called {to}")
    if not words or len(words) > 10:
        raise Refused("usage", "canvas github add takes one to ten names")
    lines = []
    for name in words:
        name = re.sub(r"^https://github.com/([\w.-]+/[\w.-]+)/pull/(\d+).*$", r"\1#\2", name)
        kind = "stack" if name.endswith(" stack") else "repository" if "#" not in name else "pull-request"
        lines.append(f'{kind} "{name}"' + (f" in {group['id']}" if group else ""))
        world["removed"] = [e for e in world["removed"] if e["name"] != name.lower()]
    changes = draw(world, "\n".join(lines))
    added = []
    for change in changes:
        shape = find(world, change["id"])
        added.append({"did": "added" if change["did"] == "created" else "was there already", "id": shape["id"], "kind": shape["kind"],
                      "name": shape["title"], "in": github.title_of(world, shape.get("in"))})
    return {"added": added}


def clear(world, words):
    inside = take(words, "--in")
    group = find(world, inside) if inside else None
    cleared, kept = [], []
    for shape in list(world["board"]):
        if shape["kind"] not in ("pull-request", "stack") or (group and shape.get("in") != group["id"]):
            continue
        verdict = github.clearable(world, shape)
        if verdict is True:
            world["board"] = [s for s in world["board"] if s is not shape and s.get("in") != shape["id"]]
            cleared.append(shape["title"])
        elif verdict:
            kept.append({"name": shape["title"], "why": verdict["no"], "id": shape["id"]})
    return {"cleared": cleared, "kept": kept}


def allow(world, words):
    what = words.pop(0) if words else ""
    say = next((said for said, word in (("no", "--no"), ("paused", "--pause"), ("forget", "--forget")) if flag(words, word)), "yes")
    if what == "rerun":
        repo = take(words, "--repo")
        for name in [repo] if repo else github.may_rerun(world):
            if say == "forget":
                world["allowed"]["rerun"].pop(name, None)
            else:
                world["allowed"]["rerun"][name] = say
        return {"mayRerun": github.may_rerun(world)}
    if what != "land":
        raise Refused("usage", "canvas github allow rerun|land")
    shape = card(world, words)
    at = take(words, "--at")
    opened = [one for one in github.rows(world, shape) if one["state"] == "open"]
    if say == "yes":
        if at is None:
            raise Refused("usage", 'a yes names the commits it covers: --at "TOKEN TOKEN"')
        named = {token.split(";")[0] for token in at.split()}
        for one in opened:
            now = github.token(one)
            if now.split(";")[0] not in named:
                raise Refused("changed_since", f"#{one['number']} is at {now} now, or was left out", "Read again and tell them what's new")
        world["allowed"]["land"][shape["id"]] = {"say": "yes", "commits": {one["name"]: one["head"] for one in opened}}
    elif say == "forget":
        world["allowed"]["land"].pop(shape["id"], None)
    else:
        world["allowed"]["land"][shape["id"]] = {"say": say, "commits": {}}
    answer = {"yes": "yes", "no": "no", "paused": "paused", "forget": "never asked"}[say]
    return {"card": shape["id"], "mayLand": answer, "commits": [f"#{one['number']} at {one['head'][:7]}" for one in opened] if say == "yes" else []}


def quiet(value):
    """A read without what changes by the clock alone."""
    if isinstance(value, dict):
        return {key: quiet(item) for key, item in value.items() if key not in ("since", "asOf", "watching")}
    return [quiet(item) for item in value] if isinstance(value, list) else value


def search(world, words):
    """The pull requests a search finds: whose, in which repository or owner, how they stand and the words in their titles. There are no issues here,
    and any other qualifier is one this GitHub can't read, which finds nothing."""
    if not words or not words[0].strip():
        raise Refused("invalid_value", "a search is some words, 512 letters at most, or a link to a page of github.com with a search on it")
    found = list(world["pulls"].values())
    for word in words[0].replace("(", " ").replace(")", " ").split():
        name, _, value = word.lower().partition(":")
        value = github.ME if value == "@me" else value
        keep = {"is": lambda one: value in ("pr", one["state"]) or (value == "draft" and one.get("draft")), "state": lambda one: one["state"] == value,
                "repo": lambda one: one["repo"] == value, "org": lambda one: one["repo"].startswith(value + "/"),
                "author": lambda one: one["author"] == value, "sort": lambda one: True,
                "review-requested": lambda one: any(asked["who"] == value for asked in one["asked"])}.get(name if value else "")
        if value and not keep:
            found = []
        elif keep:
            found = [one for one in found if keep(one)]
        else:
            found = [one for one in found if name in (one["title"] + " " + one.get("body", "")).lower()]
    cards = {shape.get("title"): shape["id"] for shape in world["board"] if shape["kind"] == "pull-request"}
    rows = []
    for one in found[:50]:
        called = f"{one['repo']}#{one['number']}"
        rows.append({"name": called, "is": "pull request", "title": one["title"], "state": "draft" if one.get("draft") and one["state"] == "open" else one["state"],
                     **({"card": cards[called]} if called in cards else {})})
    return {"asOf": github.stamp(world["now"]), "stale": False, "search": words[0], "count": len(found), "found": rows}


def github_command(world, words):
    verb = words[0] if words and not words[0].startswith("-") else None
    if verb:
        words.pop(0)
    if verb == "add":
        return add(world, words)
    if verb == "search":
        return search(world, words)
    if verb == "clear":
        return clear(world, words)
    if verb == "allow":
        return allow(world, words)
    if verb == "unwatch":
        world["watching"].pop(card(world, words)["id"], None)
        return {"watching": False}
    if verb:
        raise Refused("usage", f"canvas github has no {verb}")
    watched, every = take(words, "--watching"), take(words, "--every")
    with_plate = flag(words, "--plate")
    only = []
    while "--card" in words:
        only.append(card(world, words)["id"])
    if not watched:
        return github.read(world, only, with_plate)
    shape = find(world, watched)
    if not shape:
        raise Refused("unknown_id", f"no card has the id {watched}")
    world["watching"][shape["id"]] = {"last": github.stamp(world["now"]), "everyMinutes": int(re.sub(r"\D", "", every or "") or 5)}
    answer = github.read(world, [shape["id"]])
    seen = json.dumps(quiet(answer), sort_keys=True)
    # A yes to landing is told until it's used.
    if world["seen"].get(shape["id"]) == seen and "number" not in (answer["cards"][0].get("land") or {}):
        return {"nothing new": True}
    world["seen"][shape["id"]] = seen
    return answer


# Everything else ---------------------------------------------------------------------------------------------------

def query(world, text):
    kinds = [kind for kind in KINDS if re.search(rf"(?<![\w-]){kind}(?![\w-])", text)]
    title = re.search(r'title\s*=\s*"([^"]*)"', text)
    matches = []
    for shape in world["board"]:
        if (kinds and shape["kind"] not in kinds) or (":selected" in text and not shape.get("selected")):
            continue
        if title and (shape.get("title") or "").lower() != title[1].lower():
            continue
        match = {key: value for key, value in shape.items() if key not in ("by", "of", "drawing")}
        if shape.get("in"):
            match["in"] = github.title_of(world, shape["in"])
        matches.append(match)
    edges = [{"from": github.title_of(world, e["from"]), "to": github.title_of(world, e["to"])} for e in world["edges"]]
    return {"matches": matches, "edges": edges}


def highlight(world, words):
    """Something pointed out to the person; `pointed` keeps what was, for the marks."""
    style, said = take(words, "--style") or "marker", take(words, "--say")
    for way in ("--upstream", "--downstream"):
        take(words, way)
    if style not in ("marker", "pointer", "lift"):
        raise Refused("invalid_params", f"--style takes marker, pointer or lift, not {style}")
    here = {"id": 1, "name": world["boardName"]}
    if flag(words, "--off"):
        return {"board": here, "highlighted": []}
    if not words:
        raise Refused("invalid_params", "say what to highlight", "a shape's title, or --off to take down what is highlighted")
    shapes = []
    for name in words:
        spelled = re.fullmatch(rf"({PATH})(?:\.(.+))?", name)  # a path, and maybe a row of what's at its end
        shape = find(world, re.split(r"\s*>\s*", spelled[1])[-1] if spelled else name)
        if not shape:
            raise Refused("unknown_title", f"nothing is called {name}")
        shapes.append({"id": shape["id"], "kind": shape["kind"], "title": shape.get("title"), **({"row": spelled[2]} if spelled and spelled[2] else {})})
    world["pointed"] += [{"title": shape["title"], "style": style, "say": said} for shape in shapes]
    return {"board": here, "highlighted": shapes, "style": style, "view": "moved"}


def run(world, words, standard_input):
    """The answer to one `canvas` command, to be printed as JSON; `standard_input()` reads the script a `draw` was given."""
    take(words, "--board")
    flag(words, "--json")
    command = words.pop(0) if words else "help"
    if command == "help" or "--help" in words:
        return HELP
    if command in ("status", "boards", "new"):
        return {"boards": [{"id": 1, "name": world["boardName"], "path": f"~/Boards/{world['boardName']}.canvasboard",
                            "shapes": len(world["board"])}]}
    if command == "github":
        return github_command(world, words)
    if command == "draw":
        dry, drawing = flag(words, "--dry-run"), take(words, "--drawing")
        script = standard_input() if not words or words[0] == "-" else words[0]
        target = copy.deepcopy(world) if dry else world
        return {"board": {"id": 1, "name": world["boardName"]}, "dryRun": dry, "warnings": [], "changes": draw(target, script, drawing)}
    if command == "highlight":
        return highlight(world, words)
    if command == "query":
        return query(world, " ".join(word for word in words if not word.startswith("--")))
    if command == "kinds":
        return {"kinds": KINDS, "added": {
            "frame": {"asks": '"reviews for <login>" | "mine for <login>"'},
            "pull-request": {"name": '"owner/repo#N"', "says": "48 characters", "saysAbout": "the card's `about`", "drawn": "a commit"},
            "stack": {"name": '"owner/repo#N stack"', "heading": "text", "says": "48 characters", "saysAbout": "up to three tokens"},
            "repository": {"name": '"owner/repo"'}}}
    if command == "capture":
        raise Refused("unavailable", "no screen to capture here; go by canvas query")
    raise Refused("usage", f"no command {command} here")
