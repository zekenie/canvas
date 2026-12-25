// The graph document, read into a model: nodes, the board and frames each is on, links, boards. The tool reads a node's key, its `in`, its kind
// (by what `canvas kinds` says of it) and its `layout`; of `props` it reads a name, to say it over a side, and whether a link has a value under the
// attributes `canvas kinds` calls `identity` and `apart`.
import { byTitle } from './util.mjs';
import { isLook } from './looks.mjs';

const isPlain = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);

/** What the keys of the tool's own shapes and arrows begin with (a side's frame, a coarse arrow): no document has one. */
export const OWN = 'digest:';
/** A key of the tool's own, made of what it stands for: the same from run to run, and never the same for two things. */
export const ownKey = (...parts) => OWN + parts.map((p) => String(p).replace(/[\\|]/g, '\\$&')).join('|');
export const isOwn = (key) => key.startsWith(OWN);

const names = (v) => (Array.isArray(v) ? v.filter((x) => typeof x === 'string') : []);
/**
 * Of what the app says of its kinds (`canvas kinds`'s answer, a list), what the tool reads: each kind's name, whether a document can draw it
 * (`drawable`, and `why` not), what its shapes hold (`holds`: `shapes`, on the board they're on, and then the names of the `attributes` it takes;
 * `board`, a board of their own), the pills that can stand for one (`via`), and of the arrow the attributes that make a link a statement about its
 * two ends (`identity`) and those that tell the arrows of a pair apart (`apart`). The rest is the app's alone. `extract kinds` prints it, and the
 * tool's tests read a copy (test/fixtures/kinds.json) that KindPagesTests holds to the app's answer.
 */
export function kindsRead(list) {
  if (!Array.isArray(list)) throw new Error("the app's kinds (canvas kinds) are needed: the driver gives them, as --kinds");
  return list.filter((k) => k && typeof k.kind === 'string').map((k) => {
    const out = { kind: k.kind, drawable: k.drawable !== false };
    if (k.drawable === false && typeof k.why === 'string') out.why = k.why;
    if (k.holds === 'shapes' || k.holds === 'board') out.holds = k.holds;
    if (k.holds === 'shapes') out.attributes = (isPlain(k.attributes) ? Object.keys(k.attributes) : names(k.attributes)).sort(byTitle);
    const via = (Array.isArray(k.via) ? k.via : []).filter((v) => v && typeof v.kind === 'string').map((v) => ({ kind: v.kind }));
    if (via.length) out.via = via;
    if (names(k.identity).length) out.identity = names(k.identity);
    if (names(k.apart).length) out.apart = names(k.apart);
    return out;
  });
}

/** The app's kinds as the tool reads them (`kindsRead`), by name. The tool knows no kind by its name: it lays a node out by what its kind holds. */
export function kindsTable(list) {
  const table = new Map();
  for (const k of kindsRead(list)) table.set(k.kind, { kind: k.kind, drawable: k.drawable, why: k.why || null, holds: k.holds || null, attributes: k.attributes || [], via: k.via || [], identity: k.identity || [], apart: k.apart || [] });
  return table;
}

/** The attributes of a link that make it a statement about its two ends, and those that tell the arrows of a pair apart (`canvas kinds`). */
export const linkWords = (table) => ({ identity: [...table.values()].flatMap((k) => k.identity), apart: [...table.values()].flatMap((k) => k.apart) });

/**
 * The kind of a side's frame: of those that hold shapes and take every attribute the looks write on one (`words`), the one the document's own `nodes` have
 * most, and with none of them there the first. Throws where no kind does.
 */
export function sideKind(table, nodes, words) {
  const holders = [...table.values()].filter((k) => k.holds === 'shapes' && k.drawable), fit = holders.filter((k) => words.every((w) => k.attributes.includes(w)));
  if (!fit.length) throw new Error(`no kind that holds shapes takes ${words.join(' and ')}, which the looks write on the frames at a board's sides (canvas kinds lists ${holders.map((k) => k.kind).join(', ') || 'none'})`);
  const count = (k) => nodes.filter((n) => n.kind === k.kind).length;
  return fit.reduce((a, b) => (count(b) > count(a) ? b : a)).kind;
}

/** Whether a node holds shapes on the board it is on (its kind's, as `canvas kinds` says). */
export const holdsShapes = (n) => n.holds === 'shapes';
/** Whether a node holds a board of its own. */
export const holdsBoard = (n) => n.holds === 'board';

