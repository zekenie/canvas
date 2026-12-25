// A board's blocks (place.mjs), moved about until the lines between them run short, forward, not steeply and clear of what they don't join, near and from afar.
import { courses, pairs } from './afar.mjs';
import { CHANCE, DOWN, cooling, random, strokes } from './curves.mjs';

const OVER = 4;                    // what a line's way behind a block it doesn't join costs, by its length; and what the way of one a reader looks for first costs alongside another that shows
const HIDDEN = 250, SOUGHT = 2000; // and so much more way for each block a line seen from afar goes behind, however little of it does: one, and one a reader looks for first
const HEAVIEST = 10;               // those are so many, the heaviest between two things in the middle
const NEARLY = 5, TIP = 10;        // so near, on the screen, a line is alongside another, but for so much of it at either end
const SHOWS = 3;                   // so many links make a line that shows
const BACK = 15000;                // what a link costs for going right to left; or for being part of an arc past half a circle
const AGAINST = 400;               // and for running up to a block over its own, or right to left where it may: so little that it only settles what would else be chance
const ASKEW = 150, ALMOST = 80, NEARBY = 400;   // what two blocks as near as this cost for being almost in line, by so much or less
const PLENTY = 2000;               // so many looks at a line or a block are what a move may take, one with another
const CROSS = 1500;                // what two lines crossing, seen from afar, cost, as so much more length
const BESIDE = 100, UNDER = 6;     // kept between two blocks, one beside the other, and between one and the name of the one under it
const ROOMY = 10;                  // how much more is asked for before the search is firm
const NAME = 24;                   // a name over a block hides a line that passes there
const NEVER = 1e15;

/**
 * blocks: [{w, h, up, side, x, y, held, ways, way}]: `up`, the room a name takes over it; `side`, -1 or 1 for one that stands in a column at the left or the right (its x is given), 0 for
 *   one in the middle; `held`: it stays. `ways`: the shapes it can have, [{w, h, price}], each with what it costs by itself; `way`: the one it has.
 * near: [{a, b, ax0, ax1, ay0, ay1, ay, bx0, bx1, by0, by1, by, n, straight, free}]: a link as it is drawn close up, from a part of block a to a part of block b, each by its box from the
 *   block's corner and the height its end is at; `n`: how much it weighs; `straight`: from middle to middle, not level; `whole`: 1 or 2 for a level one whose first end, or second, is at a
 *   thing with no height of its own for one; `free`: it may go right to left; `past`: {c, x, y, over}, where it is part of one arc with another, that one's other end, from the corner of
 *   block c, and `over`, whether they meet at this one's end, not its start. `as`, `bs`, `cs`: its ends, and that one, in each of the ways its blocks can be, [x0, x1, y, h] and [x, y],
 *   where one has more than one.
 * room: {w, h, zoom}: what the middle has to stand in, and the zoom the whole is seen at.
 * how: {seed, steps, hot, cold, reach, share, fresh, soft, hard, firm}: how often and how far it is stirred, and which part of that goes to the sides; `fresh`: from places of its own, not
 *   the blocks'; `soft` to `hard`: what one block on another costs, first and last; `firm`: none may stand on another, and what moves shoves up to `firm` others out of its way.
 * Gives {x, y, way, cost, looks}: `looks`, how often it has looked at a line or a block. It stops when those are used up, never by a clock, so that every engine stops at the same place.
 * A side's blocks never stand on each other.
 */
