"""What's made of a run once its rooms are over: pages a reader can follow, judges' answers, a score and the gaps.

A judge is a page (`judges/friction.md`): what it looks for, the JSON Schema its answer is held to, and on top
whether it's asked for each room or once for the run, what it reads and what it may use. It gets a desk with those
pages and nothing else, so a judge that mustn't know something can't: `facts` hears the talk and never sees the
board, which is what makes `coverage` a check and not an echo. Its answer is `judged/<name>.json`.

The score is counted by the experiment's own `score.py`, with no model asked. Two judges are known here by name:
what `merge` calls a gap goes into the experiment's ledger, `gaps.json`, where it keeps its id from run to run, with
the scripts `replay` found to show it.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import re
import shutil
import statistics
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from sessions import ask_once


# The pages -------------------------------------------------------------------------------------------------------

def events(room):
    return [json.loads(line) for line in (room / "record.jsonl").read_text().split("\n") if line]


def write_pages(room, experiment, world):
    """talk.md (what was said out loud, no more), log.md (everything, in order, a call the world has a `gist` of as that),
    debrief.md, and each script as a file."""
    works = {name for name, role in experiment.roles.items() if role["uses"]}
    record = sorted(events(room), key=lambda event: event["t"])
    start = next((event["t"] for event in record if event["kind"] == "starts"), 0)
    title = lambda who: experiment.roles[who]["title"]
    clock = lambda t: f"{int(t - start) // 60}:{int(t - start) % 60:02}" if t >= start else "before"
    talk, log, debrief = [], [], []
    (room / "scripts").mkdir(exist_ok=True)
    running = {}   # a tool's id → what it ran, and the calls made while it did
    for event in record:
        kind, at, who = event["kind"], clock(event["t"]), title(event["who"]) if "who" in event else ""
        if kind == "said":
            line = f"**{event['id']}** {who}: {event['text']}"
            if event["channel"] == experiment.channel:
                talk.append(line)
            else:
                line = line.replace(":", " (not out loud):", 1)
            log.append(f"\n{at} {line}\n")
        elif kind == "look":
            log.append(f"{at} ({who} looked at it after waiting {event['waited']} s{'' if event['settled'] else ', while it was still being changed'}.)")
        elif kind in ("thinks", "writes") and event["who"] in works:
            log.append(f"{at} {who} {'thought' if kind == 'thinks' else 'wrote'}: {event['text']}")
        elif kind == "loads" and event["who"] in works:
            log.append(f"{at} {who} was given a skill's first page ({event['size'] // 1000} KB)")
        elif kind == "runs":
            running[event["id"]] = {"input": event["input"], "calls": []}
            what = event["input"].get("command") if event["tool"] == "Bash" else json.dumps(event["input"], ensure_ascii=False)
            log.append(f"{at} {who} ran {event['tool']}:\n```\n{what}\n```")
        elif kind == "call":
            for one in running.values():
                one["calls"].append(event)
            given = event.get("given")
            if given:
                (room / "scripts" / f"{event['id']}{world.script}").write_text(given)
            typed = not given or any(given.strip() in one["input"].get("command", "") for one in running.values())
            words = " ".join(event["words"])
            log.append(f"{at} **{event['id']}** `{world.tool} {words}` {'went through' if event['exit'] == 0 else 'WAS REFUSED'} in {event['seconds']} s"
                       + (f" (the board after it: {event['picture']})" if event.get("picture") else "")
                       + ("" if typed else f", given\n```\n{given}\n```")
                       + f"\n```\n{world.gist(event) or short(compact(event['out'] + event['err']))}\n```")
        elif kind == "denied":
            log.append(f"{at} THE ROOM DIDN'T LET IT: {event['text']}")
        elif kind == "gets":
            ran = running.pop(event["id"], {"calls": []})
            same = "".join(call["out"] + call["err"] for call in ran["calls"]).strip()
            if event["text"] == "[image]":
                log.append(f"{at} {who} looked at the picture.")
            elif event["text"].strip() != same:
                log.append(f"{at} {who} got{' an error' if event['error'] else ''}:\n```\n{short(compact(event['text']))}\n```")
        elif kind in ("starts", "ends"):
            log.append("\n## They start talking\n" if kind == "starts" else "\n## They've finished talking\n")
        elif kind == "left":
            log.append(f"{at} At the end: " + ", ".join(f"{name} {value}" for name, value in event.items() if name not in ("t", "kind")))
        elif kind == "asked":
            log.append(f"\n{at} {who} is asked: {event['text']}\n")
        elif kind == "debrief":
            debrief.append(f"**{who}**: {event['text']}")
    (room / "talk.md").write_text("\n\n".join(talk) + "\n")
    (room / "log.md").write_text("\n".join(log) + "\n")
    (room / "debrief.md").write_text("\n\n".join(debrief) + "\n")


def compact(text):
    """JSON on one line; anything else as it is."""
    try:
        return json.dumps(json.loads(text), ensure_ascii=False)
    except ValueError:
        return text.strip()


def short(text, most=3000):
    return text if len(text) <= most else f"{text[:most]} … ({len(text) - most} characters more)"


# The judges ------------------------------------------------------------------------------------------------------

class Judge:
    def __init__(self, page):
        self.name, text = page.stem, page.read_text()
        _, top, rest = text.split("---\n", 2)
        self.about = dict(line.split(": ", 1) for line in top.strip().splitlines())
        self.prompt, schema = re.match(r"(.*)```json\n(.*)\n```\s*$", rest, re.S).groups()
        self.schema, self.page = json.loads(schema), hashlib.sha1(text.encode()).hexdigest()[:8]
        self.per = self.about["per"]
        self.reads, self.uses = self.listed("reads"), self.listed("uses")

    def listed(self, key):
        return [part.strip().strip('"') for part in self.about.get(key, "[]").strip("[]").split(",") if part.strip()]

    def ask(self, base, world):
        """Its answer about `base` (a room or a run), from a desk that holds what it reads."""
        place_folder = base / "judged" / self.name
        shutil.rmtree(place_folder, ignore_errors=True)
        desk = place_folder / "desk"
        desk.mkdir(parents=True)
        files = sorted({file for pattern in self.reads for file in base.glob(pattern) if file.is_file()})
        for file in files:
            (desk / file.relative_to(base)).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(file, desk / file.relative_to(base))
        pages = [file for file in files if file.suffix in (".md", ".json")]
        others = [str(file.relative_to(base)) for file in files if file not in pages]
        question = [self.prompt.strip(), *(f'<page name="{file.relative_to(base)}">\n{file.read_text().strip()}\n</page>' for file in pages)]
        if others:
            question.append("In the folder you're in, to open when you need them: " + ", ".join(others))
        place, kit = None, {"tools": ["Read"], "allowed": [f"Read(/{desk}/**)"], "system": "Answer what you're asked from the pages you're given, and nothing else."}
        began = time.time()
        try:
            if self.uses:
                place = world.open(place_folder, lambda call: None)
                kit = place.kit(self.uses)
            answer, usd = ask_once("\n\n".join(question), self.schema, desk, self.about["model"], self.about.get("effort"), raw=place_folder / "session.jsonl", **kit)
        finally:
            if place:
                place.close()
        (base / "judged" / f"{self.name}.json").write_text(json.dumps(answer, indent=1, ensure_ascii=False))
        shutil.rmtree(desk)   # copies of what `base` has, and half of what a run would take
        return {"page": self.page, "model": self.about["model"], "effort": self.about.get("effort"), "usd": round(usd, 3), "seconds": round(time.time() - began)}


def asked(judge, base, world, about):
    """Asks a judge and writes down, beside its answer, how it was asked or why none came. Whether one did."""
    (base / "judged").mkdir(exist_ok=True)
    try:
        how = judge.ask(base, world)
        print(f"  {about}: {judge.name} ({how['seconds']} s, ${how['usd']})", flush=True)
    except Exception as error:
        how = {"failed": f"{type(error).__name__}: {error}"[:600]}
        print(f"  {about}: {judge.name} gave no answer ({error})"[:400], flush=True)
    file = base / "judged/by.json"
    file.write_text(json.dumps({**read(file, {}), judge.name: how}, indent=1))
    return "failed" not in how


def judge(run, experiment, world, first=None, at_once=3):
    """Judges a run, or asks its judges again from the `first` on, since each may read what the last one found. `experiment`
    is the folder as it is now, so an old run can be judged by better judges; `world` is the build it was held over."""
    about, names = json.loads((run / "run.json").read_text()), experiment.says["judges"]
    if first and first not in names:
        raise SystemExit(f"rooms: no judge is called {first} (there are {', '.join(names)})")
    judges = [Judge(experiment.folder / "judges" / f"{name}.md") for name in names[names.index(first) if first else 0:]]
    ledger = experiment.folder / "gaps.json"

    def one(name):
        room = run / "rooms" / name
        write_pages(room, experiment, world)
        all(asked(judge, room, world, name) for judge in judges if judge.per == "room")   # up to the first that gives no answer

    rooms = [name for name, room in about["rooms"].items() if "failed" not in room]
    for judge in judges:   # what was said of the last time's snags isn't about this time's
        for base in [run] if judge.per == "run" else [run / "rooms" / name for name in rooms]:
            (base / "judged" / f"{judge.name}.json").unlink(missing_ok=True)
    with ThreadPoolExecutor(at_once) as pool:
        list(pool.map(one, rooms))
    (run / "gaps.json").write_text(json.dumps(unsighted(ledger, run), indent=1, ensure_ascii=False))
    for judge in judges:
        if judge.per == "run" and asked(judge, run, world, "the run") and judge.name == "merge":
            enter(run, about, ledger, world)
    report(run, about, experiment)


# The ledger ------------------------------------------------------------------------------------------------------

def read(file, otherwise):
    return json.loads(file.read_text()) if file.exists() else otherwise


def unsighted(file, run):
    """The ledger with nothing seen in this run: what its judge is told, the second time as the first."""
    ledger = read(file, {"next": 1, "gaps": []})
    for gap in ledger["gaps"]:
        gap["seen"] = [seen for seen in gap["seen"] if seen["run"] != run.name]
    return ledger


def enter(run, about, ledger, world):
    """Puts a run's gaps in the ledger: a sighting under one it knows, or a new one with the next id. The scripts that show
    one are run once more by themselves, so what's written down is what they came to, not what a judge remembers."""
    answer = json.loads((run / "judged/merge.json").read_text())
    shown_by = {f"{room}/{check['snag']}": check for room in about["rooms"] for check in read(run / "rooms" / room / "judged/replay.json", {"checked": []})["checked"]}
    for number, gap in enumerate(answer["gaps"], 1):
        check = shown_by.get(gap["shown_by"], {})
        gap["scripts"], gap["zoom"], gap["expected"] = check.get("scripts", []), check.get("zoom"), check.get("expected", "")
        gap["came_to"], gap["place"] = "", f"judged/merge/gap-{number}"
        if gap["scripts"]:
            try:
                gap["came_to"] = world.show(gap["scripts"], run / gap["place"], gap["zoom"])
            except Exception as error:
                gap["came_to"] = f"couldn't be run: {error}"
    known = unsighted(ledger, run)   # read only now, so another run judged meanwhile isn't written over
    for gap in answer["gaps"]:
        old = next((one for one in known["gaps"] if one["id"] == gap.get("known")), None)
        gap["was"] = old["state"] if old and old["seen"] else "new"
        if not old:
            old = {"id": f"G{known['next']}", "state": "open", **{key: gap[key] for key in ("title", "kind", "of", "cause", "fix", "ask")}, "seen": []}
            known["next"] += 1
            known["gaps"].append(old)
        gap["id"] = old["id"]
        if gap["scripts"] and (gap["was"] not in ("open", "left") or not old.get("scripts")):   # what showed one that's still there first still does
            old.update({key: gap[key] for key in ("scripts", "zoom", "expected", "came_to")})
        if gap["was"] == "fixed":
            old["state"] = "open"
        old["seen"].append({"run": run.name, "build": about["world"]["build"], **{key: gap[key] for key in ("rooms", "snags", "extra", "left_wrong")}})
    known["gaps"] = [gap for gap in known["gaps"] if gap["seen"] or gap["state"] != "open"]
    (run / "judged/merge.json").write_text(json.dumps(answer, indent=1, ensure_ascii=False))
    ledger.write_text(json.dumps(known, indent=1, ensure_ascii=False) + "\n")


