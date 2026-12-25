#!/bin/sh
# The corpus check: the layout spike's document (docs/plans/board-layout/spike/data.tar.gz: this repository's 71 module boards, what uses what, and the app's
# measurement of it) planned by the driver against the fake canvas, and the drawing held to the document by holds.mjs. No app and no network; it needs node.
#   mise run test:digest-corpus        or        sh .claude/skills/canvas-digest/tool/test/corpus.sh
# JSC=1 runs the tool under the system's jsc instead of node, for the same drawing. KEEP=DIR leaves its files there.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SPIKE=$(cd "$HERE/../../../../../docs/plans/board-layout/spike" && pwd)
if [ -n "${JSC:-}" ]; then unset JSC; else export JSC=/nonexistent; fi
if [ -n "${KEEP:-}" ]; then mkdir -p "$KEEP"; W=$(cd "$KEEP" && pwd); else W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; fi
tar xzf "$SPIKE/data.tar.gz" -C "$W" data
mv "$W/data/measure.json" "$W/sizes.json"   # the app's sizes, which the fake canvas gives for the shapes it has them for
export FAKE_DIR=$W CANVAS_CLI=$W/canvas
printf '#!/bin/sh\nexec node "%s/fake-canvas.mjs" "$@"\n' "$HERE" > "$CANVAS_CLI"
chmod +x "$CANVAS_CLI"
"$HERE/../../digest" plan "$W/data/graph.json" --out "$W/out" --view 1440x900
node "$HERE/corpus.mjs" "$W/data/graph.json" "$W/out"
