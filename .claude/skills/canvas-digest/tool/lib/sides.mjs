// The rule: which links are drawn on which board, how exactly, and what is said once at the sides. `sidesOf` turns a graph document into the one that is
// drawn: it adds a frame for each group of pills and the coarse arrows, says which pill each arrow goes through, and leaves out what another way says.
import { buildModel, holdsBoard, holdsShapes, ownKey, sideKind } from './model.mjs';
import { byTitle } from './util.mjs';
import { boardOf, holdersOf, isOver, linksOn, nameFrom, namesAt, partsOf } from './seen.mjs';
import { fold, outside, spoken, standsFor, tallest } from './leaf.mjs';
import { mapOf, isBand } from './maps.mjs';
import { dress, frameWords, looksOf, titled } from './looks.mjs';
import { DEFAULT_VIEW } from './health.mjs';

const NUL = '\u0000', pairOf = (a, b) => a + NUL + b;
const endsOf = (a) => [a.from, a.fromRow || '', a.to, a.toRow || ''].join(NUL);
/** What an arrow the tool would draw is known by, when the app refuses it: where it is, its ends and what it says. */
export const signature = (board, a, props) => JSON.stringify([board, a.from, a.fromRow || null, a.to, a.toRow || null, props || {}]);

/** The values of the attributes that tell a pair's arrows apart that all these links share. */
function shared(model, seen) {
  const out = {};
  for (const w of model.words.apart) {
    const first = seen[0].link.props[w];
    if (first != null && seen.every((s) => s.link.props[w] === first)) out[w] = first;
  }
  return out;
}

/**
 * The arrows of a board from its links as they go: `items`, {s, from, fromRow, to, toRow, side, exact, again} each. `exact`: both ends are themselves, so it
 * is the link's own arrow, with all it says: the document's edge, or, on the board of its end where its start's has that (`again`), one of the tool's own,
 * and one for two links the app can't tell apart (it refuses the document's own, in its words).
 * The rest become one arrow for each two ends, with the values its links share; one of the tool's own the app refuses goes from the thing as a whole, then
 * plain, and is left out if it is refused still. What a link's own arrow between the same two says too is not said again. Returns {arrows, refused}.
 */
function arrowsFrom(model, board, items, refused) {
  const arrows = [], exact = new Map(), copies = new Map(), left = [], coarse = [];
  for (const it of items) {
    const copy = it.exact && it.again ? signature(board, it, shared(model, [it.s])) : null;
    if (!it.exact || refused.has(copy)) { coarse.push(it); continue; }
    if (copies.has(copy)) { copies.get(copy).seen.push(it.s); continue; }
    const a = { from: it.from, fromRow: it.fromRow, to: it.to, toRow: it.toRow, side: it.side, link: it.s.link, again: it.again, seen: [it.s], props: it.s.link.props, folded: false };
    arrows.push(a);
    if (copy) copies.set(copy, a);
    if (it.s.statement) continue;
    const k = endsOf(a);
    if (!exact.has(k) || (exact.get(k).link.quiet && !a.link.quiet)) exact.set(k, a);
  }
  const group = (list) => {
    const out = new Map();
    for (const it of list) {
      const own = exact.get(endsOf(it));
      if (own) { own.seen.push(it.s); continue; }
      const k = endsOf(it);
      if (!out.has(k)) out.set(k, { from: it.from, fromRow: it.fromRow, to: it.to, toRow: it.toRow, side: it.side, items: [], folded: it.folded });
      out.get(k).items.push(it);
    }
    return [...out.values()];
  };
  const no = (g, props) => refused.has(signature(board, g, props));
  const put = (g, props) => arrows.push({ from: g.from, fromRow: g.fromRow, to: g.to, toRow: g.toRow, side: g.side, link: null, seen: g.items.map((x) => x.s), props, folded: g.folded });
  const whole = [];
  for (const g of group(coarse)) {
    if (!g.fromRow && !g.toRow) { whole.push(...g.items); continue; }
    const props = shared(model, g.items.map((x) => x.s));
    if (no(g, props)) whole.push(...g.items.map((x) => Object.assign({}, x, { fromRow: null, toRow: null }))); else put(g, props);
  }
  for (const g of group(whole)) {
    const props = shared(model, g.items.map((x) => x.s));
    if (!no(g, props)) put(g, props); else if (!no(g, {})) put(g, {}); else left.push(...g.items.map((x) => x.s));
  }
  return { arrows, refused: left };
}

