// Where everything on one board goes, from the numbers board.mjs makes of it: what is in rows or in bands by itself, inner frames before outer, then all
// the rest at once, beside its sides. Nothing here knows a document, so a board can be laid out in a process of its own.
import { blank, NAMED, placeBoard, ROOMY, WINDOW_EDGE } from './place.mjs';
import { placeBands } from './bands.mjs';
import { BESIDE, inRows, roomOver, UNDER } from './rows.mjs';
import { HELD, loosened, makeRoom, putDown, round, settled } from './held.mjs';
import { grown, stayed } from './pack.mjs';

const INSET = 40;     // round what a frame in rows or in bands holds, and more over it where a name needs it
const APART = 160;    // between a map and what no card of it is joined to
const FLOW = { things: 60, joined: 120 };   // the most things, and pairs of them an arrow joins, laid out as a flow: more would keep one waiting, as the search for their places grows with both
const TURNS = 4;      // how often what a grown frame covers may be put elsewhere

/**
 * What a board holds, as a tree: each thing with the lines between two things in it (`pairs`; `whole` where one goes from the one to the other, not to a row, nor
 * to something inside) and how many lines leave it for what it isn't in (`leaves`).
 */
function tree(problem) {
  const by = new Map(), node = (t, up) => { const n = { t, key: t.key, up, kids: [], pairs: [], leaves: 0 }; if (t.key != null) by.set(t.key, n); return n; };
  const add = (t, up) => { const n = node(t, up); up.kids.push(n); for (const k of t.things || []) add(k, n); };
  const root = node({ rows: problem.rows }, null), side = node({}, root);
  for (const t of problem.things) add(t, root);
  for (const f of [...problem.sides.left, ...problem.sides.right]) for (const p of f.pills) node(p, side);
  const way = (key) => { const v = []; for (let n = by.get(key); n; n = n.up) v.unshift(n); return v; };
  for (const l of problem.lines) {
    const p = way(l.from.key), q = way(l.to.key);
    let i = 0;
    while (i < p.length && i < q.length && p[i] === q[i]) i++;
    if (i === p.length || i === q.length) continue;   // a thing and what holds it
    p[i - 1].pairs.push({ a: p[i], b: q[i], l, whole: i === p.length - 1 && i === q.length - 1 && l.from.y == null && l.to.y == null });
    for (const v of [p, q]) for (const n of v.slice(i, -1)) n.leaves++;
  }
  return root;
}

const linesIn = (c) => c.pairs.map((p) => p.l).concat(...c.kids.map(linesIn));

const isBlank = (n) => !!n.t.frame && !n.kids.length && !n.t.at;
const isRanked = (c) => c.kids.some((k) => k.t.rank != null), isHeld = (c) => c.kids.some((k) => k.t.at);
/** Whether all that joins what a container holds goes from one of its things to another. */
const isFlow = (c) => !isRanked(c) && !c.t.rows && c.pairs.length > 0 && !c.leaves && c.pairs.every((p) => p.whole);
const isSmall = (c) => c.kids.length <= FLOW.things && new Set(c.pairs.map(({ a, b }) => JSON.stringify([a.key, b.key]))).size <= FLOW.joined;
/** Lines that go from the same card to the same one, as one that says what they all do. */
const merged = (lines) => {
  const by = new Map();
  for (const { from, to, n = 1, through } of lines) { const k = JSON.stringify([from, to, through]); if (by.has(k)) by.get(k).n += n; else by.set(k, { from, to, n, through }); }
  return [...by.values()];
};

/** Whether a container is a list by its ranks: nothing in it holds anything, nor is joined to anything. */
const isList = (c) => isRanked(c) && !isHeld(c) && !c.leaves && !c.pairs.length && c.kids.every((k) => !k.kids.length);

/**
 * How what a container holds is laid out: in `bands` by its ranks, or as a `list` of them, each in rows of its own; in `rows` where it asked, or nothing joins it; as a `flow`,
 * what is joined in one band and the rest in rows under it; else `free`, as is what the file has of it already.
 */
function wayOf(c) {
  if (isRanked(c)) return isList(c) ? 'list' : 'bands';
  if (isHeld(c)) return 'free';
  if (c.t.rows) return 'rows';
  if (isFlow(c)) return isSmall(c) ? 'flow' : 'free';
  return c.leaves || c.pairs.length ? 'free' : 'rows';
}

