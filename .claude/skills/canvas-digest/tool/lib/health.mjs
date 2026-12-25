// What a finished board is like, measured on its places: whether anything stands on anything else, how many arrows run behind something, how many pieces with
// nothing to do with each other it is in, and how large a window shows it whole. Lines are measured as the app draws them.
import { arrowPath, cellsAlong, cellsOf, len, segHitsBox } from './geom.mjs';
import { aside, halves } from './curves.mjs';

/** A window no one has measured: wider than tall. */
export const DEFAULT_VIEW = { w: 1440, h: 960 };
/** The smallest a board is laid out for: one with panes at both its sides has next to no room of its own. */
export const LEAST_VIEW = { w: 300, h: 200 };
export const HEALTH = { overlap: 1, cell: 320, margin: 32, examples: 5 };   // `margin`: what the app leaves round a board it fits in the window

// how the app shapes a level arrow (Arrows' `ArrowStyle`): how far each end goes on level before it turns, by how far the other is ahead or behind; and how far beyond a side of what is
// joined as a whole the other end is for the arrow to come in by that
const LEVEL = { ahead: 0.5, back: 6.25, least: 24, beside: 80, steps: 24 };

/**
 * An arrow the app draws level, as points: from box `A` to box `B`, each met as `a` and `b` say (`ends`, board.mjs). At a row it is at the side that faces the other end, both ends at the
 * right where one shape is over the other. At a thing as a whole that has a height for it, at that height on the side the other end is far enough beyond, by the most, else at whichever
 * of its four sides (its two, where it is met at those alone) that is the most beyond, but on the row's side where the other end is a row over or under it; and at one that has none, at the
 * middle of the side that the line from its middle to the other end crosses.
 */
export function levelPath(A, a, B, b) {
  const middle = (S) => S.x + S.w / 2, isRow = (e) => e.y != null && !e.whole, over = A.x < B.x + B.w && B.x < A.x + A.w;
  const beside = (S, right, y) => ({ x: right ? S.x + S.w : S.x, y, nx: right ? 1 : -1, ny: 0 }), upright = (S, down) => ({ x: middle(S), y: down ? S.y + S.h : S.y, nx: 0, ny: down ? 1 : -1 });
  const row = (S, s, O, o) => (isRow(s) ? beside(S, over && isRow(o) ? true : middle(O) >= middle(S), S.y + s.y) : null), rows = [row(A, a, B, b), row(B, b, A, a)];
  const met = (S, s, to, other) => {
    const y = S.y + (s.y == null ? S.h / 2 : s.y), x = to.x - middle(S), all = [beside(S, false, y), beside(S, true, y)].concat(s.sides ? [] : [upright(S, false), upright(S, true)]), ahead = (m) => m.nx * (to.x - m.x) + m.ny * (to.y - m.y);
    if (s.y == null) return Math.abs(x) * S.h >= Math.abs(to.y - y) * S.w ? beside(S, x >= 0, y) : upright(S, to.y >= y);
    if (other && over && !S.pill) return beside(S, other.nx > 0, y);
    const far = all.filter((m) => !m.ny && ahead(m) >= LEVEL.beside); return (far.length ? far : all).reduce((m, n) => (ahead(n) > ahead(m) ? n : m));
  };
  const p = rows[0] || met(A, a, rows[1] || { x: middle(B), y: B.y + (b.y == null ? B.h / 2 : b.y) }, rows[1]), q = rows[1] || met(B, b, p, rows[0]);
  const reach = (m, o) => { const along = m.nx * (o.x - m.x) + m.ny * (o.y - m.y); return Math.max(LEVEL.least, along >= 0 ? along * LEVEL.ahead : LEVEL.back * Math.sqrt(-along)); };
  const i = reach(p, q), j = reach(q, p), P = [[p.x, p.y], [p.x + p.nx * i, p.y + p.ny * i], [q.x + q.nx * j, q.y + q.ny * j], [q.x, q.y]], out = [];
  for (let k = 0; k <= LEVEL.steps; k++) {
    const t = k / LEVEL.steps, u = 1 - t, w = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t];
    out.push([0, 1].map((c) => w[0] * P[0][c] + w[1] * P[1][c] + w[2] * P[2][c] + w[3] * P[3][c]));
  }
  return out;
}

/** Every shape and pill of a board where it is on it: a Map from its key to {x, y, w, h, above, up (the keys of what holds it, outermost first), holds, pill}. */
export function laidOut(problem, answer) {
  const out = new Map();
  const add = (t, x, y, up, holds) => { const b = answer.boxes[t.key] || answer.pills[t.key]; const at = { x: x + b.x, y: y + b.y, w: b.w, h: b.h, above: t.above || 0, wide: t.minW || 0, up, holds: !!holds }; out.set(t.key, at); return at; };
  const thing = (t, x, y, up) => { const at = add(t, x, y, up, t.frame); for (const k of t.things || []) thing(k, at.x, at.y, up.concat([t.key])); };
  for (const t of problem.things) thing(t, 0, 0, []);
  for (const f of [...problem.sides.left, ...problem.sides.right]) { const at = add(f, 0, 0, [], true); for (const p of f.pills) add(p, at.x, at.y, [f.key]).pill = true; }
  for (const b of problem.map ? problem.map.bands : []) {
    if (b.bare) { for (const t of b.things) add(t, 0, 0, []); continue; }
    const at = add(b, 0, 0, [], true);
    for (const t of b.things) add(t, at.x, at.y, [b.key]);
  }
  return out;
}

