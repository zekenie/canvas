// Where the cards of a map go: a board, or a container, whose things stand in bands, first at the top (`across`: first at the left), with arrows
// between them. A pure function over numbers: it names no kind and reads no document. The same input gives the same places in every engine (geom.mjs).
import { halves } from './curves.mjs';
import { bows, map, spread } from './spread.mjs';

const SIDE = 56, TOP = 66, FOOT = 46, GUTTER = 76;   // room in a band beside, over and under its cards, and between two bands
const GAP_X = 56, GAP_Y = 60, OVER_NAME = 12;        // between two cards, one beside the other and one over the other; and between a card and the name of the one under it
const DROP = 112;                                    // an arrow's end is this far below its start, middle to middle
const DENSITY = 0.24, CLOSE = 0.34, SEEN = 0.3356;   // how much of a map is card, and of things to be read where they stand; and the zoom all of a map is seen at, at most: a small one is drawn larger
const SMALL = 196, STEP = 50;                        // a small card's size, which the search's prices are for; the lattice cards stand on
const FEW = 30, ORDER = 15;                          // so many cards make a small map; and what two in the wrong order cost there
const HOT = 8000, WARM = 400, COLD = 25;             // how the search cools: to `WARM` with straight arrows, then on with ones that may bow
const TRIES = 80, MOST = 1000000, ENOUGH = 50;       // it tries so often for each two cards, and each card and arrow, but no more; and things to be read
                                                     // where they stand need no more than so many of both ask for
const LIGHT = { weight: 0.35, over: 1, cross: 0.35 }, STRONG = { weight: 1, over: 1.4, cross: 1.5 }, PLAIN = { weight: 1, over: 1.2, cross: 1 };

const clamp = (v, lo, hi) => (v < lo ? lo : v > hi ? hi : v);
const sum = (v, f) => v.reduce((s, x) => s + f(x), 0), most = (v, f) => v.reduce((s, x) => Math.max(s, f(x)), 0);

/**
 * Where the cards of a map go.
 *
 * `view`: the window it is first seen whole in, {w, h}.
 * `bands`: [{key, title, things, at?, w?, h?, bare?, loose?}], the first at the top. `bare`: nothing is drawn round it, so it is exactly what it holds, with no
 *   room beside, over or under that. `things`: [{key, w, h, above, at?, fixed?}]: `above` is how far a name reaches over it, at 100%. A small map is
 *   drawn larger, its cards with it, so that all of it is seen from afar: a card's `w` and `h` are what it is to be drawn at. If any thing is `fixed` (its
 *   size is the app's: a note, a frame laid out), nothing is.
 *   What has `at`, [x, y], stays there: a band's from the map's origin, a thing's from its band's top-left. A held band is made no smaller than its
 *   `w` and `h`; what is new goes in beside what is held, the band grows down where it needs the room (a bare one along, first), and the bands under it
 *   move no more than that takes. A band that is new goes under the one before it, or over the first that is held. A `loose` one, which a person took out of
 *   the others' order, has `at`: no other goes by where it is, and it moves for none.
 *   With anything held every size is as given.
 * `lines`: [{from, to, n, strong?, through?}]: ends are things' keys, or a band's, for an arrow that says something of all in it. `strong`: the one a thing has to
 *   what it leans on most, kept shortest and clearest. `through`: the thing at one end of it that it runs on through: the two lines that say the same one are
 *   drawn as one arc, by the middles of what they join and of that thing.
 * `across`: the bands run from left to right, and so do the arrows.
 *
 * The answer: `boxes`, {key: {x, y, w, h}}, a band's from the map's origin and a thing's from its band's top-left; `bends`, a number for each line, in the
 * lines' order: how far its middle is pushed along (-dy, dx), as `bend:` writes it, 0 for a straight one. They follow from the finished boxes and the
 * lines alone. `bounds`, {x, y, w, h}, all the bands; `measures`: `zoom`, what the window fits it at, `behind`, how often an arrow goes behind a card it
 * isn't about, `crossings`, `strong` ones among them, and `scale`, how much larger than given the cards are.
 */
