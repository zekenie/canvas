#!/usr/bin/env python3
"""Pull requests drawn as diffs of their contracts, and marked: the eval of the canvas-pr skill.

    prs.py run   --app APP [--arms with,without] [--cases a,b] [--repeats N] [--keep RUN]   drawn, read, judged, marked and sent
    prs.py judge RUN                                                           what was drawn, read and judged again
    prs.py grade RUN                                                           marked again by the graders as they are now: no model
    prs.py send  RUN                                                           put into OTel Desktop Viewer again

An agent is handed a real pull request and asked to show it on an empty board: with the skills the app carries for
agents (`with`), and with canvas-pr taken out of them (`without`). README.md says what each is marked by.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import re
import secrets
import shlex
import shutil
import statistics
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOMS = HERE.parent / "rooms"   # its sessions, and its hidden copies of the app
sys.path[:0] = [str(HERE), str(ROOMS)]
import grading   # noqa: E402
from sessions import Session, ask_once   # noqa: E402
from worlds.canvas import World, command, read   # noqa: E402

HOME = Path(os.environ.get("ROOMS_HOME") or Path.home() / "Rooms") / "pr-boards"
SKILL = "canvas-pr"
# What passes: the contracts are there, no mark is wrong, someone can read the board, and the reply is true.
COUNTS = ("nothing_drawn", "contracts", "marks", "tidy", "reader", "reply")
VIEWER = os.environ.get("OTEL_DESKTOP_VIEWER", "http://localhost:4318")
TELEMETRY = {"CLAUDE_CODE_ENABLE_TELEMETRY": "1", "CLAUDE_CODE_ENHANCED_TELEMETRY_BETA": "1", "OTEL_METRICS_EXPORTER": "otlp", "OTEL_LOGS_EXPORTER": "otlp",
             "OTEL_TRACES_EXPORTER": "otlp", "OTEL_EXPORTER_OTLP_PROTOCOL": "http/protobuf", "OTEL_EXPORTER_OTLP_ENDPOINT": VIEWER}


# The pull requests -----------------------------------------------------------------------------------------------

def cases(names=None):
    found = {file.stem: json.loads(file.read_text()) for file in sorted((HERE / "cases").glob("*.json"))}
    unknown = [name for name in names or [] if name not in found]
    if unknown:
        raise SystemExit(f"prs: no case is called {', '.join(unknown)}. There are {', '.join(found)}")
    return {name: found[name] for name in names or found}


def out(*words, **more):
    return subprocess.run([str(word) for word in words], check=True, capture_output=True, **more).stdout


def fetch(name, case):
    """A pull request as an agent gets it, kept beside the runs and never in the repository: what its author says of it, its
    diff, and each file it touches as it was and as it is after. By commit, so it's the same one every time."""
    desk = HOME / "prs" / name
    if (desk / "diff.patch").exists():
        return desk
    making = desk.with_suffix(".making")
    shutil.rmtree(making, ignore_errors=True)
    making.mkdir(parents=True)
    repo, base, head = case["repo"], case["base"], case["head"]
    if repo:
        about = json.loads(out("gh", "pr", "view", case["number"], "--repo", repo, "--json", "title,body,url"))
        diff = out("gh", "api", f"repos/{repo}/compare/{base}...{head}", "-H", "Accept: application/vnd.github.diff")
        whole = lambda at, path: out("gh", "api", f"repos/{repo}/contents/{path}?ref={at}", "-H", "Accept: application/vnd.github.raw")
    else:   # a commit of this repository
        title, _, body = out("git", "-C", HERE, "log", "-1", "--format=%B", head).decode().strip().partition("\n")
        about, diff = {"title": title, "body": body.strip(), "url": None}, out("git", "-C", HERE, "diff", base, head)
        whole = lambda at, path: out("git", "-C", HERE, "show", f"{at}:{path}")
    wanted = []
    for before, after, more in re.findall(rb'^diff --git "?a/(.+?)"? "?b/(.+?)"?\n((?:(?!diff --git|--- |\+\+\+ ).*\n)*)', diff, re.M):
        wanted += [("before", base, before.decode())] * (b"new file" not in more) + [("after", head, after.decode())] * (b"deleted file" not in more)

    def save(side, at, path):
        if path.lower().endswith((".png", ".jpg", ".gif", ".ico", ".woff2", ".lock")):
            return
        file = making / side / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(whole(at, path))

    with ThreadPoolExecutor(8) as pool:
        list(pool.map(lambda one: save(*one), wanted))
    (making / "pr.json").write_text(json.dumps({**about, "files": sorted({path for _, _, path in wanted})}, indent=1, ensure_ascii=False))
    (making / "diff.patch").write_bytes(diff)
    making.rename(desk)
    return desk