# The score and the report ----------------------------------------------------------------------------------------

def counting(experiment):
    """An experiment's `score.py`."""
    spec = importlib.util.spec_from_file_location("score", experiment / "score.py")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def scores(run, about, experiment):
    """Every room's numbers, by the experiment's own count."""
    module, found = counting(experiment.folder), {}
    for name, room in about["rooms"].items():
        folder = run / "rooms" / name
        if "failed" not in room:
            judged = {file.stem: json.loads(file.read_text()) for file in (folder / "judged").glob("*.json") if file.stem != "by"}
            found[name] = module.score(events(folder), judged, read(folder / "board.json", []))
    return module.SCORES, found


def shown(values, unit):
    """A number, or the middle of several with how far they ranged."""
    values = sorted(value for value in values if value is not None)
    if not values:
        return "–"
    said = [f"{value:.0%}" if unit == "%" else f"{round(value, 1):g}{unit}" for value in (statistics.median(values), values[0], values[-1])]
    return said[0] + (f" ({said[1]} to {said[2]})" if said[1] != said[2] else "")


def untried(run, about, experiment):
    """What the experiment means to cover that no room did: those of its `covers` whose words no call had in it."""
    calls = [event for name in about["rooms"] for event in events(run / "rooms" / name) if event["kind"] == "call"]
    tried = "\n".join(" ".join(call["words"]) + "\n" + (call.get("given") or "") for call in calls)
    return [what for what, words in experiment.says.get("covers", {}).items() if words not in tried]


