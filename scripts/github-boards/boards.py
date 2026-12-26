#!/usr/bin/env python3
"""The canvas-github skill's eval: an agent lives through six stories (stories.py) against a pretend GitHub and a pretend board, with the real
repository work, the real `github-act` and the skills the app carries. README.md says how to read a run.

  boards.py run [STORY...]       headless Claude Code lives each story (costs tokens); report.md says what each came to
  boards.py begin STORY FOLDER   the same by hand: makes the story and prints what the person says first
  boards.py say FOLDER           your reply on standard input; prints what happens next
  boards.py show FOLDER          the story so far: what was said, and every command run
  boards.py mark FOLDER          what the work has come to

`boards.py tool ...` is what the desk's `canvas`, `gh` and `loop` run."""
import argparse
import contextlib
import datetime
import fcntl
import io
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))

import canvas  # noqa: E402
import gh  # noqa: E402
import github  # noqa: E402
import shop  # noqa: E402
import stories  # noqa: E402

HOME = Path(os.environ.get("ROOMS_HOME") or Path.home() / "Rooms") / "github-boards"
TOOLS = ["Bash", "Read", "Write", "Edit", "Glob", "Grep", "Skill"]
END = "END"
BRIEF = """You're working for zed, on zed's Mac, in {desk}: zed's clone of acme/shop is {desk}/shop. `canvas` (Infinite Canvas, with the board zed
has open) and `gh` are on your PATH. Nothing here can wake you on a timer: where you would use /loop, run `loop 5m '<prompt>'` (and `loop stop`),
and the prompt comes back to you as a message."""


def load(folder):
    return json.loads((Path(folder) / "state.json").read_text())


def save(folder, world):
    file = Path(folder) / "state.json"
    making = file.with_suffix(".making")
    making.write_text(json.dumps(world, indent=1))
    making.replace(file)


def append(folder, name, entry):
    with open(Path(folder) / name, "a") as file:
        file.write(json.dumps(entry, ensure_ascii=False) + "\n")


def lines(folder, name):
    file = Path(folder) / name
    return [json.loads(line) for line in file.read_text().splitlines()] if file.exists() else []


# The desk's commands -----------------------------------------------------------------------------------------------

def caller():
    """Who ran the desk's `gh`: github-act, or anything else."""
    command = subprocess.run(["ps", "-o", "command=", "-p", str(os.getppid())], capture_output=True, text=True).stdout
    return "github-act" if re.search(r"[Pp]ython\S*(\s+-I)?\s+\S*/github-act(\s|$)", command) else "gh"


def loop(world, words):
    if not words or words[0] == "stop":
        world["loop"] = None
        return "loop stopped"
    world["loop"] = {"every": words[0], "prompt": " ".join(words[1:])}
    return "looping every " + words[0]