/** A board of things (leaf.mjs): its arrows, its two sides folded, and what of its links is drawn. `far`: what says each link's end that is outside. */
function leafBoard(model, board, seen, far, ctx) {
  const gone = (s) => !far.has(s) && !(s.a.self && s.b.self) && ctx.refused.has(signature(board, { from: s.a.key, to: s.b.key }, {}));
  const drawn = spoken(model, seen, gone), kept = new Set(drawn), ends = { left: [], right: [] }, items = [];
  for (const s of drawn) {
    if (far.has(s)) ends[s.a ? 'right' : 'left'].push({ s, ...far.get(s) });
    else items.push({ s, from: s.a.key, fromRow: s.a.row, to: s.b.key, toRow: s.b.row, side: null, exact: s.a.self && s.b.self });
  }
  const sides = {};
  for (const side of ['left', 'right']) {
    const f = sides[side] = fold(model, board, ends[side], ctx.tall);
    for (const e of ends[side]) {
      const p = f.at(e), l = e.s.link, near = side === 'left' ? e.s.b : e.s.a, far = side === 'left' ? [l.from, l.fromRow] : [l.to, l.toRow];
      const exact = near.self && p.key === far[0] && (p.row || null) === (far[1] || null), again = side === 'left' && !isOver(model, l.a.board, board);
      const [a, b] = side === 'left' ? [p, near] : [near, p];
      items.push({ s: e.s, from: a.key, fromRow: a.row, to: b.key, toRow: b.row, side, exact, again, folded: p.folded });
    }
  }
  const { arrows, refused } = arrowsFrom(model, board, items, ctx.refused);
  return { arrows, refused, way: seen.filter((s) => !kept.has(s)), sides };
}

/** A board of cards (maps.mjs): its arrows, and the map, for its bands and sizes. */
function mapBoard(model, board, seen, children, ctx) {
  const map = mapOf(model, board, seen, children, (from, to) => ctx.refused.has(signature(board, { from, to }, {})));
  const sideOf = (p) => (map.outside.has(p.from) ? 'left' : map.outside.has(p.to) ? 'right' : null), items = [], way = [], refused = [], strong = new Map(), band = [];
  for (const p of map.pairs) {
    if (p.gone) { refused.push(...p.seen); continue; }
    if (!p.needed) { way.push(...p.seen); continue; }
    if (p.band) { band.push(...p.seen); continue; }
    strong.set(pairOf(p.from, p.to), p);
    for (const s of p.seen) {
      const self = (s.a ? s.a.self : p.from === s.link.from) && (s.b ? s.b.self : p.to === s.link.to);
      items.push({ s, from: p.from, fromRow: self ? s.link.fromRow : null, to: p.to, toRow: self ? s.link.toRow : null, side: sideOf(p), exact: self });
    }
  }
  const made = arrowsFrom(model, board, items, ctx.refused);
  for (const a of made.arrows) { const p = strong.get(pairOf(a.from, a.to)); a.strong = p.strong; a.tree = p.tree; }
  for (const b of map.bandArrows) {
    const seenBy = b.pairs.flatMap((p) => p.seen), props = shared(model, seenBy), a = { from: b.from, fromRow: null, to: b.to, toRow: null };
    made.arrows.push(Object.assign(a, { side: map.outside.has(b.to) ? 'right' : null, link: null, seen: seenBy, props: ctx.refused.has(signature(board, a, props)) ? {} : props, band: true, folded: false }));
  }
  // what is outside and no arrow is drawn to or from, as the app takes none, isn't there
  const shown = new Set(made.arrows.flatMap((a) => [a.from, a.to]));
  for (const side of ['into', 'out']) {
    const keys = map.sides[side] = map.sides[side].filter((k) => shown.has(k));
    if (map.bands) map.bands = map.bands.filter((b) => b.side !== side || keys.length).map((b) => (b.side === side ? Object.assign({}, b, { things: keys }) : b));
  }
  return { arrows: made.arrows, refused: refused.concat(made.refused), way, band, map };
}

