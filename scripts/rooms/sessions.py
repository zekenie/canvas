"""A live Claude Code session with no one at the keyboard.

`Session` stays up for as long as its room does. What it's told goes in as it happens, also while it's in
the middle of something (Claude Code hands it over between two tool calls), and everything it says, thinks
and runs comes out as events. `ask_once` is the other shape: one question, one answer held to a JSON Schema,
which is how a judge is asked.

Every session is a stranger to this repository: no CLAUDE.md, no memory, no settings, hooks, plugins or MCP
servers of the person's, and none of the caller's environment. It knows what it's told here and no more, since
an agent that knows the app from the inside would walk past the gaps a room is there to find.
"""
from __future__ import annotations

import base64
import json
import os
import shutil
import subprocess
import threading
import time
from pathlib import Path


def claude():
    """The `claude` on the PATH, by its real place (version managers put links there that go away)."""
    found = shutil.which("claude")
    if not found:
        raise SystemExit("rooms: there is no `claude` on the PATH")
    return found


def clean_environment(path=(), extra=None):
    """What a session's process is given: who the person is (Claude Code's sign-in needs it) and a plain PATH."""
    keep = {key: os.environ[key] for key in ("HOME", "USER", "LOGNAME", "TMPDIR") if key in os.environ}
    places = [*map(str, path), str(Path(claude()).parent), str(Path(os.path.realpath(claude())).parent)]
    if shutil.which("node"):
        places.append(str(Path(shutil.which("node")).parent))
    return {**keep, "SHELL": "/bin/zsh", "LANG": "en_US.UTF-8", "TERM": "dumb",
            "PATH": ":".join([*places, "/usr/bin", "/bin", "/usr/sbin", "/sbin"]),
            "CLAUDE_CODE_DISABLE_AUTO_MEMORY": "1", "DISABLE_AUTOUPDATER": "1", **(extra or {})}


def arguments(model, effort=None, tools=(), allowed=(), settings=None, plugins=(), system=None, adds=None):
    words = [claude(), "-p", "--model", model, "--setting-sources", "", "--strict-mcp-config", "--permission-prompts", "none",
             "--tools", ",".join(tools), "--settings", json.dumps({"showThinkingSummaries": True, **(settings or {})}), "--verbose"]
    if effort:
        words += ["--effort", effort]
    if allowed:
        words += ["--allowedTools", *allowed]
    for folder in plugins:
        words += ["--plugin-dir", str(folder)]
    if system is not None:
        words += ["--system-prompt", system]
    if adds is not None:
        words += ["--append-system-prompt", adds]
    return words


