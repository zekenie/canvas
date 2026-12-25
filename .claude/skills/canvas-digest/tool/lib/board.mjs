// One board as numbers: what stands on it, how large each is and which lines join what. solve.mjs lays it out, in a process of its own if need be, and
// reads no document; held.mjs says beside it what the file has of the board already.
import { holdsShapes, isOwn, ownKey } from './model.mjs';
import { farOf } from './sizes.mjs';
import { arrowId, pillId } from './current.mjs';
import { byTitle } from './util.mjs';

/**
 * The pills of a board's edges: `pills`, a Map from a pill's key (`pillId`) to {id, in, key, row, by (`arrowId` of the one that makes it), shows (its card)}, and `idOf(edge)`, the key of the one an edge goes through
 * (null: none). One arrow makes each (`place.pill.in`), and the others share it by its near end: the pill that end's arrow the same way made, as a thing that
 * points both ways makes one at each side; else the one its arrow the other way did, on a map, where a card outside is shown once.
 */
export function pillsOf(edges) {
  const pills = new Map(), madeBy = new Map(), maker = (near, far, isTo) => pillId(near, far.key, far.row) + isTo;
  for (const e of edges) {
    const far = farOf(e), holder = far && e.place.pill.in;
    if (!holder) continue;
    const id = pillId(holder, far.key, far.row);
    pills.set(id, { id, in: holder, key: far.key, row: far.row, by: arrowId(e), shows: !!e.place.pill.size });
    madeBy.set(maker(far.near, far, far.key === e.to), id);
  }
  const idOf = (e) => {
    const far = farOf(e);
    if (!far) return null;
    const { in: holder, share } = e.place.pill, isTo = far.key === e.to;
    return holder ? pillId(holder, far.key, far.row) : madeBy.get(maker(share, far, isTo)) || madeBy.get(maker(share, far, !isTo));
  };
  return { pills, idOf };
}

/** The band of what stands on a map in no band's order, as a person put it there. */
export const besideOf = (board, things = []) => ({ key: ownKey('band', board, 'beside'), title: null, bare: true, side: 'own', rank: null, things, loose: true });

/**
 * The problem of a board, for solve.mjs: {board, view, across, rows, things, sides: {left, right}, lines, map}. `ctx`: {model, sided, sides, sizes, view, across}.
 *
 * `things`: {key, w, h, above, minW} each, and `rank` with its `title`; a frame with `frame`, what is in it as its own `things`, to any depth, and `rows` where it asked to be laid out in
 * rows. `sides`: frames of pills, {key, minW, above, pills: [{key, of (what it stands for), by (the arrow that makes it), w, h, shows (its card, as large as the document says)}]}.
 * `lines`: {from, to, n, e, through}: `n` how much its links weigh, `e` the edge's place in the document `sides` wrote, `through` the thing at one end of it that the app draws it and another
 * as one line through, by their middles. An end is {key}, and for an arrow the app draws level {key, y}, how far down it comes in: at a row, or (`whole`) at a thing as a whole that has a
 * place for one (a line of its own, its first row, or it is a pill), which it may come to from over or under instead, but for one at its first row whose other end is a row (`sides`).
 * `map`: {bands: [{key, title, bare, side, rank, things}], lines: [{from, to, n, strong, e, through}]}; `things` and `lines` are then what no card of the map is joined to. The cards the file
 * has beside the tool's own band (current.mjs's `isBeside`) are one more, `loose`. A card that is outside is a pill that shows it, in the room the app says that takes, whatever the others
 * grow to (`fixed`).
 */
