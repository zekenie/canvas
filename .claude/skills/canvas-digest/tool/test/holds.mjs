// What must hold of any drawing, worked out from the graph document and the document `canvas apply` is given (drawing.json) alone, with none of the tool's own code but
// how it reads a kind: the app would take it, every link can be followed on every board it concerns, and nothing stands on anything else.
import { kindsTable, linkWords } from '../lib/model.mjs';

const NUL = '\u0000';
const isSaid = (v) => v != null && v !== '' && !(Array.isArray(v) && !v.length);
const rowed = (key, row) => (row ? `${key}.${row}` : key), worded = (e) => `${rowed(e.from, e.fromRow)} -> ${rowed(e.to, e.toRow)}`;

/** Where the nodes of a document are: `frames(key)`, those that hold a node on its board, nearest first; `on(key)`, its board; `way(board)`, the boards from the drawing's own down to it. */
function whereOf(document, table) {
  const by = new Map(document.nodes.map((n) => [n.key, n])), isBoard = (key) => table.get(by.get(key).kind).holds === 'board';
  const up = (key) => { const v = []; for (let k = by.get(key).in; k != null; k = by.get(k).in) v.push(k); return v; };
  const frames = (key) => { const v = up(key), i = v.findIndex(isBoard); return i < 0 ? v : v.slice(0, i); };
  return { by, isBoard, up, frames, on: (key) => up(key).find(isBoard) || 'root', way: (board) => (board === 'root' ? ['root'] : ['root', ...up(board).filter(isBoard).reverse(), board]) };
}

/** Which end of an edge its pill stands for: {far, near, row} by their keys, or null for one with no pill. */
function farOf(e) {
  const pill = e.place && e.place.pill;
  if (!pill) return null;
  const isTo = pill.for == null || pill.for === e.to;
  return { far: isTo ? e.to : pill.for, near: isTo ? e.from : e.to, row: (isTo ? e.toRow : e.fromRow) || '', isTo };
}

/**
 * What the app would refuse of a drawing, or join otherwise than meant: an arrow between two boards with no pill, a pill that isn't on its arrow's board, a sharer listed
 * before the maker of its pill, a key used twice, a frame smaller than its kind may be. `kinds`: the app's answer whole.
 */
export function refusedOf(drawing, kinds) {
  const { by, on } = whereOf(drawing, kindsTable(kinds)), smallest = new Map(kinds.map((k) => [k.kind, k.smallest])), bad = [], made = new Set(), keys = new Set();
  if (by.size !== drawing.nodes.length) bad.push('two nodes have one key');
  for (const { key, kind, place } of drawing.nodes) {
    const least = smallest.get(kind), size = place && place.size;
    if (least && size && least.split('x').some((n, i) => size[i] < +n)) bad.push(`${key}: ${size.join('x')}, and the least is ${least}`);
  }
  for (const e of drawing.edges) {
    const say = (s) => bad.push(`${worded(e)}: ${s}`), pill = e.place && e.place.pill, end = farOf(e);
    if (!by.has(e.from) || !by.has(e.to)) { say('an end is no node'); continue; }
    if (!e.place || e.place.behind !== true) say('not behind the shapes');
    if (!end && on(e.from) !== on(e.to)) say('two boards and no pill');
    if (end && end.far !== e.from && end.far !== e.to) say('a pill for neither end');
    // one near end makes one pill for a thing at each end of an arrow, and an arrow shares the one made the same way, else the other
    const board = on(end ? end.near : e.from), id = (isTo) => [pill.share == null ? end.near : pill.share, end.far, end.row, isTo].join(NUL);
    if (end && pill.share != null && !made.has(id(true)) && !made.has(id(false))) say(`shares a pill ${pill.share} has not made yet`);
    if (end && pill.share == null) {
      if (made.has(id(end.isTo))) say('makes a pill that is made');
      made.add(id(end.isTo));
      if (pill.in != null && (!by.has(pill.in) || on(pill.in) !== board)) say('its pill is on another board'); else if (!Array.isArray(pill.at)) say('its pill has no place');
    }
    if (e.key && keys.has(e.key)) say('its key twice');
    keys.add(e.key);
  }
  return bad;
}