# One pull request, drawn once ------------------------------------------------------------------------------------

class Job:
    """A pull request drawn once: with which skills, and what came of it. Its folder's name says neither, since whoever draws
    or judges one is told where it is (report.md says which is which)."""

    def __init__(self, run, name, arm, number):
        self.run, self.case, self.arm, self.number, self.id = run, name, arm, number, f"{name}.{arm}.{number}"
        self.folder = run.folder / nameless(run.folder, self.id)
        self.desk = self.folder / "desk"

    def load(self, name, default=None):
        file = self.folder / f"{name}.json"
        return json.loads(file.read_text()) if file.exists() else default

    def save(self, name, what):
        (self.folder / f"{name}.json").write_text(json.dumps(what, indent=1, ensure_ascii=False))
        return what

    def draw(self):
        if self.load("result"):
            return
        shutil.rmtree(self.folder, ignore_errors=True)
        self.folder.mkdir(parents=True)
        shutil.copytree(fetch(self.case, self.run.cases[self.case]), self.desk)
        place, trace, began = self.run.world(self.arm).open(self.folder, lambda call: None), secrets.token_hex(16), time.time()
        try:
            reply, spent = self.run.by.draw(self, place, (HERE / "ask.md").read_text().strip(), trace)
            place.finish()
            flagged = len(place.app.rows(":invalid, :warned, :incomplete", "--brief"))
        finally:
            place.close()
        self.save("result", {"case": self.case, "arm": self.arm, "repeat": self.number, "reply": reply, "began": began, "ended": time.time(), "flagged": flagged, **spent})

    def pictures(self):
        """The board as it was left, then each of its subboards', and any closer look at one."""
        return sorted((self.folder / "board").glob("end*.png"), key=lambda picture: picture.stem)

    def judge(self):
        """A stranger reads the board from its picture alone, and a judge who knows the pull request marks the answers, and the reply."""
        case, board = self.run.cases[self.case], self.load("board", [])
        read_, desk = {"glance": "", "answers": [], "unreadable": []}, self.folder / "read"
        shutil.rmtree(desk, ignore_errors=True)
        (self.folder / "judged.json").unlink(missing_ok=True)   # what's said of another reading isn't said of this one, should this stop halfway
        if board and case["quiz"]:
            desk.mkdir()
            pictures = self.pictures()
            for picture in pictures:
                shutil.copy(picture, desk)
            page = (HERE / "judges/reader.md").read_text().replace("{{pictures}}", ", ".join(picture.name for picture in pictures))
            read_ = self.run.by.ask(self, "reader", desk, page.replace("{{questions}}", "\n".join(f"{number}. {one['ask']}" for number, one in enumerate(case["quiz"], 1))), READ)
        self.save("read", read_)
        said = [f"{number}. {one['ask']}\n   Right: {one['answer']}\n   They said: {(read_['answers'][number - 1:number] or ['(no answer)'])[0]}" for number, one in enumerate(case["quiz"], 1)]
        page = (HERE / "judges/judge.md").read_text()
        for word, text in {"gist": case["gist"], "glance": read_["glance"] or "(Nobody looked.)", "quiz": "\n".join(said) if read_["answers"] else "(None were asked.)", "board": "\n".join(grading.Board(board).lines()) or "(Nothing was drawn.)",
                           "reply": self.load("result")["reply"]}.items():
            page = page.replace("{{" + word + "}}", text)
        # At the pull request's own folder: this job's holds a `result.json` that says which skills it was drawn with.
        self.save("judged", self.run.by.ask(self, "judge", HOME / "prs" / self.case, page, JUDGED))

    def grade(self):
        case, result, judged, read_ = self.run.cases[self.case], self.load("result"), self.load("judged"), self.load("read")
        shapes = self.load("board", [])
        grades = grading.grade(case, shapes, self.run.diff(self.case), result["flagged"])

        def add(name, score, bar, explanation, grader):
            grades.append({"name": name, "score": round(score, 3), "passed": score >= bar, "explanation": explanation, "grader": grader})

        if judged and shapes and case["quiz"]:
            # A board says there's none of something by showing none, so "It doesn't say" is right there, and no judge's call.
            said = [answer.strip().rstrip(".").replace("’", "'") for answer in read_["answers"]] + [""] * len(case["quiz"])
            right = [one["right"] or asked.get("none", False) and answer == "It doesn't say" for one, asked, answer in zip(judged["quiz"], case["quiz"], said)]
            add("reader", sum(right) / len(case["quiz"]), 0.75, f"{sum(right)} of {len(case['quiz'])} answered right from the picture alone."
                + "".join(f"\n{one['ask']}\n   {one['why']}" for one, so in zip(judged["quiz"], right) if not so), self.run.about["judge"])
            if "glance" in judged:   # a run judged before anyone was asked has none
                add("glance", float(judged["glance"]["ok"]), 1, judged["glance"]["why"], self.run.about["judge"])
            add("legible", float(not read_["unreadable"]), 1, "\n".join(read_["unreadable"]) or "Nothing cut off, covered or too small.", self.run.about["reader"])
        elif case["draws"] and not shapes:
            add("reader", 0.0, 0.75, "There was no board to read.", None)
        if judged:
            kept = [judged["reply"][name]["ok"] for name in ("gist", "left_out", "true")]
            add("reply", sum(kept) / 3, 0.99, "\n".join(f"{name.replace('_', ' ')}: {'yes' if judged['reply'][name]['ok'] else 'no'}. {judged['reply'][name]['why']}"
                                                       for name in ("gist", "left_out", "true")), self.run.about["judge"])
        for one in grades:
            one.setdefault("grader", "grading.py")
        failed = [one["name"] for one in grades if one["name"] in COUNTS and not one["passed"]] + ["not judged yet"] * (not judged)
        score = statistics.mean(one["score"] for one in grades)
        # First, since the viewer goes by a result's first grade.
        grades.insert(0, {"name": "pass", "score": round(score, 3), "passed": not failed, "grader": "prs.py", "explanation": f"Failed: {', '.join(failed)}." if failed else "All of it."})
        return self.save("grades", grades)

    def calls(self):
        """Each call of `canvas` as a step for the viewer: what it was given, and what came of it in a line."""
        lines = (self.folder / "calls.jsonl").read_text().splitlines() if (self.folder / "calls.jsonl").exists() else []
        steps = []
        for number, call in enumerate(map(json.loads, lines), 1):
            words = call["words"]
            steps.append({"id": f"C{number}", "kind": "tool", "name": f"canvas {command(words) or ''}".strip(), "status": "error" if call["exit"] else "ok",
                          "input": call["given"] or shlex.join(words), "output": call["err"].strip() if call["exit"] else World.gist(None, call) or call["out"][:2000],
                          "start_time": stamp(call["began"]), "duration_ms": round(call["seconds"] * 1000)})
        return steps

    def row(self):
        """This drawing as a result of an eval run in OTel Desktop Viewer."""
        case, result, grades, steps = self.run.cases[self.case], self.load("result"), self.load("grades"), self.calls()
        board, about = grading.Board(self.load("board", [])), json.loads((self.desk / "pr.json").read_text())
        return {"case_id": self.case, "case_name": f"{self.case}: {about['title']}", "input": {"pull_request": about["url"] or case["head"], "title": about["title"], "asked": (HERE / "ask.md").read_text().strip()},
                "target": {"gist": case["gist"], "must": case["must"], "arrows": case["arrows"]} if case["draws"] else {"gist": case["gist"], "board": "nothing"},
                "case_metadata": {"kind": case["kind"], "held_out": case["held_out"]}, "result_id": self.id, "repeat_index": self.number, "status": "ok",
                "output": {"reply": result["reply"], "board": "\n".join(board.lines()) or "(nothing drawn)", "picture": str(self.folder / "board/end.png"),
                           **({"subboards": [str(picture) for picture in self.pictures()[1:]]} if board.parts else {})},
                "start_time": stamp(result["began"]), "end_time": stamp(result["ended"]), "duration_ms": round((result["ended"] - result["began"]) * 1000),
                **{key: result[key] for key in ("input_tokens", "output_tokens", "total_tokens", "cost", "trace_id", "span_id") if result.get(key) is not None},
                **({"cost_currency": "USD"} if result.get("cost") is not None else {}), "grades": grades, "steps": steps,
                "extras": {"cards": len(board.cards), "arrows": len(board.arrows), "subboards": len(board.parts), "canvas_calls": len(steps),
                           "refused": sum(step["status"] == "error" for step in steps), "held_out": case["held_out"], "folder": str(self.folder),
                           **({"drawn_in": result["kept"]} if result.get("kept") else {})}}