export function placeBands({ view, bands = [], lines = [], across = false }) {
  const T = read(bands, lines, across), held = T.cards.some((c) => c.at) || T.bands.some((b) => b.at);
  if (T.cards.length && !held) fresh(T, view); else again(T);
  return answer(T, view, across);
}

/** The map as cards, bands and arrows by their numbers, along the bands (x) and down them (y), whichever way they run on the board. */
function read(given, lines, across) {
  const byKey = new Map(), cards = [], turn = (a, b) => (across ? [b, a] : [a, b]);
  const add = (v) => { if (typeof v.key !== 'string' || byKey.has(v.key)) throw new Error('place: a key given twice, or none: ' + v.key); byKey.set(v.key, v); return v; };
  const bands = given.map((b, rank) => add({
    key: b.key, rank, bare: !!b.bare, loose: !!b.loose, title: String(b.title || ''), cards: [], at: b.at && turn(b.at[0], b.at[1]), least: turn(b.w || 0, b.h || 0), x: 0, y: 0, w: 0, h: 0,
  }));
  given.forEach((b, k) => {
    for (const t of b.things || []) {
      const [w, h] = turn(t.w, t.h), c = add({ key: t.key, band: bands[k], i: cards.length, w, h, above: t.above || 0, at: t.at && turn(t.at[0], t.at[1]), x: 0, y: 0 });
      cards.push(c); bands[k].cards.push(c);
    }
  });
  const arrows = lines.map((l) => {
    const a = byKey.get(l.from), b = byKey.get(l.to);
    if (!a || !b) throw new Error('place: a line ends at ' + (a ? l.to : l.from) + ', which is not on the map');
    return { a, b, strong: !!l.strong, n: l.n || 1, free: false, none: a === b || a.band === b || b.band === a };
  });
  const T = { cards, bands, arrows, lines: arrows.filter((l) => !l.none), across, scale: 1 };
  halves(T.lines, lines.filter((_, i) => !arrows[i].none).map((l) => byKey.get(l.through)));
  T.fixed = given.some((b) => (b.things || []).some((t) => t.fixed)); T.any = lines.some((l) => l.strong);
  T.close = T.fixed && bands.every((b) => b.bare);   // no map, but things to be read where they stand: how large they are seen counts at any zoom
  loops(T);
  return T;
}

/** Which arrows may go up: those that lead to a band over their own, and those that would close a circle in one, the weakest first. */
function loops(T) {
  const next = T.cards.map(() => []), rank = (q) => (q.band || q).rank;
  const leads = (from, to) => { const seen = new Set([from]); for (const i of seen) { if (i === to) return true; for (const k of next[i]) seen.add(k); } return false; };
  for (const { l } of T.lines.map((l, i) => ({ l, i })).sort((p, q) => q.l.strong - p.l.strong || q.l.n - p.l.n || p.i - q.i)) {
    if (rank(l.a) !== rank(l.b)) l.free = rank(l.a) > rank(l.b);
    else if (leads(l.b.i, l.a.i)) l.free = true;
    else next[l.a.i].push(l.b.i);
  }
}

/** How large a small card is on this map, and the room to be kept, both by its cards as they are now. */
function measure(T) {
  const sizes = T.cards.map((c) => Math.sqrt(c.w * c.h)).sort((p, q) => p - q), unit = (sizes[sizes.length >> 1] || SMALL) / SMALL, pad = clamp(unit, 1, T.fixed ? 2 : Infinity);
  T.unit = unit; T.K = { side: SIDE * pad, top: TOP * pad, foot: FOOT * pad, gutter: GUTTER * pad, x: GAP_X * pad, y: GAP_Y * pad, drop: DROP * unit };
}
/** The room inside a band, beside, over and under its cards: none in a bare one. */
const inner = (T, b) => (b.bare ? { side: 0, top: 0, foot: 0 } : T.K);
/** What is kept clear over a card. */
const nameRoom = (T, c) => Math.max(T.K.y, c.above + OVER_NAME);