/**
 * What a container holds (or `kids` of it) as placeBands takes it: `list`, a band for each rank, the lowest first, with its things as `cards`, and `lines` between two of them. A
 * frame alone at its rank is a band itself (`of`); what shares a rank stands side by side in one with nothing drawn round it, and so does, by itself, a frame that has a way
 * of its own: it asked for rows, or its things are joined, and to each other alone.
 */
function bandsOf(c, kids = c.kids) {
  const ranks = new Map(), cardOf = new Map(), list = [], mark = (n, key) => { cardOf.set(n.key, key); n.kids.forEach((k) => mark(k, key)); };
  for (const k of kids) { const r = k.t.rank == null ? Infinity : k.t.rank; if (!ranks.has(r)) ranks.set(r, []); ranks.get(r).push(k); }
  for (const [rank, all] of [...ranks].sort((p, q) => p[0] - q[0])) {
    const [first] = all, of = all.length === 1 && first.kids.length && !first.t.rows && (first.leaves || !first.pairs.length) ? first : null, cards = of ? of.kids : all;
    for (const k of cards) mark(k, k.key);
    if (of) cardOf.set(of.key, of.key);
    list.push({ of, key: of ? of.key : `\u0000${rank}`, title: of ? of.t.title : '', bare: !of, cards });
  }
  const lines = linesIn(c).map((l) => ({ from: cardOf.get(l.from.key), to: cardOf.get(l.to.key), n: l.n, through: l.through, l })).filter((l) => l.from != null && l.to != null && l.from !== l.to);
  return { list, lines };
}

/**
 * A board laid out: {board, boxes, pills, homes, bends}. `boxes`: {x, y, w, h} by key, from the top-left of what holds each; `pills`, the same of each pill, by its key;
 * `homes`: what holds each pill that a person put in no frame it would be in (held.mjs); `bends`: how far the middle of an arrow bows, by its edge's place.
 */
