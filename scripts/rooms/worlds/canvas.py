"""The canvas world: what's on the table in a room about Infinite Canvas.

Each room gets a copy of the app of its own, hidden, with one empty board open and a socket no other app
listens at, so rooms run side by side and never reach the person's app or boards. Who uses `canvas` finds the
app's own command line on the PATH, recorded (`recorded/canvas`), with the skills the app carries for agents
(what `canvas install` puts in), in a sandbox that reaches that one socket and nothing else. Who sees the
`board` is handed pictures of it.

The engine knows none of this. It asks a world what the `tool` and a `script` of it are called, to `open` a place
for a room, what a call did in a line (`gist`), and to do work over with no model asked (`show`, pictured at the
zoom it's given, and `replay`). It asks a place for a `kit` (what a session gets to use a thing with), a `look`,
what's there at the end (`finish`), and to `close`. A place starts as the file beside its idea does
(`ideas/homeroom.canvasboard`), or empty.
"""
from __future__ import annotations

import json
import os
import signal
import subprocess
import tempfile
import threading
import time
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
DRAWS = ("draw", "apply")


class World:
    tool, script = "canvas", ".draw"

    def __init__(self, options, folder):
        if not options.get("app"):
            raise SystemExit("rooms: say which build to try, --app path/to/InfiniteCanvas.app")
        self.app = Path(options["app"]).resolve()
        self.canvas = self.app / "Contents/Helpers/canvas"
        self.agents = Path(options.get("skills") or self.app / "Contents/Resources/agents").resolve()
        self.skills = self.agents / "canvas"
        if not self.canvas.exists():
            raise SystemExit(f"rooms: {self.app} isn't a build of the app (./build.sh makes one)")
        if not (self.skills / "skills").is_dir():   # a room without the manual would say nothing about it
            raise SystemExit(f"rooms: there are no skills in {self.agents} (./build.sh agents DIR makes them)")
        if ".worktree." not in self.info("CFBundleIdentifier"):   # it would share the person's preferences, and push their boards' views out of them
            raise SystemExit(f"rooms: {self.app} is the main checkout's build, the person's own app. Build one in a worktree.")
        self.blank = folder / f"blank-{self.info('InfiniteCanvasBuild')}.canvasboard"
        if not self.blank.exists():   # the app writes it: only the app knows what a board's file says
            app = App(self, None)
            app.canvas("new", str(self.blank))
            app.quit()

    def about(self):
        return {"app": str(self.app), "build": self.info("InfiniteCanvasBuild"), "name": self.info("CFBundleName"), "skills": str(self.agents),
                "skill_bytes": sum(page.stat().st_size for page in (self.skills / "skills").rglob("*.md"))}

    def info(self, key):
        return subprocess.run(["plutil", "-extract", key, "raw", str(self.app / "Contents/Info.plist")], capture_output=True, text=True).stdout.strip()

    def open(self, folder, hear, starts=None):
        return Place(self, folder, hear, starts)

    def put(self, board, starts=None):
        """A board's file where a place begins."""
        own = Path(f"{starts}.canvasboard")
        board.write_bytes((own if starts and own.exists() else self.blank).read_bytes())
        return board

    def gist(self, call):
        """What a script that went in did, or what a picture is of, in a line for the log, with every warning word for word.
        None for any other call, whose answer is worth reading whole."""
        answer, did = read(call["out"]), {}
        if call["exit"] or not (command(call["words"]) == "draw" and "changes" in answer or command(call["words"]) == "capture"):
            return None
        if "zoom" in answer:
            did["a picture"] = [f"at {answer['zoom']}%"]
        for row in answer.get("changes", []):
            ends = [f"{row[end]}" + (f".{row[end + 'Row']}" if row.get(end + "Row") else "") for end in ("from", "to") if end in row]
            name = " -> ".join(ends) if len(ends) == 2 else row.get("title") or f"a {row.get('kind', 'shape')}"
            extra = [f"{key} {', '.join(row[key]) if isinstance(row[key], list) else row[key]}"
                     for key in ("also", "was", "channel", "via", "pushedPast", "replaced", "dropped") if row.get(key)]
            did.setdefault(row["did"], []).append(name + (f" ({', '.join(extra)})" if extra else ""))
        if answer.get("moved"):
            for way in ("down", "right"):
                if any(way in row for row in answer["moved"]):
                    did[f"pushed {way} to make room"] = [f"{row.get('title') or 'a ' + row['kind']} ({row[way]:g})" for row in answer["moved"] if way in row]
        if answer.get("outOfView"):
            did["out of view"] = [str(answer["outOfView"])]
        lines = [f"{what}: {', '.join(names)}" for what, names in did.items()] or ["nothing changed"]
        return "\n".join(lines + [f"warning: {warning['message'] if isinstance(warning, dict) else warning}" for warning in answer.get("warnings", [])])

    def show(self, scripts, place, zoom=None):
        """Draws a gap's scripts in order on an empty board, with no model, and says what each came to. Leaves the board at
        `place` with a picture beside it, for what only shows in one: of all of it, or at the `zoom` it shows at."""
        app, came_to = App(self, self.put(Path(f"{place}.canvasboard"))), []
        try:
            for script in scripts:
                run = app.run("draw", "-", given=script)
                came_to.append(self.gist({"exit": run.returncode, "words": ["draw"], "out": run.stdout}) or f"refused: {why(run.stderr, 'message')}")
            app.canvas("capture", f"{place}.png", "--root", "--scale", "2", *(["--zoom", str(zoom)] if zoom else []))
        finally:
            app.quit()
        return came_to[0] if len(came_to) == 1 else "\n".join(f"{number}. {what}" for number, what in enumerate(came_to, 1))

    def replay(self, calls, place, starts=None):
        """Draws a room's recorded scripts again, in order, with no model: for each, whether it went in then and now, or what
        it was refused for. A shape a script names by its id is found by the id it has this time. What's on the board at the
        end is left beside its picture."""
        app, names, rows = App(self, self.put(Path(f"{place}.canvasboard"), starts)), {}, []
        try:
            for call in calls:
                if command(call["words"]) not in DRAWS or "--dry-run" in call["words"]:
                    continue
                script, words = call["given"], without_board(call["words"])
                for old, new in names.items():
                    script, words = script and script.replace(old, new), [word.replace(old, new) for word in words]
                now = app.run(*words, given=script)
                for a, b in zip(read(call["out"]).get("changes", []), read(now.stdout).get("changes", [])):
                    if a.get("id") and b.get("id") and a.get("title") == b.get("title"):
                        names[a["id"]] = b["id"]
                rows.append({"call": call["id"], "then": why(call["err"], "reason") if call["exit"] else "in", "now": why(now.stderr, "reason") if now.returncode else "in"})
            app.canvas("capture", f"{place}.png", "--root", "--scale", "2")
            Path(f"{place}.json").write_text(json.dumps(app.rows("*"), indent=1, ensure_ascii=False))
        finally:
            app.quit()
        return rows