/** What each board says: its parts, the map among them if its cards are joined, and the arrows. A link with an end nothing may stand for there is `unsaid`, and no part's. */
function boardsOf(model, ctx) {
  const on = linksOn(model), out = new Map();
  for (const board of model.boards) {
    const far = new Map(on.get(board).filter((s) => !s.a || !s.b).map((s) => [s, outside(model, board, s, ctx.rowPill)])), isMute = (s) => far.has(s) && !far.get(s);
    const parts = partsOf(model, board, on.get(board).filter((s) => !isMute(s)));
    const isMap = (p) => p.seen.length > 0 && p.joined.every((k) => model.node(k).holds === 'board');
    const maps = parts.filter(isMap), rest = parts.filter((p) => !isMap(p));
    // a card no link joins stands among the map's own, and so does a frame of them
    const beside = maps.length ? rest.filter((p) => !p.seen.length && p.children.every((c) => isBand(model, c))) : [];
    const said = { arrows: [], refused: [], unsaid: on.get(board).filter(isMute), way: [], band: [], sides: null, map: null, seen: on.get(board), apart: [] };
    const add = (r) => { for (const k of ['arrows', 'refused', 'way', 'band']) if (r[k]) said[k].push(...r[k]); };
    if (maps.length) { const r = mapBoard(model, board, maps.flatMap((p) => p.seen), maps.concat(beside).flatMap((p) => p.children).sort(byTitle), ctx); add(r); said.map = r.map; }
    const others = rest.filter((p) => !beside.includes(p));
    if (others.length) { const r = leafBoard(model, board, others.flatMap((p) => p.seen), far, ctx); add(r); said.sides = r.sides; said.apart = maps.length ? others.flatMap((p) => p.children).sort(byTitle) : []; }
    out.set(board, said);
  }
  return out;
}

/** What each thing at a board's sides is grouped under (`holdersOf`), but for those in a map's bands: {left, right}. */
function groupsOf(model, said) {
  const banded = new Set(said.map ? said.map.things : []), at = (side, far) => holdersOf(model, new Set(said.arrows.filter((a) => a.side === side && !banded.has(far(a))).map(far)));
  return { left: at('left', (a) => a.from), right: at('right', (a) => a.to) };
}

/**
 * The colors of what boards point at: on each board, of the frames at its right the ones most arrows go to, as many as there are looks for; what is most
 * often among them chooses first, each the color it meets least, so it has the same one on every board where it can. Returns a Map from a board to a Map
 * from a frame's holder to the place of its look.
 */
function colorsOf(model, boards, count) {
  const most = new Map(), often = new Map(), beside = new Map(), add = (map, k) => map.set(k, (map.get(k) || 0) + 1);
  const byCount = (map) => [...map].sort((p, q) => q[1] - p[1] || byTitle(p[0], q[0])).map((e) => e[0]);
  const met = (p, q) => (p < q ? pairOf(p, q) : pairOf(q, p));
  for (const [board, said] of boards) {
    const n = new Map();
    for (const a of said.arrows) if (a.side === 'right' && !a.folded && said.groups.right.has(a.to)) add(n, said.groups.right.get(a.to));
    const list = byCount(n).slice(0, count);
    most.set(board, list);
    list.forEach((h, i) => { add(often, h); for (const k of list.slice(i + 1)) add(beside, met(h, k)); });
  }
  const order = byCount(often), own = new Map(), looks = Array.from({ length: count }, (_, i) => i);
  for (const h of order) {
    const cost = looks.map((i) => { let c = 0; for (const [k, v] of own) if (v === i) c += beside.get(met(h, k)) || 0; return c; });
    own.set(h, cost.indexOf(Math.min(...cost)));
  }
  const out = new Map();
  for (const [board, list] of most) {
    const mine = order.filter((h) => list.includes(h)), got = new Map(), used = new Set();
    for (const h of mine) if (!used.has(own.get(h))) { got.set(h, own.get(h)); used.add(own.get(h)); }
    for (const h of mine) if (!got.has(h)) { const i = looks.find((x) => !used.has(x)); got.set(h, i); used.add(i); }
    out.set(board, got);
  }
  return out;
}

