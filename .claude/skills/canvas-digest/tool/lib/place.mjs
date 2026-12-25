// Where everything on a leaf board goes: the things it is about in the middle, a column of frames of pills at each side. A pure function over
// numbers: it names no kind and reads no document. The same input gives the same places in every engine (geom.mjs says why it matters).
import { BETWEEN, EDGE, FOOT, grown, lay, pack } from './pack.mjs';
import { halves } from './curves.mjs';
import { settle, stack } from './settle.mjs';

export const WINDOW_EDGE = 32;                                         // what the app leaves round a board it fits in the window
const PILL_LEFT = 40, PILL_TOP = 40, PILL_EDGE = 20, PILL_FOOT = 16;   // room in a side's frame round its pills
const WIDEST = 1000;                                                   // how wide a frame is made for its name's sake, at the most
export const NAMED = 0.35;                                             // and the zoom its name shows whole down to, where the board is seen larger
const SHOWN = 0.8;                                                     // how much of its name a frame that has its size must show
const NONE = { w: 0, h: 0 };                                           // the size of a frame that has none
export const ROOMY = 0.98;                                             // how much smaller than aimed at the board may come out before its names need more
// how much of the middle its things fill: more than the first only where the board would else be seen at less than this, under which the app writes no names on cards
const FILL = [0.6, 0.84], LEGIBLE = 0.207;
const GAP = [320, 420], GAP_A_LINE = 0.7;                              // between a side and the middle: the first, and more for each line up to the second
const APART = [100, 6];                                                // between two of the middle's things, beside each other and one over the other's name
const COLUMNS = 6, LONGEST = 2600;                                     // the most columns a frame is made of; and how wide more than one of them may make it
// How long it searches: so many moves for each two things that move, and for each and two that are joined, no fewer than the second and no more than the third. And how often, from
// places of its own: it begins again while its looks so far, times how often it has begun, are under `ENOUGH`, so a small board two dozen times and one that takes long once or twice.
const MOVES = [25, 400, 60000], STARTS = 24, ENOUGH = 300e6;
const HOT = 100000, WARM = 8000, COLD = 200;                           // how the search cools: things may stand on each other down to `WARM`, and none from there on
const clamp = (v, lo, hi) => (v < lo ? lo : v > hi ? hi : v), most = (v, f) => v.reduce((s, x) => Math.max(s, f(x)), 0), sum = (v, f) => v.reduce((s, x) => s + f(x), 0);

/**
 * Where everything on a leaf board goes.
 *
 * `view`: the window it is first seen whole in, {w, h}.
 * `things`: what it is about, [{key, w, h, above, minW, things?, at?}]. A thing with `things` (an empty list too) is a frame and holds them, to any
 *   depth: its size is worked out. `above` is how far its name reaches over it and `minW` how wide its name is, both as `canvas measure` says them
 *   (`above`, `titleWidth`), at 100%: from afar a name keeps its size on the screen, so the room for it is made larger here.
 *   `at`: [x, y], from the top-left of what holds it (the board's origin when nothing does): it stays exactly there. A frame with `at` may say its
 *   `w` and `h` now, and is made no smaller: larger where what it holds needs that, or, but for one a person gave its size (`sized`), its name.
 * `sides`: {left, right}, each a list of frames of pills, [{key, minW, above, pills: [{key, w, h, of?, at?}]}]. `of`: what a pill is a part of, or stands for: those of
 *   one stay together. `at`: [x, y], from the frame's top-left: it stays there, and the others go down their column round it.
 * `lines`: [{from: {key, y?}, to: {key, y?}, n, through?}]: `key` a thing's (a card's or a frame's) or a pill's; `y`, from its top, where a line the app draws level comes in: at a
 *   row, at a pill, or at a thing as a whole that has a place for one. A line with neither is straight. `n` how many links the line says (1 when left out).
 *   `through`: the thing at one end of it that it runs on through: the two lines that say the same one are drawn as one arc, by the middles of what they
 *   join and of that thing.
 *
 * The answer: `boxes`, {key: {x, y, w, h}} for every thing and side frame, from the top-left of what holds it; `pills`, the same for every pill, from
 * its frame's; `bounds`, {x, y, w, h}, all of it with its names; `measures`: `zoom`, what the window fits it at, and `looks`, how often the search looked
 * at a line or a thing.
 */
