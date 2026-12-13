#!/usr/bin/env python3
"""Rooms: a few agents with different parts, who hear and see different things, over one piece of work that
only some of them can touch. Everything is recorded, and judges read the record for what got in the way.

    rooms.py run    EXPERIMENT --app APP [--rooms a,b] [--exchanges N]   conversations, held and judged
    rooms.py replay RUN --app NEW                                        its scripts, and its gaps', again: no model, seconds
    rooms.py judge  RUN [--from friction]                                judged again, by the judges as they are now

An experiment is a folder (`experiments/pr-25`): `experiment.json` says who is in the room and, for each, four
lists: what they hear, say, see and use. This file knows no role, no board and no product. README.md has the rest.
"""
from __future__ import annotations

import argparse
import datetime
import importlib
import json
import os
import re
import shutil
import sys
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import judging   # noqa: E402
from sessions import Session   # noqa: E402

HOME = Path(os.environ.get("ROOMS_HOME") or Path.home() / "Rooms")


class Experiment:
    def __init__(self, folder, changes=(), name=None):
        self.folder = Path(folder)
        self.name = name or self.folder.name
        self.says = json.loads((self.folder / "experiment.json").read_text())
        for change in changes:   # cartographer.model=opus
            name, value = change.split("=", 1)
            role, _, key = name.partition(".")
            self.says["roles"][role][key] = json.loads(value) if value[:1] in "[0123456789" else value
        self.roles, self.floor = self.says["roles"], self.says["floor"]
        for name, role in self.roles.items():
            role.setdefault("title", name.replace("-", " ").capitalize())
            for verb in ("hears", "says", "sees", "uses"):
                role.setdefault(verb, [])
        self.channel = self.roles[self.floor[0]]["says"][0]   # what's said out loud is the floor's first channel

    def prompt(self, name, idea):
        return (self.folder / "roles" / f"{name}.md").read_text().replace("{{idea}}", idea).strip()

    def models(self, number):
        """Who thinks with what in a run's room of that number: where a role names several models, the rooms take turns."""
        return {name: role["model"] if isinstance(role["model"], str) else role["model"][number % len(role["model"])] for name, role in self.roles.items()}

    def listeners(self, channel, speaker):
        return [name for name, role in self.roles.items() if channel in role["hears"] and name != speaker]

    def contract(self, name):
        """The mechanics of the room, said to a role from its lists, so no prompt has to."""
        role, lines = self.roles[name], []
        if name in self.floor:
            lines.append("What you write is said out loud in the room, word for word, so write only what you'd say. Never use markup or headings, or describe what you're doing."
                         + (" That's the last thing you write in a turn: what comes before it, as you work, nobody hears." if role["uses"] else ""))
            for channel in role["says"]:
                if channel != self.channel:
                    to = " and ".join(self.roles[other]["title"].lower() for other in self.listeners(channel, name))
                    lines.append(f"Anything you put between <{channel}> and </{channel}> isn't said out loud: it goes to the {to} alone, who can't answer. Leave it out when you have nothing for them.")
            if role["sees"]:
                lines.append(f"Before you speak you're shown the {' and the '.join(role['sees'])} if it changed since you last looked.")
            lines.append("When everything you came for is settled, end your last turn with <done/>.")
        else:
            lines.append("Nobody in the room hears or reads what you write. What they say reaches you line by line as it's said, also while you're in the middle of something.")
        if "scratchpad" in role["uses"]:
            lines.append('"$SCRATCHPAD" is a file of your own, for whatever you want to write down for yourself. Nobody in the room sees it.')
        return "\n".join(f"- {line}" for line in lines)