/**
 * How each link of the document can be followed on each board it is said on: from its start's up to the first that holds both ends, and down to its end's, which leave a
 * statement out; on its start's a statement is its own arrow or lost. `exact`: along an arrow between the two themselves; `coarse`: along one between what stands for them;
 * `way`: along several, where that is allowed, for a quiet link or among cards; `far`: along several where it isn't; `lost`: not at all. Returns {boards: {board: {exact,
 * coarse, way, far, lost}}, wrong: [each that is far or lost, in words]}. `skip(edge, board)`: links that were not to be drawn there.
 */
export function followed(document, drawing, kinds, skip = () => false) {
  const table = kindsTable(kinds), words = linkWords(table), all = words.identity.concat(words.apart), asked = whereOf(document, table), drawn = whereOf(drawing, table);
  const boards = {}, wrong = [], arrows = new Map(), nexts = new Map(), said = [], stands = (key) => (drawn.by.get(key).layout || {}).stands === true;
  for (const e of drawing.edges) {
    const end = farOf(e), board = drawn.on(end ? end.near : e.from);
    if (!arrows.has(board)) arrows.set(board, []);
    arrows.get(board).push({ e, from: { key: e.from, out: !!end && !end.isTo }, to: { key: e.to, out: !!end && end.isTo } });
  }
  const told = (e) => JSON.stringify([e.from, e.fromRow || null, e.to, e.toRow || null, ...all.map((w) => (e.props || {})[w])]);
  // a thing on a longer way: the nearest frame that stands for what is in it, else itself; and what is outside, by its board, or a card's own, at the side it is at: but on
  // a map, where each is one card whichever way an arrow runs, by itself
  const unit = (key) => [key, ...drawn.frames(key)].find(stands) || key, off = (board, side, key) => (isMap(board, null) ? '=' + key : side + (drawn.isBoard(key) ? key : drawn.on(key)));
  const inside = new Map();
  for (const n of drawing.nodes) if (n.in != null) { if (!inside.has(n.in)) inside.set(n.in, []); inside.get(n.in).push(n.key); }
  // every link on every board it is said on: {e, board, itself (a statement, on its start's board), a, b (what each end is seen as there: null where it is outside)}
  for (const e of document.edges || []) {
    const p = asked.way(asked.on(e.from)), q = asked.way(asked.on(e.to)), statement = words.identity.some((w) => isSaid((e.props || {})[w]));
    let n = 0;
    while (n < p.length && n < q.length && p[n] === q[n]) n++;
    for (const board of statement ? p.slice(n - 1) : [...p.slice(n - 1), ...q.slice(n)]) {
      const shown = (way, key) => { const at = way.indexOf(board); return at < 0 ? null : at === way.length - 1 ? key : way[at + 1]; }, a = shown(p, e.from), b = shown(q, e.to);
      if ((a == null || a !== b) && !skip(e, board)) said.push({ e, board, itself: statement && board === p[p.length - 1], a, b });   // else both are in one card
    }
  }
  // whether what `key` is joined to on a board (null: all that is outside, which is one) is a map: the links of that part of it join cards alone
  const maps = new Map(), isMap = (board, key) => {
    if (!maps.has(board)) {
      const up = new Map(), find = (k) => { while (up.has(k) && up.get(k) !== k) k = up.get(k); return k; }, not = new Set(), top = (k) => (k == null ? null : asked.frames(k).pop() || k);
      const ends = said.filter((x) => x.board === board).map((x) => [x.a, x.itself && x.b !== x.e.to ? null : x.b]);
      for (const [a, b] of ends) up.set(find(top(a)), find(top(b)));
      for (const k of ends.flat()) if (k != null && !asked.isBoard(k)) not.add(find(top(k)));
      maps.set(board, (k) => !not.has(find(top(k))));
    }
    return maps.get(board)(key);
  };
  const nextOn = (board) => {
    if (nexts.has(board)) return nexts.get(board);
    const next = new Map(), add = (a, b) => { if (!next.has(a)) next.set(a, new Set()); next.get(a).add(b); };
    for (const { from, to } of arrows.get(board) || []) {
      // an arrow from a frame that doesn't itself stand for what is in it is one from each of them (a band's)
      const all = from.out || drawn.isBoard(from.key) || stands(from.key) ? [] : inside.get(from.key) || [];
      for (const a of [from.out ? off(board, '<', from.key) : unit(from.key), ...all.map(unit)]) add(a, to.out ? off(board, '>', to.key) : unit(to.key));
    }
    nexts.set(board, next);
    return next;
  };
  const places = (board, side, key) => { const one = isMap(board, null); return asked.way(asked.on(key)).concat(one || asked.isBoard(key) ? [key] : []).map((k) => (one ? '=' : side) + k); };
  for (const { e, board, itself, a, b } of said) {
    const count = boards[board] || (boards[board] = { exact: 0, coarse: 0, way: 0, far: 0, lost: 0 }), here = arrows.get(board) || [], own = told(e);
    if (here.some((x) => told(x.e) === own)) { count.exact++; continue; }
    const isFor = (end, spot, key) => (spot == null ? end.out && (end.key === key || asked.up(key).includes(end.key)) : !end.out && [spot, ...drawn.frames(spot)].includes(end.key));
    if (!itself && here.some((x) => isFor(x.from, a, e.from) && isFor(x.to, b, e.to))) { count.coarse++; continue; }
    const next = nextOn(board), goals = new Set(b == null ? places(board, '>', e.to) : [unit(b)]), todo = a == null ? places(board, '<', e.from) : [unit(a)], met = new Set();
    let found = !itself && a != null && b != null && unit(a) === unit(b);
    while (todo.length && !found) for (const k of next.get(todo.pop()) || []) { if (goals.has(k)) found = true; if (!met.has(k)) { met.add(k); todo.push(k); } }
    const how = !found || itself ? 'lost' : (e.layout && e.layout.quiet) || isMap(board, a) ? 'way' : 'far';
    count[how]++;
    if (how !== 'way') wrong.push(`${worded(e)} on ${board}: ${how}`);
  }
  return { boards, wrong };
}