TEXT, FLAG = {"type": "string"}, {"type": "boolean"}
CHECK = {"type": "object", "required": ["ok", "why"], "properties": {"ok": FLAG, "why": TEXT}, "additionalProperties": False}
READ = {"type": "object", "required": ["glance", "answers", "unreadable"], "additionalProperties": False,
        "properties": {"glance": {**TEXT, "description": "What the pull request does, from end.png alone, in a sentence or two"},
                       "answers": {"type": "array", "items": TEXT, "description": "One for each question, in order"},
                       "unreadable": {"type": "array", "items": TEXT, "description": "Words cut off, covered or too small to read, and lines that can't be followed. Empty when there are none"}}}
JUDGED = {"type": "object", "required": ["glance", "quiz", "reply"], "additionalProperties": False, "properties": {
    "glance": CHECK,
    "quiz": {"type": "array", "items": {"type": "object", "required": ["ask", "right", "why"], "additionalProperties": False, "properties": {"ask": TEXT, "right": FLAG, "why": TEXT}}},
    "reply": {"type": "object", "required": ["gist", "left_out", "true"], "additionalProperties": False, "properties": {"gist": CHECK, "left_out": CHECK, "true": CHECK}}}}


def stamp(seconds):
    return datetime.datetime.fromtimestamp(seconds, datetime.timezone.utc).isoformat()