export function placeBoard({ view, things = [], sides = {}, lines = [] }) {
  const T = tree(things, sides, lines), blocks = [...T.middle, ...T.left, ...T.right], L = T.lines.filter((l) => l.top), many = blocks.filter((n) => !n.at).length;
  blocks.forEach((n, i) => { n.block = i; });
  const joins = new Set(L.map((l) => l.ka.block + ' ' + l.kb.block)).size, steps = clamp(MOVES[0] * many * (many + joins), MOVES[1], MOVES[2]), starts = clamp(4 * many, 1, STARTS);
  let best = null, start = null, all = 0;
  // from places of its own a few times; and, where it comes out too small to read, once more in a room smaller by as much
  for (let turn = 0, tight = 1; turn < 2 && blocks.length && (!best || best.under); turn++) {
    let looks = 0; if (start) put(T, start);
    const room = ready(T, view, tight); start = keep(T);
    const search = (seed, how) => {
      const g = settle(blocks.map((n) => ({ w: n.w, h: n.h, up: n.room, side: n.side, x: n.x, y: n.y, held: !!n.at, ways: n.ways, way: n.way })), near(T, L), room, { seed, share: 0.4, ...how });
      blocks.forEach((n, i) => { n.x = g.x[i]; n.y = g.y[i]; if (n.ways && n.way !== g.way[i]) take(n, g.way[i]); });
      looks += g.looks; return g.cost;
    };
    for (let seed = 1; seed <= starts && looks * (seed - 1) < ENOUGH; seed++) {
      put(T, start);
      search(seed, { steps, hot: HOT, cold: WARM, reach: 1200, fresh: true, soft: 0.15, hard: 100 });
      order(T); for (const n of T.middle) inside(T, n, room.zoom, true);
      apart(T);
      search(seed, { steps: steps / 2, hot: WARM, cold: COLD, reach: 600, soft: 6, hard: 6, firm: 4 });
      order(T); apart(T);
      const inner = sum(T.middle, (n) => (n.ways ? n.ways[n.way].price : 0)); for (const n of T.middle) n.ways = null;
      const zoom = named(T, view), cost = inner + search(seed, { steps: 0, hot: COLD, cold: COLD, reach: 1, soft: 6, hard: 6 }), under = zoom < LEGIBLE && room.zoom >= LEGIBLE;
      if (!best || (under === best.under ? cost < best.cost : best.under)) best = { ...keep(T), cost, zoom, under };
    }
    tight = Math.max(0.9, best.zoom / LEGIBLE) * 0.995; all += looks;
  }
  if (best) put(T, best); else { ready(T, view, 1); named(T, view); }
  return answer(T, view, all);
}

/** Everything's size for the zoom it will be seen at, the sides at the two sides of the middle's room; and that room, `tight` times as large as it would be. */
function ready(T, view, tight) {
  let zoom = 0.26, room = null, window = view;
  T.gaps = [T.left, T.right].map((list, i) => (list.length ? Math.min(GAP[1], GAP[0] + GAP_A_LINE * T.lines.filter((l) => l.a.side === 2 * i - 1 || l.b.side === 2 * i - 1).length) : 0));
  for (let turn = 0; turn < 3; turn++) {
    for (const n of [...T.middle, ...T.rest]) inside(T, n, zoom * ROOMY, false);
    for (const list of [T.left, T.right]) { const wide = sideWidth(list, zoom * ROOMY); for (const n of list) seat(n, wide, zoom * ROOMY); }
    const beside = T.gaps[0] + T.gaps[1] + most(T.left, (n) => n.w) + most(T.right, (n) => n.w);
    room = roomFor(T, window, beside, tight); zoom = room.zoom;
    // what stands under it takes its part of the window
    if (T.rest.length) window = { w: view.w, h: Math.max(view.h / 2, view.h * room.h / (room.h + rows(T, view, { x: 0, y: 0, w: room.w + beside, h: room.h }))) };
  }
  // the room's own corner is where it was when the board was drawn, beside the left side; and what is held is held from there
  const at = [T.left.length ? T.left[0].w + T.gaps[0] : 0, 0]; T.corner = T.held.reduce((c, n) => [Math.min(c[0], n.t.at[0]), Math.min(c[1], n.t.at[1] - n.room)], at);
  for (const n of T.held) { n.at = [n.x, n.y] = [n.t.at[0] - T.corner[0], n.t.at[1] - T.corner[1]]; room.w = Math.max(room.w, n.x + n.w); room.h = Math.max(room.h, n.y + n.h); }
  for (const n of T.left) n.x = -T.gaps[0] - n.w;
  for (const n of T.right) n.x = room.w + T.gaps[1];
  return room;
}