class App:
    """One hidden copy of the app. It's only ever asked to quit by the process id it gave for itself."""

    def __init__(self, world, board):
        self.world, self.socket = world, f"{tempfile.gettempdir()}/room-{uuid.uuid4().hex[:8]}.sock"
        subprocess.run(["open", "-n", "-g", "-j", "--env", f"CANVAS_SOCKET={self.socket}", "-a", str(world.app), *([str(board)] if board else []),
                        "--args", "-ApplePersistenceIgnoreState", "YES"], check=True)
        until, self.pid = time.time() + 30, None
        while True:
            answer = self.run("status", "--format", "json")
            if answer.returncode == 0:
                self.pid = json.loads(answer.stdout)["pid"]
                if not board or json.loads(self.run("boards", "--format", "json").stdout or "[]"):   # it answers before its board is open
                    return
            if time.time() > until:
                if self.pid:
                    self.quit()
                raise RuntimeError(f"the app never answered: {answer.stderr.strip() or 'its board never opened'}")
            time.sleep(0.1)

    def run(self, *words, given=None):
        return subprocess.run([str(self.world.canvas), *words], input=given, env={**os.environ, "CANVAS_SOCKET": self.socket}, capture_output=True, text=True)

    def canvas(self, *words, given=None):
        """What `canvas` answers, or None if it refused."""
        answer = self.run(*words, given=given)
        return json.loads(answer.stdout) if answer.returncode == 0 and answer.stdout.strip() else None

    def rows(self, query, *words):
        """What's on the board, for the harness itself. No answer is an error, never an empty board; a busy app gets a second try."""
        for _ in range(2):
            answer = self.canvas("--timeout", "60", "query", "--limit", "5000", *words, query)
            if answer is not None:
                return answer["rows"]
        raise RuntimeError(f"the app didn't say what's on the board ({query})")

    def quit(self):
        """As File › Quit does, so the board is saved. On a busy machine the app sometimes never hears it, so it's asked again,
        and one that still hasn't gone is stopped, with what it was last drawn saved by then (the app saves a board by itself)."""
        for ask in (self._ask, self._ask, lambda: os.kill(self.pid, signal.SIGTERM)):
            ask()
            until = time.time() + 15
            while time.time() < until:
                if subprocess.run(["ps", "-p", str(self.pid)], capture_output=True).returncode:
                    return
                time.sleep(0.1)

    def _ask(self):
        subprocess.run(["osascript", "-l", "JavaScript", "-e", "ObjC.import('AppKit'); "
                        f"$.NSRunningApplication.runningApplicationWithProcessIdentifier({self.pid}).terminate"], capture_output=True)