def report(run, about, experiment):
    """report.md: what a person reads."""
    kinds, found = scores(run, about, experiment)
    merged, rooms = read(run / "judged/merge.json", {"verdict": "", "gaps": []}), about["rooms"]
    by = {name: read((run / "rooms" / name if name else run) / "judged/by.json", {}) for name in ("", *found)}
    judging = sum(how.get("usd", 0) for hows in by.values() for how in hows.values())
    differ = [role for role in experiment.roles if not isinstance(experiment.roles[role]["model"], str)]   # whose model the rooms took in turn
    lines = [f"# {experiment.name}: {run.name}", "",
             f"Build {about['world']['build']}, {len(found)} rooms, {about['began']}. The rooms cost ${sum(room.get('usd', 0) for room in rooms.values()):.2f} and their judges ${judging:.2f}.", "",
             merged["verdict"], "", "| Room | " + " | ".join(kinds) + " | |", "|---" * (len(kinds) + 2) + "|"]
    for name, numbers in found.items():
        models = [rooms[name]["models"][role] for role in differ if "models" in rooms[name]]
        links = ", ".join(f"[{what}](rooms/{name}/{file})" for what, file in (("talk", "talk.md"), ("log", "log.md"), ("after", "debrief.md"), ("board", "board/end.png"),
                          *((f"{pad.stem}'s scratchpad", f"scratchpads/{pad.name}") for pad in (run / "rooms" / name / "scratchpads").glob("*.md") if pad.stat().st_size)) if (run / "rooms" / name / file).exists())
        lines.append(f"| {', '.join([name, *models])} | " + " | ".join(shown([numbers[key]], kind["unit"]) for key, kind in kinds.items()) + f" | {links} |")
    if len(found) > 1:
        lines.append("| **all** | " + " | ".join(shown([numbers[key] for numbers in found.values()], kind["unit"]) for key, kind in kinds.items()) + " | |")
    lines += ["", *(f"- **{key}**: {kind['is']}; {kind['better']} is better." for key, kind in kinds.items())]
    lines += [f"\n{name} wasn't held to its end: {room['failed']}" for name, room in rooms.items() if "failed" in room]
    lines += [f"\n{name or 'The run'} isn't fully judged: {judge} gave no answer ({how['failed']})" for name, hows in by.items() for judge, how in hows.items() if "failed" in how]
    if never := untried(run, about, experiment):
        lines += ["", f"No room tried {', '.join(never)}: nothing here says how those do."]
    for group in dict.fromkeys(gap["of"] for gap in merged["gaps"]):
        lines += ["", f"## Gaps of {group}", "", *(f"- {gap['id']} ({gap['kind']}{', the owner’s to decide' if gap['ask'] else ''}) {gap['title']}" for gap in merged["gaps"] if gap["of"] == group)]
    if merged["gaps"]:
        lines += ["", "## Each gap"]
    for gap in merged["gaps"]:
        seen = {"new": "new", "open": "seen before", "left": "seen before, and left as it is", "fixed": "**back after it was fixed**"}.get(gap["was"], gap["was"])
        zoom = f" at {gap['zoom']}%" if gap.get("zoom") else ""
        picture = f" ([picture{zoom}]({gap['place']}.png))" if (run / f"{gap['place']}.png").exists() else ""
        cost = f"; it cost {gap['extra']} extra command{'s' if gap['extra'] != 1 else ''}" if gap["extra"] else ""
        lines += ["", f"### {gap['id']} {gap['title']}", "", f"{gap['kind']} of {gap['of']}; {', '.join(gap['rooms'])}; {seen}", "", gap["cause"],
                  *(f"\n```\n{script.strip()}\n```" for script in gap["scripts"]),
                  *(["", f"Comes to{picture}:", "", "```", gap["came_to"], "```"] if gap["came_to"] else []),
                  *(["", f"It should: {gap['expected']}"] if gap["expected"] else []),
                  "", f"Fix: {gap['fix']}", *([f"\nLeft at the end: {gap['left_wrong']}"] if gap["left_wrong"] else []), f"\nSeen in {', '.join(gap['snags']) or 'what they said afterwards'}{cost}."]
    (run / "report.md").write_text("\n".join(lines) + "\n")
    print(run / "report.md")
