// Documents written compactly, and stand-ins for the app, for tests that run without it: what `canvas measure` would answer for a document, with sizes estimated, and what
// `canvas query` would answer once a drawing is in the file. (Test code: it reads `props` to guess how big the app would draw a note. The tool never does.)
import { kindsTable, linkWords } from '../lib/model.mjs';

export const note = (key, more) => ({ key, kind: 'sticky-note', ...more });
export const frame = (key, kids = [], more) => ({ key, kind: 'frame', kids, ...more });
export const board = (key, kids = [], more) => ({ key, kind: 'subboard', kids, ...more });
/** A graph document: `kids`, what stands on the drawing's own board, and `links`, each `'a -> b'`, `'a.row -> b.row'`, or a list of that, its layout hints and its props. */
export function doc(kids, links = [], layout) {
  const nodes = [], add = ({ kids: inside, ...n }, up) => { nodes.push(up == null ? n : { ...n, in: up }); for (const k of inside || []) add(k, n.key); };
  for (const k of kids) add(k, null);
  const edges = links.map((l) => {
    const [words, hints, props] = Array.isArray(l) ? l : [l], [[from, fromRow], [to, toRow]] = words.split(' -> ').map((end) => end.split('.'));
    return { from, to, ...(fromRow && { fromRow }), ...(toRow && { toRow }), ...(props && { props }), ...(hints && { layout: hints }) };
  });
  return { drawing: 't', ...(layout && { layout }), nodes, edges };
}

const titleOf = (n) => (n.props && typeof n.props.title === 'string' ? n.props.title : n.key);
const NUL = '\u0000';

/** A note's width: 300, or wider for a long title, with room for a chip. */
export const noteWidth = (title) => Math.max(300, Math.ceil((27 + 10.2 * title.length + 8 + 75 + 16) / 20) * 20);
/** How wide the app makes a pill that says this: 64..280. */
export const pillEstimate = (title) => Math.min(280, Math.max(64, Math.ceil(53 + 7.3 * title.length)));

/** The room of a pill that shows a card `of` large, as large as fits `size` in its own proportions: in a border, under its name. */
const shownRoom = ([w, h], of) => { const k = Math.min(w / of[0], h / of[1]); return [Math.round(of[0] * k) + 20, Math.round(of[1] * k) + 58]; };
const cardSize = (n) => (n.place && n.place.size) || [240, 160];
/** The size of a pill: as wide as what it says, `row` its thing's, or showing the card it stands for. */
const pillSize = (node, row, size) => (size ? shownRoom(size, cardSize(node)) : [pillEstimate(titleOf(node) + (row ? '.' + row : '')), 40]);

/** Where an arrow to a thing as a whole comes in, for the kinds that have a place for one, as the app says it. */
const LEVEL = { api: { y: 20, always: true }, class: { y: 8, always: true }, table: { y: 20, always: false } };

/**
 * What `canvas measure` answers for the document `sides` wrote: a note is as tall as its text needs, at least 200, and has the rows its edges name; so has any other thing that holds
 * nothing, and where an arrow to one of `LEVEL` comes in, whose height is what it holds, whatever its place says, as another's is not; a card is 240 x 160, or as large as its place says; a frame's entry is the app's default size, with the width of its title; a pill
 * is as wide as its label, one for each thing and row a pill is made for, or shows a card. `refuse(edge, index)`: the app's refusal of an edge, or nothing; `rowless`: the kinds no pill for a row is made of;
 * `through`: the keys of what the app draws the two arrows at as one line through.
 */
