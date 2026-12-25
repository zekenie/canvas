// A board of things (not a map: maps.mjs): every link that is said there is drawn. What the board is about is joined as the document says, or by a card's
// one arrow for all that is in it; who points in is a pill in a column at the left, what the board points at a pill in a column at the right.
import { byTitle } from './util.mjs';
import { boardOf, common, holdersOf, isOver } from './seen.mjs';
import { HEALTH } from './health.mjs';

/**
 * What a frame of a side takes: what its name takes over it, seen from afar, the room over its pills, a pill, and the room under them. And how tall a side
 * may be: `full` of what the window shows at `seen`, the least at which the app writes what is on a card (the rest is room between the frames, each beside
 * what it is joined to).
 */
export const SIDE = { name: 50, top: 40, pill: 40, foot: 16, seen: 0.207, full: 0.9 };
/** How tall a side may be in a window, `view`: {w, h}. */
export const tallest = (view) => SIDE.full * (view.h - 2 * HEALTH.margin) / SIDE.seen;

/** The nearest thing that holds a node on its own board and stands for what is in it, if a pill may stand for that. */
export function standsFor(model, node) {
  for (let i = node.frames.length - 1; i >= 0; i--) { const f = model.node(node.frames[i]); if (f.stands && !f.never) return f; }
  return null;
}

/** The card of a board, seen from `board`: null for the drawing's own, for one that holds `board`, and where nothing may stand for it. */
function cardOf(model, board, at) {
  if (at === 'root' || isOver(model, at, board)) return null;
  const n = model.node(at);
  return n.never ? null : n;
}

/**
 * What says an end that is outside the board, before anything is folded: {thing, row}, or null where nothing may. It is said exactly, but: who points at
 * a thing of the board is said by the nearest thing round it that stands for it (`standsFor`), where there is one; the start of a quiet link, which isn't
 * worth a pill of its own, by the card of its board, or of the next up that may be said; and so is a start nothing may stand for. A card's arrow goes to a
 * card: the outside end's on the first board that holds both. What is on a board over this one has no card outside: it is always said by itself.
 */
export function outside(model, board, s, rowPill) {
  const left = !s.a, far = left ? s.link.a : s.link.b, near = left ? s.b : s.a, row = left ? s.link.fromRow : s.link.toRow;
  const whole = (n) => n && { thing: n.key, row: null }, exact = far.never ? null : { thing: far.key, row: row && rowPill(far.key) ? row : null };
  if (s.statement || isOver(model, far.board, board)) return exact;
  if (!near.self) return whole(cardOf(model, board, model.path.get(far.board)[common(model, board, far.board)]));
  let by = left ? standsFor(model, far) : null;
  if (!by && exact && !(left && s.link.quiet)) return exact;
  for (let at = far.board; !by && at !== 'root' && !isOver(model, at, board); at = model.node(at).board) by = cardOf(model, board, at);
  return whole(by) || exact;
}

/**
 * One side, folded until it is no taller than `tall`. `ends`: {s, thing, row} for each link said there. The thing with the most rows named becomes
 * one pill for the thing, and so on down; when that isn't enough, the board with the fewest links becomes one pill for its card, in a frame for what
 * holds the card, and so on up, then the boards those cards are on. A statement's pill is never folded.
 * Returns `at(end)`, the pill an end goes to ({key, row, folded}), and what was folded.
 */