class Room:
    """One idea talked through."""

    def __init__(self, experiment, world, folder, idea, number, exchanges):
        self.experiment, self.folder, self.exchanges, self.models = experiment, folder, exchanges, experiment.models(number)
        self.idea = (experiment.folder / "ideas" / f"{idea}.md").read_text()
        folder.mkdir(parents=True)
        (folder / "sessions").mkdir()
        self.began, self.lock, self.said = time.time(), threading.Lock(), 0
        self.record = open(folder / "record.jsonl", "a")
        self.place = world.open(folder, lambda call: self.note("call", **call), experiment.folder / "ideas" / idea)
        self.desk = folder / "desk"   # where a session with a shell works
        self.desk.mkdir(exist_ok=True)
        self.inbox, self.sessions, self.spent = {name: [] for name in experiment.roles}, {}, {}

    def note(self, kind, **what):
        with self.lock:
            at = what.pop("began", None)
            self.record.write(json.dumps({"t": round((at or time.time()) - self.began, 2), "kind": kind, **what}, ensure_ascii=False) + "\n")
            self.record.flush()

    def seat(self, name):
        role = self.experiment.roles[name]
        own, pad = [thing for thing in role["uses"] if thing != "scratchpad"], self.folder / "scratchpads" / f"{name}.md"
        if len(own) < len(role["uses"]):   # no part of the world's: a file nobody else in the room is shown, kept with the rest
            pad.parent.mkdir(exist_ok=True)
            pad.touch()
            kit = self.place.kit(own, [pad])
            kit["env"]["SCRATCHPAD"] = str(pad)
        else:
            kit = self.place.kit(own)
        prompt = self.experiment.prompt(name, self.idea) + "\n\nIn this room:\n" + self.experiment.contract(name)

        def hear(kind, what):
            if kind == "spent":
                self.spent[name] = what["usd"]
            self.note(kind, who=name, **(what if isinstance(what, dict) else {"text": what}))
        # Who uses something works as Claude Code does, its own prompt kept; who only talks is only their part.
        self.sessions[name] = Session(name, self.desk, self.folder / "sessions" / f"{name}.jsonl", hear, model=self.models[name], effort=role.get("effort"),
                                      **({"adds": prompt} if role["uses"] else {"system": prompt}), **kit)

    def post(self, channel, speaker, text):
        with self.lock:
            self.said += 1
            number = f"M{self.said}"
        self.note("said", id=number, channel=channel, who=speaker, text=text)
        line = f"{self.experiment.roles[speaker]['title']}{'' if channel == self.experiment.channel else ', to you alone'}: {text}"
        for name in self.experiment.listeners(channel, speaker):
            if name in self.experiment.floor:
                self.inbox[name].append(line)
            elif name in self.sessions:
                self.sessions[name].tell(line)

    def working(self):
        return [self.sessions[name] for name, role in self.experiment.roles.items() if role["uses"]]

    def look(self, name):
        """What a role is shown before it speaks, once those who can change it have caught up (or its patience is out)."""
        role, pictures = self.experiment.roles[name], []
        if not role["sees"]:
            return "", []
        began, until = time.time(), time.time() + role.get("patience", 60)
        settled = all([session.wait(max(0.1, until - time.time())) for session in self.working()])
        for session in self.working():
            session.resumed()
        for view in role["sees"]:
            pictures += self.place.look(view, name)
        self.note("look", who=name, waited=round(time.time() - began, 1), settled=settled, pictures=[file.name for _, file in pictures])
        views = " and the ".join(role["sees"])
        return f"\n(Here's the {views} now.)" if pictures else f"\n(The {views} hasn't changed.)", pictures

    def speak(self, name, nudge=""):
        shown, pictures = self.look(name)
        heard, self.inbox[name] = "\n".join(self.inbox[name]), []
        return self.sessions[name].ask("\n".join(filter(None, [heard or nudge or "(They're waiting for you.)", heard and nudge])) + shown, pictures)

    def split(self, name, text):
        """A turn's words for each channel: what's in <notes></notes> to `notes`, the rest out loud."""
        own, apart = self.experiment.roles[name]["says"], {}
        for channel in own:
            if channel != self.experiment.channel:
                apart[channel] = [part.strip() for part in re.findall(rf"<{channel}>(.*?)</{channel}>", text, re.S) if part.strip()]
                text = re.sub(rf"<{channel}>.*?</{channel}>", "", text, flags=re.S)
        done = "<done/>" in text
        return text.replace("<done/>", "").strip(), apart, done

    def hold(self):
        try:
            return self.play()
        finally:   # however it went, nothing it started is left running
            for session in self.sessions.values():
                session.close()
            self.place.close()
            self.record.close()

    def play(self):
        roles, floor = self.experiment.roles, self.experiment.floor
        for name in roles:
            self.seat(name)
        for session in self.working():
            session.ask("They start talking when you're ready.", timeout=300)
        self.note("starts")
        self.converse()
        self.note("ends")
        for name in roles:
            if name not in floor:
                self.sessions[name].tell("(They've finished talking. Finish what you're doing, then stop.)")
        for session in self.working():
            if not session.wait(self.experiment.says.get("wrap_up", 300)):
                session.interrupt()
                session.wait(20)
        left = self.place.finish()
        self.note("left", **left)
        self.debrief()
        return {"models": self.models, "seconds": round(time.time() - self.began), "usd": round(sum(self.spent.values()), 2), **left}

    def converse(self):
        floor, done = self.experiment.floor, set()
        for exchange in range(self.exchanges):
            before = self.said
            for name in floor:
                nudge = "(You start.)" if self.said == 0 else ""
                if exchange == self.exchanges - 3:   # said early: told it's their last turn, people say everything that's left at once
                    nudge = "(Time's nearly up: you have three more turns, with this one.)"
                text, apart, finished = self.split(name, self.speak(name, nudge))
                if text:   # the line out loud first, since a note may be about it; nothing at all is a turn passed
                    self.post(self.experiment.channel, name, text)
                for channel, notes in apart.items():
                    for note in notes:
                        self.post(channel, name, note)
                done = done | {name} if finished else done - {name}
            if done == set(floor) or self.said == before:
                break
        if not self.said:
            raise RuntimeError("nobody said anything")

    def debrief(self):
        """One question for each role once it's over, while it still has the whole room in mind (and, if it sees things,
        how they ended before it): leads for the judges, not evidence. A room without an answer was held all the same."""
        for name, role in self.experiment.roles.items():
            if role.get("debrief"):
                self.note("asked", who=name, text=role["debrief"])
                try:
                    shown, pictures = self.look(name)
                    answer = self.sessions[name].ask(f"(The room is over; this is the person who runs it.) {role['debrief']}{shown}", pictures)
                except Exception as error:
                    answer = f"(no answer: {error})"
                self.note("debrief", who=name, text=answer)


