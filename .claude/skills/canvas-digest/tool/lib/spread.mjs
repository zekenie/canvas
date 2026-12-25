// A map's cards (bands.mjs), moved about in their bands until the arrows between their middles run down, are short, pass behind no card and cross little.
import { CHANCE, PARTS as S, arched, aside, cooling, curl, curled, pieces, random, within } from './curves.mjs';

// Prices, as so much length, in units of a small card's size.
const UP = 1100, UPWARD = 5, LEVEL = 420;                    // an arrow that goes up, and each unit of it; one that runs level, less the nearer it comes to the drop it should have
const SLOPE = 2.4, SLOPED = 0.6, FAR = 0.0006;               // each unit across beyond so much of the way down; each unit of length squared
const STRIKE = 1500, STRUCK = 2.5, NEAR = 22, NEARLY = 14;   // an arrow behind a card it isn't about, and each unit of it; one nearer to a card than this, each unit
const CROSS = 60, SHARP = 0.99619469809, SHARPLY = 160;      // two arrows that cross; two at one card less than 5 degrees apart
const EVEN = 70, TIDY = 140, MISS = 90, BESIDE = 260;        // what a strong arrow gains by being upright; two neighbors that miss a common row or column by less than this
const ON = 4000, ONTO = 30;                                  // a card too near another, and each unit
const UNDER = 1000, REACH = 70, ASIDE = 20;                  // a band's own arrow that meets its edge right by a card of the band, as if it were that card's: so near under or over it, and beside it
const BOW = 110, BOWED = 0.5, OUT = 5000;                    // an arrow that bows, and each unit of how far; one that leaves the page
const BENDS = [0.04, 0.07, 0.1, 0.14, 0.18, 0.23].flatMap((f) => [f, -f]), MOST = 300;   // how far one bows, to either side: these parts of its length, and no farther than this
const P = S + 1;                                             // the ends of a bowed arrow's pieces

/** Which side of a line a point is on. */
const side = (ax, ay, bx, by, cx, cy) => (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);

/**
 * The cards of a map, the bands an arrow may start or end at, and the arrows, with what each costs where it stands: numbers in typed arrays.
 * cards: [{w, h, up}] by their number, the bands after them: [{x, y, w, h}], which stay. `up`: the room over a card. `padX`: the room beside one.
 * lines: [{a, b, weight, over, cross, drop, free, tie, past, through}]: what a unit of it costs, its being behind a card, its crossings; the way down it should have; `free`:
 * it may go up; `tie`: it is no arrow, and only keeps two cards near, the first on the left; `past`: it runs on through one of its two ends, `through`, to this card or band, and is
 * drawn as its part of one arc. page: {x0, x1, y0, y1}, where a bow must stay.
 */
