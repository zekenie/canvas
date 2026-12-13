#!/usr/bin/env python3
"""Evals for a type's formulas and the model that keeps its words and its schema in step (TypeSync): do words that ask for a value
worked out come back as a field with a formula that reads only what the type can read, and nothing else get one?
The request is put together as the app puts it: the system prompts, max_tokens, the model and its effort out of
Sources/Types/Sync/SchemaPrompts.swift (`toSchemaSystem`, `toSchemaTitle`, `toSchemaNewTitle`, `toSchemaFormulas` and the
to-prompt three), the user message as `SchemaPrompts.toSchema` and `toPrompt` lay it out with `reads` (what a formula of the type can
read, as FormulaReads words it), and the answer read as `SchemaPrompts.parse` reads it.

    python3 formula_evals.py --check                   # read the prompts and settings, self-test the scoring; no call
    python3 formula_evals.py                           # every case in formula_cases.py, three times
    python3 formula_evals.py --runs 1 --only average,typed_total -v
    EVAL_EFFORT=high python3 formula_evals.py          # another effort than the app's

A to-schema answer is right when its formulas are the ones the case lists (field by field, spacing and case aside), the formulas it
was sent come back as they were, no formula reads a name the case doesn't list, and no field has one the case doesn't ask for. A
to-prompt answer says what the case lists, in words, and never the formula's own text.
Reads the key from ~/Library/Application Support/InfiniteCanvas/anthropic-api-key (where the app's Settings saves it), else
$ANTHROPIC_API_KEY, and never prints it (evalkit).
"""
import argparse
import concurrent.futures
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from evalkit import SOURCES, Fatal, block, call, literal, load_key, number_setting, read_swift, text_setting, unwrap  # noqa: E402
from formula_cases import TO_PROMPT, TO_SCHEMA  # noqa: E402

SWIFT = os.path.join(SOURCES, "Types", "Sync", "SchemaPrompts.swift")
NO_CHANGE = "NO_CHANGE"
KEYWORD = "x-canvas-formula"
FUNCTIONS = "sum avg min max count any all first last sort unique join contains if round abs date year month day".split()
WORDS = "and or not yes no today me blank title color inside parent incoming outgoing from to arrow".split()


def swift_settings():
    src = read_swift(SWIFT)
    lit = lambda name: literal(src, name, SWIFT)  # noqa: E731
    return {"to_schema": lit("toSchemaSystem") + "\n" + lit("toSchemaTitle") + "\n" + lit("toSchemaNewTitle") + "\n" + lit("toSchemaFormulas"),
            "to_prompt": lit("toPromptSystem") + "\n" + lit("toPromptTitle") + "\n" + lit("toPromptFormulas"),
            "model": text_setting(src, "model", SWIFT), "effort": text_setting(src, "effort", SWIFT),
            "tokens": {"to_schema": int(number_setting(src, "toSchemaMaxTokens", SWIFT)), "to_prompt": int(number_setting(src, "toPromptMaxTokens", SWIFT))}}


# ------------------------------------------------------------------ the request, as the app sends it

def reads_text(reads):
    """FormulaReads.text: the values, then the rows with the type they lead to and what each of those has."""
    def value(label, kind):
        return f"{label} ({kind})"
    lines = ["Values:"] + ([f"- {value(*v)}" for v in reads["values"]] or ["- none"]) + ["Rows:"]
    for label, far, values in reads["rows"]:
        lines.append(f"- {label} ({far})" + (": " + ", ".join(value(*v) for v in values) if values else ""))
    if not reads["rows"]:
        lines.append("- none")
    return "\n".join(lines)


def schema_text(case, key="schema"):
    """The schema as TypeSync sends it: the note's name as the root "title", first."""
    fields = case.get(key)
    if fields is None:
        return None
    return json.dumps({"title": case["name"], "type": "object", "properties": fields}, indent=2, ensure_ascii=False)


def to_schema_message(case):
    """SchemaPrompts.toSchema's blocks: reads, previous_prompt, prompt, schema (no `<schemas>`: no other type is named)."""
    blocks = [block("reads", reads_text(case["reads"])), block("previous_prompt", case.get("previous", "")), block("prompt", case["words"]),
              block("schema", schema_text(case))]
    return "\n\n".join(b for b in blocks if b)


def to_prompt_message(case):
    blocks = [block("prompt", case.get("words", "")), block("previous_schema", schema_text(case, "previous_schema")), block("schema", schema_text(case))]
    return "\n\n".join(b for b in blocks if b)


