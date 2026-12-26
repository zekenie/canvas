"""`gh` and `canvas` as canvas-github's github-act runs them, standing in for both: it reaches nothing. GitHubActTests runs it through a
two-line program of each name, on a PATH of its own, as `github_stand_in.py gh|canvas ARGS...`.

The folder $STAND_IN names holds world.json, what the two answer, and calls.jsonl, a line for each call made of them.

world.json:
  reads      what `canvas github` answers, a call each, the last from then on: an object, or {"fail": words} or {"text": words}
  login      whose account `gh` acts as; tokenLogin, whose with GH_TOKEN set
  write      what a call that writes gets: {"status": 202, "body": {...}}, {"silent": words} (no answer), {"die": true} (killed)
  polls      what asking about a merge gets, the same way, a call each, the last from then on
  cutOff     "user" or "write": at that call, whoever called is told to stop, as when its caller gives up waiting
"""
import json
import os
import signal
import sys
import time


def stop_the_caller():
    os.kill(os.getppid(), signal.SIGTERM)
    time.sleep(30)   # still waiting when the caller's gone


def answer(reply):
    """A reply as `gh api --include` prints it."""
    if "silent" in reply:
        print(reply["silent"], file=sys.stderr)
        return 1
    if "die" in reply:
        os.kill(os.getpid(), signal.SIGKILL)
    status, body = reply["status"], reply.get("body", {})
    sys.stdout.write("HTTP/2.0 %d Stand-in\r\nContent-Type: application/json\r\n\r\n%s" % (status, json.dumps(body)))
    if status >= 300:
        print("gh: %s (HTTP %d)" % (body.get("message", "refused"), status), file=sys.stderr)
        return 1
    return 0


def main(tool, words):
    folder = os.environ["STAND_IN"]
    with open(os.path.join(folder, "world.json")) as file:
        world = json.load(file)
    log = os.path.join(folder, "calls.jsonl")
    calls = []
    if os.path.exists(log):
        with open(log) as file:
            calls = [json.loads(line) for line in file]

    method = None
    path = None
    if tool == "gh":
        if words[:1] != ["api"]:
            print("the stand-in answers gh api alone", file=sys.stderr)
            return 1
        rest = words[1:]
        sends = False
        while rest:
            word = rest.pop(0)
            if word in ("--hostname", "--method", "-X", "-f", "-F", "--input"):
                value = rest.pop(0)
                if word in ("--method", "-X"):
                    method = value
                sends = sends or word in ("-f", "-F", "--input")
            elif word != "--include":
                path = word
        method = method or ("POST" if sends else "GET")

    kind = "read" if tool == "canvas" else "write" if method != "GET" else "user" if path == "user" else "poll"
    with open(log, "a") as file:
        file.write(json.dumps({"kind": kind, "words": words, "method": method, "path": path}) + "\n")
    before = sum(1 for call in calls if call["kind"] == kind)

    if world.get("cutOff") == kind:
        stop_the_caller()
    if kind == "read":
        reads = world["reads"]
        reply = reads[min(before, len(reads) - 1)]
        if "fail" in reply:
            print(json.dumps({"error": {"reason": "unavailable", "message": reply["fail"]}}), file=sys.stderr)
            return 1
        print(reply["text"] if "text" in reply else json.dumps(reply))
        return 0
    if kind == "user":
        print(json.dumps({"login": world["tokenLogin"] if os.environ.get("GH_TOKEN") else world.get("login", "zed")}))
        return 0
    if kind == "write":
        return answer(world["write"])
    polls = world["polls"]
    return answer(polls[min(before, len(polls) - 1)])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2:]))