def new_run(experiment, label, source, **about):
    """A folder for a run, with the experiment as it is this time. `source` is the experiment's own folder, whose judges
    and ledger a run is judged by."""
    today = datetime.date.today().isoformat()
    number = 1
    while True:
        folder = HOME / experiment.name / f"{today}-{label}-{number}"
        try:
            folder.mkdir(parents=True)
            break
        except FileExistsError:
            number += 1
    shutil.copytree(experiment.folder, folder / "experiment")   # what was asked of whom, as it was this time
    (folder / "experiment/experiment.json").write_text(json.dumps(experiment.says, indent=2, ensure_ascii=False))
    (folder / "run.json").write_text(json.dumps({"what": label, "began": time.strftime("%Y-%m-%d %H:%M"), "experiment": str(source), **about}, indent=1))
    return folder


def open_world(experiment, options, folder):
    return importlib.import_module(f"worlds.{experiment.says['world']}").World(options, folder)


def hold_rooms(experiment, options, folder, ideas):
    """A room for each idea, several at once, each written into run.json as it ends."""
    world = open_world(experiment, options, folder)
    run = {**json.loads((folder / "run.json").read_text()), "world": world.about(), "rooms": {}}
    (folder / "run.json").write_text(json.dumps(run, indent=1))
    writing = threading.Lock()

    def one(number, idea):
        try:
            result = Room(experiment, world, folder / "rooms" / idea, idea, number, options["exchanges"] or experiment.says["exchanges"]).hold()
        except Exception as error:   # one room's trouble is that room's: it's said, and judged as not held
            result = {"failed": f"{type(error).__name__}: {error}"}
        with writing:
            run["rooms"][idea] = result
            (folder / "run.json").write_text(json.dumps(run, indent=1))
            print(f"  {idea}: {result}", flush=True)

    print(folder, flush=True)
    with ThreadPoolExecutor(options["at_once"]) as pool:
        list(pool.map(one, range(len(ideas)), ideas))