# ------------------------------------------------------------------ reading an answer

def says_no_change(text):
    def starts(t):
        if not t.startswith(NO_CHANGE):
            return False
        rest = t[len(NO_CHANGE):]
        return not rest or not (rest[0].isalnum() or rest[0] == "_")
    last = ([line for line in text.split("\n") if line] or [""])[-1].strip()
    return starts(text) or (len(last) < len(NO_CHANGE) + 3 and starts(last))


def parse_schema(answer):
    """SchemaPrompts.parse, to-schema: the schema's properties; {} for NO_CHANGE; None for one that can't be used."""
    if answer["stop_reason"] != "end_turn":
        return None
    text = unwrap(answer["text"], "schema")
    if says_no_change(text):
        return "NO_CHANGE"
    if not (text.startswith("{") and text.endswith("}")):
        return None
    try:
        root = json.loads(text)
    except ValueError:
        return None
    return root if isinstance(root, dict) else None


def parse_prompt(answer):
    """SchemaPrompts.parse, to-prompt: what is inside the answer's tags (the whole answer without them), or NO_CHANGE."""
    if answer["stop_reason"] != "end_turn":
        return None
    text = answer["text"]
    m = list(re.finditer(r"<answer>(.*?)</answer>", text, re.S))
    inside = m[-1].group(1) if m else (text.rsplit("<answer>", 1)[1] if "<answer>" in text else text)
    inside = unwrap(inside, "prompt")
    if says_no_change(inside):
        return "NO_CHANGE"
    return inside.strip().strip('"“”').strip() or None


# ------------------------------------------------------------------ scoring

def normal(formula):
    """A formula without spaces and case, and `average` as `avg`: what two spellings of one formula have the same."""
    return re.sub(r"\baverage\(", "avg(", re.sub(r"\s+", "", formula.lower()))


def listed(reads):
    """Every name a formula of the type may read: its values, its rows and the values at the rows' far ends."""
    names = {label for label, _ in reads["values"]}
    for label, _, values in reads["rows"]:
        names.add(label)
        names.update(v[0] for v in values)
    return names


def own_names(schema):
    """The fields a schema writes are values too: each by its key, its title and its key in words (`birthYear` is `birth year`)."""
    names = set()
    for key, field in ((schema or {}).get("properties", {})).items():
        names.add(key)
        names.add(re.sub(r"(?<=[a-z0-9])(?=[A-Z])", " ", key).lower())
        if isinstance(field, dict) and isinstance(field.get("title"), str):
            names.add(field["title"])
    return names


def unlisted(formula, reads, schema=None):
    """The words of a formula that are no listed name, no field of the schema, no function and none of the language's: what it invents."""
    text = re.sub(r"'[^']*'|\"[^\"]*\"", " ", formula)
    for name in sorted(listed(reads) | own_names(schema), key=len, reverse=True):
        text = re.sub(r"(?<![A-Za-z])" + re.escape(name) + r"(?![A-Za-z])", " ", text, flags=re.I)
    return [w for w in re.findall(r"[A-Za-z_][A-Za-z_0-9]*", text) if w.lower() not in FUNCTIONS + WORDS]


def formulas_of(schema):
    """The fields' formulas. A new type's title ("$title") is written with the same word, and cases.csv has its cases."""
    fields = (schema or {}).get("properties", {})
    return {k: v[KEYWORD] for k, v in fields.items() if not k.startswith("$") and isinstance(v, dict) and isinstance(v.get(KEYWORD), str)}


