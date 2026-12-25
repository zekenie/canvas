#!/bin/sh
# The driver (../../digest) run against a fake canvas (fake-canvas.mjs): its commands, what it asks of the app, what it prints on a refusal.
# Needs node. Run by hand:   sh tool/test/driver.sh      (exit status 0 when every step holds; DRIVER_JSC=/path/to/jsc runs the tool under it)
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
DIGEST=$HERE/../../digest
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
export FAKE_DIR=$W
printf '#!/bin/sh\nexec node "%s/fake-canvas.mjs" "$@"\n' "$HERE" > "$W/canvas"
chmod +x "$W/canvas"
export CANVAS_CLI=$W/canvas
export JSC=${DRIVER_JSC:-/nonexistent}
cp "$HERE/fixtures/acme.graph.json" "$W/acme.json"
fail() { echo "FAIL $*"; exit 1; }
lines() { wc -l < "$1" | tr -d ' '; }

"$DIGEST" ready --out "$W/o" | grep -q '^ready:' || fail ready
"$DIGEST" check "$W/acme.json" --out "$W/o" | grep -q '^ok$' || fail check
"$DIGEST" measure "$W/acme.json" --out "$W/o" >"$W/m.txt" || fail measure
grep -q '^measure: 29 nodes' "$W/m.txt" || fail "measure said: $(cat "$W/m.txt")"
[ -s "$W/o/sided.json" ] && [ -s "$W/o/sides.json" ] && [ -s "$W/o/measure.json" ] || fail "measure's files"
: > "$W/measure.log"
"$DIGEST" plan "$W/acme.json" --out "$W/o" --view 1600x900 >"$W/p.txt" || fail plan
grep -q 'for a window of 1600 x 900' "$W/p.txt" || fail "plan said: $(cat "$W/p.txt")"
[ "$(lines "$W/measure.log")" = 1 ] || fail "plan measures, once: $(cat "$W/measure.log")"
[ -s "$W/o/drawing.json" ] && [ -s "$W/o/report.json" ] || fail "plan files"
"$DIGEST" apply --dry-run --out "$W/o" | grep -q '^dry run acme' || fail "apply dry"
[ -s "$W/o/results/apply.dry.json" ] || fail "apply.dry.json"
grep -q -- '--dry-run' "$W/apply.log" || fail "dry-run flag passed"
"$DIGEST" apply --out "$W/o" --on Backend | grep -q '^applied acme' || fail "apply"
[ -s "$W/o/results/apply.json" ] || fail "apply.json"
tail -1 "$W/apply.log" | grep -q -- '--on Backend' || fail "--on passed"

# all: no drawing in the file yet (the query answers no rows), so no current.json
rm -f "$W/applied.json"; : > "$W/apply.log"; : > "$W/measure.log"
"$DIGEST" all "$W/acme.json" --out "$W/o2" --on Backend >"$W/all.txt" || fail "all"
[ "$(lines "$W/measure.log")" = 1 ] && grep -q -- '--on Backend' "$W/measure.log" || fail "measured once, on the board named: $(cat "$W/measure.log")"
[ ! -e "$W/o2/current.json" ] || fail "no current.json when the file lacks the drawing"
[ "$(lines "$W/apply.log")" = 2 ] || fail "all applies twice (dry, real)"
head -1 "$W/apply.log" | grep -q -- '--dry-run' || fail "dry run first"
grep -q ':drawn-by("acme")' "$W/query.log" || fail "the query"

# then the file holds it, and drawing it again changes nothing
"$DIGEST" all "$W/acme.json" --out "$W/o3" >"$W/all2.txt" || fail "all again"
[ -s "$W/o3/current.json" ] || fail "current.json"
grep -q '^redraw: 1 of 1 board as the file has it$' "$W/all2.txt" || fail "a redraw said: $(cat "$W/all2.txt")"
cmp -s "$W/o2/drawing.json" "$W/o3/drawing.json" || fail "the same document drawn again is the same drawing"