export function map(cards, bands, lines, padX, page) {
  const N = cards.length, T = N + bands.length, M = lines.length, two = 2 * M, reals = (f) => Float64Array.from(lines, f);
  const X = new Float64Array(T), Y = new Float64Array(T), HW = new Float64Array(T), HH = new Float64Array(T), UPS = new Float64Array(T);
  cards.forEach((c, i) => { HW[i] = c.w / 2; HH[i] = c.h / 2; UPS[i] = c.up; });
  bands.forEach((b, i) => { X[N + i] = b.x + b.w / 2; Y[N + i] = b.y + b.h / 2; HW[N + i] = b.w / 2; HH[N + i] = b.h / 2; });
  const A = Int32Array.from(lines, (l) => l.a), B = Int32Array.from(lines, (l) => l.b), past = Int32Array.from(lines, (l) => l.past ?? -1);
  const free = Uint8Array.from(lines, (l) => (l.free ? 1 : 0)), tie = Uint8Array.from(lines, (l) => (l.tie ? 1 : 0));
  const W = reals((l) => l.weight), WO = reals((l) => l.over), WC = reals((l) => l.cross), D = reals((l) => l.drop);
  // an arrow's shape as it is, at l, and as it would be, at M + l: its pieces' ends, its bounds, its way and one over its length; `bend`, the part of its length it bows by
  const px = new Float64Array(two * P), py = new Float64Array(two * P), left = new Float64Array(two), right = new Float64Array(two), top = new Float64Array(two), foot = new Float64Array(two);
  const bend = new Float64Array(two), dx = new Float64Array(two), dy = new Float64Array(two), il = new Float64Array(two);

  /** How round the arc is that arrow l is part of. */
  const round = (l) => { const hub = lines[l].through, end = hub === A[l] ? B[l] : A[l], on = past[l]; return curl(X[hub], Y[hub], X[end], Y[end], X[on], Y[on]); };
  /** Puts arrow l at g as its cards stand, bowed by `f`, or as the arc it is part of, and gives what it costs by itself. */
  const lay = (l, g, f) => {
    const a = A[l], b = B[l], on = past[l]; let ax = X[a], ay = Y[a], bx = X[b], by = Y[b], u = bx - ax, v = by - ay, bowed = 0;
    if (on >= 0) { f = aside(ax, ay, bx, by, X[on], Y[on]); const o = round(l); bowed = curled(o) * Math.sqrt(u * u + v * v) + (o > 1 ? OUT * (o - 0.5) : 0); }
    if (a >= N || b >= N) {                              // cut where it leaves a band
      const uu = u < 0 ? -u : u, vv = v < 0 ? -v : v;
      if (a >= N) { let t = 1; if (uu * t > HW[a]) t = HW[a] / uu; if (vv * t > HH[a]) t = HH[a] / vv; ax += u * t; ay += v * t; }
      if (b >= N) { let t = 1; if (uu * t > HW[b]) t = HW[b] / uu; if (vv * t > HH[b]) t = HH[b] / vv; bx -= u * t; by -= v * t; }
      u = bx - ax; v = by - ay; f = 0;
    }
    const len = Math.sqrt(u * u + v * v), w = W[l], uu = u < 0 ? -u : u;
    dx[g] = u; dy[g] = v; bend[g] = 0;
    if (tie[l]) { left[g] = top[g] = Infinity; right[g] = foot[g] = -Infinity; return w * len + (u < -1 ? D[l] : 0); }
    const p = g * P; let x0 = ax < bx ? ax : bx, x1 = ax < bx ? bx : ax, y0 = ay < by ? ay : by, y1 = ay < by ? by : ay, long = len;
    il[g] = len > 0 ? 1 / len : 0;
    if (f === 0 || len === 0) { px[p] = ax; py[p] = ay; px[p + 1] = bx; py[p + 1] = by; }
    else {
      let o = f * len; if (on < 0) { if (o > MOST) o = MOST; else if (o < -MOST) o = -MOST; bowed = BOW + BOWED * ((o < 0 ? -o : o) / len) * len; } else long = len * arched(f);
      bend[g] = f; pieces(px, py, p, ax, ay, u, v, o / len);
      for (let i = p + 1; i <= p + S; i++) { const x = px[i], y = py[i]; if (x < x0) x0 = x; else if (x > x1) x1 = x; if (y < y0) y0 = y; else if (y > y1) y1 = y; }
      if (x0 < page.x0 || x1 > page.x1 || y0 < page.y0 || y1 > page.y1) bowed += OUT;
    }
    left[g] = x0; right[g] = x1; top[g] = y0; foot[g] = y1;
    let c = long + FAR * long * long; const s = uu - SLOPE * (free[l] ? (v < 0 ? -v : v) : v > 0 ? v : 0);
    if (w >= 1 && (uu < 0.6 || (v < 0.6 && v > -0.6))) c -= EVEN;
    if (s > 0) c += SLOPED * s;
    c = c * w + bowed;
    if (!free[l]) { if (v < -0.01) c += UP - UPWARD * v + LEVEL; else if (v < D[l] - 0.01) c += LEVEL * (1 - v / D[l]); }
    return c;
  };
  /** Whether arrow l, its shape at g, is a band's own and meets the band's edge right by card i. */
  const under = (l, g, i) => {
    if (A[l] < N && B[l] < N) return false;
    const p = g * P + (A[l] < N ? 1 : 0), u = px[p] - X[i], v = py[p] - Y[i], w = HW[i] + ASIDE, h = HH[i] + REACH;
    return u < w && u > -w && v < h && v > -h;
  };
  /** What arrow l, its shape at g, costs for card i: behind it, too near, or, a band's own, under it. */
  const strike = (l, g, i) => {
    if (under(l, g, i)) return UNDER;
    const hw = HW[i], hh = HH[i], x = X[i], y = Y[i];
    if (left[g] > x + hw + NEAR || right[g] < x - hw - NEAR || top[g] > y + hh + NEAR || foot[g] < y - hh - NEAR || A[l] === i || B[l] === i) return 0;
    const p = g * P;
    if (bend[g] === 0) {
      const ax = px[p] - x, ay = py[p] - y, u = dx[g], v = dy[g], reach = (hw * (v < 0 ? -v : v) + hh * (u < 0 ? -u : u)) * il[g]; let off = (ax * v - ay * u) * il[g]; if (off < 0) off = -off;
      if (off >= reach + NEAR) return 0;
      const q = within(ax, ay, ax + u, ay + v, hw, hh); if (q > 0) return WO[l] * (STRIKE + STRUCK * q / il[g]);
      if (within(ax, ay, ax + u, ay + v, hw + NEAR, hh + NEAR) <= 0) return 0;
      return WO[l] * NEARLY * (NEAR - (off > reach ? off - reach : 0));
    }
    let hit = 0, close = 0;
    for (let k = 0; k < S; k++) {
      const ax = px[p + k] - x, ay = py[p + k] - y, bx = px[p + k + 1] - x, by = py[p + k + 1] - y, w = hw + NEAR, h = hh + NEAR;
      if ((ax > w && bx > w) || (ax < -w && bx < -w) || (ay > h && by > h) || (ay < -h && by < -h)) continue;
      const q = within(ax, ay, bx, by, hw, hh);
      if (q > 0) hit += q * Math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay)); else if (!hit && within(ax, ay, bx, by, w, h) > 0) close = 1;
    }
    return hit > 0 ? WO[l] * (STRIKE + STRUCK * hit) : close * WO[l] * NEARLY * NEAR * 0.5;
  };
  /** What two arrows, l at g and k at h, cost each other: they cross, or leave one card almost the same way. */
  const meet = (l, g, k, h) => {
    if (left[g] > right[h] || left[h] > right[g] || top[g] > foot[h] || top[h] > foot[g]) return 0;
    const a = A[l], b = B[l], c = A[k], d = B[k], p = g * P, q = h * P, one = bend[g] === 0, other = bend[h] === 0; let price = 0;
    if (a === c || b === d || a === d || b === c) {
      const ea = a === c || a === d, ec = c === a || c === b;     // which end of each is the shared one
      let ux, uy, vx, vy;
      if (one) { ux = ea ? dx[g] : -dx[g]; uy = ea ? dy[g] : -dy[g]; } else { const e = ea ? p : p + S, f = ea ? p + 2 : p + S - 2; ux = px[f] - px[e]; uy = py[f] - py[e]; }
      if (other) { vx = ec ? dx[h] : -dx[h]; vy = ec ? dy[h] : -dy[h]; } else { const e = ec ? q : q + S, f = ec ? q + 2 : q + S - 2; vx = px[f] - px[e]; vy = py[f] - py[e]; }
      const dot = ux * vx + uy * vy;
      if (dot > 0) { const z = dot / Math.sqrt((ux * ux + uy * uy) * (vx * vx + vy * vy)); if (z > SHARP) price = WC[l] * WC[k] * SHARPLY * (1 + (z - SHARP) / (1 - SHARP)); }
      if (one && other) return price;
    } else if (one && other) {
      const u = dx[g], v = dy[g], r = dx[h], s = dy[h], ex = px[q] - px[p], ey = py[q] - py[p], s1 = u * ey - v * ex, s2 = s1 + u * s - v * r; if (s1 * s2 >= 0) return 0;
      const s3 = s * ex - r * ey, s4 = s3 + r * v - s * u; return s3 * s4 < 0 ? CROSS * WC[l] * WC[k] : 0;
    }
    for (let i = 0, n = one ? 1 : S; i < n; i++) {
      const ax = px[p + i], ay = py[p + i], bx = px[p + i + 1], by = py[p + i + 1], x0 = ax < bx ? ax : bx, x1 = ax < bx ? bx : ax, y0 = ay < by ? ay : by, y1 = ay < by ? by : ay;
      for (let j = 0, e = other ? 1 : S; j < e; j++) {
        const cx = px[q + j], cy = py[q + j], ex = px[q + j + 1], ey = py[q + j + 1];
        if ((cx < x0 && ex < x0) || (cx > x1 && ex > x1) || (cy < y0 && ey < y0) || (cy > y1 && ey > y1)) continue;
        if (side(ax, ay, bx, by, cx, cy) * side(ax, ay, bx, by, ex, ey) < 0 && side(cx, cy, ex, ey, ax, ay) * side(cx, cy, ex, ey, bx, by) < 0) return price + CROSS * WC[l] * WC[k];
      }
    }
    return price;
  };
  /** What card i costs for standing where it does: too near others, or almost in a row or a column with one. */
  const crowd = (i) => {
    const x = X[i], y = Y[i], hw = HW[i], hh = HH[i], up = UPS[i]; let c = 0;
    for (let j = 0; j < N; j++) {
      const u = x < X[j] ? X[j] - x : x - X[j], sx = hw + HW[j]; if (u >= sx + BESIDE || j === i) continue;
      const v = y < Y[j] ? Y[j] - y : y - Y[j], sy = hh + HH[j]; if (v >= sy + BESIDE) continue;
      const ox = sx + padX - u, oy = sy + (y < Y[j] ? UPS[j] : up) - v;
      if (ox > 0.01 && oy > 0.01) { c += ON + ONTO * (ox < oy ? ox : oy); continue; }
      if (v > 0.6 && v < MISS) c += TIDY;
      if (u > 0.6 && u < MISS) c += TIDY;
    }
    return c;
  };
  /** An arrow's shape at g, put at h. */
  const copy = (g, h) => {
    left[h] = left[g]; right[h] = right[g]; top[h] = top[g]; foot[h] = foot[g]; bend[h] = bend[g]; dx[h] = dx[g]; dy[h] = dy[g]; il[h] = il[g];
    for (let p = g * P, q = h * P, i = 0, n = bend[g] === 0 ? 2 : P; i < n; i++) { px[q + i] = px[p + i]; py[q + i] = py[p + i]; }
  };
  /** Whether arrow l goes behind card i; whether two cross that share no card; how far one is pushed aside, but for one that is part of an arc, which goes by its cards alone. */
  const behind = (l, i) => strike(l, l, i) >= WO[l] * STRIKE, crosses = (l, k) => A[l] !== A[k] && B[l] !== B[k] && A[l] !== B[k] && B[l] !== A[k] && meet(l, l, k, k) > 0;
  const bowed = (l) => { if (past[l] >= 0) return 0; const o = bend[l] * Math.sqrt(dx[l] * dx[l] + dy[l] * dy[l]); return o > MOST ? MOST : o < -MOST ? -MOST : o; };
  return { N, M, X, Y, HW, HH, UPS, A, B, W, tie, past, bend, dx, dy, lay, strike, meet, crowd, copy, behind, under, crosses, round, bowed };
}