def picture(file):
    """A picture file as a block of a message."""
    return {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": base64.b64encode(Path(file).read_bytes()).decode()}}


class Session:
    """One role's session. `hear(kind, what)` is told each thing it does: `thinks`, `writes` (text), `runs`
    (a tool's input), `gets` (a tool's answer), `loads` (a skill's page put before it), `denied` (Claude Code
    wouldn't let it) and `spent` (a turn's end, with what the session has cost). Asking one that's gone, or whose
    turns keep failing, raises."""

    def __init__(self, name, folder, raw, hear, env=None, path=(), **kind):
        self.name, self.hear, self.raw = name, hear, open(raw, "a")
        self.lock = threading.Condition()
        self.sent = self.taken = self.turns = self.failures = 0
        self.busy, self.gone, self.last_event, self.answer, self.cost, self.usage, self.trouble = False, False, time.time(), "", 0.0, {}, None
        self.process = subprocess.Popen(
            [*arguments(**kind), "--input-format", "stream-json", "--output-format", "stream-json", "--replay-user-messages"],
            cwd=str(folder), env=clean_environment(path, env), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        threading.Thread(target=self._read, daemon=True).start()

    def tell(self, text, pictures=()):
        """Hands it something now, whatever it's doing."""
        with self.lock:
            if self.gone:
                return
            self.sent, self.last_event = self.sent + 1, time.time()
            content = [{"type": "text", "text": text}]
            for caption, file in pictures:
                content += [{"type": "text", "text": caption}, picture(file)]
            self.process.stdin.write(json.dumps({"type": "user", "message": {"role": "user", "content": content}}) + "\n")
            self.process.stdin.flush()

    def wait(self, timeout):
        """Waits until it has taken in all it was told and has nothing left to do; False if it hasn't by then."""
        until = time.time() + timeout
        with self.lock:
            while not self.gone:
                # Lines handed over together can come back as one, so a session that ended a turn and has been
                # silent since is done too.
                if not self.busy and self.turns and (self.taken >= self.sent or time.time() - self.last_event > 8):
                    return True
                if time.time() >= until:
                    return False
                self.lock.wait(0.5)
            return False

    def ask(self, text, pictures=(), timeout=300):
        """Tells it something and waits for what it writes back."""
        self.answer = ""
        self.tell(text, pictures)
        self.wait(timeout)
        while self.resumed():
            self.wait(timeout)
        return self.answer.strip()

    def resumed(self):
        """Whether it has just been told to go on, its last turn having failed: the network goes, a computer sleeps. Raises
        if it's gone, or for the third turn that failed."""
        if self.trouble and not self.gone and self.failures < 2:
            self.failures, self.trouble = self.failures + 1, None
            self.tell("(The connection dropped there, and that was lost. Go on from where you were.)")
            return True
        if self.trouble or self.gone:
            raise RuntimeError(f"{self.name}: {self.trouble or 'its session ended'}")
        return False

    def interrupt(self):
        with self.lock:
            if not self.gone:
                self.process.stdin.write(json.dumps({"type": "control_request", "request_id": "stop", "request": {"subtype": "interrupt"}}) + "\n")
                self.process.stdin.flush()

    def close(self):
        with self.lock:
            if not self.gone:
                try:
                    self.process.stdin.close()
                except OSError:
                    pass
        try:
            self.process.wait(20)
        except subprocess.TimeoutExpired:
            self.process.kill()
        self.raw.close()

    def _read(self):
        for line in self.process.stdout:
            self.raw.write(line)
            self.raw.flush()
            try:
                event = json.loads(line)
            except ValueError:
                continue
            try:
                for kind, what in self._take(event):
                    self.hear(kind, what)
            except Exception as error:   # what it heard is in the raw file; a room that waits on a dead reader waits for good
                self.trouble = f"couldn't read an event ({type(error).__name__}: {error})"
        with self.lock:
            self.gone, self.busy = True, False
            self.lock.notify_all()

    def _take(self, event):
        """What an event of the stream says happened, and what it makes of `busy`."""
        found, kind = [], event.get("type")
        with self.lock:
            self.last_event = time.time()
            message = event.get("message")
            content = message.get("content") if isinstance(message, dict) else None
            if kind == "user" and event.get("isReplay"):
                self.taken, self.busy = self.taken + 1, True
            elif kind == "user" and isinstance(content, list):
                if event.get("isSynthetic") and plain(content).startswith("Base directory for this skill"):   # not its own asides
                    found.append(("loads", {"text": plain(content)[:200], "size": len(plain(content).encode())}))
                for part in content:
                    if part.get("type") == "tool_result":
                        found.append(("gets", {"id": part.get("tool_use_id"), "error": bool(part.get("is_error")), "text": plain(part.get("content"))}))
            elif kind == "assistant":
                self.busy = True
                for part in content or []:
                    if part["type"] == "thinking" and part.get("thinking", "").strip():
                        found.append(("thinks", part["thinking"].strip()))
                    elif part["type"] == "text" and part["text"].strip():
                        found.append(("writes", part["text"].strip()))
                    elif part["type"] == "tool_use":
                        found.append(("runs", {"id": part["id"], "tool": part["name"], "input": part["input"]}))
            elif event.get("subtype") == "permission_denied":
                found.append(("denied", {"id": event.get("tool_use_id"), "tool": event.get("tool_name"), "text": message}))
            elif kind == "result":
                self.busy, self.turns = False, self.turns + 1
                if event.get("is_error"):
                    self.trouble = f"its turn failed ({event.get('subtype')}): {str(event.get('result'))[:300]}"
                self.answer = event.get("result") or ""
                self.cost, self.usage = event.get("total_cost_usd") or self.cost, event.get("modelUsage") or self.usage
                found.append(("spent", {"usd": self.cost, "usage": self.usage, "how": event.get("subtype")}))
            self.lock.notify_all()
        return found


def plain(content):
    """A tool's answer as text, its pictures said to be there."""
    if isinstance(content, str):
        return content
    return "\n".join(part.get("text", "") if part.get("type") == "text" else f"[{part.get('type')}]" for part in content or [])


def ask_once(prompt, schema, folder, model, effort=None, timeout=1200, env=None, path=(), raw=None, **kind):
    """One question, answered by the schema: (answer, what it cost). Raises if none came."""
    run = subprocess.run([*arguments(model=model, effort=effort, **kind), "--no-session-persistence", "--output-format", "stream-json", "--json-schema", json.dumps(schema)],
                         cwd=str(folder), env=clean_environment(path, env), input=prompt, capture_output=True, text=True, timeout=timeout)
    if raw:
        Path(raw).write_text(run.stdout)
    for line in reversed(run.stdout.splitlines()):
        try:
            event = json.loads(line)
        except ValueError:
            continue
        if event.get("type") == "result":
            if event.get("structured_output") is None:
                raise RuntimeError(f"no answer by the schema ({event.get('subtype')}): {str(event.get('result'))[:400]}")
            return event["structured_output"], event.get("total_cost_usd") or 0.0
    raise RuntimeError(f"claude ended without a result (exit {run.returncode}): {(run.stdout or run.stderr)[-400:]}")
