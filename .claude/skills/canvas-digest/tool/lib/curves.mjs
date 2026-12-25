// Arithmetic a search for places can afford millions of times over, the same in every engine: + - * / and Math.sqrt alone (geom.mjs says why).
//
// A level line leaves one side of a shape level and comes in level at another. Whatever is between the two, it is one curve stretched: the cubic from
// (0, 0) to (1, 1) whose handles are half the way across. So how far down it is at any place across, and the other way round, is read off one table,
// and where it goes behind a shape or over another line is worked out without drawing it. A line that leaves the top or the bottom of a shape upright and
// comes in level is a curve stretched too, half the way up and half across its handles, and it and a straight one are read off tables of their own, so
// all are asked alike.

export const FINE = 1024;                                     // steps in the tables
const N = FINE + 1;
/** How far down a line is (0 to 1), by how far across (0 to FINE): a level line's first, then, from `STRAIGHT` on, a straight one's, and those of one that is upright at its left end, or its right. */
export const DOWN = new Float64Array(4 * N);
/** How far across a line is, by how far down. */
export const ACROSS = new Float64Array(4 * N);
export const STRAIGHT = N;
const UPRIGHT = [2 * N, 3 * N];
/** Points along a line, `PIECES` pieces of it: how far across and down a level one is at each, and how much of its two ends and of its middle there is in one that goes round. */
const PIECES = 20, RUN = new Float64Array(PIECES + 1), RISE = new Float64Array(PIECES + 1);
const HEAD = new Float64Array(PIECES + 1), TAIL = new Float64Array(PIECES + 1), BELLY = new Float64Array(PIECES + 1);
/** When a line that goes round is so far down: the t of its cubic, by how far down (0 to FINE). */
const WHEN = new Float64Array(N);
/** How long a level line is, by its box: over its longer side, when the shorter is i/64 of it; first for one wider than tall, then for one taller than wide. */
const LONG = new Float64Array(2 * 66);
/** And one upright at an end, either way. */
const TURNED = new Float64Array(66);

{
  const x = (t) => 1.5 * t * (1 - t) + t * t * t, y = (t) => t * t * (3 - 2 * t);
  for (let i = 0; i < N; i++) DOWN[N + i] = ACROSS[N + i] = i / FINE;
  // both rise all the way, so the t of each is found by halving
  const at = (f, v) => { let lo = 0, hi = 1; for (let k = 0; k < 40; k++) { const m = (lo + hi) / 2; if (f(m) < v) lo = m; else hi = m; } return (lo + hi) / 2; };
  for (let i = 0; i < N; i++) { DOWN[i] = y(at(x, i / FINE)); WHEN[i] = at(y, i / FINE); ACROSS[i] = x(WHEN[i]); }
  DOWN[0] = ACROSS[0] = 0; DOWN[FINE] = ACROSS[FINE] = 1;
  for (let i = 0; i <= PIECES; i++) { const t = i / PIECES, u = 1 - t; RUN[i] = x(t); RISE[i] = y(t); HEAD[i] = u * u * u; TAIL[i] = t * t * t; BELLY[i] = 3 * t * u; }
  const summed = (dx, dy) => { let s = 0; for (let k = 0; k < 64; k++) { const t = (k + 0.5) / 64, u = dx(t), v = dy(t); s += Math.sqrt(u * u + v * v); } return s / 64; };
  const long = (w, h) => summed((t) => w * (1.5 - 3 * t + 3 * t * t), (t) => h * 6 * t * (1 - t));
  for (let i = 0; i < 66; i++) { LONG[i] = long(1, i / 64); LONG[66 + i] = long(i / 64, 1); }
  // upright at (0, 0), level at (1, 1); the other is this one turned about, end for end
  const out = (t) => t * t * (1.5 - t / 2), up = (t) => t * (1.5 - t * t / 2), [left, right] = UPRIGHT;
  for (let i = 0; i < N; i++) { DOWN[left + i] = up(at(out, i / FINE)); ACROSS[left + i] = out(at(up, i / FINE)); }
  for (const T of [DOWN, ACROSS]) { T[left] = 0; T[left + FINE] = 1; for (let i = 0; i < N; i++) T[right + i] = 1 - T[left + FINE - i]; }
  for (let i = 0; i < 66; i++) TURNED[i] = summed((t) => 3 * t - 1.5 * t * t, (t) => (1.5 - 1.5 * t * t) * i / 64);
}