def score_schema(case, answer):
    """What's wrong with a to-schema answer, each a line; none for an answer that's right."""
    expect = case["expect"]
    if answer == "NO_CHANGE":
        return [] if not expect.get("formulas") and not expect.get("keeps") and not expect.get("fields") and not expect.get("plain") else ["NO_CHANGE"]
    wrong, found = [], formulas_of(answer)
    fields = (answer or {}).get("properties", {})
    for field, formula in expect.get("keeps", {}).items():
        if found.get(field) != formula:
            wrong.append(f"{field}: {found.get(field)!r}, which was sent as {formula!r} and says the same")
    for field in expect.get("plain", []):
        if field not in fields:
            wrong.append(f"{field}: gone")
        elif field in found:
            wrong.append(f"{field}: still worked out, {found[field]!r}")
    for field in expect.get("fields", []):
        if field not in fields:
            wrong.append(f"{field}: not added")
    rest = {k: v for k, v in found.items() if k not in expect.get("keeps", {})}
    groups = expect.get("formulas", {})
    named = {k: v for k, v in groups.items() if not k.startswith("*")}
    anonymous = [v for k, v in groups.items() if k.startswith("*")]
    for field, allowed in named.items():
        if field not in rest:
            wrong.append(f"{field}: no formula")
        elif normal(rest.pop(field)) not in [normal(a) for a in allowed]:
            wrong.append(f"{field}: {found[field]!r}, wanted one of {allowed}")
    for allowed in anonymous:
        match = next((f for f, text in rest.items() if normal(text) in [normal(a) for a in allowed]), None)
        if match is None:
            wrong.append(f"no field with one of {allowed}" + (f" (it has {sorted(rest.values())})" if rest else ""))
        else:
            rest.pop(match)
    if expect.get("none"):
        rest = {k: v for k, v in found.items() if k not in expect.get("keeps", {})}
    for field, text in rest.items():
        wrong.append(f"{field}: {text!r}, which nothing asks for" if groups or expect.get("none") or expect.get("keeps") else f"{field}: {text!r}")
    if expect.get("reads_only", True):
        for field, text in found.items():
            invented = unlisted(text, case["reads"], answer)
            if invented:
                wrong.append(f"{field}: {text!r} reads {sorted(set(invented))}, which the type can't")
    if "title" in (answer or {}) and answer["title"] != case["name"]:
        wrong.append(f"title: {answer['title']!r}")
    return wrong


def score_prompt(case, words):
    wrong = []
    expect = case["expect"]
    if words == "NO_CHANGE":
        return ["NO_CHANGE"] if expect.get("any") else []
    if words is None:
        return ["no words"]
    lower = words.lower()
    for group in expect.get("any", []):
        if not any(w.lower() in lower for w in group):
            wrong.append(f"says none of {group}")
    for text in expect.get("not", []):
        if text.lower() in lower:
            wrong.append(f"says {text!r}")
    return wrong


