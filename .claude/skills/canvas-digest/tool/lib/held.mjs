// Drawing again in place. A shape moves only for a reason: the document changed it, what the document changed needs its room, or a person put something on
// it. So what the file has of a board stays where it is (`at`), a new thing goes to the best place free, and the sides, the tool's own, follow.
import { isOwn, ownKey } from './model.mjs';
import { besideOf } from './board.mjs';
import { pillId } from './current.mjs';
import { LEAST } from './pack.mjs';
import { inColumn } from './place.mjs';
import { byTitle } from './util.mjs';

export const HELD = { gap: 40, least: LEAST };   // the room round a thing put down again, and where a frame has none so large, the least

const isPill = (key) => key.includes('\u0000'), near = (a, b) => Math.abs(a - b) <= 1;
/** The room a thing takes, its name over it. */
const roomOf = (t, at = t.at) => ({ x: at[0], y: at[1] - (t.above || 0), w: t.w, h: t.h + (t.above || 0) });
const meet = (a, b, gap = -1) => a.x < b.x + b.w + gap && b.x < a.x + a.w + gap && a.y < b.y + b.h + gap && b.y < a.y + a.h + gap;

/** How much larger than asked the cards of a map are drawn in the file, by what most of them say. */
function scaleOf(pairs) {
  let best = { r: 1, n: 0 };
  for (const [t, b] of pairs) { const r = b.w / t.w, n = pairs.filter(([u, c]) => near(u.w * r, c.w) && near(u.h * r, c.h)).length; if (n > best.n) best = { r, n }; }
  return best.r;
}

/** How many of a container's ranked things ([rank, box] each) stand out of their order, at the least: without them the rest all runs one way. `isWrong(a, b)`: whether two don't, a's rank being the lower. */
function astray(list, isWrong) {
  const wrong = ([r, a], [q, b]) => (r < q ? isWrong(a, b) : q < r && isWrong(b, a)), left = list.map((t) => ({ t, n: list.filter((o) => wrong(t, o)).length }));
  for (let out = 0; ; out++) {
    const worst = left.reduce((m, c) => (c.n > m.n ? c : m), { n: 0 });
    if (!worst.n) return out;
    worst.n = 0;
    for (const c of left) if (c.n && wrong(c.t, worst.t)) c.n--;
  }
}

/**
 * Pills stay where the file has them: what the plan says of each is where it is, since the app leaves one there anyway while the document says the place it said last, and what is round it
 * makes room. One that a person moved in its frame has `at`, from the frame's corner. One they put in another frame of a side, or of a map's bands, is there. One they took out of all of
 * those is a thing on the board, or in the document's frame that it is in, and is `loose`. A frame that is left with none goes. `homes`, on the problem, says what holds each that isn't in
 * the frame `sides` put it in, null where that is the board itself. Returns the file's row of each pill that is where the plan has it, by its key.
 */