/** The map as the search takes it, in small cards' units. `ties`: lines that are no arrows, and only keep two cards near. */
function world(T, ties = []) {
  const { K, bands, cards } = T, u = 1 / T.unit, n = cards.length, end = (q) => (q.band ? q.i : n + q.rank);
  const lines = T.lines.map((l) => ({
    a: end(l.a), b: end(l.b), free: l.free, drop: (l.a.band && l.a.band === l.b.band ? l.a.band.drop ?? K.drop : K.drop) * u,
    ...(l.strong ? STRONG : T.any ? LIGHT : PLAIN), ...(l.a.band && l.b.band ? {} : { weight: 2 }), ...(l.past && { past: end(l.past), through: end(l.through) }),
  }));
  const page = {
    x0: Math.min(...bands.map((b) => b.x)), x1: Math.max(...bands.map((b) => b.x + (b.reach ?? b.w))), y0: Math.min(...bands.map((b) => b.y)), y1: Math.max(...bands.map((b) => b.y + b.h)),
  };
  const out = bands.every((b) => b.bare) ? -K.side / 2 : 10;
  const m = map(
    cards.map((c) => ({ w: c.w * u, h: c.h * u, up: nameRoom(T, c) * u })), bands.map((b) => ({ x: b.x * u, y: b.y * u, w: b.w * u, h: b.h * u })),
    lines.concat(ties), K.x * u, { x0: (page.x0 + out) * u, x1: (page.x1 - out) * u, y0: (page.y0 + out) * u, y1: (page.y1 - out) * u },
  );
  for (const c of cards) { m.X[c.i] = (c.band.x + c.x + c.w / 2) * u; m.Y[c.i] = (c.band.y + c.y + c.h / 2) * u; }
  return m;
}
/** Where a card's middle may be, and where the lattice it stands on starts: the middle of its band, in the first row. */
function room(T, c) {
  const b = c.band, { side, top, foot } = inner(T, b), w = b.reach ?? b.w, u = 1 / T.unit, x = [b.x + side + c.w / 2, b.x + w - side - c.w / 2], y = [b.y + top + c.h / 2, b.y + b.h - foot - c.h / 2];
  if (x[1] < x[0]) x[0] = x[1] = (x[0] + x[1]) / 2;
  if (y[1] < y[0]) y[1] = y[0];
  return { x0: x[0] * u, x1: x[1] * u, y0: y[0] * u, y1: y[1] * u, ox: (b.x + w / 2) * u, oy: (b.y + top + most(b.cards, (q) => q.h) / 2) * u, band: b.rank, held: !!c.at };
}
/** Puts the cards where the search left them. */
function take(T, m) { for (const c of T.cards) if (!c.at) { c.x = m.X[c.i] * T.unit - c.w / 2 - c.band.x; c.y = m.Y[c.i] * T.unit - c.h / 2 - c.band.y; } }
const keep = (T) => ({ cards: T.cards.map((c) => [c.x, c.y]), bands: T.bands.map((b) => [b.x, b.y, b.w, b.h]) });
const put = (T, s) => { T.cards.forEach((c, i) => { [c.x, c.y] = s.cards[i]; }); T.bands.forEach((b, i) => { [b.x, b.y, b.w, b.h] = s.bands[i]; }); };