export function fold(model, board, ends, tall) {
  const free = ends.filter((e) => !e.s.statement), folded = new Set();
  const rowsOf = new Map(), kept = new Map();   // the rows named of each thing: by links that may be folded, and by statements
  const note = (map, e) => { if (!map.has(e.thing)) map.set(e.thing, new Set()); map.get(e.thing).add(e.row); };
  for (const e of ends) note(e.s.statement ? kept : rowsOf, e);
  const up = (key) => { let k = key; while (folded.has(model.node(k).board)) k = model.node(k).board; return k; };
  const pill = (key, row) => key + '\u0000' + (row || '');
  let whole = new Set();
  const at = (e) => {
    if (e.s.statement) return { key: e.thing, row: e.row, folded: false };
    const key = up(e.thing);
    return key !== e.thing ? { key, row: null, folded: true } : { key, row: whole.has(key) ? null : e.row, folded: false };
  };
  /** The pills of the side as it is said now, by what each is grouped under. */
  const pillsBy = () => {
    const said = ends.map(at), under = holdersOf(model, new Set(said.map((p) => p.key))), out = new Map();
    for (const p of said) { const h = under.get(p.key); if (!out.has(h)) out.set(h, new Set()); out.get(h).add(pill(p.key, p.row)); }
    return out;
  };
  // how tall the side is with each thing's rows named; then things said whole, the most rows first, until it fits
  const say = () => {
    whole = new Set();
    const pills = pillsBy();
    let h = 0;
    for (const v of pills.values()) h += SIDE.name + SIDE.top + SIDE.pill * v.size + SIDE.foot;
    const many = [...rowsOf].filter(([k]) => up(k) === k).map(([k, rows]) => {
      const said = kept.get(k) || new Set(), now = new Set([...rows, ...said]).size, then = new Set([null, ...said]).size;
      return { k, n: rows.size, saves: now - then };
    }).filter((x) => x.saves > 0).sort((p, q) => q.n - p.n || byTitle(p.k, q.k));
    for (const { k, saves } of many) { if (h <= tall) break; whole.add(k); h -= SIDE.pill * saves; }
    return h;
  };
  let height = say();
  const first = new Set();   // the boards folded at the first turn, whose things are said on them
  for (let turn = 0; height > tall; turn++) {
    const load = new Map();
    for (const e of free) {
      const b = model.node(up(e.thing)).board;
      if (!cardOf(model, board, b)) continue;
      if (!load.has(b)) load.set(b, { b, loud: 0, quiet: 0 });
      load.get(b)[e.s.link.quiet ? 'quiet' : 'loud'] += e.s.link.weight;
    }
    if (!load.size) break;
    for (const { b } of [...load.values()].sort((p, q) => p.loud - q.loud || p.quiet - q.quiet || byTitle(p.b, q.b))) {
      if (height <= tall) break;
      folded.add(b);
      if (!turn) first.add(b);
      height = say();
    }
  }
  // a board alone in the frame its card is in, with one pill either way, saved nothing by going there
  const frames = first.size ? [...pillsBy().values()] : [];
  const alone = [...first].filter((b) => {
    if (up(b) !== b) return false;
    const mine = new Set(free.filter((e) => model.node(e.thing).board === b).map((e) => pill(e.thing, e.row)));
    return mine.size === 1 && frames.some((f) => f.size === 1 && f.has(pill(b, null)));
  });
  if (alone.length) { for (const b of alone) folded.delete(b); height = say(); }
  return { at, whole, folded, height };
}

/**
 * Which of a board's quiet links are drawn: one only where no way through the other drawn links leads from its start to its end. A way goes from thing
 * to thing, what is in a thing that stands for it being that thing, and an outside end being its board (`boardOf`) on the side it is at. Taken the lightest first,
 * each is left out where its end can be reached without it. `out`: whether no arrow of a link can be drawn, so no way goes along it.
 * Returns the links that are drawn.
 */
export function spoken(model, seen, out = () => false) {
  const unit = (n) => { if (n.stands) return n.key; const f = standsFor(model, n); return f ? f.key : n.key; };
  const start = (s) => (s.a ? unit(model.node(s.a.key)) : 'from\u0000' + boardOf(s.link.a)), end = (s) => (s.b ? unit(model.node(s.b.key)) : 'to\u0000' + boardOf(s.link.b));
  const next = new Map(), add = (p, q) => { if (!next.has(p)) next.set(p, new Map()); const m = next.get(p); m.set(q, (m.get(q) || 0) + 1); };
  const cut = (p, q) => { const m = next.get(p), n = m.get(q) - 1; if (n) m.set(q, n); else m.delete(q); };
  const way = (p, q) => {
    const met = new Set([p]), todo = [p];
    while (todo.length) for (const n of (next.get(todo.pop()) || new Map()).keys()) { if (n === q) return true; if (!met.has(n)) { met.add(n); todo.push(n); } }
    return false;
  };
  const isQuiet = (s) => s.link.quiet && !s.statement && start(s) !== end(s);
  const pairs = new Map(), said = new Set();
  for (const s of seen) {
    const p = start(s), q = end(s), k = p + '\u0001' + q;
    if (!isQuiet(s)) { if (p !== q && !out(s)) add(p, q); continue; }
    if (!pairs.has(k)) pairs.set(k, { p, q, k, weight: 0, out: true });
    const x = pairs.get(k);
    x.weight += s.link.weight;
    x.out = x.out && out(s);
  }
  const left = [...pairs.values()].filter((x) => { if (way(x.p, x.q)) { said.add(x.k); return false; } return !x.out; });
  for (const x of left) add(x.p, x.q);
  for (const x of left.sort((a, b) => a.weight - b.weight || byTitle(a.k, b.k))) { cut(x.p, x.q); if (way(x.p, x.q)) said.add(x.k); else add(x.p, x.q); }
  return seen.filter((s) => !(isQuiet(s) && said.has(start(s) + '\u0001' + end(s))));
}