/**
 * Moves the cards of map `m` about, and gives what it costs as it came to stand. where: [{x0, x1, y0, y1, ox, oy, band, held}] by a card's number: where its
 * middle may be, where its lattice starts, its band, whether it stays. how: {seed, steps, hot, cold, near, fresh, sx, sy, bows, full}: how often and how far it
 * is stirred, down to `near` of how far at first; `fresh`: from places of its own; `sx`, `sy`: the lattice's; `bows`: arrows bow round what a move puts in
 * their way, and this part of the steps does nothing but bow one; `full`: a band's first and last rows stay taken, so it stays as tall as it is.
 */
export function spread(m, where, how) {
  const { N, M, X, Y, HW, HH, UPS, A, B, W, tie, past, bend, lay, strike, meet, crowd, copy } = m, r = random(how.seed), sx = how.sx, sy = how.sy, reals = (f) => Float64Array.from(where, f);
  // the arrows at each card, and all that go by where it is
  const joins = Array.from({ length: X.length }, () => []), ends = joins.map(() => []);
  for (let l = 0; l < M; l++) { joins[A[l]].push(l); joins[B[l]].push(l); for (const i of past[l] < 0 ? [A[l], B[l]] : [A[l], B[l], past[l]]) ends[i].push(l); }
  const of = ends.map((v) => Int32Array.from(v)), loose = Int32Array.from(where.map((_, i) => i).filter((i) => !where[i].held)), F = loose.length;
  const x0 = reals((w) => w.x0), x1 = reals((w) => w.x1), y0 = reals((w) => w.y0), y1 = reals((w) => w.y1), ox = reals((w) => w.ox), oy = reals((w) => w.oy);
  const lattice = (v, o, a, b, step) => {
    let q = o + Math.round(((v < a ? a : v > b ? b : v) - o) / step) * step;
    if (q < a - 0.01) q += step * Math.ceil((a - q) / step - 1e-6);
    if (q > b + 0.01) q -= step * Math.ceil((q - b) / step - 1e-6);
    return q < a - 0.01 ? (a + b) / 2 : q;
  };
  const atX = (i, x) => lattice(x, ox[i], x0[i], x1[i], sx), atY = (i, y) => lattice(y, oy[i], y0[i], y1[i], sy);
  const anyX = (i) => x0[i] + r() * (x1[i] - x0[i]), anyY = (i) => y0[i] + r() * (y1[i] - y0[i]);
  const fits = (i, x, y) => x > x0[i] - 0.01 && x < x1[i] + 0.01 && y > y0[i] - 0.01 && y < y1[i] + 0.01;
  if (how.fresh) for (const i of loose) { X[i] = atX(i, anyX(i)); Y[i] = atY(i, anyY(i)); }

  // what each arrow costs by itself (LC), for each card (O) and with each other arrow (C); and the sums a move is judged by: of an arrow for all cards, of a card for all arrows, of an
  // arrow with all others
  const LC = new Float64Array(M), O = new Float64Array(M * N), OL = new Float64Array(M), OC = new Float64Array(N), C = new Float64Array(M * M), CL = new Float64Array(M);
  const sums = () => {
    OL.fill(0); OC.fill(0); CL.fill(0);
    for (let l = 0; l < M; l++) { for (let i = 0; i < N; i++) { const v = O[l * N + i]; OL[l] += v; OC[i] += v; } for (let k = 0; k < M; k++) CL[l] += C[l * M + k]; }
  };
  for (let l = 0; l < M; l++) {
    LC[l] = lay(l, l, how.fresh ? 0 : bend[l]);
    for (let i = 0; i < N; i++) O[l * N + i] = strike(l, l, i);
    for (let k = 0; k < l; k++) C[l * M + k] = C[k * M + l] = meet(l, l, k, k);
  }
  sums();
  // how far up and down each band is taken, where it is to stay so
  const rows = [];
  if (how.full) where.forEach(({ band }, i) => {
    const b = (rows[band] ||= { all: [], top: Infinity, foot: -Infinity });
    b.all.push(i); b.top = Math.min(b.top, Y[i] - HH[i] + 0.5); b.foot = Math.max(b.foot, Y[i] + HH[i] - 0.5);
  });
  /** Whether card i left its band less tall than it was. */
  const empties = (i) => {
    const { all, top, foot } = rows[where[i].band]; let up = false, down = false;
    for (const k of all) { if (Y[k] - HH[k] < top) up = true; if (Y[k] + HH[k] > foot) down = true; }
    return !up || !down;
  };
  // the move being judged: its cards, where they would go and where they were, its arrows; and the same prices as above, were it kept
  const who = new Int32Array(N), wx = new Float64Array(N), wy = new Float64Array(N), was = new Float64Array(2 * N), mark = new Uint8Array(M), touched = new Int32Array(M);
  const TL = new Float64Array(M), TO = new Float64Array(M * N), TI = new Float64Array(N * M), TC = new Float64Array(M * M); let count = 0;
  const go = (i, x, y) => { who[count] = i; wx[count] = x; wy[count] = y; count++; };
  /** What arrow l, its shape at M + l, costs for all cards; for each, from `at` in TO. */
  const strikes = (l, at) => { let s = 0; for (let i = 0; i < N; i++) { const v = strike(l, M + l, i); TO[at + i] = v; s += v; } return s; };
  /** How arrow l is best bowed where it costs `least` straight, by itself and for the cards. */
  const dodge = (l, least) => {
    let best = 0;
    for (const f of BENDS) { let c = lay(l, M + l, f); for (let i = 0; c < least && i < N; i++) c += strike(l, M + l, i); if (c < least) { least = c; best = f; } }
    return best;
  };
  /** Keeps what `go` was told, or the bow `f` of arrow `only`, if the heat allows what it changes: first all but the crossings, then those, which what the rest gained may pay for. */
  const judge = (heat, only, f) => {
    const may = heat * CHANCE[(r() * 4096) | 0], more = heat * CHANCE[(r() * 4096) | 0], c = count; let d = 0, t = 0, gain = 0; count = 0;
    for (let n = 0; n < c; n++) d -= crowd(who[n]);
    for (let n = 0; n < c; n++) { const i = who[n]; was[2 * n] = X[i]; was[2 * n + 1] = Y[i]; X[i] = wx[n]; Y[i] = wy[n]; }
    for (let n = 0; n < c; n++) d += crowd(who[n]);
    if (only >= 0) { mark[only] = 1; touched[t++] = only; }
    for (let n = 0; n < c; n++) { gain += OC[who[n]]; const o = of[who[n]]; for (let e = 0; e < o.length; e++) if (!mark[o[e]]) { mark[o[e]] = 1; touched[t++] = o[e]; } }
    for (let n = 0; n < t; n++) gain += OL[touched[n]];
    let good = d - gain <= may;                          // what it could gain at most, before any of it is worked out
    for (let n = 0; how.full && good && n < c; n++) if (empties(who[n])) good = false;
    if (good) {
      for (let n = 0; n < t; n++) { const l = touched[n], e = lay(l, M + l, only >= 0 ? f : 0); TL[n] = e; d += e - LC[l] - OL[l]; }
      for (let n = 0; n < c; n++) { const i = who[n]; d -= OC[i]; for (let e = 0; e < t; e++) d += O[touched[e] * N + i]; }
      good = d <= may;
    }
    for (let n = 0; good && n < t; n++) {
      const l = touched[n]; let s = strikes(l, n * N);
      if (only < 0 && how.bows && s > 0 && past[l] < 0) { const g = dodge(l, TL[n] + s), e = lay(l, M + l, g); if (g !== 0) { d += e - TL[n]; TL[n] = e; s = strikes(l, n * N); } }
      d += s; if (d > may) good = false;
    }
    for (let n = 0; good && n < c; n++) { const i = who[n], q = n * M; for (let l = 0; l < M; l++) if (!mark[l]) { const v = strike(l, l, i); TI[q + l] = v; d += v; } if (d > may) good = false; }
    if (good) {
      let owed = 0; if (d > 0) d = 0;
      for (let n = 0; n < t; n++) owed += CL[touched[n]];
      for (let n = 0; good && n < t; n++) {
        const l = touched[n], q = n * M, z = l * M; d -= CL[l]; owed -= CL[l];
        for (let k = 0; k < M; k++) { if (mark[k]) { TC[q + k] = -1; continue; } const v = meet(l, M + l, k, k); TC[q + k] = v; d += v; }
        for (let e = 0; e < n; e++) { const k = touched[e], v = meet(l, M + l, k, M + k); TC[q + k] = v; d += v + C[z + k]; }
        if (d - owed > more) good = false;
      }
    }
    if (good) {
      for (let n = 0; n < t; n++) {
        const l = touched[n], q = n * N, z = l * N; LC[l] = TL[n]; copy(M + l, l);
        for (let i = 0; i < N; i++) { const v = TO[q + i], w = v - O[z + i]; if (w !== 0) { OL[l] += w; OC[i] += w; O[z + i] = v; } }
      }
      for (let n = 0; n < t; n++) {
        const l = touched[n], q = n * M, z = l * M;
        for (let k = 0; k < M; k++) { const v = TC[q + k]; if (v < 0) continue; const w = v - C[z + k]; if (w !== 0) { CL[l] += w; CL[k] += w; C[z + k] = C[k * M + l] = v; } }
      }
      for (let n = 0; n < c; n++) {
        const i = who[n], q = n * M;
        for (let l = 0; l < M; l++) if (!mark[l]) { const v = TI[q + l], w = v - O[l * N + i]; if (w !== 0) { OL[l] += w; OC[i] += w; O[l * N + i] = v; } }
      }
    } else for (let n = 0; n < c; n++) { X[who[n]] = was[2 * n]; Y[who[n]] = was[2 * n + 1]; }
    for (let n = 0; n < t; n++) mark[touched[n]] = 0;
  };

  // what leads to each card by strong arrows, itself first, if it can all be moved as one
  const kids = Array.from({ length: X.length }, () => []); for (let l = 0; l < M; l++) if (W[l] >= 1 && A[l] < N) kids[B[l]].push(A[l]);
  const branch = where.map((_, i) => {
    const v = new Set([i]); for (const k of v) for (const c of kids[k]) v.add(c);
    return v.size > 1 && v.size <= 20 && [...v].every((q) => !where[q].held) ? [...v] : null;
  });
  const CHUNKS = 256, cool = cooling(how.hot, how.cold, 8), nearer = cooling(1, how.near, 8), about = (v) => (r() + r() - 1) * v; let heat = how.hot, wide = 1;
  for (let c = 0; c < CHUNKS && F; c++) {
    for (let s = Math.ceil(how.steps / CHUNKS); s > 0; s--) {
      if (how.bows && r() < how.bows) {
        // an arrow bowed, or straight again: more often one that is behind something
        let l = (r() * M) | 0; for (let t = 0; t < 6 && OL[l] === 0 && bend[l] === 0; t++) l = (r() * M) | 0;
        if (tie[l] || past[l] >= 0) continue;
        const f = bend[l] !== 0 && r() < 0.5 ? 0 : BENDS[(r() * BENDS.length) | 0]; if (f !== bend[l]) judge(heat, l, f);
        continue;
      }
      const i = loose[(r() * F) | 0], o = joins[i], z = r();
      if (z < 0.06) {
        // all that leads to a card, with it, along and up or down; or turned over about it
        const v = branch[i]; if (!v) continue;
        const over = r() < 0.3, u = over ? 0 : Math.round(about(900) * wide / sx) * sx, w = over || r() < 0.6 ? 0 : Math.round(about(400) * wide / sy) * sy;
        if ((!over && !u && !w) || !v.every((k) => fits(k, over ? 2 * X[i] - X[k] : X[k] + u, Y[k] + w))) continue;
        for (const k of v) go(k, over ? atX(k, 2 * X[i] - X[k]) : X[k] + u, Y[k] + w);
      } else if (z < 0.25) {
        // two that change places
        const k = loose[(r() * F) | 0]; if (k === i) continue;
        const nx = atX(i, X[k]), ny = atY(i, Y[k]), mx = atX(k, X[i]), my = atY(k, Y[i]);
        if (Math.abs(nx - X[k]) > sx || Math.abs(ny - Y[k]) > sy || Math.abs(mx - X[i]) > sx || Math.abs(my - Y[i]) > sy) continue;
        go(i, nx, ny); go(k, mx, my);
      } else {
        let x, y;
        if (z < 0.33) { x = anyX(i); y = anyY(i); }
        else if (z < 0.5 && o.length) {
          // to the middle of what it is joined to: over what it leads to, under what leads to it
          x = y = 0; for (let e = 0; e < o.length; e++) { const l = o[e], out = A[l] === i, k = out ? B[l] : A[l]; x += X[k]; y += Y[k] + (out ? -200 : 200); }
          x = x / o.length + (r() - 0.5) * 700; y = y / o.length + (r() - 0.5) * 400;
        } else if (z < 0.7) {
          // beside another card, over it or under it, in its row or its column; or in line with what it is joined to
          const l = o.length && r() < 0.4 ? o[(r() * o.length) | 0] : -1, k = l < 0 ? (r() * N) | 0 : A[l] === i ? B[l] : A[l], w = (r() * 6) | 0; if (k === i || k >= N) continue;
          x = w === 0 ? X[k] + HW[k] + HW[i] + 80 : w === 1 ? X[k] - HW[k] - HW[i] - 80 : w === 5 ? X[i] : X[k];
          y = w === 2 ? Y[k] + HH[k] + HH[i] + UPS[i] : w === 3 ? Y[k] - HH[k] - HH[i] - UPS[k] : w === 4 ? Y[i] : Y[k];
        } else { x = X[i] + about(1000) * wide; y = Y[i] + about(550) * wide; }
        x = atX(i, x); y = atY(i, y); if (x === X[i] && y === Y[i]) continue;
        go(i, x, y);
      }
      judge(heat, -1, 0);
    }
    heat *= cool; wide *= nearer; sums();
  }
  let cost = 0; for (let l = 0; l < M; l++) cost += LC[l] + OL[l] + CL[l] / 2; for (let i = 0; i < N; i++) cost += crowd(i) / 2;
  return cost;
}

/** Bows the arrows of map `m` for where its cards stand and nothing else: each is straight, unless one that bows costs less, the others as they are. Gives the map. */
export function bows(m) {
  const { N, M, A, B, past, bend, lay, strike, meet } = m;
  const others = (l) => { let c = 0; for (let i = 0; i < N; i++) c += strike(l, l, i); for (let k = 0; k < M; k++) if (k !== l) c += meet(l, l, k, k); return c; };
  for (let l = 0; l < M; l++) lay(l, l, 0);
  for (let turn = 0, any = true; any && turn < 4; turn++) {
    any = false;
    for (let l = 0; l < M; l++) if (A[l] < N && B[l] < N && past[l] < 0) {
      const was = bend[l]; let best = 0, least = lay(l, l, 0) + others(l);
      for (const f of BENDS) { const e = lay(l, l, f), c = e < least ? e + others(l) : e; if (c < least - 0.5) { least = c; best = f; } }
      lay(l, l, best); if (best !== was) any = true;
    }
  }
  return m;
}