const keyOf = (v) => (typeof v === 'string' ? v : JSON.stringify(v));
/** What of a shape's place may be a person's, as `place.held` names it. */
const PLACE = ['at', 'size', 'in'];
/** The most an edge's `layout.weight` may be. */
export const WEIGHT_MOST = 1000000;
const EVERY = 'every link is an arrow wherever both its ends can be seen, else goes to a pill at the side of its board';
/** The hints a document no longer has, and what took their place. */
const GONE = {
  clustered: `layout.clustered is gone: ${EVERY}, and nothing groups them`,
  cut: `layout.cut is gone: ${EVERY}`,
  direct: `layout.direct is gone: ${EVERY}`,
  pill: 'layout.pill: true is gone: a pill stands for whatever a link reaches on another board (false says nothing may stand for a node)',
};

/**
 * The document's structure, every refusal found, naming keys: a document with nodes (and edges), a key that is a non-empty string and unique, a kind
 * the app can draw, an `in` that names a node whose kind holds shapes or a board and does not lead back to the node, edges whose ends name nodes,
 * the rows they name, and the layout hints the tool itself reads. What the app refuses of a value, it says. `opts.own`: the document is one `sides`
 * wrote, whose own keys are the tool's to have.
 */
export function readGraph(graph, kinds, opts = {}) {
  const errors = [];
  if (!isPlain(graph)) return { errors: ['the document is a JSON object with nodes'], nodes: [], index: new Map() };
  const raw = Array.isArray(graph.nodes) ? graph.nodes : null;
  if (!raw) errors.push('nodes is a list');
  if (graph.edges != null && !Array.isArray(graph.edges)) errors.push('edges is a list');
  if (typeof graph.drawing !== 'string' || !graph.drawing.trim()) errors.push('drawing is the drawing\'s name, a non-empty string');
  const taken = (key, where) => { if (!opts.own && typeof key === 'string' && isOwn(key)) errors.push(`${where} has the key "${key}", and a key that begins with "${OWN}" is the tool's own`); };
  const placed = (l, whose) => { if (l.placement != null && l.placement !== PLACEMENT) errors.push(`${whose}layout.placement is ${PLACEMENT}, or left out, not ${JSON.stringify(l.placement)}`); };
  const lay = graph.layout;
  if (lay != null && !isPlain(lay)) errors.push('layout is an object');
  else if (lay) {
    if (lay.ranks != null && !RANKS.includes(lay.ranks)) errors.push(`layout.ranks is rows or columns (left out: rows), not ${JSON.stringify(lay.ranks)}`);
    placed(lay, '');
    if (lay.clustered != null) errors.push(GONE.clustered);
    if (lay.looks != null && !isPlain(lay.looks)) errors.push(`layout.looks is an object (reference/graph.md, Looks), not ${JSON.stringify(lay.looks)}`);
  }
  const nodes = [], index = new Map();
  (raw || []).forEach((n, i) => {
    if (!isPlain(n)) { errors.push(`nodes[${i}] is an object`); return; }
    if (typeof n.key !== 'string' || !n.key) { errors.push(`nodes[${i}] has no key (a non-empty string)`); return; }
    if (index.has(n.key)) { errors.push(`two nodes have the key "${n.key}" (nodes[${index.get(n.key).index}] and nodes[${i}])`); return; }
    taken(n.key, `nodes[${i}]`);
    const item = { key: n.key, raw: n, index: i };
    index.set(n.key, item);
    nodes.push(item);
    if (typeof n.kind !== 'string' || !n.kind) { errors.push(`"${n.key}" has no kind`); return; }
    const k = kinds.get(n.kind);
    if (!k) errors.push(`"${n.key}": the app has no kind ${n.kind} (canvas kinds lists ${[...kinds.keys()].sort().join(', ')})`);
    else if (!k.drawable) errors.push(`"${n.key}": a document can't draw the kind ${n.kind}${k.why ? `: ${k.why}` : ''} (canvas kinds)`);
    else if (k.holds === 'board' && n.key === 'root') errors.push('"root" names the drawing\'s own board in the layout: give the node that holds a board another key');
    const l = n.layout;
    if (l != null && !isPlain(l)) errors.push(`"${n.key}": layout is an object`);
    else if (l) {
      if (l.rank != null && !(typeof l.rank === 'number' && isFinite(l.rank))) errors.push(`"${n.key}": layout.rank is a number, not ${JSON.stringify(l.rank)}`);
      if (l.pill === true) errors.push(`"${n.key}": ${GONE.pill}`);
      else if (l.pill != null && l.pill !== false) errors.push(`"${n.key}": layout.pill is false, or left out, not ${JSON.stringify(l.pill)}`);
      if (l.stands != null && typeof l.stands !== 'boolean') errors.push(`"${n.key}": layout.stands is true or false, not ${JSON.stringify(l.stands)}`);
      else if (l.stands === true && k && k.holds !== 'shapes') errors.push(`"${n.key}": layout.stands is for a node that holds shapes, and the kind ${n.kind} holds ${k.holds ? 'a board' : 'none'}`);
      if (l.look != null && !isLook(l.look)) errors.push(`"${n.key}": layout.look is an object of a frame's props and an edge's (reference/graph.md, Looks), not ${JSON.stringify(l.look)}`);
      placed(l, `"${n.key}": `);
    }
    const held = isPlain(n.place) ? n.place.held : null;
    if (held != null && !(Array.isArray(held) && held.every((w) => PLACE.includes(w)))) errors.push(`"${n.key}": place.held is a list of any of ${PLACE.map((w) => `"${w}"`).join(', ')}, not ${JSON.stringify(held)}`);
  });
  // what holds each node
  for (const it of nodes) {
    const ref = it.raw.in;
    if (ref == null) continue;
    const holder = typeof ref === 'string' ? index.get(ref) : null;
    if (!holder) { errors.push(`"${it.key}" is in ${keyOf(ref)}, which is not a node's key`); continue; }
    const k = kinds.get(holder.raw.kind);
    if (k && !k.holds) errors.push(`"${it.key}" is in "${holder.key}", and the kind ${holder.raw.kind} holds no shapes or board (canvas kinds)`);
    it.parent = holder;
  }
  // `in` must lead to the top: a shape inside itself, or two inside each other, has no board to be on
  const ringed = new Set();
  for (const it of nodes) {
    if (!it.parent || ringed.has(it.key)) continue;
    const chain = [it];
    for (let p = it.parent; p; p = p.parent) {
      const seen = chain.indexOf(p);
      if (seen >= 0) {
        const ring = chain.slice(seen).concat([p]);
        for (const r of ring) ringed.add(r.key);
        errors.push(ring.length === 2 ? `"${p.key}" is in itself` : `"in" runs in a circle: ${ring.map((r) => `"${r.key}"`).join(' is in ')}; a shape cannot be inside itself`);
        break;
      }
      if (ringed.has(p.key)) break;
      chain.push(p);
    }
  }
  (Array.isArray(graph.edges) ? graph.edges : []).forEach((e, i) => {
    if (!isPlain(e)) { errors.push(`edges[${i}] is an object`); return; }
    const ends = `edges[${i}] ${keyOf(e.from)} -> ${keyOf(e.to)}`;
    for (const end of ['from', 'to']) {
      if (typeof e[end] !== 'string' || !e[end]) errors.push(`edges[${i}]: ${end} is the key of a node, not ${JSON.stringify(e[end])}`);
      else if (!index.has(e[end])) errors.push(`${ends}: ${end} "${e[end]}" is not a node's key`);
      const row = e[end + 'Row'];
      if (row != null && (typeof row !== 'string' || !row)) errors.push(`${ends}: ${end}Row is a row's name, not ${JSON.stringify(row)}`);
    }
    taken(e.key, `edges[${i}]`);
    const l = e.layout;
    if (l != null && !isPlain(l)) errors.push(`edges[${i}]: layout is an object`);
    else if (l) {
      // a weight is summed over the links one arrow stands for: bounded, so no sum reaches Infinity
      if (l.weight != null && !(typeof l.weight === 'number' && l.weight > 0 && l.weight <= WEIGHT_MOST)) errors.push(`${ends}: layout.weight is a number above 0 and at most 1,000,000, not ${JSON.stringify(l.weight)}`);
      if (l.quiet != null && typeof l.quiet !== 'boolean') errors.push(`${ends}: layout.quiet is true or false, not ${JSON.stringify(l.quiet)}`);
      if (l.direct != null) errors.push(`${ends}: ${GONE.direct}`);
      if (l.cut != null) errors.push(`${ends}: ${GONE.cut}`);
    }
  });
  return { errors, nodes, index, cyclic: ringed.size > 0 };
}