function pillsPut(problem, file, home) {
  const { board, sides, map } = problem, rows = new Map(), homes = problem.homes = {}, bands = map ? map.bands : [], outside = bands.filter((b) => b.side === 'into' || b.side === 'out');
  const within = (things, key) => { for (const t of things) { const f = t.key === key ? t : within(t.things || [], key); if (f) return f; } return null; };
  const sideOf = (f) => (sides.left.includes(f) ? 'left' : 'right'), taken = new Set();   // a map's one card is a pill at each side once the board is no map
  const follow = (p, f, ends) => {
    const [, far, row] = p.key.split('\u0000'), rowAt = (end) => file.pills.get(pillId(board, far, row) + end), r = ends.map(rowAt).find((k) => k && !taken.has(k)), up = r && file.holder.get(r);
    if (r) taken.add(r);
    if (!r || up === f.key) { if (r) rows.set(p.key, r); return; }
    const other = [...sides.left, ...sides.right, ...bands].find((o) => o.key === up && !o.bare);
    // whether the document may have had it in another of the tool's frames, by what the file has: at a side, in that of the board that what it stands for is on, or of what holds that, or in its
    // own (sides.mjs); on a map, with what points the same way
    const hadIn = () => {
      if (other.side) return other.side !== 'own' && !!rowAt(other.side === 'into' ? 'from' : 'to');
      return file.carried.has(far) || ['b:' + file.on.get(far), 'f:' + file.holder.get(far), 'b:' + far].some((h) => ownKey(sideOf(f), board, h) === up);
    };
    if (isOwn(up || '') && (!other || (!file.carried.has(r) && hadIn()))) return;
    if (!other && up === home && map && !bands.some((b) => b.loose)) bands.push(besideOf(board));
    const to = other || (up !== home ? within(problem.things, up) : map ? bands.find((b) => b.loose) : problem);
    if (!to) return;
    const from = f.pills || f.things;
    from.splice(from.indexOf(p), 1);
    (to.pills || to.things || (to.things = [])).push(p);
    homes[p.key] = up === home ? null : up; rows.set(p.key, r);
    if (!other) Object.assign(p, { above: 0, loose: true });
  };
  const all = [...sides.left.map((f) => [f, ['from']]), ...sides.right.map((f) => [f, ['to']]), ...outside.map((f) => [f, ['from', 'to']])].flatMap(([f, ends]) => (f.pills || f.things).map((p) => [p, f, ends]));
  for (const [p, f, ends] of all) follow(p, f, ends);
  // the tool puts none beside its column
  for (const f of [...sides.left, ...sides.right]) for (const p of f.pills) {
    const r = rows.get(p.key), b = r && file.at.get(r), c = file.at.get(f.key);
    if (b && c && (file.moved.has(r) || (!file.resized.has(f.key) && !inColumn(sideOf(f) === 'left', b.x - c.x, b.w, c.w)))) p.at = [b.x - c.x, b.y - c.y];
  }
  for (const side of ['left', 'right']) sides[side] = sides[side].filter((f) => f.pills.length);
  if (map) {
    map.bands = bands.filter((b) => b.things.length || !outside.includes(b));
    // a line to one that isn't on the map any more is laid with nothing of it
    const on = new Set(map.bands.flatMap((b) => [b.key, ...b.things.map((t) => t.key)])), isOn = (l) => on.has(l.from) && on.has(l.to);
    problem.lines = problem.lines.concat(map.lines.filter((l) => !isOn(l)).map((l) => Object.assign({}, l, { from: { key: l.from }, to: { key: l.to } })));
    map.lines = map.lines.filter(isOn);
  }
  // one that says a name is as large as the file has it, while the arrow that makes it goes into it there: apply leaves it so, and one drawn anew is wider or narrower once a container on
  // its place's line, or the file, is called something else
  for (const [p] of all) {
    const r = rows.get(p.key), b = !p.shows && file.at.get(r);
    if (!b || !file.arrows.get(r).includes(p.by)) continue;
    // one a person made large shows its card, and no arrow comes in level at that
    if (!near(p.h, b.h)) for (const l of problem.lines) for (const end of [l.from, l.to]) if (end.key === p.key) delete end.y;
    Object.assign(p, { w: b.w, h: b.h });
  }
  return rows;
}

/**
 * Says on a board's problem (board.mjs) what the file has of it. `file`: `fileFrom`'s (current.mjs). On each thing the file has in the same container: `at`, from the
 * top-left of what holds it, and a frame's size; `firm`, a person put it there; `sized`, they gave it its size; `grew`, it isn't the size it was (`was`). `kept`
 * on the problem where nothing is to move: everything has `at`, and `kept` is the frames of its sides, which have it too, with their pills as `things`.
 */