class Place:
    """A room's board. `hear` is told of every call an agent makes of `canvas`, once the board it left is pictured."""

    def __init__(self, world, folder, hear, starts):
        self.world, self.folder, self.hear = world, folder, hear
        self.board = world.put(folder / "board.canvasboard", starts)
        self.calls, self.changes, self.seen, self.looks = folder / "calls.jsonl", [], {}, 0
        (folder / "board").mkdir(exist_ok=True)
        self.calls.touch()
        self.app, self.open, self.heard = App(world, self.board), True, 0
        self.watcher = threading.Thread(target=self._watch, daemon=True)
        self.watcher.start()

    def kit(self, uses, keeps=()):
        """What a session is started with to use `canvas`, as an agent in Claude Code has it after `canvas install`
        (or its `manual` alone, to read), and the files it `keeps`, which it may write."""
        if not uses:
            return {}
        assert set(uses) <= {"canvas", "manual"}, f"the canvas world has no {uses}"
        own, shell = self.folder / "tmp", self.folder / "shell.sh"
        own.mkdir(exist_ok=True)
        shell.write_text(f"export TMPDIR='{own}'\n")   # the sandbox's own is one folder for every session there is
        # Not the room's folder itself: what the others were told, and what they thought, is written down there.
        reads = [str(place) for place in (own, self.folder / "desk", self.world.app, self.world.skills, HERE / "recorded")]
        return {"tools": ["Bash", "Read", "Skill"], "allowed": ["Bash", "Skill", *(f"Read(/{place}/**)" for place in reads), *(f"Read(/{file})" for file in keeps)],
                "plugins": [self.world.skills], "path": [HERE / "recorded"] if "canvas" in uses else [],
                "env": {"CANVAS_SOCKET": self.app.socket, "ROOM_CANVAS": str(self.world.canvas), "ROOM_CALLS": str(self.calls),
                        "CLAUDE_ENV_FILE": str(self.folder / "shell.sh")},
                "settings": {"sandbox": {"enabled": True, "autoAllowBashIfSandboxed": True, "allowUnsandboxedCommands": False,
                                         "filesystem": {"allowWrite": [str(self.calls), str(own), *map(str, keeps)], "denyRead": [str(Path.home()), str(self.folder.parents[1])],
                                                        "allowRead": [*reads, str(shell), str(self.calls), *map(str, keeps)]},
                                         "network": {"allowUnixSockets": [self.app.socket], "allowedDomains": []}}}}

    def look(self, view, who):
        """Pictures of what changed since `who` last looked, as (caption, file); none when nothing did."""
        assert view == "board", f"the canvas world has no {view} to see"
        until = time.time() + 5
        while self.heard < self.calls.read_text().count("\n") and time.time() < until:   # the last call may not have been read yet
            time.sleep(0.05)
        so_far, pictures = len(self.changes), []
        fresh = self.changes[self.seen.get(who, 0):so_far]
        there = {row["id"] for row in self.app.rows("*", "--brief")} if fresh else set()
        for board in list(dict.fromkeys(change["board"] for change in reversed(fresh)))[:3]:
            name = next((change["title"] for change in fresh if change["board"] == board), None)
            where = ["--root"] if board == "root" else ["--in", f"#{board}"]
            whole = self._picture(who, *where)
            if not whole:
                continue
            pictures.append((f"The board inside {name}:" if name else "The board:", whole[0]))
            new = list(dict.fromkeys(shape for change in fresh if change["board"] == board for shape in change["shapes"] if shape in there))
            if whole[1] < 60 and new:   # too small to read: what's new, closer
                near = self._picture(who, *(word for shape in new[-8:] for word in ("--shape", f"#{shape}")))
                if near and near[1] > whole[1] * 1.2:
                    pictures.append(("Closer, what's new:", near[0]))
        if pictures:   # what couldn't be pictured now is still new the next time
            self.seen[who] = so_far
        return pictures

    def _picture(self, who, *words):
        self.looks += 1
        file = self.folder / "board" / f"{who}-{self.looks:03}.png"
        answer = self.app.canvas("capture", str(file), *words)
        return (file, answer["zoom"]) if answer else None

    def _watch(self):
        """Reads the calls as they're written down."""
        with open(self.calls) as file:
            rest = ""
            while True:
                done = not self.open
                rest += file.read()
                *lines, rest = rest.split("\n")
                for line in lines:
                    self._heard(json.loads(line))
                if done:
                    return
                time.sleep(0.1)

    def _heard(self, call):
        self.heard += 1
        call["id"] = f"C{self.heard}"
        if command(call["words"]) in DRAWS and call["exit"] == 0 and "--dry-run" not in call["words"]:
            answer = read(call["out"])
            rows = [row for row in answer.get("changes", []) if row.get("did") != "unchanged"]
            if rows or "changes" not in answer:   # one it can't read (`--format text`) may have changed anything
                on = answer.get("on") or {}
                self.changes.append({"call": call["id"], "board": on.get("board", "root"), "title": on.get("title"),
                                     "shapes": [row["id"] for row in rows if row.get("id") and row["did"] != "deleted"]})
                file = self.folder / "board" / f"{call['id']}.png"
                if self.app.canvas("capture", str(file), *(["--root"] if on.get("board", "root") == "root" else ["--in", f"#{on['board']}"])):
                    call["picture"] = f"board/{file.name}"
        self.hear(call)

    def finish(self):
        """Leaves what's on the board at the end for the judges: every shape (board.json), and pictures of every board,
        whole (end.png) and, where that's too far out to read, in parts (end-1.png, …)."""
        everything = self.app.rows("*")
        (self.folder / "board.json").write_text(json.dumps(everything, indent=1, ensure_ascii=False))
        within = lambda board: [row for row in everything if row["board"] == board and row["kind"] not in ("arrow", "frame", "database")]
        for name, board in [("end", "root"), *((f"end-{row.get('title') or row['id']}".replace("/", "-"), row["id"]) for row in everything if row["kind"] == "subboard")]:
            where = ["--root"] if board == "root" else ["--in", f"#{board}"]
            whole = self.app.canvas("capture", str(self.folder / "board" / f"{name}.png"), *where, "--scale", "2")
            if whole and whole["zoom"] < 60:
                for number, part in enumerate(parts(within(board)), 1):
                    self.app.canvas("capture", str(self.folder / "board" / f"{name}-{number}.png"), *(word for row in part for word in ("--shape", f"#{row['id']}")))
        return {"shapes": len(everything), "flagged": len(self.app.rows(":invalid, :warned, :incomplete", "--brief"))}

    def close(self):
        self.open = False
        self.watcher.join(30)
        self.app.quit()