/** A map from nothing: its width, its bands' heights, then the better of two searches. */
function fresh(T, view) {
  measure(T);
  const { K, cards, bands } = T, n = cards.length, aspect = T.across ? (view.h - 64) / (view.w - 64) : (view.w - 64) / (view.h - 64);
  const W0 = Math.max(Math.sqrt(aspect * sum(cards, (c) => c.w * c.h) / (T.close ? CLOSE : DENSITY)), most(cards, (c) => c.w) + 2 * K.side), row = most(bands, (b) => long(T, b)) + 2 * K.side;
  const steps = clamp(TRIES * n * Math.min(n + T.lines.length, T.close ? ENOUGH : Infinity), 2000, MOST), ties = tied(T);
  const settle = (seed, more) => { const m = world(T, ties), cost = spread(m, cards.map((c) => room(T, c)), { seed, steps, sx: STEP, sy: STEP, near: 0.35, ...more }); take(T, m); return cost; };
  let best = null;
  // a small map is tried with every band in one row too
  for (const width of n <= FEW && row > W0 && row < 2.5 * W0 ? [W0, row] : [W0]) for (let seed = 1; seed <= 2; seed++) {
    heights(T, width, aspect); settle(seed, { hot: HOT, cold: WARM, fresh: true });
    trim(T); settle(seed, { hot: WARM, cold: COLD, bows: 0.15, full: true });
    twins(T); part(T); alone(T); trim(T, true);
    const w = worth(T, view);
    if (!best || w < best.worth) best = { ...keep(T), worth: w };
  }
  put(T, best);
  // seen whole from afar: all of it as much larger
  const fits = fit(T, view);
  if (!T.fixed && fits > SEEN) { const z = T.scale = fits / SEEN; for (const q of [...cards, ...bands]) { q.x *= z; q.y *= z; q.w *= z; q.h *= z; } }
}
/** What keeps cards together that no arrow does: those of a band that nothing joins stand by each other; on a small map all stand in their order. */
function tied(T) {
  const joined = new Set(T.lines.flatMap((l) => [l.a, l.b])), tie = (weight, drop) => (c, i, v) => ({ a: v[i - 1]?.i, b: c.i, tie: true, weight, over: 0, cross: 0, drop }), all = [];
  for (const b of T.bands) {
    all.push(...b.cards.filter((c) => !joined.has(c)).map(tie(LIGHT.weight, 0)).slice(1));
    if (T.cards.length <= FEW) all.push(...b.cards.map(tie(0, ORDER)).slice(1));
  }
  return all;
}
/** The zoom the window fits a map at, were it to be drawn larger too. */
function fit(T, view) {
  const end = T.bands[T.bands.length - 1], w = T.bands[0].w, h = end.y + end.h;
  return T.across ? Math.min((view.w - 64) / h, (view.h - 64) / w) : Math.min((view.w - 64) / w, (view.h - 64) / h);
}
/** How long a band's cards are in one row, on the lattice, wherever it starts. */
const long = (T, b) => { const step = STEP * T.unit; return sum(b.cards, (c) => Math.ceil((c.w + T.K.x) / step) * step) - T.K.x + step; };

/**
 * The bands, one under another, W wide: how much room each has for the search. A row if everything fits in one and at most one arrow follows another; else
 * what its rows and its longest way down ask for, and a share of what is left by how many arrows it holds.
 */