# a note a person carried out of its frame is where they put it, in the document that is measured and in the drawing
node --input-type=module -e '
  import fs from "fs";
  const { rowsOf } = await import(process.argv[1]), read = (f) => JSON.parse(fs.readFileSync(f, "utf8")), d = read(process.argv[2]), key = d.nodes.find((n) => n.in && n.kind === "sticky-note").key;
  fs.writeFileSync(process.argv[4] + "/rows.json", JSON.stringify(rowsOf(d, read(process.argv[3]), (rows, by) => { delete by.get(key).in; by.get(key).at[0] = [-900, -700]; })));
  fs.writeFileSync(process.argv[4] + "/changed.json", JSON.stringify([{ key, changed: ["frame", "moved"] }]));
  console.log(key);' "$HERE/helpers.mjs" "$W/o2/drawing.json" "$HERE/fixtures/kinds.json" "$W" > "$W/carried-key.txt"
"$DIGEST" all "$W/acme.json" --out "$W/o8" >"$W/all8.txt" || fail "all with a carried note"
for F in sided drawing; do
  node -e 'const d = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).nodes.find((n) => n.key === process.argv[2]); if (d.in) process.exit(1);' "$W/o8/$F.json" "$(cat "$W/carried-key.txt")" || fail "$F.json has the note out of its frame"
done
node -e 'const d = JSON.parse(require("fs").readFileSync(process.argv[1], "utf8")).nodes.find((n) => n.key === process.argv[2]); if (String(d.place.at) !== "-900,-700") process.exit(1);' "$W/o8/drawing.json" "$(cat "$W/carried-key.txt")" || fail "the note is where the person put it"
grep -q '1 shape where a person put it, 1 of them in another container' "$W/all8.txt" || fail "the summary says a note was carried: $(cat "$W/all8.txt")"
rm "$W/rows.json" "$W/changed.json"

# an edge the app won't draw is left out, in its words, and what is drawn without it is measured again
echo '[["CTO","Platform team"]]' > "$W/refuses.json"; : > "$W/measure.log"; rm -f "$W/applied.json"
"$DIGEST" plan "$W/acme.json" --out "$W/o9" >"$W/no.txt" || fail "plan with an edge refused"
[ "$(lines "$W/measure.log")" = 2 ] || fail "measured again without it: $(cat "$W/measure.log")"
grep -q 'warning: edge "CTO" -> "Platform team" left out: the app refuses it: no arrow goes there' "$W/no.txt" || fail "the edge left out: $(cat "$W/no.txt")"
rm "$W/refuses.json"

# a query that fails is not "the file lacks the drawing": stop, saying what canvas said
touch "$W/query-fails"
if "$DIGEST" all "$W/acme.json" --out "$W/o4" >"$W/q.txt" 2>"$W/q.err"; then fail "a failed query stops all"; fi
grep -q 'too slow' "$W/q.err" || fail "the query failure said: $(cat "$W/q.err")"
rm "$W/query-fails"

# --board reaches measure, query and apply
: > "$W/measure.log"; : > "$W/query.log"; : > "$W/apply.log"
"$DIGEST" all "$W/acme.json" --out "$W/o5" --board 3 >/dev/null || fail "all --board"
grep -q -- '--board 3' "$W/measure.log" || fail "measure takes --board: $(cat "$W/measure.log")"
grep -q -- '--board 3' "$W/query.log" || fail "query takes --board"
grep -q -- '--board 3' "$W/apply.log" || fail "apply takes --board"

# apply given the graph path (relative) finds the plan beside it, and a failed apply says what it knows
(cd "$W" && "$DIGEST" plan acme.json >/dev/null && "$DIGEST" apply acme.json | grep -q '^applied acme') || fail "apply with a relative graph"
rm -rf "$W/o6"
if "$DIGEST" apply --out "$W/o6" 2>/dev/null; then fail "apply with no drawing"; fi
[ ! -e "$W/o6" ] || fail "no folder left behind by an apply with no drawing"
touch "$W/timeout"
if "$DIGEST" apply --out "$W/o" 2>"$W/t.err"; then fail "a timed out apply exits 1"; fi
grep -q 'may still be applying' "$W/t.err" && ! grep -q 'nothing was changed' "$W/t.err" || fail "timed out wording: $(cat "$W/t.err")"
rm "$W/timeout"

