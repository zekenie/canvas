// From the document `sides` wrote and what the app measured of it to where everything goes. Boards have nothing to do with each other, so each is a
// problem of its own (`problemsOf`), shared out among processes (`shareOut`) and laid out in whichever (`layOut`): the places are the same however it falls.
import { buildModel, kindsTable } from './model.mjs';
import { sizesFrom } from './sizes.mjs';
import { problemOf } from './board.mjs';
import { fileFrom, theirsOf } from './current.mjs';
import { hold } from './held.mjs';
import { solve } from './solve.mjs';
import { healthOf } from './health.mjs';
import { byTitle } from './util.mjs';

const PART = 4000;   // what one process does before a second is worth its start

/**
 * Every board as a problem: {model, problems, theirs (what of the file's shapes is a person's: `theirsOf`)}. `input`: {graph, sides (what sides.mjs wrote), measure, kinds, view: {w, h},
 * ranks (`rows`, `columns`, or null: the document's own word), current, changed (the file's rows, for drawing again in place, or null)}.
 */
export function problemsOf({ graph, sides, measure, kinds, view, ranks, current, changed }) {
  const table = kindsTable(kinds), model = buildModel(graph, table, { own: true }), way = ranks || model.ranks;
  const ctx = { model, sided: graph, sides, sizes: sizesFrom(measure), view, across: way ? way === 'columns' : null };
  const file = current && fileFrom(current, changed, kinds);
  return { model, problems: model.boards.map((b) => { const p = problemOf(ctx, b); return file ? hold(p, file) : p; }), theirs: file ? theirsOf(file, model, sides.carried) : {} };
}

/** How long a board takes to lay out, one beside another: nearly nothing where it stays as the file has it. */
const costOf = (p) => { let n = 0; const count = (t) => { n++; (t.things || []).forEach(count); }; p.things.forEach(count); return p.kept ? 1 : 50 + n + 4 * p.lines.length + (p.map ? 4 * p.map.lines.length : 0); };

/** The boards in as many parts as are worth a process each, `most` at the most: the longest first, each to the part with the least to do. */
export function shareOut(problems, most) {
  const costs = new Map(problems.map((p) => [p, costOf(p)])), total = [...costs.values()].reduce((t, c) => t + c, 0);
  const parts = Array.from({ length: Math.max(1, Math.min(most, problems.length, Math.ceil(total / PART))) }, () => ({ cost: 0, problems: [] }));
  for (const p of problems.slice().sort((a, b) => costs.get(b) - costs.get(a) || byTitle(a.board, b.board))) {
    const part = parts.reduce((a, b) => (b.cost < a.cost ? b : a));
    part.problems.push(p); part.cost += costs.get(p);
  }
  return parts.map((p) => p.problems);
}

/** Everything that stands on a board but its sides, as the file has it: {key, at (from the top-left of what holds it, or null), firm (a person put it there), made (the frame of a band of the tool's)}. */
function inFile(problem) {
  const out = [], note = (t, [x, y] = [0, 0]) => { out.push({ key: t.key, at: t.at ? [t.at[0] + x, t.at[1] + y] : null, firm: !!t.firm, made: !!t.side }); };
  const all = (t) => { if (!t.of) note(t); (t.things || []).forEach(all); };
  problem.things.forEach(all);
  for (const b of problem.map ? problem.map.bands : []) { if (!b.bare) note(b); for (const t of b.things) if (!t.of) note(t, b.bare ? b.at : undefined); }
  return out.sort((p, q) => byTitle(p.key, q.key));
}

/**
 * Boards laid out: for each, solve.mjs's answer with its `health` (health.mjs), `ms`, and where the file has some of it `redraw`: {kept (all of it is as the file has it),
 * new, moved, held (where a person put them)}, lists of keys.
 */
export function layOut(problems, now) {
  const out = [];
  for (const p of problems) {
    const start = now(), was = inFile(p), a = solve(p), keys = (is) => was.filter(is).map((t) => t.key);
    a.health = healthOf(p, a);
    if (was.some((t) => t.at)) {
      const isMoved = ({ key, at }) => a.boxes[key].x !== Math.round(at[0]) || a.boxes[key].y !== Math.round(at[1]);
      a.redraw = { kept: !!p.kept, new: keys((t) => !t.at && !t.made), moved: keys((t) => t.at && isMoved(t)), held: keys((t) => t.firm && !isMoved(t)) };
    }
    a.ms = now() - start;
    out.push(a);
  }
  return out;
}