function heights(T, W, aspect) {
  const { K, bands } = T, step = STEP * T.unit, tallest = (b) => most(b.cards, (c) => c.h);
  for (const b of bands) {
    const own = T.lines.filter((l) => !l.free && l.a.band === b && l.b.band === b), down = new Map(), { top, foot } = inner(T, b);
    const far = (c) => { if (!down.has(c)) { let v = 0; for (const l of own) if (l.a === c) v = Math.max(v, 1 + far(l.b)); down.set(c, v); } return down.get(c); };
    const rows = long(T, b) <= W - 2 * K.side + 1 ? 1 : Math.ceil(long(T, b) / (0.92 * (W - 2 * K.side)));
    b.steps = most(b.cards, far); b.flat = rows === 1 && b.steps <= 1;
    b.need = top + foot + tallest(b) + (rows - 1) * Math.ceil((tallest(b) + most(b.cards, (c) => nameRoom(T, c))) / step + 0.01) * step;
    b.wish = b.flat ? 0 : Math.max(0, top + foot + tallest(b) + b.steps * K.drop - b.need);
    b.busy = b.flat ? 0 : T.lines.filter((l) => l.a.band === b || l.b.band === b).length;
  }
  const left = Math.max(0, W / aspect - (bands.length - 1) * K.gutter - sum(bands, (b) => b.need)), wish = sum(bands, (b) => b.wish), busy = sum(bands, (b) => b.busy);
  let y = 0;
  for (const b of bands) {
    b.x = 0; b.w = W; b.y = y; b.h = b.need + b.wish * Math.min(1, left / (wish || 1)) + (busy ? Math.max(0, left - wish) * b.busy / busy : 0); y += b.h + K.gutter;
    const { top, foot } = inner(T, b); b.drop = b.flat ? 0 : b.steps ? Math.min(K.drop, (b.h - top - foot - tallest(b)) / b.steps) : K.drop;
  }
}
/** How wide a band must be for its title, seen from afar. */
const named = (T) => most(T.bands, (b) => (b.bare ? 0 : 8 * b.title.length + 40)) / SEEN;
/** Each band closed to the cards it holds, those over and under it moving with it; and (`across`) all of them to the widest. */
function trim(T, across) {
  const { K, bands, cards } = T, x0 = Math.min(...cards.map((c) => c.x - inner(T, c.band).side)), x1 = Math.max(...cards.map((c) => c.x + c.w + inner(T, c.band).side));
  const w = across ? Math.max(x1 - x0, Math.min(bands[0].w, named(T))) : bands[0].w, by = (w - x0 - x1) / 2;
  let y = 0;
  for (const b of bands) {
    const { top, foot } = inner(T, b), up = b.cards.reduce((s, c) => Math.min(s, c.y), Infinity) - top;
    for (const c of b.cards) { c.x += by; c.y -= up; }
    b.w = w; b.y = y; b.h = b.cards.length ? most(b.cards, (c) => c.y + c.h) + foot : top + foot; y += b.h + K.gutter;
  }
}
/** Room made between two cards that came to stand too near: all beyond them moves on by what is wanting, in whole steps, so rows and columns stay. */
function part(T) {
  const { K, bands, cards } = T, step = STEP * T.unit, up = (v) => Math.ceil(v / step - 1e-6) * step;
  for (let turn = 0; turn < 200; turn++) {
    const [c, d] = pairs(T)[0] || []; if (!c) return;
    const [l, r] = c.x + c.w / 2 <= d.x + d.w / 2 ? [c, d] : [d, c], [t, b] = c.y + c.h / 2 <= d.y + d.h / 2 ? [c, d] : [d, c], x = up(l.x + l.w + K.x - r.x), y = up(t.y + t.h + nameRoom(T, b) - b.y);
    const at = r.x + r.w / 2 - 1, under = b.y + b.h / 2 - 1, band = c.band;
    if (r.x + r.w / 2 > l.x + l.w / 2 && x * band.h <= y * band.w) { for (const q of cards) if (q.x + q.w / 2 > at) q.x += x; for (const q of bands) q.w += x; }
    else { for (const q of band.cards) if (q === b || (q !== t && q.y + q.h / 2 > under)) q.y += y; band.h += y; }
  }
}
/** Cards of one size and joined to the same things, or to nothing, in their order: along a row, and row after row. */
function twins(T) {
  const joins = T.cards.map(() => []), alike = new Map();
  for (const l of T.lines) { const mark = l.strong ? '!' : ''; if (l.a.band) joins[l.a.i].push('>' + l.b.key + mark); if (l.b.band) joins[l.b.i].push('<' + l.a.key + mark); }
  for (const c of T.cards) { const k = [c.band.rank, c.w, c.h, ...joins[c.i].sort()].join('\0'); if (!alike.has(k)) alike.set(k, []); alike.get(k).push(c); }
  for (const v of alike.values()) {
    const at = v.map((c) => [c.x, c.y]).sort((p, q) => (Math.abs(p[1] - q[1]) > v[0].h / 2 ? p[1] - q[1] : p[0] - q[0]));
    v.forEach((c, i) => { [c.x, c.y] = at[i]; });
  }
}
/** A band that nothing joins to the rest, and that has nothing held, has no better place for its cards than another: they begin where the bands do. */
function alone(T) {
  const joined = new Set(T.lines.flatMap((l) => [l.a, l.b])), left = (v) => Math.min(...v.map((c) => c.x - inner(T, c.band).side));
  const lone = (b) => b.cards.length && !joined.has(b) && !b.cards.some((c) => c.at || joined.has(c));
  const rest = T.cards.filter((c) => !lone(c.band)), x = T.cards.some((c) => c.at) || !rest.length ? 0 : left(rest);
  for (const b of T.bands) if (lone(b)) { const by = x - left(b.cards); for (const c of b.cards) c.x += by; }
}