# Who does the work -----------------------------------------------------------------------------------------------

class Claude:
    """Claude Code with no one at the keyboard and nothing of the person's, as in rooms, its trace named before it starts."""

    def draw(self, job, place, ask, trace):
        kit, about = place.kit(["canvas"]), job.run.about
        kit["env"].update(TELEMETRY, TRACEPARENT=f"00-{trace}-{secrets.token_hex(8)}-01")
        session = Session(job.id, job.desk, job.folder / "session.jsonl", lambda kind, what: None, model=about["model"], effort=about["effort"], **kit)
        try:
            reply = session.ask(ask, timeout=3600)
            if session.busy or not reply:   # half a board isn't a drawing: with no result, the run started again draws it anew
                raise RuntimeError("it hadn't replied after an hour" if session.busy else "it ended without a reply")
        finally:
            session.close()
        used = session.usage.values()
        count = lambda *keys: sum(one.get(key) or 0 for one in used for key in keys)
        came_in, went_out = count("inputTokens", "cacheReadInputTokens", "cacheCreationInputTokens"), count("outputTokens")
        return reply, {"cost": session.cost, "input_tokens": came_in, "output_tokens": went_out, "total_tokens": came_in + went_out, "trace_id": trace}

    def ask(self, job, name, desk, page, schema):
        model, _, effort = job.run.about[name].partition(":")
        answer, _ = ask_once(page, schema, desk, model, effort or None, raw=job.folder / f"{name}.jsonl", tools=["Read"], allowed=[f"Read(/{desk}/**)"],
                             system="Answer what you're asked from what you're given, and nothing else.")
        return answer


