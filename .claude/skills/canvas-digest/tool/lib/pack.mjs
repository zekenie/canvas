// What a frame holds put in columns: by which way its lines leave before anything stands, and by where they go once it does.
import { CHANCE, cooling, random, strokes, together } from './curves.mjs';

export const EDGE = 40, FOOT = 36, BETWEEN = 110;    // room beside and under what a frame holds, and between two columns
export const LEAST = 8;                              // the least room there is, in a frame that has its size, round what is put in it
const BLANK = 16, GROWN = 40;                        // what empty room in a frame costs, by its area over 100; and room beyond the box it is to keep to
const NAME = 27, BESIDE = 4;                         // the name over a card, and a hair at its sides, hide a line too
const BACK = 700, UP = 500, ROUND = 12000;           // for a line that goes right to left, or down or up in a column; more for up; and for one that is part of an arc past half a circle
const PLENTY = 1e7;                                  // so many looks at a line and a card are what a search may take
const FEWER = 1e7;                                   // for a way with fewer columns than were asked for

/** Whether a thing (`at`, `w` and `h` as the file has it) is there still, in its box. */
export const stayed = (t, { x, y, w, h }) => !!t.at && !t.grew && Math.abs(x - t.at[0]) + Math.abs(y - t.at[1]) <= 1 && w <= t.w + 1 && h <= t.h + 1;
/**
 * How large a frame that has its size, `t`, is round what it holds now, [thing, box] each: {w, h}. It is as it was round what stayed, however near its edges, and while the rest leaves
 * it a little room; else it has all the room round it that a new one has, so that it grows once.
 */
export function grown(t, kids) {
  const long = (i, k, room) => { const ends = kids.map(([o, b]) => [b[i] + b[k], stayed(o, b)]); return ends.some(([end, isStill]) => end > t[k] + (isStill ? 1 : -LEAST)) ? Math.max(...ends.map((e) => e[0])) + room : t[k]; };
  return { w: long('x', 'w', EDGE), h: long('y', 'h', FOOT) };
}

/** Cards put down as `order` says, by their numbers, and n or more for a new column: where each goes, kept in X and Y; gives how wide and how tall a frame round them is. */
export function lay(cards, order, wide, X, Y) {
  const n = cards.length; let x = EDGE, y = 0, most = 0, h = 0;
  for (let q = 0; q < order.length; q++) {
    const i = order[q];
    if (i >= n) { if (y) { x += most + BETWEEN; y = 0; most = 0; } continue; }
    const c = cards[i]; y += c.up; X[i] = x; Y[i] = y; y += c.h; if (c.w > most) most = c.w; if (y > h) h = y;
  }
  return [Math.max(y ? x + most + EDGE : x - BETWEEN + EDGE, wide), h + FOOT];
}

/**
 * cards: [{w, h, up}], `up` the room its name takes over it. lines: [{a, ax0, ax1, ay, b, bx0, bx1, by, ah, bh, straight, n, past}] between two of them, each end by its box from its card's corner,
 * `ah` and `bh` how high it is, but 0 where a level one comes in at a height of its own; `past`: {i, x, y, over}, where it is part of one arc with another, that one's other end, from the corner of card i, and `over`, whether they meet at this one's end, not its start.
 * rays: [{i, x0, x1, y, h, out, n, to}]: a line that leaves card i, at the right (`out`) or the left; `to`: {x0, x1, y, h}, where its other end stands from the frame's corner, once that is
 * known; `h` as `ah`.
 * wide: the least the frame may be.
 * how: {columns}: the best way there is in so many; {from, box}: the best near one it has, `from`, that grows beyond `box`, [w, h], only for much; {from, still}: that one as it is.
 * Gives {columns, w, h, cost, price}: how bad it is, and what of that its lines are, those between its cards and those that go behind one on their way out.
 */