/** What nothing joins, in rows under what is `over` it, as many in a row as show all of it largest in the window; and how much taller that makes it. */
function rows(T, view, over) {
  const list = T.rest, up = most(list, (n) => n.room) + APART[1], widest = most(list, (n) => n.w); let best = null, wide = -APART[0];
  for (const n of list) {
    wide += n.w + APART[0];
    const at = [], width = Math.max(wide, widest); let x = 0, y = up, w = 0, h = 0;
    for (const n of list) { if (x + n.w > width) { x = 0; y = h + up; } at.push([x, y]); x += n.w + APART[0]; w = Math.max(w, x - APART[0]); h = Math.max(h, y + n.h); }
    const shown = Math.min(view.w / Math.max(w, over.w), view.h / (over.h + h));
    if (!best || shown > best.shown) best = { at, h, shown };
  }
  list.forEach((n, i) => { n.x = over.x + best.at[i][0]; n.y = over.y + over.h + best.at[i][1]; });
  return best.h;
}

/** All of the board as it stands, to come back to. */
const keep = (T) => ({
  all: T.all.map((n) => ({ x: n.x, y: n.y, w: n.w, h: n.h, room: n.room, wide: n.wide, columns: n.columns, ways: n.ways, way: n.way, pills: n.pills.map((p) => [p, p.x, p.y]) })),
});
const put = (T, s) => T.all.forEach((n, i) => { const { pills, ...rest } = s.all[i]; Object.assign(n, rest); n.pills = pills.map(([p, x, y]) => { p.x = x; p.y = y; return p; }); });

/** Every frame as wide, and as clear over it, as its name needs at the zoom the board is seen whole at, and what stands beside it moved on. Gives that zoom, as the answer says it. */
function named(T, view) {
  for (let turn = 0; ; turn++) {
    if (T.rest.length) rows(T, view, extent(T, false, [...T.middle, ...T.left, ...T.right]));
    const zoom = whole(T, view), frames = T.all.filter((n) => n.frame).reverse(); let any = false;
    if (turn === 40) return zoom;
    const widen = (n, w, z) => { w = Math.min(WIDEST, Math.ceil(w / z)); if (w <= n.w) return 0; any = true; const by = w - n.w; n.w = w; return by; };
    for (const n of frames) {
      const room = nameRoom(n, zoom); if (room > n.room) { n.room = room; any = true; }
      if (isShort(n, zoom)) widen(n, n.t.minW || 0, Math.min(zoom, NAMED));
      if (n.kids.some((k) => k.frame)) arrange(n, n.w);
    }
    for (const list of [T.left, T.right]) { const w = most(list, (n) => n.t.minW || 0); for (const n of list) { const by = widen(n, w, zoom); if (n.side < 0) for (const p of n.pills) if (!p.t.at) p.x += by; } }
    if (!any) return zoom;
    apart(T);
  }
}
/** The zoom the window fits the board at, in whole thousandths and no more than it is. */
function whole(T, view) {
  const e = extent(T, false);
  return Math.floor(1000 * Math.min(1, (view.w - 2 * WINDOW_EDGE) / Math.max(1, e.w), (view.h - 2 * WINDOW_EDGE) / Math.max(1, e.h)) + 1e-9) / 1000;
}