export function hold(problem, file) {
  const home = problem.board === 'root' ? null : problem.board, origin = { x: 0, y: 0 };
  let bands = problem.map ? problem.map.bands : [], rows = new Map();   // the pills', by their keys
  const rowOf = (key) => (isPill(key) ? rows.get(key) : key);
  const found = (key, holder) => { const row = rowOf(key); return row != null && (isPill(key) || (file.holder.get(row) === holder && file.on.get(row) === problem.board)) ? file.at.get(row) || null : null; };
  // what a band holds, in it or on the board: a band of the tool's may have come round what the file has, or gone from round it
  const inBand = (t, b) => found(t.key, b.bare ? home : b.key) || (b.bare || !file.at.has(b.key) ? found(t.key, b.bare ? b.key : home) : null);
  // what is on the board itself, where a band of the tool's may have held it while the board was a map
  const onBoard = (key) => { const up = file.holder.get(key); return found(key, up != null && isOwn(up) && file.holder.get(up) === home ? up : home); };
  // ranked things keep running the way the file has them, down or across; asked to run the other way, the board is laid out afresh
  const ranked = (things, holder) => [things.filter((t) => t.rank != null && !file.held.has(t.key)).map((t) => [t.rank, found(t.key, holder)]), ...things.flatMap((t) => (t.things ? ranked(t.things, t.key) : []))];
  const inRow = bands.filter((b) => !b.loose).flatMap((b, i) => (b.bare ? b.things : [b]).filter((t) => !file.held.has(t.key)).map((t) => [i, t === b ? found(b.key, home) : inBand(t, b)]));
  const lists = [...ranked(problem.things, home), inRow].map((list) => list.filter(([, b]) => b)), outOf = (isWrong) => lists.reduce((n, list) => n + astray(list, isWrong), 0);
  const more = outOf((a, b) => b.y < a.y + a.h - 1) - outOf((a, b) => b.x < a.x + a.w - 1);   // than across, are out of order if they run down
  if (problem.across === false ? more > 0 : problem.across && more < 0) return problem;
  if (more) problem.across = more > 0;
  rows = pillsPut(problem, file, home);
  if (problem.map) bands = problem.map.bands;
  let same = true, some = false;
  const put = (t, b, from) => {
    if (!b) { same = false; for (const k of t.things || []) put(k, null, null); return; }
    some = true;
    t.at = [b.x - from.x, b.y - from.y];
    if (b.x + b.w > from.x + from.w + 1 || b.y + b.h > from.y + from.h + 1) same = false;   // it sticks out of its frame, which grows
    if (file.held.has(rowOf(t.key))) t.firm = true;
    if (file.resized.has(t.key)) t.sized = true;
    // a card a person gave a size is as the file has it, but for one measured at its width that is another height: that follows from what it holds
    if (t.things || t.frame || (near(t.w, b.w) ? near(t.h, b.h) : t.sized)) { t.w = b.w; t.h = b.h; } else { t.grew = true; t.was = { w: b.w, h: b.h }; same = false; }
    for (const k of t.things || []) put(k, found(k.key, t.key), b);
  };
  for (const t of problem.things) put(t, onBoard(t.key), origin);
  const cards = bands.flatMap((b) => b.things.filter((t) => !t.fixed).map((t) => [t, inBand(t, b)])), scale = scaleOf(cards.filter(([, b]) => b));
  for (const [t] of cards) { t.w = Math.round(t.w * scale); t.h = Math.round(t.h * scale); }
  const loose = [];   // what stands on the board itself, in a band with nothing round it
  for (const b of bands) {
    const box = b.bare ? null : found(b.key, home);
    if (box) { put(b, box, origin); continue; }
    if (!b.bare) same = false;
    for (const t of b.things) { put(t, inBand(t, b), origin); if (b.bare) loose.push(Object.assign({}, t)); }
    round(b, b.bare ? 0 : HELD.gap);
    if (!b.bare && b.at) b.grew = true;   // a frame that came round them
  }
  if (!some) return problem;
  // the sides stay only where all of the board does: the same frames with the same pills, and nothing on them that a person moved
  const sides = [...problem.sides.left, ...problem.sides.right].map((f) => Object.assign({}, f, { things: f.pills.map((p) => Object.assign({}, p)) }));
  for (const f of sides) { put(f, found(f.key, home), origin); if (file.count.get(f.key) !== f.pills.length) same = false; }
  const wanted = new Set([...sides, ...bands].map((f) => f.key));
  if ((file.own.get(home) || []).some((k) => !wanted.has(k))) same = false;
  if (same && !clashes([...problem.things, ...sides, ...bands.filter((b) => !b.bare), ...loose])) problem.kept = sides;
  return problem;
}

/** A band that isn't in the file is round what the file has of its `things`, `pad` from them: `at`, `w` and `h` for it, and their places from its corner. */
export function round(band, pad = 0) {
  const had = band.things.filter((t) => t.at), [x, y] = [0, 1].map((i) => Math.min(...had.map((t) => t.at[i])) - pad), far = (i, k) => Math.max(...had.map((t) => t.at[i] + (t.was || t)[k])) + pad;
  if (!had.length) return band;
  Object.assign(band, { at: [x, y], w: far(0, 'w') - x, h: far(1, 'h') - y });
  for (const t of band.things) if (t.at) t.at = [t.at[0] - x, t.at[1] - y];
  return band;
}