def judge(run, options):
    """Judges a run by its experiment's judges as they are now (as they were, if it's gone), over the build it was held over."""
    about = json.loads((run / "run.json").read_text())
    source = Path(about["experiment"])
    experiment = Experiment(source if source.exists() else run / "experiment", name=source.name)
    world = open_world(experiment, {key: options[key] or about["world"][key] for key in ("app", "skills")}, run)
    judging.judge(run, experiment, world, options["first"], options["at_once"])


def replay(run, world, folder, count):
    """What a run's recorded scripts, and its gaps' own, come to over `world`'s build, with no model asked: in lines, and
    what they left with its pictures in `folder`. `count` is the experiment's `score.py`, for the numbers that are a board's alone."""
    said = []
    for name in json.loads((run / "run.json").read_text())["rooms"]:
        calls = [event for event in judging.events(run / "rooms" / name) if event["kind"] == "call"]
        rows = world.replay(calls, folder / name, run / "experiment/ideas" / name)
        changed = [row for row in rows if row["then"] != row["now"]]
        boards = [judging.read(file, []) for file in (run / "rooms" / name / "board.json", folder / f"{name}.json")]
        looks = [f"{key.lower()} {was}, now {now}" for (key, was), now in zip(count.looks(boards[0]).items(), count.looks(boards[1]).values())] if all(boards) and hasattr(count, "looks") else []
        said += ["; ".join([f"- {name}: {len(rows)} scripts, {len(changed)} answered otherwise", *looks]), *(f"  - {row['call']}: was {row['then']}, now {row['now']}" for row in changed)]
    for gap in judging.read(run / "judged/merge.json", {"gaps": []})["gaps"]:
        if gap.get("scripts"):
            now = world.show(gap["scripts"], folder / gap["id"], gap.get("zoom"))
            said += [f"- {gap['id']} {gap['title']}: " + ("the same answer" if now == gap["came_to"] else "now " + now.replace("\n", "; ")), f"  - it should: {gap['expected']}"]
    (folder / "replay.md").write_text("\n".join(said) + "\n")
    return said


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("what", choices=["run", "replay", "judge"])
    parser.add_argument("of")
    parser.add_argument("--app", help="the build to try")
    parser.add_argument("--skills", help="the skills to give instead of the app's own: the DIR that ./build.sh agents DIR made, compiling nothing")
    parser.add_argument("--rooms", help="only these ideas, by name, commas between")
    parser.add_argument("--exchanges", type=int)
    parser.add_argument("--set", action="append", default=[], metavar="ROLE.KEY=VALUE", help="a role changed for this run alone: cartographer.model=opus")
    parser.add_argument("--at-once", type=int, default=3)
    parser.add_argument("--from", dest="first", metavar="JUDGE", help="judge again from this one on: those after it read what it found")
    parser.add_argument("--unjudged", action="store_true", help="hold the rooms and leave the judging for later")
    given = parser.parse_args()
    options = vars(given)

    if given.what == "run":
        folder = Path(given.of) if Path(given.of).is_dir() else HERE / "experiments" / given.of
        experiment = Experiment(folder, given.set)
        run = new_run(experiment, "run", folder.resolve())
        hold_rooms(experiment, options, run, given.rooms.split(",") if given.rooms else experiment.says["ideas"])
        if not given.unjudged:
            judge(run, options)
        return

    old = Path(given.of).resolve()
    if given.what == "judge":
        return judge(old, options)
    about = json.loads((old / "run.json").read_text())
    experiment = Experiment(old / "experiment", name=Path(about["experiment"]).name)
    folder = new_run(experiment, "replay", about["experiment"], of=str(old))
    source = Path(about["experiment"])   # as it counts now, if it's still there
    print(folder, *replay(old, open_world(experiment, options, folder), folder, judging.counting(source if source.exists() else experiment.folder)), sep="\n")


if __name__ == "__main__":
    main()