/** The board's things as nodes, with what holds each and what it holds, and its lines: `top` where they join two outermost things. */
function tree(things, sides, given) {
  const byKey = new Map(), all = [];
  const add = (t, up, side) => {
    if (typeof t.key !== 'string' || byKey.has(t.key)) throw new Error('place: a key given twice, or none: ' + t.key);
    const n = { t, key: t.key, at: t.at, up, side, kids: [], pills: [], within: [], leaving: [], x: 0, y: 0, w: t.w || 0, h: t.h || 0, above: t.above || 0, frame: Array.isArray(t.things) };
    byKey.set(t.key, n); all.push(n);
    n.kids = (t.things || []).map((k) => add(k, n, side));
    n.pills = (t.pills || []).map((p) => {
      if (byKey.has(p.key)) throw new Error('place: a key given twice: ' + p.key);
      const q = { t: p, key: p.key, up: n, side, pill: true, w: p.w, h: p.h, x: 0, y: 0, ys: [] }; byKey.set(p.key, q); return q;
    });
    return n;
  };
  const middle = things.map((t) => add(t, null, 0)), left = (sides.left || []).map((t) => add(t, null, -1)), right = (sides.right || []).map((t) => add(t, null, 1));
  const chain = (n) => { const v = [n]; while (n.up) v.push(n = n.up); return v; }, lines = [];
  for (const l of given) {
    const a = byKey.get(l.from.key), b = byKey.get(l.to.key);
    if (!a || !b) throw new Error('place: a line ends at ' + (a ? l.to : l.from).key + ', which is not on the board');
    const ca = chain(a), cb = chain(b);
    if (ca.includes(b) || cb.includes(a)) continue;                      // a thing and what holds it: the line goes nowhere
    while (ca.length && cb.length && ca[ca.length - 1] === cb[cb.length - 1]) { ca.pop(); cb.pop(); }
    const ka = ca[ca.length - 1], kb = cb[cb.length - 1], ya = l.from.y, yb = l.to.y;
    const line = { a, b, ya, yb, n: l.n || 1, straight: ya === undefined && yb === undefined, top: !ka.up, ka, kb, hub: byKey.get(l.through) };
    lines.push(line);
    if (line.ka.up) line.ka.up.within.push(line);
    for (const [c, out] of [[ca, true], [cb, false]]) for (let i = 0; i + 1 < c.length; i++) c[i + 1].leaving.push({ line, kid: c[i], out });
  }
  halves(lines, lines.map((l) => (l.straight ? l.hub : null)));
  // what no line joins to anything stands by itself; but on a board drawn again it goes to a place that is free, as anything new does
  const held = middle.filter((n) => n.at), joined = new Set(lines.filter((l) => l.top).flatMap((l) => [l.ka, l.kb])), rest = held.length ? [] : middle.filter((n) => !joined.has(n));
  return { all, middle: middle.filter((n) => !rest.includes(n)), rest, left, right, lines, held };
}

/** An end's box from the corner of `holder` (the board's when null), and the height the line is at. */
function endIn(n, y, holder) {
  let x = 0, top = 0;
  for (let q = n; q !== holder; q = q.up) { x += q.x; top += q.y; }
  return { x0: x, x1: x + n.w, y0: top, y1: top + n.h, y: top + (y === undefined ? n.h / 2 : y) };
}

/** The thing in `holder` (on the board, when null) that holds one, or is it; and where that one's middle is from its corner. */
function middleIn(n, holder) { let k = n; while (k.up && k.up !== holder) k = k.up; const p = endIn(n, undefined, k); return { k, x: (p.x0 + p.x1) / 2, y: p.y }; }

/**
 * The room a name takes over a thing when the whole board is seen: over a frame, a card, or a side's frame, which holds nothing with a name over it.
 * The app raises a frame's name over that of the first card in it, and keeps it as large at every zoom, while a card's shrinks under 25%: where something is
 * in its way it goes to the left of the frame, out of the window at the board's edge. What it takes at 20%, the least a card's name is written at, is enough
 * at any zoom over that, so it stays where it is in a smaller window too; and what is seen at much less has more.
 */
const nameRoom = (n, zoom) => (!n.above ? 40 : n.side ? clamp(9 / zoom + 10, 30, 50) : n.frame ? clamp(30 / zoom - 65, 128, 200) : clamp(16 / zoom, 66, 90));

/**
 * Whether a frame's name may make it wider: of those that have their size only one that would cut off much of its name, as each would be another size whenever the board is, and none
 * that is as large as a person made it.
 */
const isShort = (n, zoom) => !n.at || (!(n.t.sized && n.w <= n.t.w + 1 && n.h <= n.t.h + 1) && (n.t.w || 0) < SHOWN * (n.t.minW || 0) / Math.min(zoom, NAMED));