const hints = (x) => (x && isPlain(x.layout) ? x.layout : {});   // a node's or an edge's layout hints
/** How a container's ranked children may run. */
export const RANKS = ['rows', 'columns'];
/** How a container may be asked to be placed, whatever its links: in rows (rows.mjs). */
export const PLACEMENT = 'rows';

/** What a node is called, as a person reads it: its title, else its key. */
export const nameOf = (raw) => (isPlain(raw.props) && typeof raw.props.title === 'string' && raw.props.title ? raw.props.title : raw.key);
const isSaid = (v) => v != null && v !== '' && !(Array.isArray(v) && !v.length);

/**
 * The model of a document over the app's kinds: `nodes` by key (each with the `board` it is on, `root` for the drawing's own, the `frames` that hold
 * it there, outermost first, its `container`, `f:<frame>` or `b:<board>`, and its `look`, its own or its holder's), `boards` (outer before inner), `path` (a
 * board's boards from the drawing's own down to it), `kids` (each container's nodes, by key) and `links`, one for each edge of the document but those in `dropped`, a Map from an
 * edge's place in the list to why: `refused`, by the app (`opts.refused`: a Map from the place to {reason, message, hint}), or `unsaid`, where the edge
 * comes from another board to a node nothing may stand for. Each is said in a warning. Throws the first refusal of `readGraph`.
 */