/**
 * Whether each link said on a board can be followed there along the arrows drawn on it: from where its start is seen to where its end is. A thing in one that
 * stands for it is that one; a band's own arrow leads from everything in the band; an outside end is found at its side by its board (`boardOf`), or by a
 * card that holds that board. Where what is outside is a map's (`mapped`), each is one card there, whichever way an arrow runs. Returns the links that can't.
 */
export function lost(model, board, seen, arrows, mapped) {
  const unit = (key) => { const n = model.node(key); if (n.stands) return key; const f = standsFor(model, n); return f ? f.key : key; };
  const on = (key) => model.node(key).board === board, next = new Map();
  const add = (p, q) => { if (!next.has(p)) next.set(p, new Set()); next.get(p).add(q); };
  const off = (side, key) => (mapped ? 'out' + NUL + key : side + boardOf(model.node(key)));
  const places = (side, n) => model.path.get(n.board).concat(mapped || n.holds === 'board' ? [n.key] : []).map((k) => (mapped ? 'out' + NUL : side) + k);
  for (const a of arrows) {
    const from = on(a.from) ? (a.band ? model.kids.get('f:' + a.from) : [a.from]).map(unit) : [off('from' + NUL, a.from)];
    const to = on(a.to) ? unit(a.to) : off('to' + NUL, a.to);
    for (const f of from) add(f, to);
  }
  const reached = new Map(), reach = (p) => {
    if (reached.has(p)) return reached.get(p);
    const met = new Set(), todo = [p];
    while (todo.length) for (const n of next.get(todo.pop()) || []) if (!met.has(n)) { met.add(n); todo.push(n); }
    reached.set(p, met);
    return met;
  };
  return seen.filter((s) => {
    const from = s.a ? [unit(s.a.key)] : places('from' + NUL, s.link.a), to = s.b ? [unit(s.b.key)] : places('to' + NUL, s.link.b);
    if (s.a && s.b && from[0] === to[0]) return false;
    return !from.some((p) => { const r = reach(p); return to.some((q) => r.has(q)); });
  });
}

/**
 * The document that is drawn. `opts`: `looks` (looks.json), `view` (the window, {w, h}: how tall a side may be), `refused` ({edges: a Map from the place of an edge of the document to the
 * app's refusal; arrows: a Set of `signature`s of the tool's own it refused; rowless: the keys of things the app makes no pill for a row of}), `isBeside(key, band)` (whether the file has a
 * card beside a band of the tool's that would hold it: it stays there), `sized` (a Map from a card a person gave a size to that size), `turnOf(board, end, arrow)` (which of a pill's arrows
 * makes it, the least first, where the file has it already).
 *
 * Returns {graph, sides, model}. `graph`: the document with, added, a frame for each group of pills and each band the tool makes, the coarse arrows, and on each arrow that goes through a
 * pill `place.pill` ({in} or {share}, and `for`), whose own place is not known yet. `place.size` says how large a card of a map is, and any card a person gave a size, and
 * `place.pill.size` how large one that is outside is shown. The links nothing draws as they are are not in it. `sides`: what the plan and the report need: `edges`, for each edge of `graph`
 * its place in the document (null for one of the tool's own), `weights`, how much the links it says weigh, `links`, what became of each of the document's, and for each board `edges` (which
 * of `graph`'s are on it: the first and how many), its sides, its map and its counts.
 */
export function sidesOf(document, kinds, opts = {}) {
  const refusals = opts.refused || {}, refused = refusals.arrows || new Set(), rowless = refusals.rowless || new Set();
  const model = buildModel(document, kinds, { refused: refusals.edges });
  const looks = looksOf(opts.looks, document.layout && document.layout.looks);
  const boards = boardsOf(model, { refused, tall: tallest(opts.view || DEFAULT_VIEW), rowPill: (key) => !rowless.has(key) });
  return write(model, document, boards, looks, opts.isBeside || (() => false), opts.sized || new Map(), opts.turnOf || (() => 0));
}