/** The size of a frame that holds nothing, seen at `zoom`: it has only its name to say, so it is as wide as shows that whole, and flat. */
export const blank = (name, zoom = NAMED) => ({ w: Math.round(clamp(name / Math.min(zoom, NAMED), 260, WIDEST)), h: 110 });

/**
 * What a frame holds put in place, and its size: by which way its lines leave, in each number of columns, for the search to choose from; or (`known`), by where
 * they go now that everything stands, near what it is.
 */
function inside(T, n, zoom, known) {
  n.room = nameRoom(n, zoom);
  if (!n.frame) return;
  for (const k of n.kids) inside(T, k, zoom, known);
  n.wide = isShort(n, zoom) ? Math.min(WIDEST, (n.t.minW || 0) / Math.min(zoom, NAMED)) : 0;
  if (!n.kids.length) { Object.assign(n, blank(n.wide ? n.t.minW : 0, zoom)); return; }
  const { lines, rays } = ends(n, known), way = (how) => pack(boxes(n), lines, rays, n.wide, how);
  if (known) n.ways = n.ways.map((p, i) => (i === n.way ? way({ from: p.columns, box: [n.w, n.h] }) : p));
  else if (n.ways) n.ways = n.ways.map((p) => way({ from: p.columns, still: true }));
  else {
    const all = [way({ columns: 1 })];
    for (let c = 2, p; c <= Math.min(COLUMNS, n.kids.length) && (p = way({ columns: c })).w <= LONGEST; c++) all.push(p);
    // none that is no better in anything than another; and in a frame that is itself in one, the best
    const best = all.reduce((p, q) => (q.cost < p.cost ? q : p));
    n.ways = n.up || n.at || n.kids.some((k) => k.at) ? [best] : all.filter((p) => p === best || !all.some((q) => q !== p && q.w <= p.w && q.h <= p.h && q.price <= p.price + 1));
  }
  if (!known) n.way = n.ways.reduce((b, p, i) => (p.cost < n.ways[b].cost ? i : b), 0);
  take(n, n.way);
}
/** A frame in one of its ways. */
function take(n, way) { n.way = way; n.columns = n.ways[way].columns; arrange(n, n.wide); }
/** The lines between what a frame holds, and those that leave it, as `pack` takes them; those alike as one. */
function ends(n, known) {
  const index = new Map(n.kids.map((k, i) => [k, i])), lines = [], rays = [], seen = new Map(), high = (end, y) => (y === undefined ? end.h : 0);
  const once = (key, l, list) => { const e = seen.get(key); if (e) e.n += l.n; else { seen.set(key, l); list.push(l); } };
  for (const l of n.within) {
    const p = endIn(l.a, l.ya, l.ka), q = endIn(l.b, l.yb, l.kb), a = index.get(l.ka), b = index.get(l.kb);
    const m = l.past && middleIn(l.past, n), past = m && index.has(m.k) ? { i: index.get(m.k), x: m.x, y: m.y, over: l.through === l.b } : null;
    const line = { a, ax0: p.x0, ax1: p.x1, ay: p.y, ah: high(l.a, l.ya), b, bx0: q.x0, bx1: q.x1, by: q.y, bh: high(l.b, l.yb), straight: l.straight, n: l.n, past };
    once([a, p.y, b, q.y, line.ah, line.bh, !!past].join(' '), line, lines);
  }
  const corner = known ? endIn(n, 0, null) : null;
  for (const { line, kid, out } of n.leaving) {
    const [end, other] = out ? [[line.a, line.ya], [line.b, line.yb]] : [[line.b, line.yb], [line.a, line.ya]];
    const p = endIn(...end, kid), i = index.get(kid), ray = { i, x0: p.x0, x1: p.x1, y: p.y, h: high(...end), out, n: line.n };
    if (!known) { once(['r', i, p.y, out].join(' '), ray, rays); continue; }
    const q = endIn(...other, null); ray.to = { x0: q.x0 - corner.x0, x1: q.x1 - corner.x0, y: q.y - corner.y0, h: high(...other) };
    once(['r', i, p.y, ray.h, out, ray.to.x0, Math.round(ray.to.y / 60), ray.to.h].join(' '), ray, rays);
  }
  return { lines, rays };
}
const boxes = (n) => n.kids.map((k) => ({ w: k.w, h: k.h, up: k.room }));
/** What a frame holds put down in the columns it has, what is held where it is held, and the frame round it, `wide` or wider. */
function arrange(n, wide) {
  const X = [], Y = [];
  lay(boxes(n), n.columns, wide, X, Y);
  n.kids.forEach((k, i) => { k.x = X[i]; k.y = Y[i]; });
  hold(n.kids, BETWEEN);
  const { w, h } = grown(n.at ? n.t : NONE, n.kids.map((k) => [k.t, k]));
  n.w = Math.round(Math.max(wide, w)); n.h = Math.round(h);
}