/**
 * What stands on what, or reaches out of what holds it: nothing, on a drawing laid out right. `measure`: what the app measured, for the size of its pills; one that a person took out of the
 * frame it was measured in is as large as it was there.
 */
export function standing(drawing, kinds, measure) {
  const { by, frames, on } = whereOf(drawing, kindsTable(kinds)), bad = [], boards = new Map(), corners = new Map(), sizes = new Map(measure.pills.flatMap((p) => ['', p.from].map((up) => [[up, p.target, p.row || ''].join(NUL), p.size])));
  const corner = (key) => { if (!corners.has(key)) { const n = by.get(key), up = frames(key).length ? corner(n.in) : [0, 0]; corners.set(key, [up[0] + n.place.at[0], up[1] + n.place.at[1]]); } return corners.get(key); };
  const put = (name, board, holder, [x, y], [w, h], up) => {
    if (holder) { const f = by.get(holder).place.size, [cx, cy] = corner(holder); if (x < cx || y < cy || x + w > cx + f[0] || y + h > cy + f[1]) bad.push(`${name} reaches out of ${holder}`); }
    if (!boards.has(board)) boards.set(board, []);
    boards.get(board).push({ name, x, y, w, h, up });
  };
  for (const n of drawing.nodes) put(n.key, on(n.key), frames(n.key)[0], corner(n.key), n.place.size, frames(n.key));
  for (const e of drawing.edges) {
    const pill = e.place.pill, end = farOf(e);
    if (!pill || !pill.at) continue;
    const up = pill.in == null ? [] : [pill.in, ...frames(pill.in)], [x, y] = up.length ? corner(pill.in) : [0, 0], size = [pill.in, ''].map((from) => sizes.get([from, end.far, end.row].join(NUL))).find((s) => s);
    put(`the pill for ${rowed(end.far, end.row)} ${up.length ? 'in ' + pill.in : 'on the board'}`, on(end.near), pill.in, [x + pill.at[0], y + pill.at[1]], size, up);
  }
  for (const [board, list] of boards) list.forEach((a, i) => { for (const b of list.slice(0, i)) if (!a.up.includes(b.name) && !b.up.includes(a.name) && a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h) bad.push(`${b.name} and ${a.name}, on ${board}`); });
  return bad;
}