/** A map drawn before: what is held stays, and what is new goes in beside it. */
function again(T) {
  measure(T);
  const { K, cards, bands } = T, add = cards.filter((c) => !c.at), n = add.length, wide = (c) => c.w + 2 * inner(T, c.band).side, stack = bands.filter((b) => !b.loose);
  const W = Math.max(named(T), 1, most(stack, (b) => b.least[0]), most(cards, (c) => (c.at ? c.at[0] + c.w + inner(T, c.band).side : wide(c))));
  for (const c of cards) if (c.at) [c.x, c.y] = c.at;
  for (const b of bands) {
    const { side, top, foot } = inner(T, b), fresh = b.cards.filter((c) => !c.at);
    b.w = Math.max(b.at ? b.least[0] : W, most(b.cards, (c) => (c.at ? out(c.x + c.w, b.least[0], side) : 0)));
    b.h = Math.max(b.least[1], hold(T, b), fresh.length ? top + most(fresh, (c) => c.h) + foot : 0, b.at ? 0 : top + foot);
  }
  stand(T);
  // a bare band has room along the whole map, and past what the file has of it
  const end = most(stack, (b) => b.x + b.w);
  for (const b of bands) if (b.bare) b.reach = Math.max(end - b.x, (b.at ? b.w : -K.x - STEP * T.unit) + sum(b.cards, (c) => (c.at ? 0 : c.w + K.x + STEP * T.unit)));
  // room for what is new: as the bands are, then half a row more in each that has too little
  for (let more = 0, tight = bands; n && tight.length && more < 40; more++) {
    const steps = clamp(400 * n * (cards.length + T.lines.length), 2000, 200000); let best = null;
    for (let seed = 1; seed <= 3; seed++) {
      const m = world(T), cost = spread(m, cards.map((c) => room(T, c)), { seed, steps, hot: HOT, cold: COLD, near: 0.3, fresh: true, sx: STEP / 2, sy: STEP / 2, bows: 0.1 });
      if (!best || cost < best.cost) best = { cost, m };
    }
    take(T, best.m); tight = [...new Set(pairs(T).map(([c]) => c.band))];
    for (const b of tight) b.h += most(b.cards, (c) => (c.at ? 0 : c.h + nameRoom(T, c))) / 2;
    stand(T);
  }
  alone(T);
  for (const b of bands) {
    b.h = Math.max(b.least[1], hold(T, b), b.at || b.cards.length ? 0 : inner(T, b).top + inner(T, b).foot);
    if (b.bare) { b.w = Math.max(b.least[0], most(b.cards, (c) => c.x + c.w)); b.reach = undefined; }
  }
  stand(T);
}
/** How far a held band must reach for a held thing in it: no farther than it does, unless the thing sticks out. */
const out = (end, least, edge) => (end > least ? end + edge : 0);
/** How tall a band must be for what stands in it. */
const hold = (T, b) => most(b.cards, (c) => (c.at ? out(c.y + c.h, b.least[1], inner(T, b).foot) : c.y + c.h + inner(T, b).foot));
const near = (T, c, d) => {
  const up = nameRoom(T, c.y < d.y ? d : c), x = T.K.x;
  return !(c.at && d.at) && c.x < d.x + d.w + x - 1 && d.x < c.x + c.w + x - 1 && c.y < d.y + d.h + up - 1 && d.y < c.y + c.h + up - 1;
};
/** The cards that stand too near each other, but for two that are held. */
const pairs = (T) => T.bands.flatMap((b) => b.cards.flatMap((c, i) => b.cards.slice(0, i).filter((d) => near(T, c, d)).map((d) => [c, d])));
/**
 * The bands of a map drawn before, each where it was, as tall as they are now. One that stood under another keeps the room there was between them, up to a gutter, so it goes down where that one
 * grew into it, and by no more. A new band goes under the one before it, and what stands there under that; where none before it was there, over the one after.
 */
function stand(T) {
  const { gutter } = T.K, bands = T.bands.filter((b) => !b.loose), first = Math.max(0, bands.findIndex((b) => b.at));
  for (const b of T.bands) if (b.at) [b.x, b.y] = b.at;
  bands.forEach((b, i) => {
    if (i < first) return;
    if (!b.at) [b.x, b.y] = i ? [bands[i - 1].x, bands[i - 1].y + bands[i - 1].h + gutter] : [0, 0];
    for (const a of bands.slice(first, i)) {
      if (a.x + a.w <= b.x || b.x + b.w <= a.x) continue;
      const room = a.at && b.at ? b.at[1] - a.at[1] - a.least[1] : null;
      if (room == null ? b.y < a.y + a.h + gutter && a.y < b.y + b.h : room > -1) b.y = Math.max(b.y, a.y + a.h + (room == null ? gutter : Math.min(room, gutter)));
    }
  });
  for (let i = first - 1; i >= 0; i--) { bands[i].x = bands[i + 1].x; bands[i].y = bands[i + 1].y - bands[i].h - gutter; }
}