/** What is held put where it is held, and each of the others moved to the nearest place clear of all that stands. */
function hold(list, gap) {
  const held = list.filter((n) => n.at);
  if (!held.length) return;
  for (const n of held) [n.x, n.y] = n.at;
  const taken = held.slice(), clear = (n, x, y) => taken.every((o) => x >= o.x + o.w + gap || x + n.w + gap <= o.x || y - n.room >= o.y + o.h || y + n.h <= o.y - o.room);
  for (const n of list) {
    if (n.at) continue;
    const xs = [n.x], ys = [n.y];
    for (const o of taken) { xs.push(o.x, o.x + o.w + gap, o.x - n.w - gap); ys.push(o.y, o.y + o.h + n.room, o.y - o.room - n.h); }
    let best = null, least = Infinity;
    for (const x of xs) for (const y of ys) {
      const far = Math.abs(x - n.x) + Math.abs(y - n.y);
      if (far < least && (!n.up || (x >= EDGE && y >= n.room)) && clear(n, x, y)) { least = far; best = [x, y]; }
    }
    if (best) [n.x, n.y] = best; else { n.x = held[0].x; n.y = Math.max(...taken.map((o) => o.y + o.h)) + n.room; }
    taken.push(n);
  }
}

/** How wide a side's frames are: as their names need, and no narrower than their pills, each in the column or, where a person put it, to its right. */
function sideWidth(list, zoom) {
  if (!list.length) return 0;
  const pills = PILL_EDGE + Math.max(PILL_LEFT, ...list.flatMap((g) => g.pills.map((p) => Math.max(PILL_LEFT, p.t.at ? p.t.at[0] : 0) + p.w)));
  return Math.round(clamp(Math.max(...list.map((g) => (g.t.minW || 0) / zoom)), pills, Math.max(pills, WIDEST)));
}
/** Where the column of a side's frame has a pill `w` wide: at the right of a left one (`side` under 0), where their lines leave, at the left of a right one, where lines come in. */
const columnAt = (side, w, wide) => (side < 0 ? Math.max(PILL_LEFT, wide - PILL_EDGE - w) : PILL_LEFT);
/** Whether a pill `w` wide that is `x` from the corner of a side's frame stands in its column. */
export const inColumn = (isLeft, x, w, wide) => Math.abs(x - columnAt(isLeft ? -1 : 1, w, wide)) <= 1;
/** A side's frame and its pills. */
function seat(n, wide, zoom) {
  for (const p of n.pills) p.x = columnAt(n.side, p.w, wide);
  n.w = wide; n.room = nameRoom(n, zoom); down(n);
}
/** A frame's pills down its column in the order they have, round those that are held, and the frame as tall as that needs: no less for one held over the column, as the app has a least size. */
function down(n) {
  const held = n.pills.filter((p) => p.t.at); let y = PILL_TOP;
  for (const p of held) [p.x, p.y] = p.t.at;
  for (const p of n.pills) if (!p.t.at) {
    p.y = y; for (let o; (o = held.find((o) => p.x < o.x + o.w && o.x < p.x + p.w && p.y < o.y + o.h && o.y < p.y + p.h));) p.y = o.y + o.h;
    y = p.y + p.h;
  }
  n.h = Math.max(y, ...held.map((p) => Math.max(PILL_TOP, p.y) + p.h)) + PILL_FOOT;
}

