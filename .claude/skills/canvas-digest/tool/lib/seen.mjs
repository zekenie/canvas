// Where each end of a link is seen on each board. On a board a thing is on it, or in a card of it (on a board below, seen as that card), or outside
// (anywhere else). A link is said on every board from its start's up to the first that holds both its ends, and down to its end's.
import { byTitle } from './util.mjs';

/** How many boards two have in common from the drawing's own down: the last of them is the first board that holds both. */
export function common(model, a, b) {
  const p = model.path.get(a), q = model.path.get(b);
  let n = 0;
  while (n < p.length && n < q.length && p[n] === q[n]) n++;
  return n;
}
/** Whether `board` is on `below` or over it: everything on it holds, or stands beside what holds, what is on `below`. */
export const isOver = (model, board, below) => model.path.get(below).includes(board);
/** The board a thing outside is known by at the side of a board of things: a card's own, else the one it is on. */
export const boardOf = (n) => (n.holds === 'board' ? n.key : n.board);

/**
 * Every link on every board it is said on: a Map from a board to a list of {link, statement, a, b}, in the document's order. `a` and `b` are the start and
 * the end as the board shows them, {key, row, self} (`self`: the thing itself, not the card that holds it), or null where it is outside. A link whose two ends
 * are seen as one card on a board isn't said there. A statement about its two ends is said as it is (`statement`) on its start's board, its end outside unless
 * it is on that board itself; on the boards over that one it is a link like any other, and on those down to its end's it isn't said: its end lists it.
 */
export function linksOn(model) {
  const out = new Map(model.boards.map((b) => [b, []]));
  const self = (n, row) => ({ key: n.key, row, self: true }), card = (key) => ({ key, row: null, self: false });
  for (const link of model.links) {
    const { a, b } = link, start = self(a, link.fromRow), end = self(b, link.toRow);
    const { statement } = link;
    if (a.board === b.board) { out.get(a.board).push({ link, statement, a: start, b: end }); continue; }
    const p = model.path.get(a.board), q = model.path.get(b.board), n = common(model, a.board, b.board);
    const both = { link, statement: false, a: p.length === n ? start : card(p[n]), b: q.length === n ? end : card(q[n]) };
    if (statement) out.get(a.board).push({ link, statement, a: start, b: null });
    if (both.a.key !== both.b.key && !(statement && p.length === n)) out.get(p[n - 1]).push(both);
    for (let i = n; i < p.length - (statement ? 1 : 0); i++) out.get(p[i]).push({ link, statement: false, a: i === p.length - 1 ? start : card(p[i + 1]), b: null });
    if (!statement) for (let i = n; i < q.length; i++) out.get(q[i]).push({ link, statement, a: null, b: i === q.length - 1 ? end : card(q[i + 1]) });
  }
  return out;
}

/**
 * What each of the things at a side (`keys`) is grouped under there, a container's id: the board it is on. A card goes under its own board where the side says
 * something else of that board, so no board is at a side twice; else under what holds the card (a frame, else its board).
 */
export function holdersOf(model, keys) {
  const out = new Map(), said = new Set(), deep = (k) => model.path.get(model.node(k).board).length;
  for (const k of [...keys].sort((p, q) => deep(q) - deep(p) || byTitle(p, q))) {   // what is on a board before its card
    const n = model.node(k), own = 'b:' + boardOf(n), h = n.holds !== 'board' || said.has(own) ? own : n.container;
    out.set(k, h); said.add(h);
  }
  return out;
}

/**
 * What a container is called on `board`: the names of the boards from below the last they have in common down to it, and its own where it is a
 * frame (`Types/Fields` from another module's board, `Fields` from another part's of the same). `more`: how many of the boards in common to say too.
 */
export function nameFrom(model, board, container, more = 0) {
  const key = container.slice(2), isFrame = container[0] === 'f', on = isFrame ? model.node(key).board : key;
  const way = model.path.get(on).slice(Math.max(1, common(model, board, on) - more)).map((k) => model.node(k).name);   // the first is the drawing's own board, which is no node
  if (isFrame) way.push(model.node(key).name);
  if (!way.length) way.push(key === 'root' ? model.drawing : model.node(key).name);
  return way.join('/');
}

/**
 * What each of the containers at one side of `board` is called (a Map): two that would be called the same say more of the way to them, as far as it goes. Two
 * that all of it calls the same are called so: the document has one name for both.
 */
export function namesAt(model, board, containers) {
  const said = new Map(containers.map((c) => [c, 0])), name = (c, more = 0) => nameFrom(model, board, c, said.get(c) + more);
  for (;;) {
    const names = containers.map((c) => name(c)), alike = containers.filter((c, i) => names.indexOf(names[i]) !== names.lastIndexOf(names[i]) && name(c, 1) !== names[i]);
    if (!alike.length) return new Map(containers.map((c, i) => [c, names[i]]));
    for (const c of alike) said.set(c, said.get(c) + 1);
  }
}

/**
 * The parts of a board, each with nothing to do with the others: {children (what stands on the board itself), joined (the things its links join, as the
 * board shows them), seen (the links), out (whether something outside is joined too)}. All that points out of the board is in one part.
 */
export function partsOf(model, board, seen) {
  const OUTSIDE = '\u0000', kids = model.kids.get('b:' + board), up = new Map([[OUTSIDE, OUTSIDE]]);
  for (const k of kids) up.set(k, k);
  const find = (k) => { while (up.get(k) !== k) { up.set(k, up.get(up.get(k))); k = up.get(k); } return k; };
  const top = (key) => { const n = model.node(key); return n.frames.length ? n.frames[0] : key; };
  const spot = (e) => (e ? top(e.key) : OUTSIDE);
  for (const s of seen) { const p = find(spot(s.a)), q = find(spot(s.b)); if (p !== q) up.set(p, q); }
  const parts = new Map(), partOf = (k) => { const r = find(k); if (!parts.has(r)) parts.set(r, { children: [], joined: new Set(), seen: [], out: r === find(OUTSIDE) }); return parts.get(r); };
  for (const k of kids) partOf(k).children.push(k);
  for (const s of seen) { const p = partOf(spot(s.a || s.b)); p.seen.push(s); for (const e of [s.a, s.b]) if (e) p.joined.add(e.key); }
  return [...parts.values()].map((p) => Object.assign(p, { joined: [...p.joined].sort(byTitle) }));
}