export function estimateMeasure(graph, kinds, { refuse = () => null, rowless = [], through = [] } = {}) {
  const table = kindsTable(kinds), by = new Map(graph.nodes.map((n) => [n.key, n])), rowsOf = new Map(), pills = [], made = new Set(), edges = [];
  graph.edges.forEach((e, i) => {
    for (const [key, row] of [[e.from, e.fromRow], [e.to, e.toRow]]) if (row) { if (!rowsOf.has(key)) rowsOf.set(key, new Set()); rowsOf.get(key).add(row); }
    const no = refuse(e, i), pill = e.place && e.place.pill;
    if (no) edges.push({ edge: i, refused: no });
    if (!pill || !pill.in) return;
    const target = pill.for || e.to, named = target === e.to ? e.toRow : e.fromRow, row = named && !rowless.includes(by.get(target).kind) ? named : null, id = [pill.in, target, row || ''].join(NUL);
    if (made.has(id)) return;
    made.add(id);
    pills.push({ target, ...(row && { row }), from: pill.in, size: pillSize(by.get(target), row, pill.size) });
  });
  const nodes = {};
  for (const raw of graph.nodes) {
    const title = titleOf(raw), holds = table.get(raw.kind).holds, titleWidth = Math.ceil(27 + 7.6 * title.length);
    if (holds) { nodes[raw.key] = { size: holds === 'shapes' ? [640, 400] : cardSize(raw), above: 28, titleWidth }; continue; }
    const text = (raw.props && typeof raw.props.text === 'string' ? raw.props.text : '') || '', w = noteWidth(title), named = [...(rowsOf.get(raw.key) || [])].sort();
    const perLine = Math.max(10, Math.floor((w - 40) / 7.4)), lines = text.split('\n').reduce((s, l) => s + Math.max(1, Math.ceil(l.length / perLine)), 0);
    const own = [w, Math.max(200, 40 + lines * 22, 54 + 24 * named.length)], asked = raw.place && raw.place.size;
    nodes[raw.key] = { size: asked ? [asked[0], LEVEL[raw.kind] ? own[1] : asked[1]] : own, above: 30, titleWidth, ...(LEVEL[raw.kind] && { level: LEVEL[raw.kind] }),
      ...(named.length && { rows: Object.fromEntries(named.map((r, i) => [r, 42 + 24 * i])) }) };
  }
  const lines = through.map((key) => ({ through: key, edges: graph.edges.flatMap((e, i) => (e.from === key || e.to === key ? [i] : [])) }));
  return { nodes, pills, edges, ...(lines.length && { lines }) };
}

/** An edge's key in the drawing's record: its own, else its ends with what tells it from another between them. */
const keyOfEdge = (e, words, seen) => {
  if (e.key) return e.key;
  const said = words.identity.concat(words.apart).filter((w) => e.props && e.props[w]).map((w) => ` ${w} ${e.props[w]}`).join(''), base = `${e.from}${e.fromRow ? '.' + e.fromRow : ''} -> ${e.to}${e.toRow ? '.' + e.toRow : ''}${said}`;
  seen.set(base, (seen.get(base) || 0) + 1);
  return seen.get(base) > 1 ? `${base} #${seen.get(base)}` : base;
};

/**
 * What `canvas query ':changed("NAME")' --brief` goes on answering of `changed`, a person's changes, once `drawing` is drawn over them: what its places say is `held` is theirs still. All
 * else is as the document says from then on, so no change of a person's.
 */
export function stillChanged(changed, drawing) {
  const held = new Map(drawing.nodes.map((n) => [n.key, n.place.held || []])), part = { moved: 'at', resized: 'size' };
  return changed.map(({ key, changed: how }) => ({ key, changed: how.filter((w) => (held.get(key) || []).includes(part[w] || 'in')) })).filter((c) => c.changed.length);
}

/**
 * Pills as the app leaves them, over the rows the file `had`: one goes where the document says only where that isn't what it said the last time, the frame and each number of the place by
 * itself, and else stays as the file has it, along with its frame. One that says a name is as large as it was, but where it goes into something else. It is the one in the file while the
 * arrow that makes it goes into that, and else another. Returns those that aren't where the document says, as `:changed` does: a person moved them.
 */
export function pillsLeft(rows, had) {
  const now = new Map(rows.map((r) => [r.key, r])), then = new Map(had.map((r) => [r.key, r])), by = new Map(had.map((r) => [r.id, r])), corner = (all, key) => (key != null && all.get(key) && !all.get(key).owns ? all.get(key).at[0] : [0, 0]), changed = [];
  for (const r of rows) {
    const arrow = r.said && then.get('edge ' + r.key.slice(5)), [via] = (arrow && Object.values(arrow.connection.via || {})) || [], was = via && by.get(via.id), told = r.said && r.at[0];
    if (!was) continue;
    if (was.in === r.in && !r.said.size) r.at = [told, was.at[1]];
    if (was.said.in !== r.said.in) continue;
    const isGone = was.in != null && !now.has(was.in), [to, from] = isGone ? [[0, 0], [0, 0]] : [corner(now, was.in), corner(then, was.in)];
    r.at = [[0, 1].map((i) => (r.said.at[i] === was.said.at[i] ? was.at[0][i] + to[i] - from[i] : told[i])), r.said.size ? r.at[1] : was.at[1]];
    const isElsewhere = was.in !== r.in, up = isGone ? undefined : was.in;
    if (isElsewhere) { delete r.in; Object.assign(r, { inside: isGone ? [] : was.inside }, up != null && { in: up }); }
    if (isElsewhere || String(r.at[0]) !== String(told)) changed.push({ key: r.key, changed: ['moved', ...(isElsewhere ? ['frame'] : [])] });
  }
  return changed;
}