def selftest():
    """The scoring, on answers whose verdict is known."""
    by = {c["id"]: c for c in TO_SCHEMA}
    avg = by["average"]
    right = {"properties": {"averageOrder": {"type": "number", "x-canvas-formula": "AVG( orders.total )"}}}
    failures = []

    def check(label, case, answer, passes):
        got = score_schema(case, answer) == []
        if got != passes:
            failures.append(f"{label}: {score_schema(case, answer)}")

    check("a right formula, spaced and cased another way", avg, right, True)
    check("a wrong function", avg, {"properties": {"x": {"x-canvas-formula": "sum(orders.total)"}}}, False)
    check("a name the type can't read", avg, {"properties": {"x": {"x-canvas-formula": "avg(reviews.rating)"}}}, False)
    check("two formulas where one is asked", avg, {"properties": {"x": {"x-canvas-formula": "avg(orders.total)"}, "y": {"x-canvas-formula": "count(orders)"}}}, False)
    check("none where one is asked", avg, {"properties": {"x": {"type": "number"}}}, False)
    check("a formula where none is asked", by["typed_total"], {"properties": {"total": {"x-canvas-formula": "sum(lines.price)"}}}, False)
    check("none where none is asked", by["typed_total"], {"properties": {"total": {"type": "number"}}}, True)
    check("a title from a field is no field's formula", by["typed_total"],
          {"properties": {"total": {"type": "number"}, "$title": {"x-canvas-formula": "total"}}}, True)
    check("a formula sent comes back altered", by["untouched_stays"],
          {"properties": {"averageOrder": {"x-canvas-formula": "average(orders.total)"}, "phone": {}}}, False)
    check("a formula sent comes back as it was", by["untouched_stays"],
          {"properties": {"averageOrder": {"x-canvas-formula": "avg(orders.total)"}, "phone": {}}}, True)
    check("a formula dropped by the words, the field kept", by["words_drop_formula_keep_field"], {"properties": {"averageOrder": {"type": "number"}}}, True)
    check("a formula dropped by the words, the field gone", by["words_drop_formula_keep_field"], {"properties": {}}, False)
    check("a title not the name", avg, dict(right, title="Other"), False)
    check("not listed: no formula", by["not_listed"], {"properties": {"rating": {"type": "number"}}}, True)
    check("not listed: a formula that invents", by["not_listed"], {"properties": {"rating": {"x-canvas-formula": "avg(reviews.rating)"}}}, False)
    if score_prompt(TO_PROMPT[0], "A customer: its name and region, and its average order, the average total of its orders") != []:
        failures.append("words that say it should pass")
    if score_prompt(TO_PROMPT[0], "A customer: its name, region and avg(orders.total)") == []:
        failures.append("the formula's text in the words should fail")
    for text, expected in [("```json\n{\"a\": 1}\n```", {"a": 1}), ("NO_CHANGE", "NO_CHANGE"), ("Here: {}", None)]:
        if parse_schema({"text": text, "stop_reason": "end_turn"}) != expected:
            failures.append(f"parse {text!r}")
    if parse_prompt({"text": "<answer>words</answer>", "stop_reason": "end_turn"}) != "words" or parse_prompt({"text": "NO_CHANGE", "stop_reason": "end_turn"}) != "NO_CHANGE":
        failures.append("parse a prompt")
    if failures:
        raise Fatal("the scoring's self-test failed:\n  " + "\n  ".join(failures))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true", help="read the prompts and settings out of the Swift, self-test; no call")
    ap.add_argument("--model", default=None, help="another model than the app's, to compare")
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--only", default="")
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("-v", "--verbose", action="store_true")
    ap.add_argument("--out", default="")
    args = ap.parse_args()
    settings = swift_settings()
    model = args.model or settings["model"]
    effort = os.environ.get("EVAL_EFFORT") or settings["effort"]
    wanted = args.only.split(",") if args.only else None
    cases = [("to_schema", c) for c in TO_SCHEMA] + [("to_prompt", c) for c in TO_PROMPT]
    cases = [(d, c) for d, c in cases if not wanted or c["id"] in wanted]
    selftest()
    if args.check:
        print(f"{model}, effort {effort}; to_schema prompt {len(settings['to_schema'])} characters, to_prompt {len(settings['to_prompt'])}; "
              f"{len(cases)} cases; the scoring's self-test passed")
        return
    key = load_key()
    if not key:
        raise Fatal("no key: save one in the app's Settings, or set ANTHROPIC_API_KEY")
    work = [(d, c, r) for d, c in cases for r in range(args.runs)]

    def run(item):
        d, c, r = item
        user = to_schema_message(c) if d == "to_schema" else to_prompt_message(c)
        temperature, used = (0.0, None) if model.startswith("claude-haiku-4") else (None, effort)
        answer = call(key, model, settings["tokens"][d], settings[d], user, effort=used, temperature=temperature)
        return d, c, r, answer, (parse_schema(answer) if d == "to_schema" else parse_prompt(answer))

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results = list(pool.map(run, work))
    passed, ms, tokens_in, tokens_out, records = 0, [], 0, 0, []
    for d, c, r, answer, parsed in results:
        ms.append(answer["ms"])
        tokens_in += answer["in"]
        tokens_out += answer["out"]
        if parsed is None:
            print(f"!! {c['id']} #{r}: unusable ({answer['stop_reason']}): {answer['text'][:200]!r}")
            records.append({"id": c["id"], "run": r, "unusable": True, "answer": answer["text"]})
            continue
        wrong = score_schema(c, parsed) if d == "to_schema" else score_prompt(c, parsed)
        passed += not wrong
        came = (parsed if isinstance(parsed, str) else "; ".join(f"{k} = {v}" for k, v in formulas_of(parsed).items()) or "no formula, fields "
               + ", ".join((parsed or {}).get("properties", {}))) if d == "to_schema" else parsed
        print(f"{'ok' if not wrong else '!!'} {c['id']} #{r}: {answer['ms']} ms, {answer['out']} tokens out: {came}")
        for line in wrong:
            print(f"     {line}")
        if args.verbose and d == "to_schema" and isinstance(parsed, dict):
            print("     " + json.dumps(parsed.get("properties", {}), ensure_ascii=False))
        records.append({"id": c["id"], "run": r, "came": came, "wrong": wrong, "ms": answer["ms"], "out": answer["out"]})
    print()
    print(f"{model}, effort {effort}: {passed}/{len(results)} answers right")
    ms.sort()
    if ms:
        print(f"latency p50 {ms[len(ms) // 2]} ms, max {ms[-1]} ms; tokens in {tokens_in}, out {tokens_out}")
    if args.out:
        with open(args.out, "w", encoding="utf-8") as f:
            json.dump({"model": model, "effort": effort, "passed": passed, "records": records}, f, ensure_ascii=False, indent=1)


if __name__ == "__main__":
    try:
        main()
    except Fatal as e:
        raise SystemExit(str(e))