export function solve(problem) {
  const { view } = problem, across = !!problem.across, boxes = {}, bends = {}, root = tree(problem), hasSides = problem.sides.left.length + problem.sides.right.length > 0;
  const keep = (more) => Object.assign(boxes, more);
  let seen = NAMED;   // the zoom that shows the board whole, a map's own where it is one: a frame that is nothing but its name is wide enough for it there

  /** A thing by itself: {w, h}, and where what it holds goes, in `boxes`. A frame that holds nothing is as small as its name lets it be, or the widest such name beside it, but for
   *  one the file has. */
  const alone = (n) => {
    if (isBlank(n)) return blank(Math.max(...n.up.kids.filter((k) => isBlank(k) && k.t.rank === n.t.rank).map((k) => k.t.minW || 0)), seen);
    if (!n.kids.length) return { w: n.t.w, h: n.t.h };
    const way = wayOf(n);
    if (way === 'free') { keep(place([given(n)], { left: [], right: [] }, linesIn(n)).boxes); return { w: boxes[n.key].w, h: boxes[n.key].h }; }
    const r = way === 'rows' || way === 'list' ? rows(n) : way === 'flow' ? flow(n) : ranks(n, isHeld(n) ? n.t : null);
    if (isHeld(n)) return grown(n.t, n.kids.map((k) => [k.t, boxes[k.key]]));
    const top = Math.max(INSET, ...n.kids.map((k) => roomOver(k.t) - boxes[k.key].y));
    for (const k of n.kids) boxes[k.key] = Object.assign({}, boxes[k.key], { x: boxes[k.key].x + INSET, y: boxes[k.key].y + top });
    return { w: Math.max(r.w + 2 * INSET, Math.ceil(n.t.minW || 0)), h: r.h + top + INSET };
  };

  /** `kids` of a container, as large as `items` says, in rows, each rank in its own, the lowest first, under what is `over` them ({w, h}) if anything is, or at the side of what is
   *  `by` them. Returns the room of it all, but for that. */
  const rows = (c, kids = c.kids, items = kids.map(alone), over, by) => {
    const rankOf = (k) => (k.t.rank == null || c.t.rows ? Infinity : k.t.rank);
    for (const rank of [...new Set(kids.map(rankOf))].sort((p, q) => p - q)) {
      const mine = kids.map((k, i) => ({ k, size: items[i] })).filter(({ k }) => rankOf(k) === rank);
      const { at, w, h } = inRows(mine.map(({ k, size }) => Object.assign({ up: roomOver(k.t) }, size)), view, c === root ? UNDER : BESIDE, over, by);
      mine.forEach(({ k, size }, i) => { boxes[k.key] = Object.assign({}, at[i], size); });
      over = { w, h };
    }
    return { x: 0, y: 0, w: over.w, h: over.h };
  };

  /** Whether a frame the file has must be larger than it was there. */
  const isLarger = (t, { w, h }) => w > t.w + 1 || h > t.h + 1;

  /** The bands of a container with each thing in them as large as it is by itself, and where the file has it. */
  const sized = ({ list, lines }) => {
    const card = ({ t }, size) => Object.assign({ key: t.key, above: t.above || 0, fixed: true }, size, t.at && { at: t.at, firm: t.firm, loose: t.loose, grew: t.grew || isLarger(t, size), was: t.was || { w: t.w, h: t.h } });
    for (const b of list) {
      b.things = b.cards.map((k) => card(k, alone(k)));
      if (!b.of) round(b); else if (b.of.t.at) Object.assign(b, { above: b.of.t.above, at: b.of.t.at, w: b.of.t.w, h: b.of.t.h, firm: b.of.t.firm });
    }
    return [list, lines];
  };

  /** What a container has by its ranks. `held`: the frame it is, where the file has some of it. */
  const ranks = (c, held) => {
    const [list, lines] = sized(bandsOf(c)), { bounds } = bands(list, lines);
    if (!list.some((b) => b.at)) return bounds;
    cleared(list, held);
    const kids = c.kids.map((k) => boxes[k.key]), put = c.kids.filter((k) => !stayed(k.t, boxes[k.key])).map((k) => boxes[k.key]);
    // a row that came over the first in a frame: all of it goes down, but not for what stayed, however near the edge
    for (const i of ['x', 'y']) { const first = Math.min(...put.map((b) => b[i])); if (held && first < HELD.least) for (const b of kids) b[i] += INSET - first; }
    return around(kids);
  };
  const around = (all) => { const x = Math.min(...all.map((b) => b.x)), y = Math.min(...all.map((b) => b.y)); return { x, y, w: Math.max(...all.map((b) => b.x + b.w)) - x, h: Math.max(...all.map((b) => b.y + b.h)) - y }; };

  /** What is joined runs down in one band, laid out again for what of the window the rest, in rows under it, leaves it. */
  const flow = (c) => {
    const ends = new Set(c.pairs.flatMap((p) => [p.a, p.b])), joined = sized(bandsOf(c, c.kids.filter((k) => ends.has(k)))), loose = c.kids.filter((k) => !ends.has(k));
    const items = loose.map(alone), once = merged(joined[1]), lay = (h) => bands(joined[0], once, Object.assign({}, view, { h }));
    let r = lay(view.h);
    if (loose.length) r = lay(Math.max(view.h / 2, view.h - (rows(c, loose, items, r.bounds).h - r.bounds.h) * r.measures.zoom));
    turned(joined, r.bounds);
    return loose.length ? rows(c, loose, items, r.bounds) : r.bounds;
  };

  /** What leads to what is read from left to right: a flow is turned round where more of its arrows run the other way (downward, where bands run across). */
  const turned = ([[{ things }], lines], { w, h }) => {
    const [at, size, room] = across ? ['y', 'h', h] : ['x', 'w', w], mid = (key) => boxes[key][at] + boxes[key][size] / 2;
    if (lines.reduce((n, l) => n + Math.sign(mid(l.to) - mid(l.from)), 0) < 0) for (const { key } of things) boxes[key][at] = room - boxes[key][at] - boxes[key][size];
  };

  /** Bands laid out by placeBands, what the file has of them where it is. */
  const bands = (given, lines, view = problem.view) => {
    const list = loosened(given);
    for (const b of list) if (!b.bare) makeRoom(b.things, b);
    const r = placeBands({ view, bands: list, lines, across });
    for (const b of list) {
      const at = r.boxes[b.key];
      for (const t of b.things) boxes[t.key] = b.bare ? Object.assign({}, r.boxes[t.key], { x: at.x + r.boxes[t.key].x, y: at.y + r.boxes[t.key].y }) : r.boxes[t.key];
      if (!b.bare) boxes[b.key] = at;
    }
    return r;
  };

  /** Bands where the file has some of them, and what stands beside them, once placed: what was moved along, or is new, or that something grew over, stands clear of the rest. */
  const cleared = (list, inside = null, beside = []) => {
    const card = (t, had) => {
      const b = boxes[t.key];
      return { key: t.key, above: t.above || 0, at: [b.x, b.y], w: b.w, h: b.h, firm: t.firm, loose: t.loose, grew: !!had && (t.grew || isLarger(t, b)), fresh: !had, moved: !!had && Math.abs(b.x - had[0]) + Math.abs(b.y - had[1]) > 1 };
    };
    const all = list.flatMap((b) => (b.bare ? b.things.map((t) => card(t, t.at && [b.at[0] + t.at[0], b.at[1] + t.at[1]])) : [card(b, b.at)])).concat(beside.map((t) => card(t, t.at)));
    makeRoom(all, inside);
    for (const t of all) boxes[t.key] = Object.assign({}, boxes[t.key], { x: t.at[0], y: t.at[1] });
  };

  /** A thing as the placer takes it. A frame with a way of its own is laid out first, and is one shape to the rest where no line goes into it; one that holds
   *  nothing is made as small as its name lets it be, but for one the file has. */
  const given = (n) => {
    const t = Object.assign({}, n.t), way = n.kids.length && wayOf(n);
    delete t.things;
    if (!way) return isBlank(n) ? Object.assign(t, { things: [] }) : t;
    if (way === 'free' || (way === 'rows' && !n.t.rows && !n.pairs.length)) { t.things = []; for (const k of n.kids) t.things.push(given(k)); return t; }
    const size = alone(n);
    if (t.at && isLarger(t, size)) t.grew = true;
    Object.assign(t, size);
    if (n.leaves) t.things = n.kids.map(fixed);
    return t;
  };
  const fixed = (n) => Object.assign({}, n.t, { w: boxes[n.key].w, h: boxes[n.key].h, at: [boxes[n.key].x, boxes[n.key].y] }, n.kids.length && { things: n.kids.map(fixed) });

  /** The placer, asked again where a frame of the file's had to grow and now covers what stood beside it. A line in a frame that is one shape to it isn't its. */
  const place = (things, sides, every) => {
    const keys = new Set(), note = (t) => { keys.add(t.key); for (const k of t.things || t.pills || []) note(k); };
    [...things, ...sides.left, ...sides.right].forEach(note);
    const lines = every.filter((l) => keys.has(l.from.key) && keys.has(l.to.key));
    putDown(things, lines);
    makeRoom(things);
    for (let turn = 1; ; turn++) {
      const r = placeBoard({ view, things, sides, lines });
      if (turn === TURNS || !settled(things, r.boxes) || !makeRoom(things).length) return r;
    }
  };

  /** The map, laid out for a window `view` large. Returns the zoom that shows it whole. */
  const mapped = (view) => bands(problem.map.bands, problem.map.lines, view).measures.zoom;
  const isMapHeld = !!problem.map && problem.map.bands.some((b) => b.at), besides = [...problem.things, ...problem.sides.left, ...problem.sides.right];

  const ofMap = () => around(problem.map.bands.flatMap((b) => (b.bare ? b.things.map((t) => boxes[t.key]) : [boxes[b.key]])));
  /** What no card of a map is joined to stands under it, or over it where its rank is less (at its right or left, where the bands run across). A map seen whole at
   *  `zoom` is laid out again for what of the window that leaves it, unless the file has it, so that the board fills the window, not the map alone. */
  const beside = (map, keys, zoom) => {
    if (problem.things.some((t) => t.at)) return;   // the file has some of them, and what is new was put near those
    const o = around(keys.map((k) => boxes[k]));
    const ranked = (list) => list.map((t) => t.rank).filter((r) => r != null), first = ranked(problem.things).some((r) => ranked(map.bands).every((q) => r < q));
    if (zoom && !isMapHeld) {
      const side = across ? 'w' : 'h';
      mapped(Object.assign({}, view, { [side]: Math.max(view[side] / 2, view[side] - (APART + o[side]) * zoom) }));
    }
    const m = ofMap(), past = (i, k) => (first ? m[i] - APART - o[k] - o[i] : m[i] + m[k] + APART - o[i]), middle = (i, k) => m[i] + m[k] / 2 - o[i] - o[k] / 2;
    const [dx, dy] = across ? [past('x', 'w'), middle('y', 'h')] : [middle('x', 'w'), past('y', 'h')];
    for (const k of keys) boxes[k] = Object.assign({}, boxes[k], { x: boxes[k].x + dx, y: boxes[k].y + dy });
  };

  if (problem.map && !problem.kept) seen = mapped(view);
  let pills = {};
  if (problem.kept) {
    const read = (t, [x, y] = [0, 0]) => { boxes[t.key] = { x: x + t.at[0], y: y + t.at[1], w: t.w, h: t.h }; for (const k of t.things || []) read(k); };
    for (const t of [...problem.things, ...problem.kept]) read(t);
    for (const b of problem.map ? problem.map.bands : []) if (b.bare) for (const t of b.things) read(t, b.at); else read(b);
  } else if (root.kids.length || hasSides) {
    const keys = besides.map((k) => k.key), way = root.kids.length ? wayOf(root) : 'free';
    const layOut = (zoom) => {
      if (way === 'rows' || way === 'list') rows(root, root.kids, root.kids.map(alone), ...(!problem.map ? [] : across ? [undefined, ofMap()] : [ofMap()])); else if (way === 'bands') ranks(root); else if (way === 'flow') flow(root);
      if (way === 'free' || hasSides) {
        const things = [];
        for (const k of root.kids) things.push(way === 'free' ? given(k) : fixed(k));
        const r = place(things, problem.sides, problem.lines);
        keep(r.boxes); pills = r.pills;
      }
      if (problem.map) beside(problem.map, keys, zoom);
    };
    layOut(seen);
    // an empty frame's size goes by the zoom that shows the whole board, known once it is laid out
    if (way !== 'free' && root.kids.some(isBlank)) {
      const { w, h } = around([...keys.map((k) => boxes[k]), ...(problem.map ? [ofMap()] : [])]), whole = ROOMY * Math.min((view.w - 2 * WINDOW_EDGE) / w, (view.h - 2 * WINDOW_EDGE) / h);
      if (whole < seen) { seen = whole; layOut(); }
    }
  }
  if (problem.map && !problem.kept && (isMapHeld || problem.things.some((t) => t.at))) cleared(problem.map.bands, null, besides);

  const out = { board: problem.board, boxes: {}, pills: {}, homes: problem.homes || {}, bends };
  for (const [k, b] of [...Object.entries(boxes), ...Object.entries(pills)]) out[k.includes('\u0000') ? 'pills' : 'boxes'][k] = { x: Math.round(b.x), y: Math.round(b.y), w: Math.round(b.w), h: Math.round(b.h) };
  // how far an arrow in bands bows follows from where everything is, so it is the same when the board is drawn again as it was
  const bow = (list, lines) => {
    const at = (key) => { const { x, y, w, h } = out.boxes[key] || out.pills[key]; return { w, h, at: [x, y] }; };
    const stood = list.map((b) => { const things = b.things.map((t) => Object.assign({}, t, at(t.key))), { key, title, bare } = b; return bare ? round({ key, title, bare, things }) : Object.assign({ key, title, things }, at(key)); });
    return placeBands({ view, bands: stood, lines, across }).bends;
  };
  // in a container's own bands one to a row, or into a frame, runs its own way
  const bowed = (c) => {
    if (isRanked(c) || isFlow(c)) {
      const { list, lines } = bandsOf(c);
      for (const b of list) b.things = b.cards.map((k) => ({ key: k.key, above: k.t.above || 0, fixed: true }));
      bow(list, lines).forEach((far, i) => { const { from, to, l } = lines[i]; if (far && l.from.key === from && l.to.key === to && l.from.y == null && l.to.y == null) bends[l.e] = far; });
    }
    c.kids.forEach(bowed);
  };
  bowed(root);
  if (problem.map) bow(problem.map.bands, problem.map.lines).forEach((far, i) => { if (far) bends[problem.map.lines[i].e] = far; });
  return out;
}