def parts(shapes, width=2000, height=1500):
    """A board's shapes in groups near each other, each small enough to read in one picture."""
    left, top = (min(shape["at"][0][axis] for shape in shapes) for axis in (0, 1))
    right, bottom = (max(shape["at"][0][axis] + shape["at"][1][axis] for shape in shapes) for axis in (0, 1))
    wide, high = (right - left) / width, (bottom - top) / height
    if len(shapes) == 1 or max(wide, high) <= 1:
        return [shapes]
    axis = 0 if wide > high else 1
    shapes = sorted(shapes, key=lambda shape: shape["at"][0][axis] + shape["at"][1][axis] / 2)
    return parts(shapes[:len(shapes) // 2], width, height) + parts(shapes[len(shapes) // 2:], width, height)


def read(text):
    try:
        found = json.loads(text)
        return found if isinstance(found, dict) else {}
    except ValueError:
        return {}


def why(refusal, key):
    """What a refusal says, from its first error when there are several."""
    error = read(refusal).get("error") or {}
    return (error.get("errors") or [error])[0].get(key)


def command(words):
    """Which of its commands `canvas` was run with: the first word that's no option, nor an option's value."""
    skip = False
    for word in words:
        if skip:
            skip = False
        elif word in ("--format", "--socket", "--timeout", "--board"):
            skip = True
        elif not word.startswith("-"):
            return word
    return None


def without_board(words):
    """A script's words without `--board`, whose number was another app's."""
    kept, skip = [], False
    for word in words:
        if skip:
            skip = False
        elif word == "--board":
            skip = True
        elif not word.startswith("--board="):
            kept.append(word)
    return kept