function write(model, document, boards, looks, isBeside, sized, turnOf) {
  for (const said of boards.values()) said.groups = groupsOf(model, said);
  const kind = sideKind(model.kinds, document.nodes, frameWords(looks)), colors = colorsOf(model, boards, (looks.out.each || []).length);
  const holder = new Map(), dressed = new Map(), large = new Map(), frames = [], edges = [], sides = { drawing: document.drawing, boards: {}, edges: [], weights: [] };
  const inOf = (board) => (board === 'root' ? {} : { in: board });
  const linkBest = new Map(), better = (link, how) => { const was = linkBest.get(link.index); if (was == null || RANK[how] < RANK[was]) linkBest.set(link.index, how); };
  const RANK = { exact: 0, coarse: 1, band: 2, way: 3, refused: 4, unsaid: 5, lost: 6 };
  for (const [board, said] of boards) {
    const { map } = said, made = new Map(), count = { links: said.seen.length, exact: 0, coarse: 0, band: 0, way: 0, refused: 0, unsaid: 0, lost: 0 };
    const frame = (key, title, look) => { if (!made.has(key)) { made.set(key, { key, kind, ...inOf(board), props: dress({}, Object.assign({ title }, look)) }); frames.push(made.get(key)); } return key; };
    // a map's bands of the tool's own, and its cards' colors
    const bandOf = new Map(), sizes = map && new Map([...map.sizes].filter(([k]) => holdsBoard(model.node(k))).map(([k, size]) => [k, sized.get(k) || size]));
    if (map) {
      const trees = looks.map.trees || [], colored = [...map.colors.values()].some((i) => trees[i]);   // where no tree has a color, none is told apart
      for (const [k, size] of sizes) if (model.node(k).board === board) { large.set(k, size); if (colored) dressed.set(k, (trees[map.colors.get(k)] || looks.map.rest).node); }
      for (const b of map.bands || []) {
        if (b.side) b.title = titled(looks.map[b.side], nameFrom(model, board, 'b:' + board));
        if (b.side && !b.bare) frame(b.key, b.title);
        for (const k of b.things) { bandOf.set(k, b.key); if (b.side === 'own' && !b.bare && !isBeside(k, b.key)) holder.set(k, b.key); }
      }
      if (!map.bands) for (const [side, list] of Object.entries(map.sides)) for (const k of list) bandOf.set(k, frame(ownKey('band', board, side), titled(looks.map[side], '')));
    }
    // the frame each pill is in, which is there once a pill is made in it, and its look
    const names = Object.fromEntries(['left', 'right'].map((s) => [s, namesAt(model, board, [...new Set(said.groups[s].values())])]));
    const hues = colors.get(board), frameFor = (a) => {
      const far = a.side === 'left' ? a.from : a.to;
      if (bandOf.has(far)) return { key: bandOf.get(far), look: null, put: () => {} };
      const h = said.groups[a.side].get(far), left = a.side === 'left', look = left ? looks.into : hues.has(h) ? looks.out.each[hues.get(h)] : looks.out.rest;
      const key = ownKey(a.side, board, h);
      return { key, look, put: () => frame(key, titled(left ? looks.into.title : looks.out.title, names[a.side].get(h)), look.frame) };
    };
    const lookOf = (a, side) => {
      if (a.link && a.link.statement) return null;
      if (a.band) return looks.map.band;
      if (a.strong != null) return a.strong ? (looks.map.trees || [])[a.tree] || looks.map.strong : looks.map.rest;
      if (a.seen.every((s) => s.link.quiet)) return looks.quiet;
      return side && side.look;
    };
    // what an arrow of the tool's own is known by: its two ends, and for a link's own words again what tells it from another between them
    const keyOf = (a) => ownKey('link', board, a.from, a.fromRow || '', a.to, a.toRow || '', ...(a.again ? Object.entries(shared(model, a.seen.slice(0, 1))).flat() : []));
    const order = said.arrows.map((a, i) => ({ a, i, key: a.link && !a.again ? null : keyOf(a) }))
      .sort((p, q) => !!p.a.strong - !!q.a.strong || (p.a.link ? 0 : 1) - (q.a.link ? 0 : 1) || (p.a.link ? p.a.link.index - q.a.link.index : byTitle(p.key, q.key)));
    // the pills: the first arrow into one makes it, one the app keeps it for before others, and the rest share it by that one's near end
    const pills = new Map();
    for (const o of order.filter(({ a }) => a.side)) {
      const { a } = o, [end, away] = a.side === 'left' ? ['from', 'to'] : ['to', 'from'], far = a[end], side = frameFor(a), id = [side.key, far, a[end + 'Row'] || ''].join(NUL), maker = pills.get(id);
      Object.assign(o, { side, near: a[away], far, id, turn: turnOf(board, end, { key: o.key, from: a.from, fromRow: a.fromRow, to: a.to, toRow: a.toRow }) });
      if (!maker || o.turn < maker.turn) pills.set(id, o);
    }
    for (const o of order.filter((o) => o.side)) {
      const maker = pills.get(o.id);
      o.pill = maker === o ? { in: o.side.key, ...(sizes && sizes.has(o.far) && { size: sizes.get(o.far) }) } : { share: maker.near };
      if (maker === o) o.side.put();
    }
    const n = { first: [], then: [] };
    for (const o of order) {
      const { a } = o, weight = a.seen.reduce((t, s) => t + s.link.weight, 0), raw = o.key == null ? a.link.raw : { key: o.key, from: a.from, to: a.to, ...(a.fromRow && { fromRow: a.fromRow }), ...(a.toRow && { toRow: a.toRow }) };
      const e = Object.assign({}, raw, { props: dress(a.props, (lookOf(a, o.side) || {}).edge) });
      if (o.pill) e.place = { pill: Object.assign(o.pill, o.far === e.to ? {} : { for: o.far }) };
      (o.pill && o.pill.share != null ? n.then : n.first).push({ e, a, weight });
      for (const s of a.seen) { const how = a.band ? 'band' : a.link === s.link ? 'exact' : 'coarse'; count[how]++; better(s.link, how); }
    }
    const strong = [], first = edges.length;
    for (const { e, a, weight } of n.first.concat(n.then)) { if (a.strong) strong.push(edges.length); edges.push(e); sides.edges.push(a.link && !a.again ? a.link.index : null); sides.weights.push(weight); }
    const gone = new Set(lost(model, board, said.seen, said.arrows, !!map && map.outside.size > 0));
    // one the app refuses may be said by a longer way all the same; one whose end nothing can stand for isn't, though another from there may be
    for (const how of ['way', 'refused', 'unsaid']) for (const s of said[how]) { const is = how === 'unsaid' ? how : !gone.has(s) ? 'way' : how === 'way' ? 'lost' : how; count[is]++; better(s.link, is); }
    count.lines = said.arrows.length; count.pills = pills.size;
    count.edges = [first, edges.length - first];
    const side = (f, name) => { const list = [...pills.values()].filter((o) => o.a.side === name && o.a.strong == null && !o.a.band); return { frames: [...new Set(list.map((o) => o.side.key))].sort(byTitle), pills: list.length, whole: f.whole.size, folded: f.folded.size, height: f.height }; };
    if (said.sides) Object.assign(count, { left: side(said.sides.left, 'left'), right: side(said.sides.right, 'right') });
    if (map) count.map = { bands: map.bands && map.bands.map((b) => ({ key: b.key, title: b.title || null, bare: b.bare, side: b.side, rank: b.rank == null ? null : b.rank, things: b.things })), sides: map.sides, sizes: Object.fromEntries(sizes), strong, apart: said.apart };
    sides.boards[board] = count;
  }
  const links = { document: document.edges ? document.edges.length : 0, exact: 0, coarse: 0, band: 0, way: 0, refused: 0, unsaid: 0, lost: 0 };
  for (const how of [...linkBest.values(), ...model.dropped.values()]) links[how]++;
  sides.links = links;
  const nodes = document.nodes.map((n) => {
    // a card a person gave a size is measured at that size: one that is as tall as what it holds says how tall it is now
    const look = dressed.get(n.key), up = holder.get(n.key), size = large.get(n.key) || (holdsShapes(model.node(n.key)) ? null : sized.get(n.key));
    return Object.assign({}, n, up && { in: up }, look && { props: dress(n.props, look) }, size && { place: { size } });
  });
  sides.warnings = model.warnings;
  return { graph: Object.assign({}, document, { nodes: nodes.concat(frames), edges }), sides, model };
}