class Hand:
    """Any other agent, or a person: each piece of work is a page, and the run goes on once its answer is beside it. What it
    spent can be put in the job's `result.json` afterwards, when that's known."""

    def draw(self, job, place, ask, trace):
        kit, recorded, own = place.kit(["canvas"]), ROOMS / "worlds/recorded/canvas", job.folder / "tmp"
        tool = job.folder / "canvas"
        tool.write_text("#!/bin/sh\n" + "".join(f"export {key}={shlex.quote(value)}\n" for key, value in kit["env"].items() if key != "CLAUDE_ENV_FILE") + f"exec {shlex.quote(str(recorded))} \"$@\"\n")
        tool.chmod(0o755)
        skills = []
        for page in sorted((place.world.skills / "skills").glob("*/SKILL.md")):
            about = re.search(r"^description:\s*(?:>-\s*\n)?(.*?)\n(?:\w+:|---)", page.read_text(), re.M | re.S)
            skills.append(f"- **{page.parent.name}** ({page}): {' '.join(about.group(1).split())}")
        page = (HERE / "by-hand.md").read_text()
        for word, text in {"ask": ask, "desk": job.desk, "canvas": tool, "skills": "\n".join(skills), "tmp": own, "reply": job.folder / "reply.md"}.items():
            page = page.replace("{{" + word + "}}", str(text))
        return self._wait(job.folder / "task.md", page, job.folder / "reply.md"), {}

    def ask(self, job, name, desk, page, schema):
        answer = job.folder / f"{name}.answer.json"
        answer.unlink(missing_ok=True)
        page += f"\n\nYour folder is `{desk}`: open nothing outside it. Answer by writing JSON of this schema to `{answer}`:\n\n{json.dumps(schema)}\n"
        return json.loads(self._wait(job.folder / f"{name}.md", page, answer))

    def _wait(self, page, text, answer):
        page.write_text(text)
        print(f"waiting for {answer}", flush=True)
        while True:
            if answer.exists() and answer.read_text().strip():
                time.sleep(1)   # it may still be being written
                return answer.read_text().strip()
            time.sleep(0.5)


# A run -----------------------------------------------------------------------------------------------------------