/** What holds a row's shape, outermost first, by the drawing's keys; `theirs` is a person's own frame, one of `frames` by the row's `own` (which the app keeps to itself). */
export function insideOf(row, by, frames) {
  const list = [];
  for (let r = row, up; r; r = by.get(up)) { if (r.own != null) list.unshift('theirs'); up = r.own != null ? frames[r.own].in : r.in; if (up == null) break; list.unshift(up); }
  return list;
}

/**
 * A person's own `frames` as the app leaves them once a drawing is drawn over the rows the file `had`: {in (the drawing's shape that holds it, or null), at: [[x, y], [w, h]]} each, which goes
 * with what holds it, and into another where the document has all it holds there: as far as they go, or round where they go if they don't go alike. What the run made, moved or resized is where the document says, never nudged. Each thing is in the innermost such frame that holds more than half of it, on its board
 * or in what the document has it in; one the run had to do with makes that grow to hold it whole, and what a frame grew over is in it too: round again until nothing changes. The rows say
 * which each is in (`own`).
 */
export function framesLeft(rows, had, frames) {
  const by = new Map(rows.map((r) => [r.key, r])), then = new Map(had.map((r) => [r.key, r])), ownerOf = (r) => rows.find((o) => o.id === r.board) || null, isFrame = (all, key) => key != null && !all.get(key).owns;
  const round = (list) => { const from = [0, 1].map((k) => Math.min(...list.map(([p]) => p[k]))); return [from, [0, 1].map((k) => Math.max(...list.map(([p, s]) => p[k] + s[k])))]; };
  frames.forEach((f, i) => {
    const was = f.in, held = had.filter((r) => r.own === i && by.has(r.key) && by.get(r.key).board === r.board).map((r) => [r.at, by.get(r.key)]), [up, ...others] = new Set(held.map(([, now]) => now.in ?? null));
    while (f.in != null && !by.has(f.in)) f.in = then.get(f.in).in ?? null;   // what held it is gone
    if (!held.length || others.length || up === was) {
      if (isFrame(then, f.in)) f.at[0] = f.at[0].map((v, k) => v + by.get(f.in).at[0][k] - then.get(f.in).at[0][k]);
      return;
    }
    const [from, to] = round(held.map(([at]) => at)), [least, most] = round(held.map(([, now]) => now.at)), [p, s] = f.at, before = [0, 1].map((k) => Math.max(from[k] - p[k], 0)), after = [0, 1].map((k) => Math.max(p[k] + s[k] - to[k], 0));
    f.in = up;
    f.at = [least.map((v, k) => v - before[k]), most.map((v, k) => v + after[k] - least[k] + before[k])];
  });
  const shapes = rows.filter((r) => r.at), said = new Map(shapes.map((r) => [r.key, r.in])), size = ([, [w, h]]) => w * h;
  const holds = ({ in: up, at: [[u, v], [a, b]] }, r) => {
    const [[x, y], [w, h]] = r.at, share = Math.max(0, Math.min(x + w, u + a) - Math.max(x, u)) * Math.max(0, Math.min(y + h, v + b) - Math.max(y, v)), owner = ownerOf(r), on = owner ? owner.key : null, stated = said.get(r.key);
    const onSame = up === on || (isFrame(by, up) && by.get(up).board === r.board), isRound = stated == null || stated === on || (isFrame(by, up) && (up === stated || insideOf(by.get(up), by, frames).includes(stated)));
    return onSame && isRound && share * 2 > w * h && !(x <= u && y <= v && x + w >= u + a && y + h >= v + b);
  };
  const isChanged = (r) => { const was = then.get(r.key); return !was || String(was.at) !== String(r.at) || was.own !== r.own; };
  for (let isDone = !frames.length; !isDone;) {
    isDone = true;
    for (const r of shapes) {
      const own = frames.map((f, i) => i).filter((i) => holds(frames[i], r)).sort((i, k) => size(frames[i].at) - size(frames[k].at))[0], owner = ownerOf(r), up = own == null ? said.get(r.key) : owner ? owner.key : null;
      if (own !== r.own) { isDone = false; Object.assign(r, { own, in: up }); if (own == null) delete r.own; if (up == null) delete r.in; }
      if (own == null || !isChanged(r)) continue;
      const f = frames[own], [[x, y], [w, h]] = r.at, [[u, v], [a, b]] = f.at;
      if (x >= u && y >= v && x + w <= u + a && y + h <= v + b) continue;
      const p = [Math.min(u, x - 16), Math.min(v, y - 16)];
      f.at = [p, [Math.max(u + a, x + w + 16) - p[0], Math.max(v + b, y + h + 16) - p[1]]];
      isDone = false;
    }
  }
}

