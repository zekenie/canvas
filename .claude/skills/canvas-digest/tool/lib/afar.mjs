// A board seen from afar, as the app draws it (Sources/Arrows/ArrowLines.swift): one line for each two of its blocks, however many links are between them, and lines that meet one side of a
// block sharing it.
import { STRAIGHT, levelLength, ln, together } from './curves.mjs';

const GAP = 24;                    // how far apart two blocks stand, on the screen, for a line to leave one's side for the other's
const CORNER = 0.1;                // the part of a side, at either end of it, that no line meets it in
const ROOM = 3, SPREAD = 2.5;      // what a line asks of a side beside its own width, on the screen; and how much more than they ask the lines that share a side are given
const OUT = [16, 60], REACH = 0.15; // how far out a line goes that comes back to the side it left by: the least and the most, and by the way down
const WIDE = [0.8, 0.55, 6];       // how wide a line is: for one link, more each time there are twice as many, and the most
/** The side of each of its two blocks a line meets, by the way it takes: 0 left, 1 right, 2 top, 3 bottom. */
const MEETS = [[1, 0], [0, 1], [0, 0], [1, 1], [3, 2], [2, 3]];

/**
 * The lines as they are seen from afar, one for each two blocks, the way most of its links go; each near line and each of these given its weight: together, the far ones weigh what the near
 * ones do.
 */
export function pairs(blocks, near) {
  const by = new Map(), N = blocks.length; let sum = 0;
  for (const l of near) {
    l.weight = together(l.n); sum += l.weight;
    const turn = l.b < l.a, k = turn ? l.b * N + l.a : l.a * N + l.b;
    if (!by.has(k)) by.set(k, { p: turn ? l.b : l.a, q: turn ? l.a : l.b, on: 0, back: 0, free: true });
    const e = by.get(k);
    if (turn) e.back += l.n; else e.on += l.n;
    if (!l.free) e.free = false;
  }
  const wideFor = (n) => Math.min(WIDE[2], WIDE[0] + WIDE[1] * ln(n) / 0.6931471805599453);
  const far = [...by.values()].map(({ p, q, on, back, free }) => ({ a: on >= back ? p : q, b: on >= back ? q : p, free, n: on + back, wide: wideFor(on + back) }));
  const wide = far.reduce((s, l) => s + l.wide, 0);
  for (const l of far) l.weight = sum / wide * l.wide;
  return far;
}

/**
 * The lines `far` as they are drawn between their blocks, which stand from X, Y to X1, Y1, seen at `zoom`; `pen` is what they are put down with (`strokes`).
 * `divide()`: shares each side out as the blocks stand now. The lines that meet it are put together, in the order of what they lead to and in the middle of that, each with as much of the
 *   side as it is wide. That is kept so that an end follows what its own line leads to until the side is shared out again, the other lines at it standing.
 * `lay(f, g)`: puts line f down at the pen's g, and gives its length, more for a steep one.
 */