export function buildModel(graph, kinds, opts = {}) {
  const warnings = [];
  const table = kinds instanceof Map ? kinds : kindsTable(kinds);
  const read = readGraph(graph, table, opts);
  if (read.errors.length) throw new Error(read.errors[0]);
  const nodes = new Map();
  for (const it of read.nodes.slice().sort((x, y) => byTitle(x.key, y.key))) {
    const n = it.raw, k = table.get(n.kind), h = hints(n);
    nodes.set(it.key, {
      key: it.key, index: it.index, kind: n.kind, holds: k.holds, parent: it.parent ? it.parent.key : null, name: nameOf(n), hints: h,
      never: h.pill === false || !k.via.length, stands: h.stands === true, rank: typeof h.rank === 'number' ? h.rank : null, rows: h.placement === PLACEMENT, look: h.look || null,
    });
  }
  // which board, which frames, which container; and the look: its own, else that of what holds it
  const place = (n) => {
    if (n.board) return;
    if (!n.parent) { n.board = 'root'; n.frames = []; n.container = 'b:root'; return; }
    const p = nodes.get(n.parent);
    place(p);
    n.look = n.look || p.look;
    if (holdsBoard(p)) { n.board = p.key; n.frames = []; n.container = 'b:' + p.key; }
    else { n.board = p.board; n.frames = p.frames.concat([p.key]); n.container = 'f:' + p.key; }
  };
  for (const n of nodes.values()) place(n);
  // boards: the drawing's own first, then the others by depth, then key; and the way down to each
  const path = new Map([['root', ['root']]]);
  const pathTo = (b) => { if (!path.has(b)) path.set(b, pathTo(nodes.get(b).board).concat([b])); return path.get(b); };
  const held = [...nodes.values()].filter(holdsBoard).map((n) => n.key);
  held.forEach(pathTo);
  const boards = ['root'].concat(held.sort((a, b) => path.get(a).length - path.get(b).length || byTitle(a, b)));
  const kids = new Map(boards.map((b) => ['b:' + b, []]));
  for (const n of nodes.values()) if (holdsShapes(n)) kids.set('f:' + n.key, []);
  for (const n of nodes.values()) kids.get(n.container).push(n.key);
  for (const v of kids.values()) v.sort(byTitle);
  const words = linkWords(table), refused = opts.refused || new Map(), links = [], dropped = new Map(), alone = new Map();
  (Array.isArray(graph.edges) ? graph.edges : []).forEach((e, index) => {
    const a = nodes.get(e.from), b = nodes.get(e.to), h = hints(e), no = refused.get(index);
    if (no) { warnings.push(`edge "${e.from}" -> "${e.to}" left out: the app refuses it: ${no.message}${no.hint ? ` (${no.hint})` : ''}`); dropped.set(index, 'refused'); return; }
    if (b.never && a.board !== b.board) { alone.set(b.key, (alone.get(b.key) || 0) + 1); dropped.set(index, 'unsaid'); return; }
    const props = isPlain(e.props) ? e.props : {};
    links.push({
      index, from: e.from, to: e.to, a, b, fromRow: e.fromRow || null, toRow: e.toRow || null, weight: h.weight == null ? 1 : h.weight, props, raw: e,
      quiet: h.quiet === true, statement: words.identity.some((w) => isSaid(props[w])),
    });
  });
  for (const [key, n] of alone) {
    const b = nodes.get(key);
    warnings.push(`"${key}": ${n === 1 ? 'the link to it from another board is' : `the ${n} links to it from other boards are`} left out: ${b.hints.pill === false ? 'nothing stands for it (layout.pill: false)' : `no pill stands for the kind ${b.kind} (canvas kinds)`}`);
  }
  const layout = graph.layout || {};
  return {
    drawing: graph.drawing, layout, nodes, boards, path, kids, links, warnings, dropped, kinds: table, words, raw: graph,
    ranks: layout.ranks || null, rows: layout.placement === PLACEMENT, node: (key) => nodes.get(key),
  };
}