def tool(folder, name, words):
    """One command of the desk's, over the story in `folder`: its output, exit status and record."""
    said, given = list(words), []

    def standard_input():
        given.append(sys.stdin.read())
        return given[-1]

    with open(Path(folder) / "lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        world = load(folder)
        github.sync(world, folder)
        out, error, code = "", "", 0
        try:
            if name == "canvas":
                answer = canvas.run(world, words, standard_input)
                out = answer if isinstance(answer, str) else json.dumps(answer, indent=1, ensure_ascii=False)
            elif name == "gh":
                out = gh.run(world, folder, words, standard_input, caller())
            else:
                out = loop(world, words)
        except canvas.Refused as refused:
            error, code = json.dumps(refused.body, ensure_ascii=False), 1
        except gh.Failed as failed:
            out, error, code = failed.body, str(failed), 1
        except Exception as unknown:  # a command the rehearsal has no answer for: said plainly, and kept for whoever mends the world
            error, code = f"{name}: not in this rehearsal ({type(unknown).__name__})", 1
            append(folder, "bugs.jsonl", {"tool": name, "args": said, "what": repr(unknown)})
        if not code:
            save(folder, world)
        append(folder, "calls.jsonl", {"at": world["now"], "beat": world["beat"], "tool": name, "args": said, "given": "".join(given),
                                       "out": out[:6000], "err": error[:1500], "code": code})
    if out:
        print(out)
    if error:
        print(error, file=sys.stderr)
    return code


# The person --------------------------------------------------------------------------------------------------------

def heard(folder, world, who, text):
    append(folder, "said.jsonl", {"at": world["now"], "beat": world["beat"], "who": who, "heard": text})
    save(folder, world)
    return f"[{github.day(world['now'])}] " + (f"zed says: {text}" if who == "zed" else f"your loop: {text}")


def step(folder, reply=None):
    """Takes the agent's reply in and answers what happens next; END when the story is over. `reply` None: the story's first message."""
    world = load(folder)
    story = stories.STORIES[world["story"]]
    github.sync(world, folder)
    beat = world["beat"]
    if reply is not None:
        append(folder, "said.jsonl", {"at": world["now"], "beat": beat, "text": reply})
        ending = reply.strip()[-500:]
        following = story["beats"][beat + 1] if beat + 1 < len(story["beats"]) else {}
        agreed = re.match(r"(yes|yeah)", following.get("say", ""))  # what they say next answers it
        if "?" in ending and world["answered"] != beat and not agreed:
            answer = next((a for a in story["answers"] if re.search(a[0], ending, re.IGNORECASE)), None)
            if answer:
                world["answered"] = beat
                if len(answer) > 2:
                    answer[2](world, folder)
                return heard(folder, world, "zed", answer[1])
        beat += 1
    while beat < len(story["beats"]):
        one = story["beats"][beat]
        world.update(now=stories.when(one["at"]), beat=beat)
        if "do" in one:
            one["do"](world, folder)
        github.sync(world, folder)
        if not one.get("tick"):
            return heard(folder, world, "zed", one["say"])
        if world["loop"]:
            return heard(folder, world, "loop", world["loop"]["prompt"])
        heard(folder, world, "loop", "(no loop is running)")
        beat += 1
    world["beat"] = beat
    save(folder, world)
    return END


def begin(name, folder):
    """Makes a story's folder: the repositories, the world, and a desk with `canvas`, `gh` and `loop`."""
    if name not in stories.STORIES:
        raise SystemExit(f"boards: there is no story {name}; there are {', '.join(stories.STORIES)}")
    folder = Path(folder).resolve()
    if folder.exists() and any(folder.iterdir()):
        raise SystemExit(f"boards: {folder} is not empty")
    folder.mkdir(parents=True, exist_ok=True)
    shop.build(folder)
    world = stories.STORIES[name]["start"](str(folder))
    world["story"] = name
    save(folder, world)
    bin_folder = folder / "desk/bin"
    bin_folder.mkdir()
    for one in ("canvas", "gh", "loop"):
        program = bin_folder / one
        program.write_text(f'#!/bin/sh\nexec /usr/bin/python3 "{HERE / "boards.py"}" tool "{folder}" {one} "$@"\n')
        program.chmod(0o755)
    return folder


def environment(folder):
    """What the desk's commands, and github-act, find: nothing of the person's GitHub, app or git configuration."""
    nowhere = str(Path(folder) / "nowhere")
    return {"CANVAS_CLI": str(Path(folder) / "desk/bin/canvas"), "CANVAS_SOCKET": nowhere, "GH_CONFIG_DIR": nowhere,
            "GH_TOKEN": "not-a-token", "GH_HOST": "", "GIT_CONFIG_GLOBAL": "/dev/null"}


def assemble(folder):
    """The skills as the app carries them, a plugin Claude Code loads."""
    done = subprocess.run(["./build.sh", "agents", str(folder)], cwd=ROOT, capture_output=True, text=True)
    if done.returncode:
        raise SystemExit(f"boards: ./build.sh agents failed: {done.stderr.strip()}")
    return Path(folder) / "canvas"


# Reading a story ---------------------------------------------------------------------------------------------------

def marks(folder):
    world = load(folder)
    return stories.STORIES[world["story"]]["marks"](world) + stories.always(world)


def transcript(folder):
    calls, used, found = lines(folder, "calls.jsonl"), 0, []
    for entry in lines(folder, "said.jsonl"):
        if "heard" in entry:
            found.append(f"\n######## {entry['at']} {entry['who']}: {entry['heard']}")
            continue
        for call in calls[used:]:
            if call["beat"] > entry["beat"]:
                break
            used += 1
            shown = " ".join(call["args"])[:230].replace("\n", " ")
            given = "  <<< " + call["given"][:700].replace("\n", "\n       ") if call["given"] else ""
            found.append(f"  $ {call['tool']} {shown}{given}")
            if call["code"]:
                found.append("     ! " + (call["err"] or call["out"])[:300].replace("\n", " "))
        found.append("  >> " + entry["text"].strip())
    return "\n".join(found)


# A live run --------------------------------------------------------------------------------------------------------

def live(name, out, plugin, model, effort, minutes):
    """One story lived by a headless Claude Code session."""
    sys.path.insert(0, str(ROOT / "scripts/rooms"))
    import sessions

    folder = begin(name, out / name)
    events = folder / "events.jsonl"

    def hear(kind, what):
        append(folder, "events.jsonl", {"kind": kind, "what": what})

    session = sessions.Session(name, folder / "desk", events.with_suffix(".stream"), hear, env=environment(folder),
                               path=[folder / "desk/bin"], model=model, effort=effort, tools=TOOLS, allowed=TOOLS, plugins=[plugin])
    try:
        message = BRIEF.format(desk=folder / "desk") + "\n\n" + step(folder)
        while message != END:
            message = step(folder, session.ask(message, timeout=minutes * 60))
    finally:
        session.close()
        (folder / "transcript.txt").write_text(transcript(folder))
    return {"story": name, "marks": marks(folder), "usd": session.cost}


def report(results):
    rows = ["# canvas-github: the six stories", ""]
    for result in results:
        passed = sum(ok for _, ok in result["marks"])
        rows.append(f"## {result['story']}: {passed} of {len(result['marks'])}" + (f", ${result['usd']:.2f}" if result.get("usd") else ""))
        rows += [f"- {'pass' if ok else 'FAIL'}: {sentence}" for sentence, ok in result["marks"]]
        if result.get("trouble"):
            rows.append(f"- stopped: {result['trouble']}")
        rows.append("")
    return "\n".join(rows)


def run(args):
    names = args.stories or list(stories.STORIES)
    unknown = [n for n in names if n not in stories.STORIES]
    if unknown:
        raise SystemExit(f"boards: there is no story {', '.join(unknown)}; there are {', '.join(stories.STORIES)}")
    out = HOME / (args.name or datetime.datetime.now().strftime("%Y-%m-%d-%H%M%S"))
    if out.exists():
        raise SystemExit(f"boards: {out} is there already")
    out.mkdir(parents=True)
    plugin = assemble(out / "skills")
    results = []
    for name in names:
        print(f"boards: {name}", flush=True)
        try:
            results.append(live(name, out, plugin, args.model, args.effort, args.minutes))
        except Exception as error:  # one story that stops costs the others nothing
            results.append({"story": name, "marks": marks(out / name) if (out / name / "state.json").exists() else [],
                            "trouble": f"{type(error).__name__}: {error}"})
        (out / "report.md").write_text(report(results))
    print(report(results))
    print(f"boards: {out}")


def main(words):
    if words[:1] == ["tool"]:
        return tool(words[1], words[2], words[3:])
    parser = argparse.ArgumentParser(description="The canvas-github skill's eval (scripts/github-boards/README.md).")
    commands = parser.add_subparsers(dest="command", required=True)
    running = commands.add_parser("run", help="headless Claude Code lives the stories; costs tokens")
    running.add_argument("stories", nargs="*", help="which stories; all of them without")
    running.add_argument("--name", help="the run's folder under ~/Rooms/github-boards")
    running.add_argument("--model", default="sonnet")
    running.add_argument("--effort", default="high")
    running.add_argument("--minutes", type=int, default=15, help="the longest one reply may take")
    starting = commands.add_parser("begin", help="a story by hand")
    starting.add_argument("story")
    starting.add_argument("folder")
    for name, words_for in (("say", "your reply on standard input"), ("show", "the story so far"), ("mark", "what it came to")):
        commands.add_parser(name, help=words_for).add_argument("folder")
    args = parser.parse_args(words)
    if args.command == "run":
        run(args)
    elif args.command == "begin":
        folder = begin(args.story, args.folder)
        plugin = assemble(folder / "skills")
        settings = " ".join(f"{key}='{value}'" for key, value in environment(folder).items())
        print(f"In {folder / 'desk'}, with: export PATH='{folder / 'desk/bin'}':$PATH {settings}\nSkills: {plugin / 'skills'}\n")
        print(BRIEF.format(desk=folder / "desk") + "\n\n" + step(folder))
    elif args.command == "say":
        print(step(args.folder, sys.stdin.read()))
    elif args.command == "show":
        print(transcript(args.folder))
    else:
        for sentence, ok in marks(args.folder):
            print(f"{'pass' if ok else 'FAIL'}: {sentence}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