/** {behind, on, pieces, size, zoom}: how many arrows run behind something, what stands on what ([two keys], a few), the pieces (of what lines join: what stands alone is none), [w, h], and the zoom, 1 at most. */
export function healthOf(problem, answer) {
  const at = laidOut(problem, answer), keys = [...at.keys()], cells = new Map(), on = [];
  const room = (s) => ({ x: s.x, y: s.y - s.above, w: s.w, h: s.h + s.above }), meet = (a, b) => a.x < b.x + b.w - HEALTH.overlap && b.x < a.x + a.w - HEALTH.overlap && a.y < b.y + b.h - HEALTH.overlap && b.y < a.y + a.h - HEALTH.overlap;
  keys.forEach((k, i) => { const r = room(at.get(k)); cellsOf(r.x, r.y, r.x + r.w, r.y + r.h, HEALTH.cell, (c) => { if (!cells.has(c)) cells.set(c, []); cells.get(c).push(i); }); });
  // a shape, its name over it, on another that doesn't hold it, nor is in it
  const seen = new Set();
  for (const list of cells.values()) for (let i = 0; i < list.length; i++) for (let j = i + 1; j < list.length; j++) {
    const a = keys[list[i]], b = keys[list[j]], id = list[i] * keys.length + list[j], A = at.get(a), B = at.get(b);
    if (seen.has(id)) continue;
    seen.add(id);
    if (A.up.includes(b) || B.up.includes(a)) continue;
    const name = (s) => ({ x: s.x, y: s.y - s.above, w: Math.min(s.w, s.wide || s.w), h: s.above });
    if (meet(A, B) || (A.above && meet(name(A), B)) || (B.above && meet(A, name(B)))) on.push([a, b]);
  }
  // a line is behind what it passes, but for its own ends and what holds them; one over a frame is seen
  const lines = problem.lines.concat(problem.map ? problem.map.lines.map((l) => ({ ...l, from: { key: l.from }, to: { key: l.to } })) : []).map((l) => ({ ...l, a: l.from.key, b: l.to.key })), up = new Map(keys.map((k) => [k, k]));
  const find = (k) => { while (up.get(k) !== k) { up.set(k, up.get(up.get(k))); k = up.get(k); } return k; }, top = (k) => at.get(k).up[0] || k;
  const mid = (S) => [S.x + S.w / 2, S.y + S.h / 2], bendOf = (l, A, B) => { const a = mid(A), b = mid(B); return l.past ? aside(...a, ...b, ...mid(at.get(l.past))) * len(b[0] - a[0], b[1] - a[1]) : answer.bends[l.e] || 0; };
  halves(lines, lines.map((l) => l.through));
  let behind = 0;
  for (const l of lines) {
    const A = at.get(l.from.key), B = at.get(l.to.key);
    up.set(find(top(l.from.key)), find(top(l.to.key)));
    if (A.up.includes(l.to.key) || B.up.includes(l.from.key)) continue;
    const path = l.from.y != null || l.to.y != null ? levelPath(A, l.from, B, l.to) : arrowPath(A, B, bendOf(l, A, B));
    let hit = false;
    for (let i = 1; i < path.length && !hit; i++) {
      const s = { x1: path[i - 1][0], y1: path[i - 1][1], x2: path[i][0], y2: path[i][1] };
      cellsAlong(s, HEALTH.cell, (c) => { for (const j of cells.get(c) || []) { const k = keys[j], S = at.get(k); if (!hit && !S.holds && k !== l.from.key && k !== l.to.key && segHitsBox(s, S)) hit = true; } });
    }
    if (hit) behind++;
  }
  let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
  for (const s of at.values()) { x0 = Math.min(x0, s.x); y0 = Math.min(y0, s.y - s.above); x1 = Math.max(x1, s.x + s.w); y1 = Math.max(y1, s.y + s.h); }
  const w = keys.length ? x1 - x0 : 0, h = keys.length ? y1 - y0 : 0, { view } = problem;
  const zoom = w > 0 ? Math.min(1, (view.w - 2 * HEALTH.margin) / w, (view.h - 2 * HEALTH.margin) / h) : 1;
  return { behind, on: on.slice(0, HEALTH.examples), onAll: on.length, pieces: new Set(lines.map((l) => find(top(l.from.key)))).size, size: [w, h], zoom: Math.round(zoom * 1000) / 1000 };
}