export function courses(far, zoom, pen, X, Y, X1, Y1) {
  const FAR = far.length, A = Int32Array.from(far, (l) => l.a), B = Int32Array.from(far, (l) => l.b), gap = GAP / zoom, least = OUT[0] / zoom, most = OUT[1] / zoom, { run, turn } = pen;
  // an end is `by` times what its line leads to, and `from`; no nearer the corners than `before` and `after`: four numbers for a's end and four for b's, a row a line, and a last row
  // for a line that has its sides to itself, as one has that has come to take another way (`ways`) since the sides were shared out
  const kept = new Float64Array(8 * FAR + 8), ways = new Int8Array(FAR).fill(-1), ends = Array.from(X, () => []);
  kept[8 * FAR + 1] = kept[8 * FAR + 5] = 1;
  far.forEach((l, f) => { ends[l.a].push({ f, e: 0, to: l.b }); ends[l.b].push({ f, e: 1, to: l.a }); });
  /**
   * The way a line takes: 0, out of a's right side and in at b's left; 1, the other way round; 2, both left ones, round what is between the two where one is over the other, and 3, both right
   * ones; 4, straight down, and 5, up.
   */
  const facing = (a, b) => {
    const on = X[b] - X1[a], back = X[a] - X1[b], under = Y[b] - Y1[a], over = Y[a] - Y1[b], across = on > back ? on : back, down = under > over ? under : over;
    if (across >= gap || (across > down && across >= gap / 2)) return on > back ? 0 : 1;
    if (down > gap) { const p = X[a] - X[b], q = X1[a] - X1[b]; return (p < 0 ? -p : p) <= (q < 0 ? -q : q) ? 2 : 3; }
    return Y[a] + Y1[a] <= Y[b] + Y1[b] ? 4 : 5;
  };
  const divide = () => {
    for (let f = 0; f < FAR; f++) ways[f] = facing(A[f], B[f]);
    ends.forEach((list, i) => {
      const met = [[], [], [], []];
      for (const { f, e, to } of list) { const s = MEETS[ways[f]][e]; met[s].push({ at: 8 * f + 4 * e, f, toward: s < 2 ? (Y[to] + Y1[to]) / 2 : (X[to] + X1[to]) / 2, wide: far[f].wide + ROOM }); }
      met.forEach((v, s) => {
        v.sort((p, q) => p.toward - q.toward || p.wide - q.wide || p.f - q.f);
        const asked = v.reduce((t, x) => t + x.wide, 0), sum = v.reduce((t, x) => t + x.toward * x.wide, 0);
        const given = Math.min((1 - 2 * CORNER) * (s < 2 ? Y1[i] - Y[i] : X1[i] - X[i]), asked * SPREAD / zoom); let on = 0;
        for (const { at, toward, wide } of v) {
          const part = wide / asked * given, before = on + part / 2; on += part;
          kept[at] = (sum - toward * wide) / asked - given / 2 + before; kept[at + 1] = wide / asked; kept[at + 2] = before; kept[at + 3] = given - before;
        }
      });
    });
  };
  /** Where an end is on a side from p to q, when the middle of what its line leads to is at `toward`. */
  const end = (at, toward, p, q) => { const k = (q - p) * CORNER, v = kept[at] + kept[at + 1] * toward, lo = p + k + kept[at + 2], hi = q - k - kept[at + 3]; return v < lo ? lo : v > hi ? hi : v; };
  const lay = (f, g) => {
    const a = A[f], b = B[f], way = facing(a, b), at = way === ways[f] ? 8 * f : 8 * FAR, a0 = X[a], a1 = X1[a], b0 = X[b], b1 = X1[b], p0 = Y[a], p1 = Y1[a], q0 = Y[b], q1 = Y1[b];
    if (way > 3) {
      const x0 = end(at, (b0 + b1) / 2, a0, a1), x1 = end(at + 4, (a0 + a1) / 2, b0, b1), y0 = way === 4 ? p1 : p0, y1 = way === 4 ? q0 : q1, u = x1 - x0, v = y1 - y0;
      run(g, STRAIGHT, x0, y0, x1, y1); return Math.sqrt(u * u + v * v);
    }
    const ya = end(at, (q0 + q1) / 2, p0, p1), yb = end(at + 4, (p0 + p1) / 2, q0, q1), v = ya < yb ? yb - ya : ya - yb;
    if (way < 2) {
      if (way === 0) run(g, 0, a1, ya, b0, yb); else run(g, 0, b1, yb, a0, ya);
      const u = way === 0 ? b0 - a1 : a0 - b1; return levelLength(u, v) + (v > 1.2 * u ? v - 1.2 * u : 0);
    }
    const reach = v * REACH, c = 0.75 * (reach < least ? least : reach > most ? most : reach), x0 = way === 2 ? a0 : a1, x1 = way === 2 ? b0 : b1;
    const o = way === 2 ? (x0 < x1 ? x0 : x1) - c : (x0 > x1 ? x0 : x1) + c;
    turn(g, x0, ya, x1, yb, o); return 2 * v + 0.7 * (way === 2 ? x0 - o + x1 - o : o - x0 + o - x1);
  };
  return { divide, lay };
}