/** How long the level line across a box w wide and h tall is. */
export function levelLength(w, h) {
  if (w < 1e-6) return h;
  const flat = w >= h, q = 64 * (flat ? h / w : w / h), i = q | 0, k = flat ? i : 66 + i;
  return (flat ? w : h) * (LONG[k] + (q - i) * (LONG[k + 1] - LONG[k]));
}

/** How long one that is upright at an end is, across a box w wide and h tall. */
function turnedLength(w, h) {
  const most = w > h ? w : h, q = 64 * (w > h ? h : w) / most, i = q | 0;
  return most * (TURNED[i] + (q - i) * (TURNED[i + 1] - TURNED[i]));
}

/** An arc is reckoned as so many straight pieces. */
export const PARTS = 8;
/** The ends of an arc's pieces, kept in xs and ys from `at` on: it starts at (x, y) and ends (u, v) from there, and its middle is `f` of that way aside, along (-v, u). */
export function pieces(xs, ys, at, x, y, u, v, f) {
  // part of a circle: of radius r, where its ends are 1 apart and its middle is m aside
  const m = f < 0 ? -f : f, r = (0.25 + m * m) / (2 * m), k = f < 0 ? -1 : 1; xs[at] = x; ys[at] = y;
  for (let i = 1; i <= PARTS; i++) { const t = i / PARTS, e = t - 0.5, q = k * (Math.sqrt(r * r - e * e) - r + m); xs[at + i] = x + u * t - v * q; ys[at + i] = y + v * t + u * q; }
}
/** How much, 0 to 1, of a straight piece is inside a box about the origin. */
export function within(ax, ay, bx, by, hw, hh) {
  let t0 = 0, t1 = 1; const u = bx - ax, v = by - ay;
  if (u === 0) { if (ax <= -hw || ax >= hw) return 0; }
  else { let p = (-hw - ax) / u, q = (hw - ax) / u; if (p > q) { const w = p; p = q; q = w; } if (p > t0) t0 = p; if (q < t1) t1 = q; if (t0 >= t1) return 0; }
  if (v === 0) { if (ay <= -hh || ay >= hh) return 0; }
  else { let p = (-hh - ay) / v, q = (hh - ay) / v; if (p > q) { const w = p; p = q; q = w; } if (p > t0) t0 = p; if (q < t1) t1 = q; if (t0 >= t1) return 0; }
  return t1 - t0;
}

// Two links that run on through one thing, the pill of a type say, are one arc to the app (Sources/Arrows/ArrowThrough.swift): by the middles of what they join and of that thing.
/** Tells the two lines that run on through one thing where the other ends (`past`), and which that is (`through`): `hubs`, the thing each of `lines`, from `a` to `b`, runs on through, if any. */
export function halves(lines, hubs) {
  const by = new Map();
  lines.forEach((l, i) => { const hub = hubs[i]; if (hub && (l.a === hub || l.b === hub)) { if (!by.has(hub)) by.set(hub, []); by.get(hub).push(l); } });
  for (const [hub, v] of by) {
    if (v.length !== 2) continue;
    const [p, q] = v.map((l) => (l.a === hub ? l.b : l.a)); if (p === q) continue;
    v[0].past = q; v[1].past = p; for (const l of v) l.through = hub;
  }
}
/** The part of such an arc from (x0, y0) to (x1, y1), its third point at (x2, y2): how far aside its middle is, as `pieces` takes it, away from that point; half of the way at most, a half circle. */
export function aside(x0, y0, x1, y1, x2, y2) {
  const u = x0 - x2, v = y0 - y2, p = x1 - x2, q = y1 - y2, turn = u * q - v * p, all = Math.sqrt((u * u + v * v) * (p * p + q * q)) + u * p + v * q;
  if (turn === 0) return 0;
  const f = turn / (2 * all); return f > 0.5 ? -0.5 : f < -0.5 ? 0.5 : -f;
}
/** How long an arc is whose middle is so far aside, by the way between its ends. */
export const arched = (f) => { const t = 4 * f * f; return (1 + t) / (1 + 0.28 * t); };
/** How round the whole of it is, by the middle of what it runs through and of the two others: 0 where they are on a line, 1 at half a circle, 2 where it comes back to where it began. */
export function curl(x, y, x0, y0, x1, y1) {
  const u = x0 - x, v = y0 - y, p = x1 - x, q = y1 - y, all = Math.sqrt((u * u + v * v) * (p * p + q * q));
  return all > 0 ? 1 + (u * p + v * q) / all : 0;
}
/**
 * What each of its two parts costs for that, as so much more length, by its own length straight: little for a slight bow, so that what they run through stands near the line between the two
 * others.
 */