/**
 * Bands with what a person put somewhere out of them: each such frame, and each such thing of a band with nothing round it, is a band of its own, `loose`, after the others,
 * as where it is says nothing of where the rest of its band is. So is each card beside the band it would be in.
 */
export function loosened(bands) {
  const stack = [], loose = [];
  for (const b of bands) {
    const firm = b.bare ? b.things.filter((t) => t.at && (t.firm || t.loose || b.loose)) : [], onBoard = (t) => (t.at ? Object.assign({}, t, { at: [b.at[0] + t.at[0], b.at[1] + t.at[1]] }) : t);
    if (b.firm) { loose.push(Object.assign({}, b, { loose: true })); continue; }
    for (const t of firm) loose.push(Object.assign(round({ key: b.key + '\u0000' + t.key, bare: true, things: [onBoard(t)] }), { loose: true }));
    if (!firm.length) stack.push(b);
    else if (firm.length < b.things.length) stack.push(round({ key: b.key, title: b.title, bare: true, things: b.things.filter((t) => !firm.includes(t)).map(onBoard) }));
  }
  return stack.concat(loose);
}

/** Whether something a person put where it is, or that grew, is on another thing beside it, at any depth. */
const clashes = (things) => things.some((t, i) => (t.things && clashes(t.things)) || things.some((o, j) => j > i && t.at && o.at && isNew(t, o) && meet(roomOf(t), roomOf(o))));

/** The clear place nearest where a thing was, beside the others: `inside`, what holds it, whose size it keeps to if it can. */
function clearPlace(t, others, inside) {
  const rooms = others.map((o) => roomOf(o)), [x, y] = t.at, above = t.above || 0;
  for (const gap of [HELD.gap, HELD.least]) {
    const xs = [x], ys = [y];
    for (const r of rooms) { xs.push(r.x - gap - t.w, r.x + r.w + gap); ys.push(r.y - gap - t.h, r.y + r.h + gap + above); }
    if (inside) { xs.push(HELD.gap); ys.push(HELD.gap); }
    xs.sort((p, q) => Math.abs(p - x) - Math.abs(q - x)); ys.sort((p, q) => Math.abs(p - y) - Math.abs(q - y));   // the nearest first, so that few need be tried
    let best = null;
    for (const px of xs) for (const py of ys) {
      const grows = !!inside && (px + t.w > inside.w - HELD.least || py + t.h > inside.h - HELD.least), far = (px - x) * (px - x) + (py - y) * (py - y);
      if (inside && (px < HELD.least || py - above < HELD.least)) continue;
      if (best && (grows > best.grows || (grows === best.grows && far >= best.far))) continue;
      const room = roomOf(t, [px, py]);
      if (!rooms.some((r) => meet(room, r, gap - 1))) best = { at: [px, py], grows, far };
    }
    if (best && (!best.grows || gap === HELD.least)) return best.at;
  }
  return t.at;
}

/** Where the middle of each thing is that has a place, from the board's origin: a Map by key. */
function middles(things, from = [0, 0], out = new Map()) {
  for (const t of things) if (t.at) { const x = from[0] + t.at[0], y = from[1] + t.at[1]; out.set(t.key, [x + t.w / 2, y + t.h / 2]); middles(t.things || [], [x, y], out); }
  return out;
}

/**
 * What is new in a frame the file has is put down in it before the rest is placed, so that as little stirs as can: where the frame comes to cover the fewest of
 * the things beside it, then where it grows the least, then nearest what `lines` join it to. A new frame is left to the placer, with what is in it.
 */