/**
 * What `canvas query ':drawn-by("NAME")' --brief` answers once `drawing` is in the file: a row for each shape, each pill and each arrow. `edit(rows, byKey)` changes them, as a
 * person would have. (`said`, on a pill's row, the app keeps to itself: where the document says it goes, from the corner of what holds it.)
 */
export function rowsOf(drawing, kinds, edit) {
  const table = kindsTable(kinds), words = linkWords(table), by = new Map(drawing.nodes.map((n) => [n.key, n])), rows = [], id = new Map(), at = new Map(), seen = new Map(), pills = new Map();
  const boardOf = (key) => { let up = by.get(key).in; while (up != null && table.get(by.get(up).kind).holds !== 'board') up = by.get(up).in; return up == null ? 'root' : up; };
  const spot = (key) => { if (!at.has(key)) { const n = by.get(key), up = n.in != null && table.get(by.get(n.in).kind).holds === 'shapes' ? spot(n.in) : [0, 0]; at.set(key, [up[0] + n.place.at[0], up[1] + n.place.at[1]]); } return at.get(key); };
  const add = (row) => { row.id = '#' + (rows.length + 1); rows.push(row); id.set(row.key, row.id); return row; };
  const inside = (key) => { const list = []; for (let up = by.get(key).in; up != null; up = by.get(up).in) list.unshift(up); return list; };
  for (const n of drawing.nodes) add({ key: n.key, kind: n.kind, ...(table.get(n.kind).holds === 'board' && { owns: true }), at: [spot(n.key), n.place.size], board: boardOf(n.key), inside: inside(n.key), ...(n.in != null && { in: n.in }) });
  for (const e of drawing.edges) {
    const key = keyOfEdge(e, words, seen), pill = e.place.pill, far = pill && (pill.for || e.to), near = far === e.to ? e.from : e.to, end = pill && (far === e.to ? 'to' : 'from'), row = pill && (far === e.to ? e.toRow : e.fromRow);
    if (pill && pill.share == null) {
      const board = boardOf(near), up = pill.in != null ? pill.in : board === 'root' ? null : board, [x, y] = up === board || up == null ? [0, 0] : spot(up);
      const p = add({ key: 'pill ' + key, at: [[x + pill.at[0], y + pill.at[1]], pillSize(by.get(far), row, pill.size)], board, inside: up == null ? [] : [...inside(up), up], ...(up != null && { in: up }), said: { at: pill.at, in: up, size: pill.size } });
      pills.set([near, far, row || '', end].join(NUL), p.id);
    }
    // a near end may have a pill at each side for one thing: an arrow shares the one made the same way, else the other
    const via = pill && [end, 'from', 'to'].map((way) => pills.get([pill.share || near, far, row || '', way].join(NUL))).find((p) => p);
    add({ key: 'edge ' + key, connection: { type: 'arrow', from: { id: id.get(e.from), ...(e.fromRow && { row: e.fromRow }) }, to: { id: id.get(e.to), ...(e.toRow && { row: e.toRow }) }, ...(via && { via: { [end]: { id: via } } }) } });
  }
  for (const r of rows) if (id.has(r.board)) r.board = id.get(r.board);
  if (edit) edit(rows, new Map(rows.map((r) => [r.key, r])));
  return rows;
}