export function settle(blocks, near, room, how) {
  const N = blocks.length, NEAR = near.length, far = pairs(blocks, near), FAR = far.length, L = NEAR + FAR, all = near.concat(far), reals = (v, f) => Float64Array.from(v, f);
  const X = new Float64Array(N), Y = new Float64Array(N), X1 = new Float64Array(N), Y1 = new Float64Array(N);
  const W = reals(blocks, (b) => b.w), H = reals(blocks, (b) => b.h), U = reals(blocks, (b) => b.up);
  const side = Int8Array.from(blocks, (b) => b.side || 0), held = Uint8Array.from(blocks, (b) => (b.held ? 1 : 0));
  const mid = Int32Array.from(blocks.map((_, i) => i).filter((i) => !side[i])), M = mid.length;
  const A = Int32Array.from(all, (l) => l.a), B = Int32Array.from(all, (l) => l.b), C = Int32Array.from(all, (l) => (l.past ? l.past.c : -1)), arcs = near.some((l) => l.past);
  // the lines at each block, and all that go by where it is
  const joins = blocks.map(() => []), ends = blocks.map(() => []);
  all.forEach((l, i) => { joins[l.a].push(i); joins[l.b].push(i); for (const k of new Set(C[i] < 0 ? [l.a, l.b] : [l.a, l.b, C[i]])) ends[k].push(i); });
  const of = ends.map((v) => Int32Array.from(v)), weight = reals(all, (l) => l.weight), behind = weight.map((w) => w * OVER), back = reals(all, (l) => (l.free ? AGAINST : BACK));
  const slow = reals(all, (l) => (l.free ? 0 : 0.3)), straight = Uint8Array.from(near, (l) => (l.straight ? 1 : 0)), whole = Uint8Array.from(near, (l) => l.whole || 0);
  const ax0 = reals(near, (l) => l.ax0), ax1 = reals(near, (l) => l.ax1), ay = reals(near, (l) => l.ay), ah = reals(near, (l) => l.ay1 - l.ay0);
  const bx0 = reals(near, (l) => l.bx0), bx1 = reals(near, (l) => l.bx1), by = reals(near, (l) => l.by), bh = reals(near, (l) => l.by1 - l.by0);
  const cx = reals(near, (l) => (l.past ? l.past.x : 0)), cy = reals(near, (l) => (l.past ? l.past.y : 0));
  // the ways a block can be, and where the lines at it end in each
  const way = Int32Array.from(blocks, (b) => b.way || 0), WAYS = blocks.reduce((s, b) => Math.max(s, b.ways ? b.ways.length : 1), 1);
  const ENDS = new Float64Array(WAYS > 1 ? NEAR * WAYS * 10 : 0);
  if (WAYS > 1) near.forEach((l, i) => {
    for (let s = 0; s < WAYS; s++) { const q = (i * WAYS + s) * 10; ENDS.set(l.as[s], q); ENDS.set(l.bs[s], q + 4); if (l.past) ENDS.set(l.cs[s], q + 8); }
  });
  const become = (i, s) => {
    const { w, h } = blocks[i].ways[s], o = of[i]; way[i] = s; W[i] = w; H[i] = h; X1[i] = X[i] + w; Y1[i] = Y[i] + h;
    for (let e = 0; e < o.length; e++) {
      const l = o[e], q = (l * WAYS + s) * 10; if (l >= NEAR) continue;
      if (C[l] === i) { cx[l] = ENDS[q + 8]; cy[l] = ENDS[q + 9]; }
      if (A[l] === i) { ax0[l] = ENDS[q]; ax1[l] = ENDS[q + 1]; ay[l] = ENDS[q + 2]; ah[l] = ENDS[q + 3]; }
      else if (B[l] === i) { bx0[l] = ENDS[q + 4]; bx1[l] = ENDS[q + 5]; by[l] = ENDS[q + 6]; bh[l] = ENDS[q + 7]; }
    }
  };
  const sought = new Set(far.map((_, i) => NEAR + i).filter((l) => !side[A[l]] && !side[B[l]]).sort((p, q) => all[q].n - all[p].n || p - q).slice(0, HEAVIEST));
  const extra = Float64Array.from(all, (_, l) => (sought.has(l) ? SOUGHT : l < NEAR ? 0 : HIDDEN)), first = Int32Array.from(sought), K = first.length;
  // a line's shape as it is, at l, and as it would be, at L + l; and what it costs, E
  const pen = strokes(2 * L, 2 * K, arcs), { level, direct, arc, inside, meet, copy, trace, retrace, along, left, right, top, foot, round, table, lx, ly, rx, dy, ix } = pen;
  const E = new Float64Array(2 * L), mark = new Uint8Array(L); let looks = 0;
  // how much of each line goes behind each block, a row a block, and what all that costs a block; and what it would be, for the lines of what moves (own) and for the rest behind what moves (others)
  const hid = new Float64Array(N * L), dark = new Float64Array(N), own = new Float64Array(L * M), others = [];

  const { divide, lay } = courses(far, room.zoom, pen, X, Y, X1, Y1);
  /** Line l where its blocks stand now, put at g: what it costs but for what it goes behind. */
  const shape = (l, g) => {
    const a = A[l], b = B[l], x = X[a], z = X[b];
    let e = l >= NEAR ? lay(l - NEAR, g)
      : straight[l] ? direct(g, x + ax0[l], x + ax1[l], Y[a] + ay[l], ah[l], z + bx0[l], z + bx1[l], Y[b] + by[l], bh[l])
        : level(g, x + ax0[l], x + ax1[l], Y[a] + ay[l], whole[l] === 1 ? ah[l] : 0, z + bx0[l], z + bx1[l], Y[b] + by[l], whole[l] === 2 ? bh[l] : 0);
    if (arcs && C[l] >= 0) {
      const k = C[l], [longer, o] = arc(g, x + (ax0[l] + ax1[l]) / 2, Y[a] + ay[l], z + (bx0[l] + bx1[l]) / 2, Y[b] + by[l], X[k] + cx[l], Y[k] + cy[l], near[l].past.over);
      e = e * longer + (o > 1 ? BACK * (o - 0.5) : 0);
    }
    if (!side[a] && !side[b]) {
      const ahead = z - X1[a];
      if (ahead < 0) e += back[l] + slow[l] * (ahead < -3000 ? 3000 : -ahead) + (x < X1[b] && Y[b] < Y[a] ? AGAINST : 0); else if (ahead < 100) e += 2 * (100 - ahead);
    }
    return e * weight[l];
  };
  /** How much of line l, its shape at g, goes behind each block in the middle, and `extra`, kept in `own` from `at`; and behind all of them. */
  const shaded = (l, g, at) => {
    const a = A[l], b = B[l], x0 = left[g], x1 = right[g], y0 = top[g], y1 = foot[g] + NAME; let s = 0;
    looks += M + 10;
    for (let m = 0; m < M; m++) {
      const k = mid[m]; let v = 0;
      if (x0 < X1[k] && x1 > X[k] && y0 < Y1[k] && y1 > Y[k] && k !== a && k !== b) { v = inside(g, X[k], Y[k] - NAME, X1[k], Y1[k]); if (v > 0) v += extra[l]; s += v; }
      own[at + m] = v;
    }
    return s;
  };
  /** How much of each line that stays goes behind block k where it stands now, kept in `into`; and what that costs. */
  const hides = (k, into) => {
    const x0 = X[k], x1 = X1[k], y0 = Y[k] - NAME, y1 = Y1[k]; let d = 0;
    looks += L;
    for (let l = 0; l < L; l++) {
      if (mark[l]) continue;
      let v = 0; if (left[l] < x1 && right[l] > x0 && top[l] < y1 && foot[l] > y0) { v = inside(l, x0, y0, x1, y1); if (v > 0) v += extra[l]; d += v * behind[l]; }
      into[l] = v;
    }
    return d;
  };
  const beside = BESIDE / 2 + (how.firm ? 0 : ROOMY), under = UNDER + (how.firm ? 0 : ROOMY / 5); let tight = how.soft;
  const askew = how.firm && NEAR ? ASKEW * near.reduce((s, l) => s + l.weight, 0) / NEAR : 0;
  /** What a block in the middle costs for being almost in line with others near it: with neither an edge nor the middle in common, and one of the edges nearly. */
  const crooked = (i) => {
    const x0 = X[i], x1 = X1[i], y0 = Y[i], y1 = Y1[i]; let n = 0;
    for (let m = 0; m < M; m++) {
      const k = mid[m]; if (k === i) continue;
      const a = x0 - X[k], b = x1 - X1[k], c = y0 - Y[k], d = y1 - Y1[k];
      if (a < ALMOST && a > -ALMOST && (a > 0.5 || a < -0.5) && (b > 0.5 || b < -0.5) && (a + b > 1 || a + b < -1) && (c < 0 ? Y[k] - y1 : y0 - Y1[k]) < NEARBY) n++;
      if (c < ALMOST && c > -ALMOST && (c > 0.5 || c < -0.5) && (d > 0.5 || d < -0.5) && (c + d > 1 || c + d < -1) && (a < 0 ? X[k] - x1 : x0 - X1[k]) < NEARBY) n++;
    }
    return n * askew;
  };
  /** What a block in the middle costs for standing on others, or out of the room. */
  const crowd = (i) => {
    if (side[i]) return 0;
    const x0 = X[i] - beside + 1e-6, x1 = X1[i] + beside, y0 = Y[i] - U[i] + 1e-6, y1 = Y1[i] + under; let e = 0;
    for (let m = 0; m < M; m++) {
      const k = mid[m], q0 = Y[k] - U[k], q1 = Y1[k] + under, v = (y1 < q1 ? y1 : q1) - (y0 > q0 ? y0 : q0); if (v <= 0 || k === i) continue;
      const p0 = X[k] - beside, p1 = X1[k] + beside, u = (x1 < p1 ? x1 : p1) - (x0 > p0 ? x0 : p0); if (u <= 0) continue;
      if (how.firm) return NEVER;
      e += u * v;
    }
    const ox = (X[i] < 0 ? -X[i] : 0) + (X1[i] > room.w ? X1[i] - room.w : 0), oy = (y0 < -1e-3 ? -y0 : 0) + (Y1[i] > room.h ? Y1[i] - room.h : 0);
    return (e + 4 * (ox * (H[i] + 200) + oy * (W[i] + 200))) * tight + (askew ? crooked(i) : 0);
  };

  // which lines from afar cross, what each crossing costs (two that share an end cost nothing), and what all of a line's do
  const cut = new Uint8Array(FAR * FAR), dear = new Float64Array(FAR * FAR), owed = new Float64Array(FAR);
  const mean = far.reduce((s, l) => s + l.wide, 0) / Math.max(1, FAR), scale = FAR ? far[0].weight / far[0].wide : 0;
  far.forEach((p, i) => far.forEach((q, k) => { if (p.a !== q.a && p.a !== q.b && p.b !== q.a && p.b !== q.b) dear[i * FAR + k] = scale * CROSS * p.wide * q.wide / mean; }));
  const touch = (g, h) => left[g] < right[h] && left[h] < right[g] && top[g] < foot[h] && top[h] < foot[g], across = (g, h) => (touch(g, h) && meet(g, h) ? 1 : 0);

  const r = random(how.seed), columns = [-1, 1].map((s) => blocks.map((_, i) => i).filter((i) => side[i] === s)), loose = Int32Array.from([...mid].filter((i) => !held[i]));
  const put = (i, x, y) => { X[i] = x; Y[i] = y; X1[i] = x + W[i]; Y1[i] = y + H[i]; };
  blocks.forEach((b, i) => {
    if (how.fresh && !side[i] && !held[i]) put(i, r() * Math.max(1, room.w - W[i]), U[i] + r() * Math.max(1, room.h - H[i] - U[i])); else put(i, b.x, b.y);
  });
  for (const v of columns) {
    if (!how.fresh) { v.sort((p, q) => Y[p] - Y[q] || p - q); continue; }
    const spare = Math.max(0, room.h - v.reduce((s, i) => s + U[i] + H[i], 0)) / (v.length + 1); let y = spare;
    for (let n = v.length - 1; n > 0; n--) { const k = (r() * (n + 1)) | 0, t = v[n]; v[n] = v[k]; v[k] = t; }
    for (const i of v) { put(i, X[i], y + U[i]); y += U[i] + H[i] + spare; }
  }

  // what each of the lines sought costs for running alongside each other that shows, a row a line, and all of that; and what it would, for the move being judged. A line sought is kept in
  // pieces: as it is at its row, as it would be K further on
  const shows = Int32Array.from(far.map((_, k) => k).filter((k) => sought.has(NEAR + k) || (far[k].n >= SHOWS && !side[far[k].a] && !side[far[k].b])));
  const shown = new Uint8Array(FAR), rank = new Int32Array(FAR).fill(-1);
  for (const k of shows) shown[k] = 1;
  first.forEach((l, s) => { rank[l - NEAR] = s; });
  const close = new Float64Array(K * FAR), would = new Float64Array(K * FAR), changed = new Int32Array(K * FAR), nearly = NEARLY / room.zoom, tip = TIP / room.zoom;
  let company = 0, changes = 0;
  const weigh = (s, k, v) => { const q = s * FAR + k; if (v === close[q]) return 0; would[q] = v; changed[changes++] = q; return v - close[q]; };
  /** What more it all comes to with the first `t` lines `touched` as they would be. */
  const alongside = (t) => {
    let d = 0; changes = 0;
    for (let n = 0; n < t; n++) {
      const l = touched[n], k = l - NEAR; if (k < 0 || !shown[k]) continue; const own = rank[k];
      if (own >= 0) {
        trace(L + l, K + own, tip);
        for (let m = 0; m < shows.length; m++) { const h = shows[m]; if (h !== k) d += weigh(own, h, along(K + own, (mark[NEAR + h] ? L : 0) + NEAR + h, nearly) * behind[l]); }
      }
      for (let s = 0; s < K; s++) if (s !== own && !mark[first[s]]) d += weigh(s, k, along(s, L + l, nearly) * behind[first[s]]);
    }
    return d;
  };

  // the lines from afar that go round, which are few: the rest are asked alike, without a look at what each is
  const bent = new Int32Array(FAR), turned = new Int32Array(FAR * 8 + 64); let bends = 0, curled = false, many = 0;
  const list = () => { bends = 0; for (let k = 0; k < FAR; k++) if (round[NEAR + k]) bent[bends++] = k; curled = false; };
  /** The lines from the one numbered `from` on as the blocks stand now: what each costs, and what it goes behind, crosses and runs alongside. */
  const afresh = (from) => {
    divide(); looks += (L - from) * M + FAR * FAR / 2;
    for (let l = from; l < L; l++) {
      E[l] = shape(l, l) + shaded(l, l, 0) * behind[l];
      for (let m = 0; m < M; m++) { const k = mid[m], q = k * L + l; dark[k] += (own[m] - hid[q]) * behind[l]; hid[q] = own[m]; }
    }
    list(); owed.fill(0); company = 0;
    for (let i = 0; i < FAR; i++) for (let k = 0; k < i; k++) {
      const v = dear[i * FAR + k]; if (v === 0) continue;
      const now = across(NEAR + i, NEAR + k); cut[i * FAR + k] = cut[k * FAR + i] = now; if (now) { owed[i] += v; owed[k] += v; }
    }
    for (let s = 0; s < K; s++) { trace(first[s], s, tip); for (const k of shows) if (NEAR + k !== first[s]) company += close[s * FAR + k] = along(s, NEAR + k, nearly) * behind[first[s]]; }
  };
  afresh(0);
  /** What the crossings of far line t, its shape at g, come to more than they did, with the lines that stay; those that change are noted. */
  const crossings = (g, t) => {
    const row = t * FAR; let d = 0;
    looks += FAR;
    const change = (k, now) => { const c = row + k; if (mark[NEAR + k] || dear[c] === 0) return; d += now ? dear[c] : -dear[c]; if (many < turned.length) turned[many] = c; many++; };
    if (round[g]) { for (let k = 0; k < FAR; k++) { const now = across(g, NEAR + k); if (now !== cut[row + k]) change(k, now); } return d; }
    const x0 = lx[g], x1 = rx[g], y0 = ly[g], h = dy[g], i = ix[g], t0 = table[g];
    for (let k = 0, l = NEAR; k < FAR; k++, l++) {
      const p = lx[l], a = x0 > p ? x0 : p, q = rx[l], b = x1 < q ? x1 : q; let now = 0;
      if (a < b) {
        const y = ly[l], v = dy[l], j = ix[l], t1 = table[l], up = y0 + h * DOWN[t0 + (((a - x0) * i) | 0)] - y - v * DOWN[t1 + (((a - p) * j) | 0)];
        now = +(up * (y0 + h * DOWN[t0 + (((b - x0) * i) | 0)] - y - v * DOWN[t1 + (((b - p) * j) | 0)]) < 0);
      } else if (round[l]) continue;
      if (now !== cut[row + k]) change(k, now);
    }
    for (let n = 0; n < bends; n++) { const k = bent[n], now = across(NEAR + k, g); if (now !== cut[row + k]) change(k, now); }
    return d;
  };

  // the move being judged: its blocks, where each would go and where it was, and its lines
  const who = new Int32Array(N), nx = new Float64Array(N), ny = new Float64Array(N), wasX = new Float64Array(N), wasY = new Float64Array(N), moved = new Uint8Array(N);
  const touched = new Int32Array(L); let count = 0, heat = how.hot;
  const go = (i, x, y) => { if (!moved[i]) { moved[i] = 1; who[count++] = i; } nx[i] = x; ny[i] = y; };
  const forget = () => { for (let n = 0; n < count; n++) moved[who[n]] = 0; count = 0; return false; };
  /**
   * Keeps what `go` was told if the heat allows what it changes, or puts everything back. It starts from the least the move could cost, no line behind anything, and adds what is behind
   * something a line at a time while the move may still be kept; then its crossings, which what it gained so far may pay for. `was`: the way the first block was, if it is another now.
   */
  const judge = (was = -1) => {
    const may = heat * CHANCE[(r() * 4096) | 0], more = heat * CHANCE[(r() * 4096) | 0], c = count, one = who[0], now = way[one]; let d = 0, t = 0;
    looks += 40;
    if (was >= 0) { d = blocks[one].ways[now].price - blocks[one].ways[was].price; become(one, was); }
    for (let n = 0; n < c; n++) d -= crowd(who[n]);
    if (was >= 0) become(one, now);
    for (let n = 0; n < c; n++) { const i = who[n]; wasX[i] = X[i]; wasY[i] = Y[i]; put(i, nx[i], ny[i]); }
    for (let n = 0; n < c; n++) d += crowd(who[n]);
    let good = d <= (how.firm ? heat * 9.1 + 1 : heat * 40 + 4e5);
    if (good) {
      for (let n = 0; n < c; n++) { const o = of[who[n]]; for (let m = 0; m < o.length; m++) { const l = o[m]; if (!mark[l]) { mark[l] = 1; touched[t++] = l; } } }
      for (let n = 0; n < t; n++) { const l = touched[n], e = shape(l, L + l); E[L + l] = e; d += e - E[l]; }
      for (let n = 0; n < c; n++) { const i = who[n]; if (side[i]) continue; let h = dark[i]; for (let m = 0, q = i * L; m < t; m++) { const l = touched[m]; h -= hid[q + l] * behind[l]; } d -= h; }
      good = d <= may;
    }
    for (let n = 0; good && n < t; n++) { const l = touched[n], e = shaded(l, L + l, n * M) * behind[l]; E[L + l] += e; d += e; good = d <= may; }
    for (let n = 0; good && n < c; n++) if (!side[who[n]]) { d += hides(who[n], others[n] || (others[n] = new Float64Array(L))); good = d <= may; }
    if (good && FAR) {
      let free = 0; many = 0; if (d > 0) d = 0;
      for (let n = 0; n < t; n++) if (touched[n] >= NEAR) free += owed[touched[n] - NEAR];
      for (let n = 0; good && n < t; n++) {
        const l = touched[n], f = l - NEAR; if (f < 0) continue;
        looks += t - n; d += crossings(L + l, f);
        for (let m = n + 1; c > 1 && m < t; m++) {
          const h = touched[m], q = f * FAR + h - NEAR; if (h < NEAR || dear[q] === 0) continue;
          const now = across(L + l, L + h); if (now !== cut[q]) { d += now ? dear[q] : -dear[q]; if (many < turned.length) turned[many] = q; many++; }
        }
        free -= owed[f]; good = d - free <= more && many <= turned.length;
      }
      if (good) { d += alongside(t); good = d <= more; }
    }
    if (good) {
      for (let n = 0; n < t; n++) {
        const l = touched[n]; E[l] = E[L + l]; if (l >= NEAR && round[l] !== round[L + l]) curled = true; copy(L + l, l);
        for (let m = 0, q = n * M; m < M; m++) { const k = mid[m], z = k * L + l, v = own[q + m]; dark[k] += (v - hid[z]) * behind[l]; hid[z] = v; }
      }
      for (let n = 0; n < c; n++) {
        const i = who[n], v = others[n]; if (side[i]) continue;
        for (let l = 0, q = i * L; l < L; l++, q++) if (!mark[l]) { const w = (v[l] - hid[q]) * behind[l]; if (w !== 0) { E[l] += w; dark[i] += w; hid[q] = v[l]; } }
      }
      if (curled) list();
      for (let n = 0; n < t; n++) { const s = touched[n] < NEAR ? -1 : rank[touched[n] - NEAR]; if (s >= 0) retrace(K + s, s); }
      for (let n = 0; n < changes; n++) { const q = changed[n]; company += would[q] - close[q]; close[q] = would[q]; }
      for (let n = 0; FAR && n < many; n++) {
        const q = turned[n], f = (q / FAR) | 0, k = q - f * FAR, on = cut[q] ? 0 : 1, v = on ? dear[q] : -dear[q];
        cut[q] = cut[k * FAR + f] = on; owed[f] += v; owed[k] += v;
      }
    } else {
      if (was >= 0) become(one, was);
      for (let n = 0; n < c; n++) { const i = who[n]; put(i, wasX[i], wasY[i]); }
    }
    for (let n = 0; n < t; n++) mark[touched[n]] = 0;
    forget();
    return good;
  };

  // where nothing may stand on anything, what is moved shoves the rest out of its way, all along one axis: those beyond its middle on, those before it back
  const order = Int32Array.from(mid), sent = new Int8Array(N);
  const shove = (upright) => {
    const seeds = count; let any = false;
    for (let n = 0; n < seeds && !any; n++) {
      const j = who[n], x0 = nx[j] - BESIDE, x1 = nx[j] + W[j] + BESIDE, y0 = ny[j] - U[j] - UNDER, y1 = ny[j] + H[j] + UNDER;
      for (let m = 0; m < M && !any; m++) { const k = mid[m]; any = !moved[k] && x0 < X1[k] && x1 > X[k] && y0 < Y1[k] && y1 > Y[k] - U[k]; }
    }
    if (!any) return true;
    for (let on = 1; on >= -1; on -= 2) {
      const key = (i) => (upright ? (on > 0 ? Y[i] - U[i] : -Y1[i]) : on > 0 ? X[i] : -X1[i]);     // in the order they stand along the way
      for (let a = 1; a < M; a++) { const v = order[a], kv = key(v); let b = a - 1; while (b >= 0 && key(order[b]) > kv) { order[b + 1] = order[b]; b--; } order[b + 1] = v; }
      for (let a = 0; a < M; a++) {
        const k = order[a], k0 = X[k], k1 = X1[k], kt = Y[k] - U[k], kf = Y1[k]; if (moved[k]) continue; let to = NaN;
        for (let n = 0; n < count; n++) {
          const j = who[n], x = nx[j], x1 = x + W[j], t = ny[j] - U[j], f = ny[j] + H[j];
          if (x - BESIDE >= k1 || k0 - BESIDE >= x1 || t - UNDER >= kf || kt - UNDER >= f) continue;
          if (n < seeds ? (upright ? kt + kf >= t + f : k0 + k1 >= x + x1) !== on > 0 : sent[j] !== on) continue;
          const v = upright ? (on > 0 ? f + UNDER + U[k] : t - UNDER - H[k]) : on > 0 ? x1 + BESIDE : x - BESIDE - W[k];
          if (!(on > 0 ? v <= to : v >= to)) to = v;
        }
        if (to !== to) continue;
        if (held[k] || count >= how.firm) return false;
        sent[k] = on; go(k, upright ? X[k] : to, upright ? to : Y[k]);
      }
    }
    return true;
  };
  /** Moves a block, or two, and what stands in the way of it. */
  const attempt = (i, x, y, k, z, w) => { go(i, x, y); if (k !== undefined) go(k, z, w); if (!how.firm || shove(r() < 0.65)) judge(); else forget(); };

  /** A block made another of its shapes, a corner of it, or its middle, where it was. */
  const shapely = Int32Array.from([...loose].filter((i) => blocks[i].ways && blocks[i].ways.length > 1));
  const reshape = () => {
    const i = shapely[(r() * shapely.length) | 0], n = blocks[i].ways.length, was = way[i], w = W[i], h = H[i], fx = ((r() * 3) | 0) / 2, fy = ((r() * 3) | 0) / 2;
    become(i, (was + 1 + ((r() * (n - 1)) | 0)) % n); go(i, X[i] + (w - W[i]) * fx, Y[i] + (h - H[i]) * fy);
    if (!how.firm || shove(r() < 0.65)) judge(was); else { become(i, was); forget(); }
  };
  /** Where the frame of a side would stand best: across from the middle of what it joins. */
  const goal = (i) => {
    const o = joins[i]; let s = 0, w = 0;
    for (let e = 0; e < o.length; e++) { const l = o[e]; if (l < NEAR) { s += weight[l] * (A[l] === i ? Y[B[l]] + by[l] : Y[A[l]] + ay[l]); w += weight[l]; } }
    return w ? s / w - H[i] / 2 : Y[i];
  };
  /** A side's frames put in the order of what they join, each as near its goal as the others let it be. */
  const align = (v) => {
    if (v.length < 2) return;
    const goals = new Map(v.map((i) => [i, goal(i)])), o = v.slice().sort((p, q) => goals.get(p) + H[p] / 2 - goals.get(q) - H[q] / 2 || p - q);
    const tops = stack(o.map((i) => ({ at: goals.get(i) - U[i], tall: U[i] + H[i] })), room.h);
    o.forEach((i, n) => go(i, X[i], tops[n] + U[i]));
    if (judge()) o.forEach((i, n) => { v[n] = i; });
  };
  const S = columns[0].length + columns[1].length, share = loose.length ? S / Math.max(1, loose.length + S) * how.share : 1;
  // it cools in 8 to 256 even parts, the more the longer it is, and none takes more than its part of the looks
  const steps = loose.length || S > 1 ? how.steps : 0, most = steps * PLENTY; let halvings = 3; while (halvings < 8 && 125 << halvings < steps) halvings++;
  const PARTS = 1 << halvings, cool = cooling(how.hot, how.cold, halvings), nearer = cooling(1, 0.02, halvings), firmer = cooling(how.soft, how.hard, halvings), begun = looks; let reach = how.reach;
  const snap = (v) => Math.round(v / 10) * 10, about = () => (r() + r() + r() - 1.5) / 0.75 * reach, pick = () => loose[(r() * loose.length) | 0];
  for (let c = 0; c < PARTS && steps; c++) {
    if (c) afresh(NEAR);
    align(columns[0]); align(columns[1]);
    for (let s = Math.ceil(steps / PARTS), stop = begun + most * (c + 1) / PARTS; s > 0 && looks < stop; s--) {
      if (r() < share) {
        // a side's frame changes places with the one under it, or slides between its two neighbors
        const v = r() * S < columns[0].length ? columns[0] : columns[1], at = (r() * v.length) | 0, i = v[at], next = v[at + 1];
        if (r() < 0.5 && next !== undefined) { go(next, X[next], Y[i] - U[i] + U[next]); go(i, X[i], Y1[next] - H[i]); if (judge()) { v[at] = next; v[at + 1] = i; } continue; }
        const lo = (at ? Y1[v[at - 1]] : 0) + U[i], hi = (next !== undefined ? Y[next] - U[next] : Math.max(room.h, Y1[i])) - H[i]; if (hi <= lo) continue;
        go(i, X[i], Math.min(hi, Math.max(lo, r() < 0.4 ? goal(i) : Y[i] + about()))); judge();
        continue;
      }
      if (shapely.length && r() < (how.firm ? 0.03 : 0.06)) { reshape(); continue; }
      const i = pick(), k = pick(), q = r(), half = r() < 0.5 ? 0 : 0.5;
      if (q < (how.firm ? 0.3 : 0.18)) {
        // two that change places: along one way only where they stand in a column, or in a row
        if (k === i) continue;
        const over = how.firm && X[i] < X1[k] && X[k] < X1[i], beside_ = how.firm && !over && Y[i] < Y1[k] && Y[k] < Y1[i], [p, o] = (over ? Y[i] < Y[k] : X[i] < X[k]) ? [i, k] : [k, i];
        if (over) attempt(o, X[o], Y[p] - U[p] + U[o], p, X[p], Y1[o] - H[p]);
        else if (beside_) attempt(o, X[p], Y[o], p, X1[o] - W[p], Y[p]);
        else attempt(i, snap(X[k] + (W[k] - W[i]) * half), Y[k], k, snap(X[i] + (W[i] - W[k]) * half), Y[i]);
      } else if (how.firm ? q < 0.6 : q < 0.3) {
        // in line with another, or against it
        if (k === i) continue;
        const z = (r() * (how.firm ? 4 : 2)) | 0, w = how.firm ? (r() * 5) | 0 : 4, x = z === 0 ? X[k] : z === 1 ? X1[k] - W[i] : z === 2 ? X1[k] + BESIDE : X[k] - W[i] - BESIDE;
        attempt(i, x, w === 0 ? Y[k] : w === 1 ? Y1[k] + U[i] + UNDER : w === 2 ? Y[k] - U[k] - H[i] - UNDER : w === 3 ? Y1[k] - H[i] : Y[i]);
      } else if (!how.firm && q < 0.36) {
        // to the middle of what it is joined to
        const o = joins[i], n = o.length; if (!n) continue; let x = 0, y = 0;
        for (let e = 0; e < n; e++) { const l = o[e], b = A[l] === i ? B[l] : A[l]; x += X[b] + W[b] / 2; y += Y[b] + H[b] / 2; }
        attempt(i, snap(x / n - W[i] / 2 + about()), snap(y / n - H[i] / 2 + about()));
      } else { const z = r(); attempt(i, z < 0.35 ? X[i] : snap(X[i] + about()), z > 0.65 ? Y[i] : snap(Y[i] + about())); }
    }
    heat *= cool; reach = Math.max(15, reach * nearer); tight *= firmer;
  }
  // and in line with what is near, where that costs less than it is worth
  if (askew && steps) {
    heat = 0;
    for (let turn = 0; turn < 3; turn++) for (const i of loose) for (const k of mid) {
      if (k === i) continue;
      const close = (p0, p1, q0, q1) => (p0 < q0 ? q0 - p1 : p0 - q1) < NEARBY, by = (v) => v !== 0 && v < 2.5 * ALMOST && v > -2.5 * ALMOST;
      if (close(Y[i], Y1[i], Y[k], Y1[k])) for (const x of [X[k], (X[k] + X1[k] - W[i]) / 2, X1[k] - W[i]]) if (by(x - X[i])) { go(i, x, Y[i]); judge(); }
      if (close(X[i], X1[i], X[k], X1[k])) for (const y of [Y[k], (Y[k] + Y1[k] - H[i]) / 2, Y1[k] - H[i]]) if (by(y - Y[i])) { go(i, X[i], y); judge(); }
    }
  }
  let cost = blocks.reduce((s, b, i) => s + (b.ways ? b.ways[way[i]].price : 0), company);
  if (askew) for (const i of mid) cost += crooked(i) / 2;
  for (let l = 0; l < L; l++) cost += E[l];
  for (let i = 0; i < FAR; i++) cost += owed[i] / 2;
  return { x: X, y: Y, way, cost, looks };
}

/** Things one under another, in their order, each as near its own place as the others let it be, all of them from 0 to `room` if they fit: [{at, tall}] gives where each begins. */
export function stack(list, room = Infinity) {
  const runs = [], tops = []; let off = 0;
  for (const { at, tall } of list) {
    let k = { n: 1, sum: at - off }; off += tall;
    while (runs.length && runs[runs.length - 1].sum / runs[runs.length - 1].n > k.sum / k.n) { const p = runs.pop(); k = { n: p.n + k.n, sum: p.sum + k.sum }; }
    runs.push(k);
  }
  const most = Math.max(room, off) - off; let i = 0; off = 0;
  for (const k of runs) { const at = room === Infinity ? k.sum / k.n : Math.min(most, Math.max(0, k.sum / k.n)); for (let n = 0; n < k.n; n++, i++) { tops.push(at + off); off += list[i].tall; } }
  return tops;
}