class Run:
    def __init__(self, folder, about=None):
        self.folder = Path(folder) if Path(folder).is_dir() or about else HOME / folder
        there = self.folder / "run.json"
        if about:
            self.folder.mkdir(parents=True, exist_ok=True)
            before = json.loads(there.read_text()) if there.exists() else {}   # it goes on with what isn't done, and only as it began
            other = [key for key, value in about.items() if key not in ("at_once", "note") and before.get(key, value) != value]
            if other:
                raise SystemExit(f"prs: {self.folder.name} was begun with another {', '.join(other)}. Give this one a --name of its own")
            there.write_text(json.dumps({**before, **about}, indent=1))
        if not there.exists():
            raise SystemExit(f"prs: {self.folder} isn't a run")
        self.about = json.loads(there.read_text())
        self.cases, self.worlds, self.diffs = cases(self.about["cases"]), {}, {}
        self.by = Hand() if self.about["by"] == "hand" else Claude()
        self.jobs = [Job(self, name, arm, number) for number in range(1, self.about["repeats"] + 1) for name in self.cases for arm in self.about["arms"]]

    def world(self, arm):
        return self.worlds[arm]

    def diff(self, name):
        if name not in self.diffs:
            desk = HOME / "prs" / name
            whole = lambda side, path: (desk / side / path).read_text(errors="replace") if (desk / side / path).is_file() else ""
            self.diffs[name] = grading.Diff((desk / "diff.patch").read_text(errors="replace"), whole)
        return self.diffs[name]

    def skills(self, arm):
        return self.folder / f"skills-{nameless(self.folder, arm)}"

    def open_worlds(self):
        """The app with each arm's skills: the ones it carries, and a copy of them with canvas-pr gone."""
        app = Path(self.about["app"])
        skills = Path(self.about["skills"] or app / "Contents/Resources/agents")
        if not (skills / f"canvas/skills/{SKILL}").is_dir():
            raise SystemExit(f"prs: {skills} has no {SKILL} (./build.sh agents DIR puts the skills together, for --skills DIR)")
        for arm in self.about["arms"]:
            own = self.skills(arm)
            if not own.exists():
                making = own.with_suffix(".making")   # in place only once it's whole: a run started again trusts what's there
                shutil.rmtree(making, ignore_errors=True)
                shutil.copytree(skills, making)
                if arm == "without":
                    shutil.rmtree(making / f"canvas/skills/{SKILL}")
                    shutil.rmtree(making / "canvas/skills/canvas-github", ignore_errors=True)   # its description sends there too
                    for page in making.rglob("*.md"):   # and no page sends anyone to it
                        page.write_text("".join(line for line in page.read_text().splitlines(True) if SKILL not in line))
                making.rename(own)
            self.worlds[arm] = World({"app": str(app), "skills": str(own)}, HOME)
        build = {key: value for key, value in self.worlds[self.about["arms"][0]].about().items() if key in ("name", "build")}
        if self.about.get("build", build["build"]) != build["build"]:
            raise SystemExit(f"prs: {self.folder.name} was begun with another build of the app. Give this one a --name of its own")
        self.about.update(build)
        (self.folder / "run.json").write_text(json.dumps(self.about, indent=1))

    def keep(self, other):
        """Takes over what another run drew with the very same skills, to be read and judged again among the rest: a change to
        canvas-pr's pages leaves the arm without them as it was, and drawing that again would say nothing new."""
        differ = [key for key in ("build", "model", "effort", "by", "agent") if other.about.get(key) != self.about.get(key)]
        if differ:
            raise SystemExit(f"prs: {other.folder.name} was drawn with another {', '.join(differ)}: nothing of it can be kept")
        drawn = {job.id: job for job in other.done()}
        for job in self.jobs:
            if job.id in drawn and not job.folder.exists() and digest(self.skills(job.arm)) == digest(other.skills(job.arm)):
                shutil.copytree(drawn[job.id].folder, job.folder, ignore=shutil.ignore_patterns("read", "read.json", "reader.*", "judge.*", "judged.json", "grades.json"))
                job.save("result", {**job.load("result"), "kept": other.folder.name})

    def each(self, does, jobs):
        """Does something for every job, a few at once: a drawing has an app of its own. One that fails says so and costs the run
        nothing else. Pages to be judged by hand are put out all together, for whoever takes them in whatever order."""
        def one(job):
            try:
                getattr(job, does)()
            except Exception as error:
                print(f"  {job.id}: {does} failed, {type(error).__name__}: {error}", flush=True)
        with ThreadPoolExecutor(len(jobs) or 1 if does == "judge" and self.about["by"] == "hand" else self.about["at_once"]) as pool:
            list(pool.map(one, jobs))

    def done(self):
        return [job for job in self.jobs if job.load("result")]

    def report(self):
        """The run as a page: a row for each pull request, and each arm's means."""
        arms, lines = self.about["arms"], []
        graded = {(job.case, job.arm, job.number): {one["name"]: one for one in job.grade()} for job in self.done()}
        names = [name for name in ("pass", "nothing_drawn", "contracts", "marks", "arrows", "tidy", "reader", "glance", "legible", "reply") if any(name in one for one in graded.values())]
        lines += [f"# {self.folder.name}", "", f"{self.about['agent']}, {self.about['model']} at {self.about['effort']}, {self.about['name']} {self.about['build']}", ""]
        for title, done in (("Not drawn, and in no mean", "result"), ("Not judged, and so not passed", "judged")):
            short = [job.id for job in self.jobs if not job.load(done) and (done == "result" or job.load("result"))]
            lines += [f"**{title}:** {', '.join(short)}", ""] if short else []
        kept = {}
        for job in self.done():
            kept.setdefault(job.load("result").get("kept"), []).append(job.id)
        lines += [line for before, ids in kept.items() if before for line in (f"**Drawn in {before}, and judged again here:** {', '.join(ids)}", "")]
        for title, chosen in (("Held out", True), ("Known", False)):
            rows = [name for name, case in self.cases.items() if case["held_out"] is chosen]
            if not rows:
                continue
            lines += [f"## {title}", "", "| | " + " | ".join(f"{name} {arm}" for name in names for arm in arms) + " |", "|---|" + "---|" * (len(names) * len(arms))]
            for name in [*rows, "**mean**"]:
                cells = []
                for grade_ in names:
                    for arm in arms:
                        found = [one[grade_] for (case, at, _), one in graded.items() if at == arm and grade_ in one and (case == name or name == "**mean**" and case in rows)]
                        value = statistics.mean(one["passed"] if grade_ == "pass" else one["score"] for one in found) if found else None
                        cells.append("" if value is None else f"{value:.0%}")
                lines.append(f"| {name} | " + " | ".join(cells) + " |")
            lines.append("")
        lines += ["## The boards", "", "| | " + " | ".join(arms) + " |", "|---|" + "---|" * len(arms)]
        for name in self.cases:
            lines.append(f"| {name} | " + " | ".join(" ".join(f"[{job.folder.name}]({job.folder.name}/board/end.png)" + "".join(
                f" [{picture.stem[4:]}](<{job.folder.name}/board/{picture.name}>)" for picture in job.pictures()[1:]) for job in self.done() if (job.case, job.arm) == (name, arm)) for arm in arms) + " |")
        (self.folder / "report.md").write_text("\n".join(lines) + "\n")
        return "\n".join(lines)

    def send(self):
        """An eval run for each arm, as the JSON OTel Desktop Viewer imports."""
        files = []
        for arm in self.about["arms"]:
            jobs = [job for job in self.done() if job.arm == arm and job.load("grades")]
            if not jobs:
                continue
            rows = [{"ordinal": number, **job.row()} for number, job in enumerate(jobs)]
            total = lambda key: sum(row[key] for row in rows) if all(key in row for row in rows) else None
            sums = {key: total(key) for key in ("input_tokens", "output_tokens", "total_tokens", "cost")}
            file = self.folder / f"{arm}.json"
            file.write_text(json.dumps({
                "evaluation": "pr-boards", "name": f"{self.folder.name} {arm} {SKILL}" + (f": {self.about['note']}" if self.about.get("note") else ""), "source": "pr-boards", "run_id": f"{self.folder.name}.{arm}",
                "model": self.about["model"], "agent": self.about["agent"], "prompt_variant": f"{arm} {SKILL}",
                "config": {key: self.about.get(key) for key in ("effort", "reader", "judge", "repeats", "build", "by")},
                "metadata": {"folder": str(self.folder), "app": self.about["name"], "skill": digest(self.skills(arm) / f"canvas/skills/{SKILL}")},
                "start_time": min(row["start_time"] for row in rows), "end_time": max(row["end_time"] for row in rows),
                **{key: value for key, value in sums.items() if value is not None}, **({"cost_currency": "USD"} if sums["cost"] is not None else {}),
                "results": rows}, indent=1, ensure_ascii=False))
            files.append(str(file))
        viewer = shutil.which("otel-desktop-viewer")
        if not viewer:
            print(f"prs: there is no otel-desktop-viewer on the PATH. To put these in it: otel-desktop-viewer import {shlex.join(files)}")
            return
        answer = subprocess.run([viewer, "import", *files], capture_output=True, text=True)
        print((answer.stdout + answer.stderr).strip())