/** What the middle has to stand in: the window's shape less the sides (`beside`: how wide they are), as large as its things fill well, `tight` times that; and the zoom all of it is seen at. */
function roomFor(T, view, beside, tight) {
  const M = T.middle, vw = view.w - 2 * WINDOW_EDGE, vh = view.h - 2 * WINDOW_EDGE, aspect = vw / vh;
  const tall = (list) => sum(list, (n) => n.h + n.room), full = sum(M, (n) => (n.w + 120) * (n.h + n.room + 12));
  const least = [Math.max(1, most(M, (n) => n.w + 20)), Math.max(1, tall(T.left), tall(T.right), most(M, (n) => n.h + n.room))];
  for (let fill = FILL[0]; ; fill += 0.03) {
    const area = full / fill, h = Math.max((beside + Math.sqrt(beside * beside + 4 * aspect * area)) / (2 * aspect), least[1]);
    const w = Math.max(area / h, least[0], Math.min(1, area / 3e6) * 0.8 * (aspect * h - beside)), zoom = Math.min(1, vw / (w + beside), vh / h);
    if (zoom >= LEGIBLE || fill >= FILL[1]) return { w: Math.max(w * tight, least[0]), h: Math.max(h * tight, least[1]), zoom };
  }
}

/** The lines between outermost things, as `settle` takes them, with where each ends in every way a frame can be (`as`, `bs`: [x0, x1, y, h]). */
function near(T, L) {
  const list = joined(L), many = most(T.middle, (n) => (n.ways ? n.ways.length : 1)), was = T.middle.map((n) => n.way);
  if (many < 2) return list;
  for (const l of list) { l.as = []; l.bs = []; l.cs = []; }
  for (let i = 0; i < many; i++) {
    for (const n of T.middle) if (n.ways) take(n, Math.min(i, n.ways.length - 1));
    joined(L).forEach((l, k) => { list[k].as.push([l.ax0, l.ax1, l.ay, l.ay1 - l.ay0]); list[k].bs.push([l.bx0, l.bx1, l.by, l.by1 - l.by0]); if (l.past) list[k].cs.push([l.past.x, l.past.y]); });
  }
  T.middle.forEach((n, i) => { if (n.ways) take(n, was[i]); });
  return list;
}
/** The lines between outermost things, those between the same two cards as one, or between a card and a side's frame. */
function joined(L) {
  const by = new Map();
  for (const l of L) {
    const a = l.a.pill ? l.a.up : l.a, b = l.b.pill ? l.b.up : l.b, whole = l.straight ? 0 : l.ya === undefined ? 1 : l.yb === undefined ? 2 : 0;
    const key = [a.key, b.key, l.straight, whole, l.past ? l.through.key : ''].join('\0'), p = endIn(l.a, l.ya, l.ka), q = endIn(l.b, l.yb, l.kb);
    let e = by.get(key);
    if (!e) {
      const P = endIn(a, 0, l.ka), Q = endIn(b, 0, l.kb), m = l.past && middleIn(l.past, null);
      e = { a: l.ka.block, b: l.kb.block, ax0: P.x0, ax1: P.x1, ay0: P.y0, ay1: P.y1, bx0: Q.x0, bx1: Q.x1, by0: Q.y0, by1: Q.y1, ya: 0, yb: 0, lines: 0, n: 0 };
      Object.assign(e, { straight: l.straight, whole, free: l.straight, ...(m && { past: { c: m.k.block, x: m.x, y: m.y, over: l.through === l.b } }) });
      by.set(key, e);
    }
    e.ya += p.y; e.yb += q.y; e.lines++; e.n += l.n;
  }
  return [...by.values()].map((e) => ({ ...e, ay: e.ya / e.lines, by: e.yb / e.lines }));
}

/** The pills of each side's frame in the order of what they join, those of one thing together. */
function order(T) {
  for (const n of [...T.left, ...T.right]) for (const p of n.pills) p.ys = [];
  for (const l of T.lines) { if (l.a.pill) l.a.ys.push(endIn(l.b, l.yb, null).y); if (l.b.pill) l.b.ys.push(endIn(l.a, l.ya, null).y); }
  const mean = (v) => v.reduce((s, y) => s + y, 0) / v.length;
  for (const n of [...T.left, ...T.right]) {
    const sets = new Map(), rank = new Map(n.pills.map((p, i) => [p, i]));
    for (const p of n.pills) { p.goal = p.ys.length ? mean(p.ys) : 0; const of = p.t.of ?? p.key; if (!sets.has(of)) sets.set(of, []); sets.get(of).push(p); }
    const parts = [...sets.values()].map((v) => ({ v: v.sort((p, q) => p.goal - q.goal || rank.get(p) - rank.get(q)), goal: mean(v.map((p) => p.goal)) }));
    n.pills = parts.sort((p, q) => p.goal - q.goal || rank.get(p.v[0]) - rank.get(q.v[0])).flatMap((s) => s.v);
    down(n);
  }
}