export function pack(cards, lines, rays, wide, { columns, from, box, still }) {
  const n = cards.length, COLUMNS = columns || from.reduce((s, i) => s + (i >= n), 1), X = new Float64Array(n), Y = new Float64Array(n);
  const W = Float64Array.from(cards, (c) => c.w), H = Float64Array.from(cards, (c) => c.h), U = Float64Array.from(cards, (c) => c.up), area = cards.reduce((s, c) => s + c.w * c.h, 0);
  const { level, direct, arc, inside, left, right, top, foot } = strokes(1, 0, lines.some((l) => l.past)), heavy = lines.map((l) => together(l.n)), rayHeavy = rays.map((l) => together(l.n));
  let w = 0, h = 0;
  const hidden = (a, b) => {
    let s = 0;
    for (let k = 0; k < n; k++) {
      if (k === a || k === b || left[0] >= X[k] + W[k] + BESIDE || right[0] <= X[k] - BESIDE || top[0] >= Y[k] + H[k] || foot[0] <= Y[k] - NAME) continue;
      s += inside(0, X[k] - BESIDE, Y[k] - NAME, X[k] + W[k] + BESIDE, Y[k] + H[k]);
    }
    return s;
  };
  /** What the lines between two of the cards cost as these stand. */
  const own = () => {
    let e = 0;
    for (let q = 0; q < lines.length; q++) {
      const l = lines[q], xa = X[l.a], ya = Y[l.a], xb = X[l.b], yb = Y[l.b], p = l.past;
      let long = (l.straight ? direct : level)(0, xa + l.ax0, xa + l.ax1, ya + l.ay, l.ah, xb + l.bx0, xb + l.bx1, yb + l.by, l.bh);
      if (p) {
        const [longer, o] = arc(0, xa + (l.ax0 + l.ax1) / 2, ya + l.ay, xb + (l.bx0 + l.bx1) / 2, yb + l.by, X[p.i] + p.x, Y[p.i] + p.y, p.over);
        long = long * longer + (o > 1 ? ROUND * (o - 0.5) : 0);
      }
      e += heavy[q] * (long + 5 * hidden(l.a, l.b) + (xb < xa + W[l.a] ? BACK + (yb < ya && xa < xb + W[l.b] ? UP : 0) : 0));
    }
    return e;
  };
  /** How much of a line that leaves a card goes behind others, were it to leave level. */
  const under = (l) => {
    const x = X[l.i], y = Y[l.i] + l.y; let s = 0;
    for (let k = 0; k < n; k++) if ((l.out ? X[k] > x + 1 : X[k] < x - 1) && y > Y[k] - NAME && y < Y[k] + H[k]) s += W[k];
    return s;
  };
  const cost = (order) => {
    [w, h] = lay(cards, order, wide, X, Y);
    let e = own() + BLANK * (w * h - area) / 100 + 900 * Math.max(0, Math.max(w / h, h / w) - 2.2);
    for (let q = 0; q < rays.length; q++) {
      const l = rays[q], t = l.to, x0 = X[l.i] + l.x0, x1 = X[l.i] + l.x1, y = Y[l.i] + l.y;
      e += rayHeavy[q] * (t ? (l.out ? level(0, x0, x1, y, l.h, t.x0, t.x1, t.y, t.h) : level(0, t.x0, t.x1, t.y, t.h, x0, x1, y, l.h)) + 4 * hidden(l.i, -1) : 0.6 * (l.out ? w - x1 : x0) + under(l));
    }
    return box ? e + GROWN * (Math.max(0, w - box[0]) * h + Math.max(0, h - box[1]) * w) / 100 : e;
  };
  const done = (order) => ({ columns: order.slice(), cost: cost(order), price: own() + rays.reduce((s, l, q) => s + 4 * rayHeavy[q] * under(l), 0), w, h });
  if (still || n < 2) return done(from || [0]);

  /** Whether an order has as many columns as were asked for. */
  const full = (order) => { let k = 0, any = false; for (const i of order) if (i >= n) any = false; else if (!any) { any = true; k++; } return k === COLUMNS; };
  let best = null, least = Infinity;
  const look = (order) => { const e = cost(order) + (from || full(order) ? 0 : FEWER); if (e < least - 1e-6) { least = e; best = order.slice(); } return e; };
  if (n <= 4) {                                      // every way there is
    const order = [], used = new Uint8Array(n);
    const go = (count, k) => {
      if (count === n) { if (from || k === COLUMNS) look(order); return; }
      for (let i = 0; i < n; i++) if (!used[i]) {
        used[i] = 1; order.push(i); go(count + 1, k); order.pop();
        if (count && k < COLUMNS) { order.push(n, i); go(count + 1, k + 1); order.pop(); order.pop(); }
        used[i] = 0;
      }
    };
    go(0, 1);
    return done(best);
  }
  if (from) look(from);
  else {
    // in their order, down columns as tall as each other, or along rows; and a column by how far down the lines each is
    const tall = cards.reduce((s, c) => s + c.h + c.up, 0) / COLUMNS, depth = new Int32Array(n), sets = [0, 1, 2].map(() => Array.from({ length: COLUMNS }, () => [])); let y = 0, k = 0;
    for (let t = 1; t < COLUMNS; t++) for (const l of lines) if (depth[l.b] < depth[l.a] + 1 && depth[l.a] < COLUMNS - 1) depth[l.b] = depth[l.a] + 1;
    for (let i = 0; i < n; i++) {
      if (y && y + (H[i] + U[i]) / 2 > tall && k < COLUMNS - 1) { k++; y = 0; }
      y += H[i] + U[i]; sets[0][k].push(i); sets[1][i % COLUMNS].push(i); sets[2][depth[i]].push(i);
    }
    for (const v of sets) look(v.flatMap((c, i) => (i ? [n + i - 1, ...c] : c)));
  }
  // then moved about, a card or a break between two columns at a time
  const r = random(7 + n), order = best.slice(), size = order.length, hot = from ? 800 : 2500, cool = cooling(hot, from ? 5 : 15, 6);
  const steps = Math.min((from ? 150 : 400) * Math.min(n, 14), PLENTY / (n * Math.max(1, lines.length + rays.length)));
  const swap = (p, q) => { const v = order[p]; order[p] = order[q]; order[q] = v; };
  const shift = (p, q) => { const v = order[p], by = p < q ? 1 : -1; for (let k = p; k !== q; k += by) order[k] = order[k + by]; order[q] = v; };
  let e = least, heat = hot;
  for (let c = 0; c < 64; c++, heat *= cool) for (let s = Math.ceil(steps / 64); s > 0; s--) {
    const p = (r() * size) | 0, q = (r() * size) | 0, move = r() < 0.4 ? swap : shift;
    if (p === q || (order[p] >= n && order[q] >= n)) continue;
    move(p, q);
    const now = look(order);
    if (now <= e + heat * CHANCE[(r() * 4096) | 0]) e = now; else move(q, p);
  }
  return done(best);
}
