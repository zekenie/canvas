// What the plan reads of `canvas measure`'s answer for the document `sides` wrote: how large each shape and pill is, where its rows are, and what the app
// wouldn't draw.
import { linkWords } from './model.mjs';
import { signature } from './sides.mjs';
import { pillId } from './current.mjs';

/** The key of what stands for something in an arrow of the document `sides` wrote, and its row. */
export const farOf = (e) => (e.place && e.place.pill ? ((e.place.pill.for || e.to) === e.to ? { key: e.to, row: e.toRow || null, near: e.from } : { key: e.from, row: e.fromRow || null, near: e.to }) : null);

/**
 * `node(key)`: {w, h, above (how far its name reaches over it), minW (how wide its name is), rows (the middle of each, by name, from its top), level (where a level arrow to it as a whole
 * comes in: {y, always}, or null where it has no place for one)};
 * `pill(holder, key, row)`: {w, h}; `through(edge)`: the key of the thing between the two arrows, that one by its place in the document, that the app draws as one
 * line, or undefined. Throws for a size the measurement lacks.
 */
export function sizesFrom(measure) {
  const nodes = (measure && measure.nodes) || {}, pills = new Map();
  for (const p of (measure && measure.pills) || []) pills.set(pillId(p.from, p.target, p.row), { w: p.size[0], h: p.size[1] });
  const one = new Map(((measure && measure.lines) || []).flatMap((l) => l.edges.map((e) => [e, l.through])));
  const lacks = (what) => { throw new Error(`the measurement has no size for ${what}: measure again`); };
  return {
    node(key) {
      const m = nodes[key];
      if (!m || !Array.isArray(m.size)) lacks(JSON.stringify(key));
      return { w: m.size[0], h: m.size[1], above: m.above || 0, minW: m.titleWidth || 0, rows: m.rows || {}, level: m.level || null };
    },
    pill(holder, key, row) { return pills.get(pillId(holder, key, row)) || lacks(`the pill for ${JSON.stringify(key)}${row ? `, row ${JSON.stringify(row)}` : ''}`); },
    through: (edge) => one.get(edge),
  };
}

/**
 * What the app wouldn't draw of the document `sides` wrote, with what it wouldn't before (`had`, this function's own answer, or {}): {edges: [[the place of an
 * edge of the document, the app's refusal]], arrows: [the signature of an arrow of the tool's own], rowless: [the key of a thing it makes no pill for a row
 * of]}, and `more`: how many are new, so `sides` has to be worked out again.
 */
export function refusalsFrom(sided, sides, measure, kinds, had) {
  const out = { edges: [], arrows: [], rowless: [], more: 0 }, apart = linkWords(kinds).apart;
  for (const k of ['edges', 'arrows', 'rowless']) out[k].push(...(had[k] || []));
  const byKey = new Map(sided.nodes.map((n) => [n.key, n])), known = new Set(out.arrows), rowless = new Set(out.rowless);
  const boardOf = (key) => { let up = byKey.get(key).in; while (up != null && kinds.get(byKey.get(up).kind).holds !== 'board') up = byKey.get(up).in; return up == null ? 'root' : up; };
  for (const { edge, refused } of (measure && measure.edges) || []) {
    const e = sided.edges[edge], own = sides.edges[edge];
    if (own != null) { out.edges.push([own, refused]); out.more++; continue; }
    const far = farOf(e), said = signature(boardOf(far ? far.near : e.from), e, Object.fromEntries(apart.filter((w) => e.props[w] != null).map((w) => [w, e.props[w]])));
    if (!known.has(said)) { known.add(said); out.arrows.push(said); out.more++; }
  }
  const whole = new Set(((measure && measure.pills) || []).filter((p) => !p.row).map((p) => pillId(p.from, p.target)));
  const rows = new Set(((measure && measure.pills) || []).filter((p) => p.row).map((p) => pillId(p.from, p.target, p.row)));
  for (const e of sided.edges) {
    const far = farOf(e), holder = far && e.place.pill.in;
    if (!holder || !far.row || rowless.has(far.key) || rows.has(pillId(holder, far.key, far.row)) || !whole.has(pillId(holder, far.key))) continue;
    rowless.add(far.key); out.rowless.push(far.key); out.more++;
  }
  return out;
}