export const curled = (o) => 2 * o * o;

/** The natural logarithm. */
export function ln(x) {
  let k = 0;
  while (x >= 1.5) { x /= 2; k++; }
  while (x < 0.75) { x *= 2; k--; }
  const z = (x - 1) / (x + 1), q = z * z;
  let s = 0, p = z;
  for (let i = 1; i < 32; i += 2) { s += p / i; p *= q; }
  return 2 * s + k * 0.6931471805599453;
}

/** What a search may still take: -ln of an even chance, by that chance (0 to 4095). */
export const CHANCE = Float64Array.from({ length: 4096 }, (_, i) => -ln((i + 0.5) / 4096));

/** What `n` links between the same two things weigh together: more than one, less than n (n to the 7/8). */
export const together = (n) => (n > 1 ? n / Math.sqrt(Math.sqrt(Math.sqrt(n))) : 1);

/** Numbers from 0 up to 1 that look random and are the same every time, by a seed. */
export function random(seed) {
  let s = seed | 0;
  return () => { s = (s + 0x6d2b79f5) | 0; let t = Math.imul(s ^ (s >>> 15), 1 | s); t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t; return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
}

/** The factor that brings `from` down to `to` in 2^k even steps. */
export function cooling(from, to, k) { let f = to / from; for (let i = 0; i < k; i++) f = Math.sqrt(f); return f; }

/**
 * Room for `n` lines, each by its number: `run`, `turn`, `level`, `direct` and `arc` put one there, the rest ask of it. And for `m` of them cut in pieces (`trace`), to ask how far one runs
 * `along` another.
 * A line goes all the way across, from its left end to its right one, by the table at `table`; or it goes round one side of two things one over the other, as far out as `out`; or, where
 * there may be `arcs`, it is part of one, in straight pieces, and only `inside` may be asked of it.
 */
export function strokes(n, m = 0, arcs = false) {
  const round = new Uint8Array(n), table = new Int32Array(n), out = new Float64Array(n);
  const lx = new Float64Array(n), ly = new Float64Array(n), rx = new Float64Array(n), ry = new Float64Array(n);
  const dx = new Float64Array(n), dy = new Float64Array(n), ix = new Float64Array(n), iy = new Float64Array(n);
  const left = new Float64Array(n), right = new Float64Array(n), top = new Float64Array(n), foot = new Float64Array(n), x0s = new Float64Array(n), x1s = new Float64Array(n);

  /** Line g all the way across, from one end to the other, level or straight. */
  const run = (g, t, x0, y0, x1, y1) => {
    if (x0 > x1) { let s = x0; x0 = x1; x1 = s; s = y0; y0 = y1; y1 = s; }
    const w = x1 - x0 > 1 ? x1 - x0 : 1, h = y1 - y0 > 1 || y0 - y1 > 1 ? y1 - y0 : 1;
    round[g] = 0; table[g] = t; lx[g] = x0; ly[g] = y0; rx[g] = x0 + w; ry[g] = y1; dx[g] = w / FINE; dy[g] = h; ix[g] = FINE / w; iy[g] = FINE / h;
    left[g] = x0; right[g] = x0 + w; if (y0 < y1) { top[g] = y0; foot[g] = y1; } else { top[g] = y1; foot[g] = y0; }
  };
  /** Line g round one side. */
  const turn = (g, x0, y0, x1, y1, o) => {
    round[g] = 1; lx[g] = Infinity; rx[g] = -Infinity; x0s[g] = x0; ly[g] = y0; x1s[g] = x1; ry[g] = y1; out[g] = o;
    if (o > x0) { left[g] = x0 < x1 ? x0 : x1; right[g] = o; } else { left[g] = o; right[g] = x0 > x1 ? x0 : x1; }
    if (y0 < y1) { top[g] = y0; foot[g] = y1; } else { top[g] = y1; foot[g] = y0; }
  };
  /**
   * Line g as the app draws a link level: out of a side level and in at a side level, the facing ones, or both right ones where one thing is over the other. An end at a thing with no height
   * of its own for one (`ah`, `bh`: how high it is, the middle of it at ya or yb; else 0) is at the side that the line from its middle crosses, so at the middle of its top or its bottom where
   * the other end is far above or below. Gives its length, and more for a steep one.
   */
  const level = (g, a0, a1, ya, ah, b0, b1, yb, bh) => {
    const v = ya < yb ? yb - ya : ya - yb;
    let u, isBack = false;
    if (a1 <= b0) u = b0 - a1;
    else if (b1 <= a0) { u = a0 - b1; isBack = true; let s = a0; a0 = b0; b0 = s; s = a1; a1 = b1; b1 = s; s = ya; ya = yb; yb = s; s = ah; ah = bh; bh = s; }   // from the left one to the right one
    else {
      u = a1 < b1 ? b1 - a1 : a1 - b1;
      const c = Math.sqrt(u) * 6.25, o = (a1 > b1 ? a1 : b1) + 0.75 * (c > 24 ? c : 24) * (u > 40 ? 0.6 : 1);
      turn(g, a1, ya, b1, yb, o);
      return v + 0.7 * (o - a1 + o - b1) + (v > 1.2 * u ? v - 1.2 * u : 0);
    }
    const p = (a0 + a1) / 2, q = (b0 + b1) / 2, steep = v > 1.2 * u ? v - 1.2 * u : 0, down = ya < yb ? 0.5 : -0.5;
    // that line goes to the middle of the other thing from where the link starts, and to the side it leaves by from where it ends
    if (ah > 0 && v * (a1 - a0) > ((isBack ? b0 : q) - p) * ah) { run(g, UPRIGHT[0], p, ya + down * ah, b0, yb); return turnedLength(b0 - p, v - ah / 2) + steep; }
    if (bh > 0 && v * (b1 - b0) > (q - (isBack ? p : a1)) * bh) { run(g, UPRIGHT[1], a1, ya, q, yb - down * bh); return turnedLength(q - a1, v - bh / 2) + steep; }
    run(g, 0, a1, ya, b0, yb);
    return levelLength(u, v) + steep;
  };
  /** Line g as the app draws a link between two whole things: from middle to middle, cut at their edges. The same answer. */
  const direct = (g, a0, a1, ya, ah, b0, b1, yb, bh) => {
    const p = (a0 + a1) / 2, q = (b0 + b1) / 2, u = q - p, v = yb - ya, uu = u < 0 ? -u : u, vv = v < 0 ? -v : v;
    let s = 0.5, t = 0.5;
    if (uu > 0) { s = Math.min(s, (a1 - a0) / 2 / uu); t = Math.min(t, (b1 - b0) / 2 / uu); }
    if (vv > 0) { s = Math.min(s, ah / 2 / vv); t = Math.min(t, bh / 2 / vv); }
    run(g, STRAIGHT, p + u * s, ya + v * s, q - u * t, yb - v * t);
    return (Math.sqrt(uu * uu + vv * vv) + (vv > 1.2 * uu ? vv - 1.2 * uu : 0)) * (1 - s - t);
  };
  const bx = new Float64Array(arcs ? n * (PARTS + 1) : 0), by = new Float64Array(bx.length);
  /**
   * Line g, which `direct` put there, as its part of one arc with another line, that ends at (x2, y2): from (x, y) to (z, w), the middles of what it joins. They meet at its end (`over`), or its
   * start. Gives what it costs by its length straight, longer and for how round it is; and that.
   */
  const arc = (g, x, y, z, w, x2, y2, over) => {
    const f = aside(x, y, z, w, x2, y2);
    if (f !== 0) {
      const at = g * (PARTS + 1); let x0 = x, x1 = x, y0 = y, y1 = y; pieces(bx, by, at, x, y, z - x, w - y, f); round[g] = 2;
      for (let i = at + 1; i <= at + PARTS; i++) { if (bx[i] < x0) x0 = bx[i]; if (bx[i] > x1) x1 = bx[i]; if (by[i] < y0) y0 = by[i]; if (by[i] > y1) y1 = by[i]; }
      left[g] = x0; right[g] = x1; top[g] = y0; foot[g] = y1;
    }
    const o = over ? curl(z, w, x, y, x2, y2) : curl(x, y, z, w, x2, y2); return [arched(f) + curled(o), o];
  };
  /** How much of line g is inside a box its bounds meet. */
  const inside = (g, x0, y0, x1, y1) => {
    if (round[g] === 2) {
      const x = (x0 + x1) / 2, y = (y0 + y1) / 2, w = (x1 - x0) / 2, h = (y1 - y0) / 2; let s = 0;
      for (let i = g * (PARTS + 1), e = i + PARTS; i < e; i++) {
        const p = bx[i] - x, q = by[i] - y, u = bx[i + 1] - x, v = by[i + 1] - y, k = within(p, q, u, v, w, h);
        if (k > 0) s += k * Math.sqrt((u - p) * (u - p) + (v - q) * (v - q));
      }
      return s;
    }
    if (round[g]) {
      const o = out[g]; let s = 0;
      if (o > x0 && o < x1) s += (foot[g] < y1 ? foot[g] : y1) - (top[g] > y0 ? top[g] : y0);
      for (let e = 0; e < 2; e++) {
        const y = e ? ry[g] : ly[g]; if (y <= y0 || y >= y1) continue;
        const x = e ? x1s[g] : x0s[g], p = x < o ? x : o, q = x < o ? o : x, w = (q < x1 ? q : x1) - (p > x0 ? p : x0); if (w > 0) s += w;
      }
      return s > 0 ? s : 0;
    }
    const t = table[g], j = iy[g];
    let a = (x0 - lx[g]) * ix[g], b = (x1 - lx[g]) * ix[g], v0 = (y0 - ly[g]) * j, v1 = (y1 - ly[g]) * j;
    if (a < 0) a = 0; if (b > FINE) b = FINE;
    if (j < 0) { const s = v0; v0 = v1; v1 = s; }
    let p = DOWN[t + (a | 0)] * FINE, q = DOWN[t + (b | 0)] * FINE;
    if (v0 > p) { p = v0; if (p >= q) return 0; a = ACROSS[t + (p | 0)] * FINE; }
    if (v1 < q) { q = v1; if (p >= q) return 0; b = ACROSS[t + (q | 0)] * FINE; }
    const u = (b - a) * dx[g], v = (q - p) * dy[g] / FINE;
    return Math.sqrt(u * u + v * v);
  };
  const height = (g, x) => { const u = (x - lx[g]) * ix[g]; return ly[g] + dy[g] * DOWN[table[g] + ((u < FINE ? u : FINE) | 0)]; };
  const loop = (g, h) => {                                        // g goes round, h across
    const o = out[g];
    if (o > lx[h] && o < rx[h]) { const y = height(h, o); if (y > top[g] && y < foot[g]) return true; }
    for (let e = 0; e < 2; e++) {
      const x = e ? x1s[g] : x0s[g], y = e ? ry[g] : ly[g];
      let p = x < o ? x : o, q = x < o ? o : x; if (p < lx[h]) p = lx[h]; if (q > rx[h]) q = rx[h];
      if (p < q && (height(h, p) - y) * (height(h, q) - y) < 0) return true;
    }
    return false;
  };
  const hook = (g, h) => {                                        // the upright part of g, and h's two level ones
    const o = out[g], p = out[h];
    for (let e = 0; e < 2; e++) { const x = e ? x1s[h] : x0s[h], y = e ? ry[h] : ly[h]; if (y > top[g] && y < foot[g] && (o - x) * (o - p) < 0) return true; }
    return false;
  };
  /** Whether two lines cross, whose bounds meet. */
  const meet = (g, h) => {
    if (round[g] || round[h]) return round[g] ? (round[h] ? hook(g, h) || hook(h, g) : loop(g, h)) : loop(h, g);
    const x0 = lx[g] > lx[h] ? lx[g] : lx[h], x1 = rx[g] < rx[h] ? rx[g] : rx[h];
    return x0 < x1 && (height(g, x0) - height(h, x0)) * (height(g, x1) - height(h, x1)) < 0;
  };
  const px = new Float64Array(m * PIECES), py = new Float64Array(m * PIECES), long = new Float64Array(m * PIECES);
  /** How far out the handles of line g are, which goes round: so that its middle is at `out`. */
  const handles = (g) => (8 * out[g] - x0s[g] - x1s[g]) / 6;
  /** Line g cut in pieces, kept at s: the middle of each and how long it is, which is nothing within `edge` of an end. */
  const trace = (g, s, edge) => {
    const at = s * PIECES, w = rx[g] - lx[g], h = ry[g] - ly[g], o = round[g] ? handles(g) : 0; let x = round[g] ? x0s[g] : lx[g], y = ly[g];
    for (let i = 0; i < PIECES; i++) {
      const p = x, q = y, k = i + 1;
      if (round[g]) { x = x0s[g] * HEAD[k] + x1s[g] * TAIL[k] + o * BELLY[k]; y = ly[g] + h * RISE[k]; }
      else { const f = table[g] === STRAIGHT; x = lx[g] + w * (f ? k / PIECES : RUN[k]); y = ly[g] + h * (f ? k / PIECES : RISE[k]); }
      px[at + i] = (p + x) / 2; py[at + i] = (q + y) / 2; long[at + i] = Math.sqrt((x - p) * (x - p) + (y - q) * (y - q));
    }
    for (let i = 0, d = 0; i < PIECES && (d += long[at + i]) < edge; i++) long[at + i] = 0;
    for (let i = PIECES - 1, d = 0; i >= 0 && (d += long[at + i]) < edge; i--) long[at + i] = 0;
  };
  const retrace = (from, to) => { for (let i = 0, p = from * PIECES, q = to * PIECES; i < PIECES; i++, p++, q++) { px[q] = px[p]; py[q] = py[p]; long[q] = long[p]; } };
  /** How much of the line cut in pieces at s has line h no further than `d` from it, both across and down. */
  const along = (s, h, d) => {
    const x0 = left[h] - d, x1 = right[h] + d, y0 = top[h], y1 = foot[h], bow = round[h], o = bow ? handles(h) : 0, v = FINE / Math.max(1, y1 - y0); let sum = 0;
    for (let i = s * PIECES, n = i + PIECES; i < n; i++) {
      const x = px[i], y = py[i]; if (long[i] === 0 || x < x0 || x > x1 || y < y0 - d || y > y1 + d) continue;
      let p, q;                                                   // the line's way there, on past `d` to both sides: across for one that goes round, down for the rest
      if (bow) {
        const a = y - d > y0 ? (y - d - y0) * v : 0, b = y + d < y1 ? (y + d - y0) * v : FINE, on = ly[h] < ry[h];
        const at = (k) => { const t = WHEN[(on ? k : FINE - k) | 0], u = 1 - t; return x0s[h] * u * u * u + x1s[h] * t * t * t + 3 * o * t * u; };
        p = at(a) - x; q = at(b) - x;
      } else { p = height(h, x - d > lx[h] ? x - d : lx[h]) - y; q = height(h, x + d) - y; }
      if ((p < d || q < d) && (p > -d || q > -d)) sum += long[i];
    }
    return sum;
  };
  /** Line `from` put at `to` too. */
  const copy = (from, to) => {
    round[to] = round[from]; table[to] = table[from]; out[to] = out[from]; lx[to] = lx[from]; ly[to] = ly[from]; rx[to] = rx[from]; ry[to] = ry[from]; x0s[to] = x0s[from]; x1s[to] = x1s[from];
    dx[to] = dx[from]; dy[to] = dy[from]; ix[to] = ix[from]; iy[to] = iy[from]; left[to] = left[from]; right[to] = right[from]; top[to] = top[from]; foot[to] = foot[from];
    if (round[from] === 2) for (let i = 0, p = from * (PARTS + 1), q = to * (PARTS + 1); i <= PARTS; i++, p++, q++) { bx[q] = bx[p]; by[q] = by[p]; }
  };
  return { run, turn, level, direct, arc, inside, meet, copy, trace, retrace, along, left, right, top, foot, round, table, lx, ly, rx, dy, ix };
}