/** Nothing on anything else: a side's frames pushed apart down their column, the middle's things the way that moves them least; and the sides at the two sides of the middle. */
function apart(T) {
  const M = T.middle, [gx, gy] = APART, over = (p, q) => [Math.min(p.x + p.w, q.x + q.w) - Math.max(p.x, q.x) + gx, Math.min(p.y + p.h, q.y + q.h) - Math.max(p.y - p.room, q.y - q.room) + gy];
  for (const side of [T.left, T.right]) {
    const v = side.slice().sort((p, q) => p.y + p.h / 2 - q.y - q.h / 2 || p.block - q.block), tops = stack(v.map((n) => ({ at: n.y - n.room, tall: n.room + n.h })));
    v.forEach((n, i) => { n.y = tops[i] + n.room; });
  }
  for (let turn = 0, any = true; any && turn < 400; turn++) {
    any = false;
    for (let i = 0; i < M.length; i++) for (let j = i + 1; j < M.length; j++) {
      const p = M[i], q = M[j], [dx, dy] = over(p, q);
      if (dx <= 0 || dy <= 0 || (p.at && q.at)) continue;
      any = true;
      const mine = p.at ? 0 : q.at ? 2 : 1;                              // of the way each goes, how much is p's
      if (dx < dy) { const s = (p.x + p.w / 2 <= q.x + q.w / 2 ? -1 : 1) * (dx / 2 + 0.5); p.x += mine * s; q.x -= (2 - mine) * s; }
      else { const s = (p.y + (p.h - p.room) / 2 <= q.y + (q.h - q.room) / 2 ? -1 : 1) * (dy / 2 + 0.5); p.y += mine * s; q.y -= (2 - mine) * s; }
    }
  }
  hold(M, gx);
  // what is still too near something, which pushing did not settle: down, under all that is in its way
  const stood = M.filter((n) => n.at), down = M.filter((n) => !n.at).sort((p, q) => p.y - p.room - q.y + q.room || p.block - q.block);
  for (const n of down) { for (let o; (o = stood.find((o) => Math.min(...over(n, o)) > 0.01));) n.y = o.y + o.h + n.room + gy; stood.push(n); }
  const x0 = M.length ? Math.min(...M.map((n) => n.x)) : 0, x1 = M.length ? Math.max(...M.map((n) => n.x + n.w)) : 0;
  for (const n of T.left) n.x = x0 - T.gaps[0] - n.w;
  for (const n of T.right) n.x = x1 + T.gaps[1];
}

const outer = (T) => [...T.middle, ...T.rest, ...T.left, ...T.right];
/** All that stands on the board, or `list` of it, with its names or without. */
function extent(T, names, list = outer(T)) {
  if (!list.length) return { x: 0, y: 0, w: 0, h: 0 };
  const x = Math.min(...list.map((n) => n.x)), y = Math.min(...list.map((n) => n.y - (names ? n.above : 0)));
  return { x, y, w: Math.max(...list.map((n) => n.x + n.w)) - x, h: Math.max(...list.map((n) => n.y + n.h)) - y };
}
function answer(T, view, looks) {
  const e = extent(T, true), boxes = {}, pills = {}, [x, y] = T.held.length ? T.corner : [-e.x, -e.y];
  for (const n of outer(T)) { n.x += x; n.y += y; }
  for (const n of T.all) boxes[n.key] = { x: Math.round(n.x), y: Math.round(n.y), w: Math.round(n.w), h: Math.round(n.h) };
  for (const n of T.all) for (const p of n.pills) pills[p.key] = { x: Math.round(p.x), y: Math.round(p.y), w: p.w, h: p.h };
  const b = extent(T, true);
  return { boxes, pills, bounds: { x: Math.round(b.x), y: Math.round(b.y), w: Math.round(b.w), h: Math.round(b.h) }, measures: { zoom: whole(T, view), looks } };
}