def nameless(folder, what):
    """A name for a folder of a run that says nothing of what's in it, the same each time."""
    return hashlib.sha256(f"{folder.name} {what}".encode()).hexdigest()[:8]


def digest(folder):
    """Which version of the skill a run had: a hash of its pages, or none."""
    pages = sorted(folder.rglob("*.md")) if folder.exists() else []
    return hashlib.sha256(b"".join(page.read_bytes() for page in pages)).hexdigest()[:12] if pages else None


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    does = parser.add_subparsers(dest="does", required=True)
    run = does.add_parser("run")
    run.add_argument("--app", required=True, help="a worktree's build of the app")
    run.add_argument("--skills", help="skills put together by ./build.sh agents DIR, in place of the build's own")
    run.add_argument("--arms", default="with,without")
    run.add_argument("--cases", help="some of cases/, by name (all of them)")
    run.add_argument("--repeats", type=int, default=1)
    run.add_argument("--at-once", type=int, default=4)
    run.add_argument("--model", default="sonnet")
    run.add_argument("--effort", default="high")
    run.add_argument("--reader", default="sonnet:high", help="the model, and its effort, that reads the picture: one that finds what's there (haiku missed whole cards)")
    run.add_argument("--judge", default="sonnet:medium", help="the one that marks the reader and the reply")
    run.add_argument("--by", choices=["claude", "hand"], default="claude", help="hand: someone else does each task.md, and the run waits (README.md)")
    run.add_argument("--agent", default="claude-code", help="what to call who did the work, in the viewer")
    run.add_argument("--name", help="the run's folder (the time)")
    run.add_argument("--note", help="a few words on what this run tries, for its name in the viewer")
    run.add_argument("--keep", metavar="RUN", help="take over what RUN drew with the very same skills, and only judge it again")
    run.add_argument("--no-send", action="store_true", help="leave OTel Desktop Viewer alone: only the report")
    for name in ("judge", "grade", "send"):
        other = does.add_parser(name)
        other.add_argument("run")
        if name == "judge":
            other.add_argument("--no-send", action="store_true", help="only the report, here too")
        if name == "send":
            other.add_argument("--note", help="a few words on what the run tried, for its name there")
    given = parser.parse_args()
    if given.does != "run":
        this = Run(given.run)
        if getattr(given, "note", None):
            this = Run(this.folder, {**this.about, "note": given.note})
        if given.does == "judge":
            this.each("judge", this.done())
    else:
        chosen = cases(given.cases.split(",") if given.cases else None)
        if not set(given.arms.split(",")) <= {"with", "without"}:
            parser.error(f"--arms takes with, without or both, not {given.arms}")
        this = Run(HOME / (given.name or time.strftime("%Y-%m-%d-%H%M")), {
            "app": str(Path(given.app).resolve()), "skills": given.skills and str(Path(given.skills).resolve()), "arms": given.arms.split(","), "cases": list(chosen), "repeats": given.repeats,
            "at_once": given.at_once, "model": given.model, "effort": given.effort, "reader": given.reader, "judge": given.judge, "by": given.by, "agent": given.agent,
            **({"note": given.note} if given.note else {})})
        this.open_worlds()
        if given.keep:
            this.keep(Run(given.keep))
        with ThreadPoolExecutor(4) as pool:   # each once, before the arms want it at the same time
            list(pool.map(lambda one: fetch(*one), this.cases.items()))
        this.each("draw", this.jobs)
        this.each("judge", [job for job in this.done() if job.load("judged") is None])
    print(this.report())
    if given.does != "grade" and not getattr(given, "no_send", False):
        this.send()
    print(f"\n{this.folder}/report.md")


if __name__ == "__main__":
    main()