export function putDown(things, lines) {
  const at = middles(things), joined = new Map(), join = (a, b) => { if (!joined.has(a)) joined.set(a, []); joined.get(a).push(b); };
  for (const l of lines) { join(l.from.key, l.to.key); join(l.to.key, l.from.key); }
  const fill = (list, from) => {
    for (const t of list) if (t.at && t.things) {
      const corner = [from[0] + t.at[0], from[1] + t.at[1]], beside = list.filter((o) => o !== t && o.at && !meet(roomOf(o), roomOf(t))).map((o) => roomOf(o));
      fill(t.things, corner);
      const reach = (x, y, k) => ({ w: Math.max(t.w, x + k.w + HELD.gap), h: Math.max(t.h, y + k.h + HELD.gap) }), grow = (size) => { if (size.w > t.w || size.h > t.h) Object.assign(t, size, { grew: true }); };
      for (const k of t.things.filter((o) => o.at && o.grew)) grow(reach(k.at[0], k.at[1], k));
      for (const k of t.things.filter((o) => !o.at && !o.things).sort((p, q) => q.w * q.h - p.w * p.h || byTitle(p.key, q.key))) {
        const above = k.above || 0, rooms = t.things.filter((o) => o.at).map((o) => roomOf(o)), ends = (joined.get(k.key) || []).map((e) => at.get(e)).filter(Boolean), xs = [HELD.gap], ys = [HELD.gap + above];
        for (const r of rooms) { xs.push(r.x, r.x + r.w + HELD.gap); ys.push(r.y + above, r.y + r.h + HELD.gap + above); }
        let best = null;
        for (const x of xs) for (const y of ys) {
          if (rooms.some((r) => meet(roomOf(k, [x, y]), r, HELD.gap - 1))) continue;
          const size = reach(x, y, k), room = roomOf(Object.assign({}, t, size)), middle = [corner[0] + x + k.w / 2, corner[1] + y + k.h / 2];
          const cost = [beside.filter((r) => meet(room, r)).length, size.w * size.h, ends.reduce((s, e) => s + Math.abs(e[0] - middle[0]) + Math.abs(e[1] - middle[1]), 0), y, x], i = best ? cost.findIndex((c, j) => c !== best.cost[j]) : 0;
          if (i >= 0 && (!best || cost[i] < best.cost[i])) best = { cost, x, y, size, middle };
        }
        if (!best) continue;
        k.at = [best.x, best.y];
        at.set(k.key, best.middle);
        grow(best.size);
      }
    }
  };
  fill(things, [0, 0]);
}

const STAYS = 3;
/** Who gives way to whom: what a person put where it is comes first, and of that what grew; then what grew, what stays as the file has it, what `moved` along with others or is a pill
 *  that a person took out of its side (`loose`), and what is `fresh`. */
const rankOf = (t) => (t.firm ? (t.grew ? 0 : 1) : t.grew ? 2 : t.fresh ? 5 : t.moved || t.loose ? 4 : STAYS);
/** Whether two things that stand on each other do so for a reason that is new: one isn't as the file has it, or a person put it there, though not on what they put there too, or on a pill they put
 *  there before. */
const isNew = (t, o) => (t.firm && o.firm ? !!(t.grew || o.grew) : [t, o].some((p) => p.grew || p.fresh || p.moved) || ((t.firm || o.firm) && [t, o].every((p) => p.firm || !p.loose)));

/**
 * What stands on something goes to the clear place nearest where it was, where the one or the other isn't as the file has it: a person put it there, it grew, it was moved along, or it is new.
 * What a person put where it is gives way only to another such that grew, and what only stood on another in the file stays. Returns the keys of what was put elsewhere.
 */
export function makeRoom(things, inside = null) {
  const moved = [];
  for (const t of things) if (t.things) moved.push(...makeRoom(t.things, t));
  const held = things.filter((t) => t.at).sort((p, q) => rankOf(p) - rankOf(q) || byTitle(p.key, q.key)), put = [];
  for (const t of held) {
    if (put.some((o) => isNew(t, o) && meet(roomOf(t), roomOf(o)))) { t.at = clearPlace(t, held.filter((o) => o !== t), inside); moved.push(t.key); }
    put.push(t);
  }
  return moved;
}

/** What a placing made larger, among things the file has: each `grew`, and what is new now has its place, so that `makeRoom` can put elsewhere what it covers. */
export function settled(things, boxes) {
  let grew = false;
  for (const t of things) {
    const b = boxes[t.key];
    if (!b) continue;
    if (t.at && t.things && (b.w > t.w + 1 || b.h > t.h + 1)) t.grew = grew = true;
    t.at = [b.x, b.y]; t.w = b.w; t.h = b.h;
    if (t.things && settled(t.things, boxes)) grew = true;
  }
  return grew;
}