/** The arrows of the finished map: how far each bows, and what they come to. */
function drawn(T) {
  const m = bows(world(T)), d = { m, behind: 0, under: 0, crossings: 0, strong: 0, up: 0, bent: 0, round: 0, length: 0 };
  for (let l = 0; l < m.M; l++) {
    for (let i = 0; i < m.N; i++) if (m.behind(l, i)) d.behind++; else if (m.under(l, l, i)) d.under++;
    for (let k = 0; k < l; k++) if (m.crosses(l, k)) { d.crossings++; if (T.lines[l].strong && T.lines[k].strong) d.strong++; }
    if (!T.lines[l].free && m.dy[l] < -1) d.up++;
    if (m.past[l] < 0) { if (m.bend[l] !== 0) d.bent++; } else if (m.round(l) > 1) d.round++;
    d.length += Math.sqrt(m.dx[l] * m.dx[l] + m.dy[l] * m.dy[l]);
  }
  return d;
}
/**
 * How bad a finished map is: arrows behind cards, or a band's own that look like a card's, first, then those that go up or are part of an arc past half a circle, crossings, those of strong
 * ones most, length, and cards smaller than can be read. Of things to be read where they stand, how small they are seen instead of the last two.
 */
function worth(T, view) {
  const d = drawn(T), size = SMALL * T.unit * Math.min(1, fit(T, view));
  const small = T.close ? 10 * (1 / Math.min(1, fit(T, view)) - 1) : d.length * T.unit / T.bands[0].w + 10 * Math.max(0, 100 / size - 1);
  return 12 * (d.behind + d.under) + 6 * (d.up + d.round) + d.crossings + 3 * d.strong + d.bent + small;
}

function answer(T, view, across) {
  const boxes = {}, box = (x, y, w, h) => (across ? { x: y, y: x, w: h, h: w } : { x, y, w, h }), R = Math.round;
  if (!T.bands.length) return { boxes, bends: [], bounds: { x: 0, y: 0, w: 0, h: 0 }, measures: { zoom: 1, behind: 0, crossings: 0, strong: 0, scale: 1 } };
  for (const b of T.bands) {
    const x = R(b.x), y = R(b.y); b.w = R(b.x + b.w) - x; b.h = R(b.y + b.h) - y; b.x = x; b.y = y;
    for (const c of b.cards) { c.x = R(c.x); c.y = R(c.y); c.w = R(c.w); c.h = R(c.h); }
    if (b.bare && !b.at && b.cards.length) {                                  // exactly what it holds
      const left = Math.min(...b.cards.map((c) => c.x)), top = Math.min(...b.cards.map((c) => c.y)); b.x += left; b.y += top;
      for (const c of b.cards) { c.x -= left; c.y -= top; }
      b.w = most(b.cards, (c) => c.x + c.w); b.h = most(b.cards, (c) => c.y + c.h);
    }
    boxes[b.key] = box(b.x, b.y, b.w, b.h);
    for (const c of b.cards) boxes[c.key] = box(c.x, c.y, c.w, c.h);
  }
  measure(T);
  const d = drawn(T), x = Math.min(...T.bands.map((b) => b.x)), y = Math.min(...T.bands.map((b) => b.y)), bounds = box(x, y, most(T.bands, (b) => b.x + b.w - x), most(T.bands, (b) => b.y + b.h - y));
  let k = 0;
  return {
    boxes, bends: T.arrows.map((l) => (l.none ? 0 : R((across ? -1 : 1) * d.m.bowed(k++) * T.unit) || 0)), bounds,
    measures: {
      zoom: R(1000 * Math.min(1, (view.w - 64) / bounds.w, (view.h - 64) / bounds.h)) / 1000, behind: d.behind, crossings: d.crossings, strong: d.strong, scale: R(1000 * T.scale) / 1000,
    },
  };
}