# a refusal: each key by the app's words, exit 1, nothing more; an edge by its ends
echo '[{"key":"CTO","reason":"bad","message":"a title is needed","hint":"give it one"}]' > "$W/refuse"
if "$DIGEST" apply --out "$W/o" 2>"$W/err.txt"; then fail "a refusal exits 1"; fi
grep -q '^CTO: a title is needed (give it one)$' "$W/err.txt" || fail "the refusal by key: $(cat "$W/err.txt")"
rm "$W/refuse"
# ... and an arrow or a pill that the document drops, which the app names by its id, by what it joins
echo '{"drawing":"two","nodes":[{"key":"A","kind":"subboard"},{"key":"a","kind":"sticky-note","in":"A"},{"key":"B","kind":"subboard"},{"key":"b","kind":"sticky-note","in":"B"}],"edges":[{"from":"a","to":"b"}]}' > "$W/two.json"
rm -f "$W/applied.json"; for I in 1 2; do "$DIGEST" all "$W/two.json" --out "$W/o7" >/dev/null || fail "two boards, drawn $I"; done
node -e '
  const fs = require("fs"), { rows } = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
  fs.writeFileSync(process.argv[2], JSON.stringify(["edge a -> b", "pill a -> b"].map((key) => ({ reason: "read_only", message: `${rows.find((r) => r.key === key).id} is locked`, hint: "unlock it" }))));' "$W/o7/current.json" "$W/refuse"
if "$DIGEST" apply --out "$W/o7" 2>"$W/err.txt"; then fail "a locked arrow stops apply"; fi
for SAID in 'from "a" to "b"' 'the pill for "b", in A / digest:right|A|b:B'; do
  grep -q "^canvas apply: #[0-9]* ($SAID) is locked (unlock it)\$" "$W/err.txt" || fail "a locked arrow or pill: $(cat "$W/err.txt")"
done
rm "$W/refuse" "$W/applied.json"
touch "$W/measure-refuses"
if "$DIGEST" measure "$W/acme.json" --out "$W/ow" 2>"$W/w.err"; then fail "a refused measure stops"; fi
grep -q 'digest: canvas measure failed:' "$W/w.err" && grep -q '^edge from ".*" to ".*": an arrow needs two ends$' "$W/w.err" || fail "the refusal of a measure: $(cat "$W/w.err")"
rm "$W/measure-refuses"

# a document of many boards is laid out by several processes, and one that fails stops the driver
node -e '
  const nodes = [], edges = [];
  for (let b = 0; b < 12; b++) { nodes.push({ key: "b" + b, kind: "subboard", props: { title: "Board " + b } }); for (let i = 0; i < 40; i++) nodes.push({ key: b + "." + i, in: "b" + b, kind: "sticky-note", props: { title: "Note " + i } }); }
  for (let b = 0; b < 12; b++) for (let i = 0; i < 40; i++) for (const s of [1, 7]) edges.push({ from: b + "." + i, to: (i % 5 ? b : (b + s) % 12) + "." + (i + s) % 40 });
  require("fs").writeFileSync(process.argv[1], JSON.stringify({ drawing: "many", nodes, edges }));' "$W/many.json"
"$DIGEST" plan "$W/many.json" --out "$W/om" >"$W/many.txt" || fail "plan of many boards"
[ -s "$W/om/work/2.laid" ] || fail "more than one process: $(cat "$W/many.txt")"
grep -q '^plan: 13 boards' "$W/many.txt" || fail "all the boards: $(cat "$W/many.txt")"

# a graph with an error stops at check
node -e 'const d = require(process.argv[1]); d.nodes.push({ key: "CTO", kind: "frame" }); require("fs").writeFileSync(process.argv[2], JSON.stringify(d));' "$W/acme.json" "$W/bad.json"
if "$DIGEST" check "$W/bad.json" --out "$W/ob" >"$W/bad.txt" 2>&1; then fail "check exits 1 on errors"; fi
grep -q 'two nodes have the key "CTO"' "$W/bad.txt" || fail "check says the key"
echo "driver ok"