export function problemOf(ctx, board) {
  const { model, sided, sides, sizes } = ctx, said = sides.boards[board], map = said.map || null, [first, count] = said.edges;
  const edges = sided.edges.slice(first, first + count), { pills, idOf } = pillsOf(edges);
  // a card of a map is as large as what leans on it says, or larger, in its own proportions, where its name is wider
  const sized = (key) => {
    const s = sizes.node(key), asked = map && map.sizes[key], [w, h] = asked || [s.w, s.h], k = asked ? Math.max(1, s.minW / w) : 1;
    return { key, w: Math.ceil(w * k), h: Math.ceil(h * k), above: s.above, minW: s.minW };
  };
  const thing = (key) => {
    const n = model.node(key), t = sized(key);
    if (holdsShapes(n)) t.frame = true;
    if (n.rank != null) Object.assign(t, { rank: n.rank, title: n.name });
    if (n.rows) t.rows = true;
    if (holdsShapes(n) && model.kids.get('f:' + key).length) t.things = model.kids.get('f:' + key).map(thing);
    return t;
  };
  const pill = (p) => Object.assign({}, sizes.pill(p.in, p.key, p.row), { key: p.id, of: p.key, by: p.by }, p.shows && { shows: true });
  const pillsIn = (key) => [...pills.values()].filter((p) => p.in === key).sort((a, b) => byTitle(a.id, b.id)).map(pill);
  const sideFrame = (key) => { const s = sizes.node(key); return { key, minW: s.minW, above: s.above, pills: pillsIn(key) }; };
  const lines = edges.map((e, i) => {
    const far = farOf(e), through = sizes.through(first + i), end = (key, row) => { const { rows, level } = sizes.node(key), y = row ? rows[row] : null; return y == null ? { key, level } : { key, y }; };
    // one that shows its card is that card; to any other every arrow is level
    const pillEnd = () => { const p = pills.get(idOf(e)); return { key: p.id, level: p.shows ? null : { y: sizes.pill(p.in, p.key, p.row).h / 2, always: true } }; };
    const ends = [far && far.near === e.to ? pillEnd() : end(e.from, e.fromRow), far && far.near === e.from ? pillEnd() : end(e.to, e.toRow)], isRow = (o) => o.y != null;
    const isLevel = ends.some(isRow) || (!through && ends.some(({ level }) => level && level.always));
    const [from, to] = ends.map((o, k) => {
      const { key, level } = o;
      if (isRow(o) || !isLevel || !level) return isRow(o) ? o : { key };
      return Object.assign({ key, y: level.y, whole: true }, !level.always && isRow(ends[1 - k]) && { sides: true });
    });
    return { from, to, n: sides.weights[first + i], e: first + i, through };
  }).filter((l) => l.from.key !== l.to.key);

  const problem = { board, view: ctx.view, across: ctx.across, rows: board === 'root' ? model.rows : model.node(board).rows, things: [], sides: { left: [], right: [] }, lines, map: null };
  if (!map || !map.bands) problem.things = model.kids.get('b:' + board).filter((k) => !isOwn(k)).map(thing);
  if (map && !map.bands) {
    // cards in frames within frames: no band fits, so the cards go where things do, and what is outside in a frame at each side
    for (const [side, keys] of [['left', map.sides.into], ['right', map.sides.out]]) { const p = [...pills.values()].find((x) => x.key === keys[0]); if (p) problem.sides[side] = [sideFrame(p.in)]; }
    return problem;
  }
  for (const side of ['left', 'right']) if (said[side]) problem.sides[side] = said[side].frames.map(sideFrame);
  if (!map) return problem;
  const strong = new Set(map.strong), apart = new Set(map.apart), isApart = (l) => [l.from.key, l.to.key].some((k) => { const n = model.node(k); return !!n && apart.has(n.frames[0] || k); });
  const beside = map.bands.filter((b) => b.side === 'own' && !b.bare).flatMap((b) => b.things.filter((k) => model.node(k).container !== 'f:' + b.key));
  const thingsOf = (b) => (b.side === 'into' || b.side === 'out' ? pillsIn(b.key).map((t) => Object.assign(t, { above: 0, fixed: true })) : b.things.filter((k) => !beside.includes(k)).map(sized));
  problem.map = {
    bands: map.bands.map((b) => ({ key: b.key, title: b.title || model.node(b.key).name, bare: b.bare, side: b.side, rank: b.rank, things: thingsOf(b) }))
      .concat(beside.length ? [besideOf(board, beside.map(sized))] : []),
    lines: lines.filter((l) => !isApart(l)).map((l) => ({ from: l.from.key, to: l.to.key, n: l.n, strong: strong.has(l.e), e: l.e, through: l.through })),
  };
  problem.things = map.apart.map(thing);
  problem.lines = lines.filter(isApart);
  return problem;
}
