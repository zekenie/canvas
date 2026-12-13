"""What a room is worth, in numbers: counted from its record and its judges' answers, with no model asked."""
import json
import math

LONG = 1000   # about what a window shows across at 100%: past it, nobody sees both ends of an arrow at once

SCORES = {
    "Right": {"unit": "%", "better": "more", "is": "of what the two settled, the share that's on the board and right"},
    "Only words": {"unit": "%", "better": "less", "is": "of it, the share that's only words in a note though there's a shape for it"},
    "Stray notes": {"unit": "", "better": "fewer", "is": "notes on the board at the end that no arrow joins to anything, so they're words beside the diagram"},
    "Long arrows": {"unit": "", "better": "fewer", "is": f"arrows at the end with over {LONG:,} units between what they join, a reference's pill counting as what it's drawn to"},
    "Redrawn": {"unit": "×", "better": "less", "is": "how many times an arrow or a pill was drawn for each one that's there at the end; 1 is once each"},
    "Refused": {"unit": "%", "better": "less", "is": "draw scripts the app turned back"},
    "Commands": {"unit": "", "better": "fewer", "is": "shell commands the cartographer ran, from the first word said to the board's last change, for every ten things settled"},
}


def score(record, judged, board):
    scripts = [event for event in record if event["kind"] == "call" and "draw" in event["words"][:3] and "--dry-run" not in event["words"]]
    drawn = deleted = 0
    for call in scripts:
        for row in json.loads(call["out"]).get("changes", []) if call["exit"] == 0 and call["out"].startswith("{") else []:
            if row.get("kind") in ("arrow", "reference"):
                drawn += row["did"] in ("connected", "created")
                deleted += row["did"] == "deleted"
    when = {event["kind"]: event["t"] for event in record if event["kind"] in ("starts", "left")}
    commands = sum(event["kind"] == "runs" and event["tool"] == "Bash" and when["starts"] <= event["t"] <= when["left"] for event in record)
    facts = judged.get("coverage", {}).get("facts", [])
    share = lambda some: sum(some) / len(facts) if facts else None
    return {
        "Right": share([fact["is"] == "right" for fact in facts]),
        "Only words": share([fact["only_words"] for fact in facts]),
        **looks(board),
        "Redrawn": drawn / (drawn - deleted) if drawn > deleted else None,
        "Refused": sum(call["exit"] != 0 for call in scripts) / len(scripts) if scripts else None,
        "Commands": commands / len(facts) * 10 if facts else None,
    }


def looks(board):
    """The numbers that are the board's alone, so a replay has them too, with no judge."""
    shapes, joined, long = {row["id"]: row for row in board}, set(), 0
    for arrow in (row["connection"] for row in board if row.get("connection")):
        ends = [(arrow.get("via", {}).get(side) or arrow.get(side) or {}).get("id") for side in ("from", "to")]
        joined.update(ends)
        long += all(end in shapes for end in ends) and apart(*(shapes[end]["at"] for end in ends)) > LONG
    return {"Stray notes": sum(row["kind"] == "sticky-note" and row["id"] not in joined for row in board), "Long arrows": long}


def apart(one, other):
    """How far it is between two boxes, each a corner and a size: the least an arrow from one to the other has to cross."""
    return math.hypot(*(max(0, other[0][axis] - one[0][axis] - one[1][axis], one[0][axis] - other[0][axis] - other[1][axis]) for axis in (0, 1)))
