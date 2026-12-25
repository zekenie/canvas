// The tests of the two placers (lib/place.mjs, lib/bands.mjs), run by run.js: pure functions over numbers, so nothing here needs a document or the app.
import { placeBoard } from '../lib/place.mjs';
import { placeBands } from '../lib/bands.mjs';
import { courses, pairs } from '../lib/afar.mjs';
import { FINE, random, strokes } from '../lib/curves.mjs';
import { levelPath } from '../lib/health.mjs';

const VIEW = { w: 1440, h: 900 };
const card = (key, w = 240, h = 120, more = {}) => ({ key, w, h, above: 27, minW: 90, ...more });
const frame = (key, things, more = {}) => ({ key, w: 640, h: 400, above: 28, minW: 180, things, ...more });
const group = (key, pills) => ({ key, minW: 120, above: 28, pills: pills.map((p) => ({ key: p, w: 180, h: 40 })) });
const link = (from, to, n = 1) => ({ from: typeof from === 'string' ? { key: from } : { key: from[0], y: from[1] }, to: typeof to === 'string' ? { key: to } : { key: to[0], y: to[1] }, n });

/** What stands on what, or out of what holds it: nothing, on a board that is placed right. */
function faults(input, out) {
  const bad = [], hit = (a, b) => a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;
  const among = (list, boxes) => { for (let i = 0; i < list.length; i++) for (let j = 0; j < i; j++) if (hit(boxes[list[i].key], boxes[list[j].key])) bad.push(list[j].key + ' and ' + list[i].key); };
  const within = (k, holder, box) => { if (box.x < 0 || box.y < 0 || box.x + box.w > holder.w || box.y + box.h > holder.h) bad.push(k + ' out of what holds it'); };
  const walk = (list) => { among(list, out.boxes); for (const t of list) if (t.things) { for (const k of t.things) within(k.key, out.boxes[t.key], out.boxes[k.key]); walk(t.things); } };
  walk(input.things);
  const sides = [...((input.sides || {}).left || []), ...((input.sides || {}).right || [])];
  among([...input.things, ...sides], out.boxes);
  for (const g of sides) { among(g.pills, out.pills); for (const p of g.pills) within(p.key, out.boxes[g.key], out.pills[p.key]); }
  return bad;
}

/**
 * The frames whose name has something in its way at a zoom. The app writes it as large at every zoom, 18 points high, and raises it clear over the name of the first card in it, by 4. That one
 * reaches 27 over its card, under 35% 20.5, where it is written smaller, under 25% smaller with the card, and under 20% it is a bar.
 * `among`: the things of a board or of a frame, whose places are in `boxes`; `beside`, what else is there.
 */
export function unnamed(among, boxes, zoom, beside = []) {
  const points = (n) => n / zoom, card = zoom < 0.35 ? points(6.5) + (zoom < 0.2 ? 28.8 : Math.min(points(14), 56)) : points(27), all = [...among, ...beside].map((t) => boxes[t.key]);
  const over = (t) => Math.max(points(9), ...(t.things || []).map((k) => (k.things ? over(k) : k.above ? card : 0) + points(22) - boxes[k.key].y));
  const shut = among.filter((t) => t.things && t.above && all.some((b) => {
    const f = boxes[t.key]; return b !== f && b.x < f.x + f.w && b.x + b.w > f.x && b.y < f.y && b.y + b.h > f.y - over(t);
  }));
  return [...shut.map((t) => t.key), ...among.flatMap((t) => unnamed(t.things || [], boxes, zoom))];
}

/** Whether a line between two boxes, from the middle of one's facing side to the other's, runs over a third. */
function crosses(a, b, c) {
  const end = (p, q) => (p.x + p.w <= q.x ? p.x + p.w : q.x + q.w <= p.x ? p.x : p.x + p.w / 2), x = end(a, b), y = a.y + a.h / 2, u = end(b, a) - x, v = b.y + b.h / 2 - y;
  for (let i = 0; i <= 100; i++) { const px = x + u * i / 100, py = y + v * i / 100; if (px > c.x && px < c.x + c.w && py > c.y && py < c.y + c.h) return true; }
  return false;
}

/** Of a board's ten heaviest lines between two of its things, seen whole: how many have three fifths of their way to themselves, behind nothing and with no other line that shows within 5 points. */
function open(input, out) {
  const { zoom } = out.measures, boxes = input.things.map((t) => out.boxes[t.key]), at = new Map(input.things.flatMap((t, i) => [t, ...t.things].map((k) => [k.key, i])));
  const far = pairs(boxes, input.lines.map((l) => ({ a: at.get(l.from.key), b: at.get(l.to.key), n: l.n }))), pen = strokes(far.length, 1), { left, right, top, foot } = pen;
  const { divide, lay } = courses(far, zoom, pen, boxes.map((b) => b.x), boxes.map((b) => b.y), boxes.map((b) => b.x + b.w), boxes.map((b) => b.y + b.h));
  divide(); far.forEach((l, f) => lay(f, f));
  const all = far.map((l, f) => f), most = [...all].sort((p, q) => far[q].n - far[p].n || p - q).slice(0, 10), show = all.filter((f) => far[f].n > 2 || most.includes(f));
  return most.filter((f) => {
    pen.trace(f, 0, 0); const long = pen.along(0, f, 1e9); let shut = 0;
    boxes.forEach((b, i) => { if (i !== far[f].a && i !== far[f].b && left[f] < b.x + b.w && right[f] > b.x && top[f] < b.y + b.h && foot[f] > b.y) shut += pen.inside(f, b.x, b.y, b.x + b.w, b.y + b.h); });
    pen.trace(f, 0, 10 / zoom); for (const h of show) if (h !== f) shut += pen.along(0, h, 5 / zoom);
    return shut <= 0.4 * long;
  }).length;
}

/** One number for all of an answer, so that both engines can be held to the same one. */
const print = (v) => { let h = 0x811c9dc5; for (const c of JSON.stringify(v)) h = Math.imul(h ^ c.charCodeAt(0), 0x01000193); return (h >>> 0).toString(16); };

/** A board of any kind, by a seed: up to a dozen things in the middle, frames of cards, of frames and of nothing, and cards; sides of pills; lines between any two, from rows and from the whole. */
function anyBoard(seed) {
  const r = random(seed), some = (n) => (r() * n) | 0, cards = [], pills = [];
  const one = (key) => { cards.push(key); return card(key, 180 + some(240), 60 + some(300), { minW: 40 + some(120) }); };
  const hold = (key, deep) => frame(key, Array.from({ length: some(6) }, (_, i) => (deep < 2 && r() < 0.15 ? hold(key + 'f' + i, deep + 1) : one(key + 'c' + i))), { minW: 40 + some(190) });
  const things = Array.from({ length: some(12) }, (_, i) => (r() < 0.7 ? hold('t' + i, 0) : one('t' + i)));
  const column = (name) => Array.from({ length: some(8) }, (_, i) => { const own = Array.from({ length: 1 + some(5) }, (_, k) => name + i + 'p' + k); pills.push(...own); return { ...group(name + i, own), minW: 60 + some(150) }; });
  const sides = { left: column('L'), right: column('R') }, lines = [], end = (key) => (key.includes('p') || r() < 0.2 ? key : [key, 40 + 24 * some(4)]);
  for (let k = cards.length ? some(3 * cards.length) : 0; k > 0; k--) {
    const a = cards[some(cards.length)], b = cards[some(cards.length)], p = pills[some(pills.length)], left = p && p[0] === 'L';
    if (p && r() < 0.5) lines.push(left ? link(p, end(a)) : link(end(a), p)); else if (a !== b) lines.push(link(end(a), end(b), 1 + some(4)));
  }
  return { view: VIEW, things, sides, lines };
}
/** A map of any kind, by a seed: one to four bands of up to a dozen cards, of the sizes modules have, or of any if they are fixed; arrows between any two, some strong. */
function anyMap(seed) {
  const r = random(seed), some = (n) => (r() * n) | 0, fixed = r() < 0.4, sizes = [[240, 160], [240, 160], [290, 190], [360, 230], [620, 290]];
  const bands = Array.from({ length: 1 + some(4) }, (_, i) => ({
    key: 'b' + i, title: 'Band ' + i, ...(r() < 0.2 && { bare: true }), things: Array.from({ length: some(12) }, (_, k) => {
      const [w, h] = fixed ? [200 + some(500), 120 + some(400)] : sizes[some(5)];
      return { key: 'b' + i + 't' + k, w, h, above: some(3) ? 27 : 0, ...(fixed && { fixed }) };
    }),
  }));
  const all = bands.flatMap((b) => b.things.map((t) => t.key)), lines = [];
  for (let k = all.length > 1 ? some(2 * all.length) : 0; k > 0; k--) { const from = all[some(all.length)], to = all[some(all.length)]; if (from !== to) lines.push({ from, to, n: 1 + some(5), strong: r() < 0.4 }); }
  return { view: VIEW, bands, lines, across: r() < 0.3 };
}
/** Types on a board, by a seed, and what they are to each other: each a pill (`hub`) with one link in and one out, which the app draws as one line. */
function anyTypes(seed) {
  const r = random(seed), some = (n) => (r() * n) | 0, n = 5 + some(4), things = Array.from({ length: n }, (_, i) => card('T' + i, 260, 140 + 20 * some(9))), lines = [], hubs = [];
  for (let k = 0; k < n + 2; k++) {
    const a = 'T' + some(n), b = 'T' + some(n), key = 'is' + k; if (a === b) continue;
    hubs.push([a, key, b]); things.push(card(key, 70 + some(40), 26, { above: 0 })); lines.push({ ...link(a, key), through: key }, { ...link(key, b), through: key });
  }
  return { things, lines, hubs };
}
/** A few notes as a person might put on a board, by a seed, with an arrow or two each. */
function anyFew(seed) {
  const r = random(seed), some = (n) => (r() * n) | 0, n = 4 + some(5), things = Array.from({ length: n }, (_, i) => card('t' + i, 200, 100 + 40 * some(3))), lines = [];
  for (let k = n + some(4); k > 0; k--) { const a = some(n), b = some(n); if (a !== b) lines.push(link('t' + a, 't' + b)); }
  return { view: VIEW, things, lines };
}
/** A plan, by a seed: three to six stages, given in any order, each a note or a frame of up to four that mostly lead on to one another, with an arrow or two to the next; whole things joined. */
function anyPlan(seed) {
  const r = random(seed), some = (n) => (r() * n) | 0, many = Array.from({ length: 3 + some(4) }, () => 1 + some(4)), order = many.map((_, i) => i), lines = [];
  for (let i = many.length - 1; i > 0; i--) { const k = some(i + 1); [order[i], order[k]] = [order[k], order[i]]; }
  many.forEach((n, i) => {
    for (let k = 1; k < n; k++) if (r() < 0.7) lines.push(link(`s${i}n${k - 1}`, `s${i}n${k}`));
    for (let k = i ? 1 + some(2) : 0; k > 0; k--) lines.push(link(`s${i - 1}n${some(many[i - 1])}`, `s${i}n${some(n)}`));
  });
  const notes = (i) => Array.from({ length: many[i] }, (_, k) => card(`s${i}n${k}`, 300, 200, { above: 0 }));
  return { view: VIEW, things: order.map((i) => (many[i] > 1 ? frame('s' + i, notes(i)) : notes(i)[0])), lines };
}
/** How long such a line is, by the way between the two things it joins: part of a circle by their middles and the pill's; without end where it is more than half of one. */
export function roundness(...boxes) {
  const [a, p, b] = boxes.map((q) => [q.x + q.w / 2, q.y + q.h / 2]), u = [p[0] - a[0], p[1] - a[1]], v = [b[0] - p[0], b[1] - p[1]], turn = Math.abs(Math.atan2(u[0] * v[1] - u[1] * v[0], u[0] * v[0] + u[1] * v[1]));
  return turn > Math.PI / 2 + 1e-9 ? Infinity : turn ? turn / Math.sin(turn) : 1;
}
/** The same map as it was drawn, everything held where it stands but the things named in `but`. */
const drawn = (input, out, but = []) => ({
  ...input, bands: input.bands.map((b) => {
    const { x, y, w, h } = out.boxes[b.key];
    return { ...b, at: [x, y], w, h, things: b.things.map((t) => { const c = out.boxes[t.key]; return { ...t, w: c.w, h: c.h, ...(!but.includes(t.key) && { at: [c.x, c.y] }) }; }) };
  }),
});

export async function placeTests({ test, assert, eq }) {
  await test('placeBoard: every thing, side frame and pill has a box, and nothing stands on anything else', async function () {
    const input = {
      view: VIEW,
      things: [frame('a', [card('a1'), card('a2'), frame('in', [card('i1'), card('i2')])]), frame('b', [card('b1', 300, 400)]), card('loose'), frame('empty', [])],
      sides: { left: [group('L', ['l1', 'l2'])], right: [group('R', ['r1']), group('S', ['s1', 's2', 's3'])] },
      lines: [link('l1', ['a1', 30]), link('l2', ['i2', 30]), link(['a1', 54], ['b1', 30]), link(['b1', 78], 'r1'), link(['i1', 30], 's2'), link('a', 'loose'), link('loose', 's3')],
    }, out = placeBoard(input);
    eq(Object.keys(out.boxes).sort(), ['L', 'R', 'S', 'a', 'a1', 'a2', 'b', 'b1', 'empty', 'i1', 'i2', 'in', 'loose']);
    eq(Object.keys(out.pills).sort(), ['l1', 'l2', 'r1', 's1', 's2', 's3']);
    eq(faults(input, out), []);
    assert(out.boxes.L.x + out.boxes.L.w < out.boxes.a.x && out.boxes.R.x > out.boxes.b.x + out.boxes.b.w, 'the sides stand at the sides');
    for (const box of [...Object.values(out.boxes), ...Object.values(out.pills)]) for (const v of [box.x, box.y, box.w, box.h]) assert(Number.isInteger(v), 'whole numbers: ' + JSON.stringify(box));
  });

  await test('placeBoard: on any board nothing stands on anything else, and every frame is as wide as its name needs, and as clear over it, where all of the board is seen', async function () {
    for (let seed = 1; seed <= 40; seed++) {
      const input = anyBoard(seed), out = placeBoard(input), { zoom } = out.measures;
      eq(faults(input, out), [], 'board ' + seed);
      const named = (list) => { for (const t of list) { if (t.things || t.pills) { const { w } = out.boxes[t.key]; assert(w * zoom >= t.minW || w >= 1000, `board ${seed}: ${t.key} is ${w} wide at ${zoom}, its name ${t.minW}`); } named(t.things || []); } };
      named(input.things); named(input.sides.left); named(input.sides.right);
      const sides = [...input.sides.left, ...input.sides.right]; eq(unnamed(input.things, out.boxes, zoom, sides), [], `board ${seed}: what is in the way of a name at ${zoom}`);
      if (zoom > 0.2) eq(unnamed(input.things, out.boxes, 0.2, sides).filter((k) => input.things.some((t) => t.key === k)), [], `board ${seed}, seen at 20%`);
    }
  });

  await test('placeBoard: what is joined most is joined over open ground: the ten heaviest pairs have next to nothing between them', async function () {
    let hidden = 0;
    for (let seed = 1; seed <= 6; seed++) {
      const r = random(seed), some = (n) => (r() * n) | 0, things = Array.from({ length: 9 }, (_, i) => frame('t' + i, Array.from({ length: 1 + some(3) }, (_, k) => card(`t${i}c${k}`, 200 + some(200), 80 + some(200)))));
      const pairs = new Map();
      for (let k = 0; k < 36; k++) { const a = some(9), b = some(9); if (a !== b) pairs.set(`${Math.min(a, b)} ${Math.max(a, b)}`, [`t${a}`, `t${b}`]); }
      const most = [...pairs.values()], { boxes } = placeBoard({ view: VIEW, things, lines: most.map(([a, b], i) => link([a + 'c0', 40], [b + 'c0', 40], i < 10 ? 20 - i : 1)) });
      hidden += most.slice(0, 10).filter(([a, b]) => things.some(({ key }) => key !== a && key !== b && crosses(boxes[a], boxes[b], boxes[key]))).length;
    }
    assert(hidden <= 9, `${hidden} of 60 have something between them`);
  });

  await test('placeBoard: the heaviest lines can be told apart, where most of them lead to one thing', async function () {
    let apart = 0;
    for (const seed of [1, 3]) {
      const r = random(seed), some = (n) => (r() * n) | 0, things = Array.from({ length: 14 }, (_, i) => frame('t' + i, [card('c' + i, 300 + some(200), i ? 100 + some(250) : 900)])), by = new Map();
      for (let k = 1; k <= 9; k++) by.set('0 ' + k, link(['c' + k, 40], ['c0', 40 + 24 * some(20)], 20 - k));
      for (let k = 0; k < 30; k++) { const a = 1 + some(13), b = 1 + some(13), key = Math.min(a, b) + ' ' + Math.max(a, b); if (a !== b && !by.has(key)) by.set(key, link(['c' + a, 40], ['c' + b, 40], 1 + some(4))); }
      const input = { view: VIEW, things, lines: [...by.values()] }; apart += open(input, placeBoard(input));
    }
    assert(apart >= 17, `${apart} of 20 have most of their way to themselves`);
  });

  await test('a line from afar: those that meet one side of a thing share it, in the order of what they lead to', async function () {
    // a thing 400 high and three at its right that it leads to: at 25% each line asks for 15.2 of that side, and is given two and a half times as much
    const X = [0, 1000, 1000, 1000], Y = [0, 50, 150, 250], X1 = [200, 1200, 1200, 1200], Y1 = [400, 150, 250, 350], far = [1, 2, 3].map((b) => ({ a: 0, b, n: 1, wide: 0.8 }));
    const pen = strokes(3), { divide, lay } = courses(far, 0.25, pen, X, Y, X1, Y1), ends = () => far.map((l, f) => { lay(f, f); return Math.round(pen.ly[f]); });
    divide(); eq(ends(), [162, 200, 238]);
    Y[1] += 30; Y1[1] += 30; eq(ends(), [172, 200, 238], 'an end follows what it leads to, as far as it has a say'); divide(); eq(ends(), [172, 210, 248]);
    X[1] = 0; X1[1] = 200; Y[1] = 900; Y1[1] = 1000; eq(ends(), [360, 210, 248], 'and one that leaves by another side has it to itself');
  });

  await test('a line from afar: how much of one runs alongside another', async function () {
    const pen = strokes(5, 1), { run, turn, trace, along } = pen;
    run(0, 0, 0, 0, 1000, 400); run(1, 0, 0, 3, 1000, 403); run(2, 0, 0, 400, 1000, 0); turn(3, 0, 0, 0, 900, 100); turn(4, 0, 0, 0, 900, 104);
    trace(0, 0, 0); const long = along(0, 0, 1e9);
    assert(long > 1077 && long < 1110, `how long it is: ${long}`);
    assert(along(0, 1, 5) > 0.95 * long && along(0, 1, 1) < 0.5 * long, `one 3 lower: ${along(0, 1, 5)}, and within 1 ${along(0, 1, 1)}`);
    assert(along(0, 2, 5) < 0.12 * long, `one across it: ${along(0, 2, 5)}`);
    trace(0, 0, 100); assert(along(0, 1, 5) < long - 100, 'its ends are left out');
    trace(3, 0, 0); assert(along(0, 4, 5) > 850 && along(0, 0, 5) < 150, `two that go round: ${along(0, 4, 5)}, and one that leads away: ${along(0, 0, 5)}`);
  });

  await test('a level arrow leaves by the side the app has it leave by, and comes in by the one it has it come in by', async function () {
    // the app's own (ArrowGeometry), of the same boxes: each end, its box, and where the arrow starts, and stops short of the other end
    const whole = { y: 16, whole: true }, listed = { y: 44, whole: true }, first = { y: 44, whole: true, sides: true }, row = (y) => ({ y }), pill = { y: 20, whole: true };
    const said = [
      [whole, [931, 530, 240, 160], pill, [1599, 378, 105, 40], [1171, 546], [1587, 398]], [pill, [83, 162, 105, 40], whole, [529, 74, 300, 200], [188, 182], [517, 90]],
      [listed, [931, 530, 240, 160], pill, [1599, 378, 105, 40], [1171, 574], [1587, 398]], [whole, [760, 50, 240, 160], whole, [360, 30, 300, 200], [760, 66], [672, 46]],
      [whole, [748, 360, 300, 200], whole, [518, 668, 240, 160], [748, 376], [638, 656]], [whole, [124, 66, 105, 40], whole, [56, 294, 240, 160], [177, 106], [176, 282]],
      [whole, [56, 294, 240, 160], {}, [124, 66, 105, 40], [176, 294], [176, 118]], [whole, [400, 302, 240, 160], {}, [740, 580, 300, 200], [640, 318], [890, 568]],
      [whole, [511, 430, 300, 200], row(42), [551, 30, 300, 200], [511, 446], [551, 72]], [whole, [926, 94, 300, 200], row(66), [926, 360, 300, 200], [1226, 110], [1226, 426]],
      [whole, [518, 230, 240, 160], row(90), [808, 550, 300, 200], [638, 390], [808, 640]], [first, [511, 430, 300, 200], row(42), [551, 30, 300, 200], [511, 474], [551, 72]],
      [first, [518, 230, 240, 160], row(90), [808, 550, 300, 200], [758, 274], [808, 640]],
    ];
    for (const [a, A, b, B, from, to] of said) {
      const box = ([x, y, w, h], e) => ({ x, y, w, h, pill: e === pill }), path = levelPath(box(A, a), a, box(B, b), b), near = (p, q, by) => Math.abs(p[0] - q[0]) + Math.abs(p[1] - q[1]) <= by;
      assert(near(path[0], from, 1) && near(path[path.length - 1], to, 14), JSON.stringify([A, B, path[0], path[path.length - 1], from, to]));
    }
  });

  await test('a line from a whole thing to a pill: out of its side, or upright out of its top or bottom, is as long in the search as the app draws it, and goes behind as much', async function () {
    const r = random(5), some = (n) => (r() * n) | 0, pen = strokes(1), ways = [0, 0], pill = { y: 20, whole: true };
    for (let i = 0; i < 300; i++) {
      const A = { x: 0, y: 0, w: 200 + some(700), h: 100 + some(700) }, P = { x: some(2) ? A.w + 320 + some(900) : -500 - some(900), y: some(5000) - 2500, w: 180, h: 40, pill: true }, path = i % 2 ? levelPath(A, {}, P, pill) : levelPath(P, pill, A, {});
      const [from, to] = i % 2 ? [path[0], path[path.length - 1]] : [path[path.length - 1], path[0]], isUpright = from[0] === A.w / 2, wide = P.x > 0 ? P.x - A.w : -P.x - P.w, steep = Math.max(0, Math.abs(P.y + 20 - A.h / 2) - 1.2 * wide); ways[+isUpright]++;
      eq(to, [P.x > 0 ? P.x : P.x + P.w, P.y + 20]);
      if (Math.abs(to[1] - from[1]) < 48) continue;   // too flat for its handles, which are 24 long at least
      const own = i % 2 ? pen.level(0, 0, A.w, A.h / 2, A.h, P.x, P.x + P.w, P.y + 20, 0) : pen.level(0, P.x, P.x + P.w, P.y + 20, 0, 0, A.w, A.h / 2, A.h), long = path.reduce((s, p, k) => (k ? s + Math.hypot(p[0] - path[k - 1][0], p[1] - path[k - 1][1]) : 0), 0);
      eq(pen.table[0] > 2 * FINE, isUpright, `${i}: out of the same side`);
      assert(Math.abs(own - steep - long) < 0.01 * long, `${i}: ${own - steep} long, not ${long}`);
      // a box round a point of it, and how much of it that hides
      const [x, y] = path[4 + some(16)], box = [x - 30 - some(60), y - 30 - some(60), x + 30 + some(60), y + 30 + some(60)], shut = pen.inside(0, ...box); let hid = 0;
      for (let k = 1; k < path.length; k++) for (let t = 0.05; t < 1; t += 0.1) { const [p, q] = [path[k - 1], path[k]], u = p[0] + (q[0] - p[0]) * t, v = p[1] + (q[1] - p[1]) * t; if (u > box[0] && u < box[2] && v > box[1] && v < box[3]) hid += Math.hypot(q[0] - p[0], q[1] - p[1]) / 10; }
      assert(Math.abs(shut - hid) < 0.12 * hid + 6, `${i}: ${shut} of it behind, not ${hid}`);
    }
    assert(Math.min(...ways) > 60, `both ways: ${ways}`);
  });

  await test('placeBoard: a thing with `at` stays exactly there, in a frame too, and what is new stands clear of it', async function () {
    const input = {
      view: VIEW,
      things: [card('a', 240, 120, { at: [500, 300] }), card('b', 240, 120, { at: [100, 640] }), card('new'), frame('f', [card('f1', 240, 120, { at: [90, 200] }), card('f2')], { at: [900, 300], w: 700, h: 500 }), card('newer')],
      sides: { left: [], right: [group('R', ['r1'])] }, lines: [link('a', 'new'), link('new', 'b'), link('f1', 'r1'), link('b', 'newer')],
    }, out = placeBoard(input);
    for (const [k, x, y] of [['a', 500, 300], ['b', 100, 640], ['f', 900, 300], ['f1', 90, 200]]) eq([k, out.boxes[k].x, out.boxes[k].y], [k, x, y]);
    assert(out.boxes.f.w >= 700 && out.boxes.f.h >= 500, 'a held frame is made no smaller');
    eq(faults(input, out), []);
    const held = (t) => { const { x, y, w, h } = out.boxes[t.key]; return { ...t, at: [x, y], w, h, ...(t.things && { things: t.things.map(held) }) }; };
    const kept = placeBoard({ view: VIEW, things: input.things.map(held), lines: input.lines.slice(0, 2) });
    for (const k of Object.keys(kept.boxes)) eq(kept.boxes[k], out.boxes[k], k + ', with everything held');
  });

  await test('placeBoard: a frame of many things is as wide as shows the whole board largest, not tall by itself', async function () {
    const many = Array.from({ length: 44 }, (_, i) => card('n' + i, 260, 247)), few = Array.from({ length: 9 }, (_, i) => frame('f' + i, [card('c' + i, 300, 200)]));
    const input = { view: VIEW, things: [frame('all', many), ...few], sides: { left: [group('L', ['l1'])], right: [] }, lines: [link('l1', ['c0', 40]), ...few.map((_, i) => link('n' + i, ['c' + i, 40]))] };
    const out = placeBoard(input), { w, h } = out.boxes.all;
    eq(faults(input, out), []);
    assert(h < 3000 && w < 2600, `44 things in ${w} x ${h}`);
  });

  await test('placeBoard: a board of nothing, of one thing and of sides alone; a line to nothing is an error that names it', async function () {
    eq(placeBoard({ view: VIEW, things: [], sides: { left: [], right: [] }, lines: [] }).boxes, {});
    eq(faults({ things: [card('one')] }, placeBoard({ view: VIEW, things: [card('one')], lines: [] })), []);
    const sides = { view: VIEW, things: [], sides: { left: [group('L', ['l1'])], right: [group('R', ['r1', 'r2'])] }, lines: [link('l1', 'r1')] };
    eq(faults(sides, placeBoard(sides)), []);
    let said = '';
    try { placeBoard({ view: VIEW, things: [card('one')], lines: [link('one', 'gone')] }); } catch (e) { said = e.message; }
    assert(said.includes('gone'), said);
  });

  await test('placeBoard: what is new on a board goes where its lines are shortest, clear of all that is held', async function () {
    const at = { a: [0, 60], b: [1200, 60], c: [0, 500], d: [1200, 500] }, things = [...Object.keys(at).map((k) => card(k, 260, 160, { at: at[k] })), card('new', 260, 160)];
    const lines = [link(['a', 60], ['new', 60]), link(['new', 60], ['b', 60]), link(['c', 60], ['d', 60], 3)], { boxes } = placeBoard({ view: VIEW, things, lines });
    for (const k of Object.keys(at)) eq([boxes[k].x, boxes[k].y], at[k], k);
    assert(boxes.new.x >= 360 && boxes.new.x <= 840 && Math.abs(boxes.new.y - 60) <= 60, 'between the two it joins: ' + JSON.stringify(boxes.new));
  });

  await test('placeBoard: what nothing joins stands in rows, level and as far from one another, under what is joined or alone', async function () {
    const loose = Array.from({ length: 11 }, (_, i) => card('x' + i, 240, 160)), even = (v) => new Set([...new Set(v)].sort((a, b) => a - b).map((x, i, all) => x - all[i - 1]).slice(1)).size <= 1;
    for (const joined of [[], ['a', 'b', 'c']]) {
      const input = { view: VIEW, things: [...joined.map((k) => card(k)), ...loose], lines: joined.slice(1).map((k, i) => link(joined[i], k)) }, out = placeBoard(input), own = loose.map((t) => out.boxes[t.key]);
      eq(faults(input, out), []);
      assert(even(own.map((b) => b.x)) && even(own.map((b) => b.y)) && new Set(own.map((b) => b.y)).size < 5, 'in rows: ' + JSON.stringify(own));
      for (const k of joined) for (const b of own) assert(out.boxes[k].y + out.boxes[k].h < b.y, k + ' over what nothing joins');
    }
  });

  await test('placeBoard: on a small board what is almost in line with what is near it is in line with it', async function () {
    let near = 0, askew = 0;
    for (let seed = 1; seed <= 12; seed++) {
      const input = anyFew(seed), { boxes } = placeBoard(input), all = input.things.map((t) => boxes[t.key]);
      for (const a of all) for (const b of all) for (const [x, w, y, h] of [['x', 'w', 'y', 'h'], ['y', 'h', 'x', 'w']]) {
        if (a[y] >= b[y] || b[y] - a[y] - a[h] > 400) continue;
        const ends = [a[x] - b[x], a[x] + a[w] - b[x] - b[w]], off = [...ends, (ends[0] + ends[1]) / 2].map(Math.abs); near++;
        if (Math.min(...off) > 0.5 && Math.min(off[0], off[1]) < 80) askew++;
      }
    }
    assert(askew <= 0.05 * near, `${askew} of ${near} almost in line`);
  });

  await test('placeBoard: a plan reads the way its arrows run, mostly to the right or down, though they join whole things and may run any way', async function () {
    let all = 0, against = 0;
    for (let seed = 1; seed <= 16; seed++) {
      const input = anyPlan(seed), { boxes } = placeBoard(input), holder = new Map(input.things.flatMap((t) => [t, ...(t.things || [])].map((k) => [k.key, t.key])));
      for (const pair of new Set(input.lines.map((l) => holder.get(l.from.key) + ' ' + holder.get(l.to.key)))) {
        const [a, b] = pair.split(' ').map((k) => boxes[k]); if (a === b) continue;
        all++; if (b.x + b.w <= a.x || (b.x < a.x + a.w && b.y < a.y)) against++;
      }
    }
    assert(against < all / 3, `${against} of ${all} run to the left or up`);
  });

  await test('placeBoard: however much is joined on a board, the search takes no longer than it may', async function () {
    const some = random(1), dense = (n, lines) => ({ view: VIEW, things: Array.from({ length: n }, (_, i) => card('t' + i, 240, 400)), lines: Array.from({ length: lines }, () => { const a = (some() * n) | 0; return link(['t' + a, 40 + 24 * ((some() * 12) | 0)], ['t' + ((a + 1 + some() * (n - 1)) | 0) % n, 40 + 24 * ((some() * 12) | 0)]); }) });
    for (const [n, lines, most] of [[2, 1000, 1e6], [6, 1000, 5e7], [12, 600, 2e8]]) {
      const input = dense(n, lines), out = placeBoard(input);
      eq(faults(input, out), []);
      assert(out.measures.looks < most, `${n} things, ${lines} lines: ${out.measures.looks} looks`);
    }
  });

  await test('placeBoard: two links that run on through one thing are one arc, by its middle: never more than half a circle, among other things or in a frame', async function () {
    const others = ['O0', 'O1'].map((key) => card(key));
    for (let seed = 1; seed <= 3; seed++) {
      const { things, lines, hubs } = anyTypes(seed), framed = { view: VIEW, things: [frame('F', things), ...others], lines: [...lines, link('T0', 'O0'), link('T1', 'O1')] };
      for (const input of [{ view: VIEW, things, lines }, framed]) { const { boxes } = placeBoard(input); for (const v of hubs) assert(roundness(...v.map((k) => boxes[k])) < 1.6, `board ${seed}: ${v.join(' ')}`); }
    }
  });

  await test('placeBoard: the same to the byte in both engines', async function () {
    eq([2, 5, 9, 14].map((seed) => print(placeBoard(anyBoard(seed)))), ['31997c2e', 'e0158536', '8d488bb1', '3805d8bf']);
  });

  await test('placeBands: bands one under another, or side by side, their cards in them and clear of each other; a bend a line', async function () {
    const bands = [['over', 5], ['own', 12], ['under', 3]].map(([key, n]) => ({ key, title: key, things: Array.from({ length: n }, (_, i) => ({ key: key + i, w: i ? 240 : 360, h: i ? 160 : 230, above: 28 })) }));
    const lines = [{ from: 'over0', to: 'own0', n: 3, strong: true }, { from: 'own0', to: 'under1', n: 1, strong: true }, { from: 'over', to: 'under0', n: 5, strong: true }];
    for (const across of [false, true]) {
      const out = placeBands({ view: VIEW, bands, lines, across }), [a, b, c] = bands.map((q) => out.boxes[q.key]);
      eq(out.bends.length, lines.length);
      if (across) assert(a.x + a.w < b.x && b.x + b.w < c.x, 'left to right'); else assert(a.y + a.h < b.y && b.y + b.h < c.y, 'first at the top');
      eq(faults({ things: bands }, out), []);
    }
  });

  await test('placeBands: nothing stands on anything else on any map; drawn again it is the same to the byte, its bends too; and with a card new no other moves', async function () {
    for (let seed = 1; seed <= 24; seed++) {
      const input = anyMap(seed), out = placeBands(input), same = placeBands(drawn(input, out)), all = input.bands.flatMap((b) => b.things.map((t) => t.key));
      eq(faults({ things: input.bands }, out), [], 'map ' + seed);
      eq([same.boxes, same.bends, same.bounds], [out.boxes, out.bends, out.bounds], 'map ' + seed + ' drawn again');
      for (const box of Object.values(out.boxes)) for (const v of [box.x, box.y, box.w, box.h]) assert(Number.isInteger(v), 'whole numbers: ' + JSON.stringify(box));
      if (!all.length) continue;
      const lost = all[seed % all.length], found = placeBands(drawn(input, out, [lost]));
      eq(faults({ things: input.bands }, found), [], 'map ' + seed + ' with ' + lost + ' new');
      for (const k of all) if (k !== lost) eq(found.boxes[k], out.boxes[k], k + ' of map ' + seed);
    }
  });

  await test('placeBands: a held band grows into what is free under it, and moves the ones below only when there is none, by no more than it takes', async function () {
    const card = (key, x, y) => ({ key, w: 240, h: 160, above: 28, ...(x != null && { at: [x, y] }) });
    const top = { key: 'top', title: 'Top', at: [0, 0], w: 700, h: 280, things: [card('a', 60, 70), card('b', 380, 70), card('new')] };
    const map = (y) => ({ view: VIEW, bands: [top, { key: 'under', title: 'Under', at: [0, y], w: 700, h: 280, things: [card('c', 60, 70)] }], lines: [{ from: 'a', to: 'c', n: 1 }, { from: 'new', to: 'c', n: 1 }], across: false });
    const far = placeBands(map(900)), near = placeBands(map(340));
    for (const [out, input] of [[far, map(900)], [near, map(340)]]) {
      eq(faults({ things: input.bands }, out), []);
      for (const [k, x, y] of [['top', 0, 0], ['a', 60, 70], ['b', 380, 70], ['c', 60, 70]]) eq([k, out.boxes[k].x, out.boxes[k].y], [k, x, y]);
      assert(out.boxes.top.h > 280 && out.boxes.top.w === 700, 'the band grows down: ' + JSON.stringify(out.boxes.top));
    }
    eq(far.boxes.under.y, 900, 'free under it');
    assert(near.boxes.under.y > 340 && near.boxes.under.y - near.boxes.top.h < 100, 'moved by what it takes: ' + JSON.stringify(near.boxes));
  });

  await test('placeBands: a new band goes under the one before it, or over the first there was, what stands there makes room and no more, and a loose one neither goes nor is gone by', async function () {
    const band = (key, at, more) => ({ key, title: key, things: [{ key: 'in ' + key, w: 240, h: 160, above: 28, ...(at && { at: [60, 70] }) }], ...(at && { at, w: 360, h: 280 }), ...more }), [a, b, c] = ['a', 'b', 'c'].map((key, i) => band(key, [0, 356 * i])), fresh = band('new');
    for (const across of [false, true]) {
      const turn = (q) => (across ? { ...q, w: q.h, h: q.w, ...(q.at && { at: [q.at[1], q.at[0]] }), ...(q.things && { things: q.things.map(turn) }) } : q);
      const along = (bands) => { const { boxes } = placeBands({ view: VIEW, bands: bands.map(turn), lines: [], across }); return bands.map((q) => boxes[q.key][across ? 'x' : 'y']); };
      const tall = placeBands({ view: VIEW, bands: [a, fresh].map(turn), lines: [], across }).boxes.new[across ? 'w' : 'h'], step = tall + 76;
      eq(along([a, b, c, fresh]), [0, 356, 712, 1068], 'the last');
      eq(along([fresh, a, b, c]), [-step, 0, 356, 712], 'the first');
      eq(along([a, fresh, b, c]), [0, 356, 356 + step, 712 + step], 'between two');
      eq(along([a, b, c, band('loose', [0, 200], { loose: true })]), [0, 356, 712, 200], 'on two of them, which is for who asks to say');
    }
  });

  await test('placeBands: a bare band is exactly what it holds, and a new thing beside what it holds moves nothing under it', async function () {
    const card = (key, x) => ({ key, w: 240, h: 160, above: 28, ...(x != null && { at: [x, 0] }) }), lines = [{ from: 'a', to: 'c', n: 1 }, { from: 'new', to: 'c', n: 1 }];
    const fresh = placeBands({ view: VIEW, bands: [{ key: 'up', title: 'Up', bare: true, things: [card('a'), card('b')] }, { key: 'under', title: 'Under', bare: true, things: [card('c')] }], lines: [lines[0]], across: false });
    for (const [k, held] of [['up', ['a', 'b']], ['under', ['c']]]) {
      const all = held.map((c) => fresh.boxes[c]), { w, h } = fresh.boxes[k];
      eq([Math.min(...all.map((c) => c.x)), Math.min(...all.map((c) => c.y)), Math.max(...all.map((c) => c.x + c.w)), Math.max(...all.map((c) => c.y + c.h))], [0, 0, w, h], k);
    }
    const map = { view: VIEW, bands: [{ key: 'up', title: 'Up', bare: true, at: [0, 0], w: 540, h: 160, things: [card('a', 0), card('b', 300), card('new')] }, { key: 'under', title: 'Under', at: [0, 236], w: 540, h: 160, bare: true, things: [card('c', 0)] }], lines, across: false };
    const out = placeBands(map), { x, y, h } = out.boxes.up;
    eq(faults({ things: map.bands }, out), []);
    eq([x, y, h, out.boxes.under, out.boxes.a, out.boxes.b, out.boxes.c], [0, 0, 160, { x: 0, y: 236, w: 540, h: 160 }, { x: 0, y: 0, w: 240, h: 160 }, { x: 300, y: 0, w: 240, h: 160 }, { x: 0, y: 0, w: 240, h: 160 }]);
  });

  await test('placeBands: what nothing joins to the rest, a band of it, begins where the bands do', async function () {
    const things = (k, n) => Array.from({ length: n }, (_, i) => ({ key: k + i, w: 240, h: 160, above: 27 })), lines = Array.from({ length: 9 }, (_, i) => ({ from: 'a' + (i >> 1), to: 'a' + (i + 1), n: 1 }));
    const map = { view: VIEW, bands: [{ key: 'A', title: 'A', things: things('a', 10) }, { key: 'B', title: 'B', things: things('b', 2) }, { key: 'C', title: '', bare: true, things: things('c', 1) }], lines };
    const { boxes } = placeBands(map), scale = boxes.b0.w / 240, first = Math.min(boxes.b0.x, boxes.b1.x);
    assert(boxes.C.x === boxes.A.x && boxes.c0.x === 0 && first < 60 * scale, JSON.stringify([boxes.A, boxes.B, boxes.C, boxes.b0, boxes.b1]));
    const later = placeBands({ ...map, bands: [{ ...map.bands[0], at: [100, 0], w: boxes.A.w, h: boxes.A.h, things: map.bands[0].things.map((t) => ({ ...t, w: boxes[t.key].w, h: boxes[t.key].h, at: [boxes[t.key].x, boxes[t.key].y] })) }, map.bands[2]] }).boxes;
    assert(later.C.x === 100 && later.c0.x === 0, JSON.stringify([later.A, later.C, later.c0]));
  });

  await test('placeBands: a small map is drawn larger, its cards with it, unless a thing is fixed', async function () {
    const map = (more) => ({ view: VIEW, bands: [{ key: 'b', title: 'B', things: ['one', 'two', 'three'].map((key) => ({ key, w: 200, h: 200, above: 28, ...more })) }], lines: [{ from: 'one', to: 'two', n: 1 }], across: false });
    const free = placeBands(map({})), fixed = placeBands(map({ fixed: true }));
    assert(free.measures.scale > 1.5 && free.boxes.one.w === Math.round(200 * free.measures.scale), 'larger: ' + JSON.stringify(free));
    eq([fixed.measures.scale, fixed.boxes.one.w, fixed.boxes.one.h], [1, 200, 200]);
  });

  await test('placeBands: things to be read where they stand, and nothing drawn round them, fill the window with no arrow behind one of them', async function () {
    const run = (n, links) => placeBands({ view: VIEW, bands: [{ key: 'B', title: '', bare: true, things: Array.from({ length: n }, (_, i) => ({ key: 'n' + i, w: 304, h: 200, above: 0, fixed: true })) }], lines: links.map(([a, b]) => ({ from: 'n' + a, to: 'n' + b, n: 1 })) }).measures;
    const tree = (n, k) => Array.from({ length: n - 1 }, (_, i) => [Math.floor(i / k), i + 1]);
    for (const [n, k, least] of [[8, 1, 0.9], [12, 11, 0.7], [21, 4, 0.55], [30, 5, 0.45]]) { const m = run(n, tree(n, k)); assert(m.behind === 0 && m.zoom >= least, `${n} of them, ${k} under each: seen at ${m.zoom}, ${m.behind} behind`); }
  });

  await test('placeBands: with two and a half arrows to a card, next to none passes behind one', async function () {
    let behind = 0;
    for (const seed of [2, 3]) {
      const r = random(seed), some = () => (r() * 36) | 0, keys = Array.from({ length: 36 }, (_, i) => 'c' + i), pairs = new Map();
      const bands = [[0, 6], [6, 24], [24, 36]].map(([a, b], i) => ({ key: 'b' + i, title: 'Band ' + i, things: keys.slice(a, b).map((key) => ({ key, w: 240, h: 160, above: 27 })) }));
      for (let k = 0; k < 90; k++) { const a = some(), b = some(); if (a !== b) pairs.set(Math.min(a, b) + ' ' + Math.max(a, b), [Math.min(a, b), Math.max(a, b)]); }
      behind += placeBands({ view: VIEW, bands, lines: [...pairs.values()].map(([a, b], i) => ({ from: keys[a], to: keys[b], n: 1, strong: i % 3 === 0 })) }).measures.behind;
    }
    assert(behind <= 6, `${behind} behind a card, of 170`);
  });

  await test("placeBands: an arrow of a whole band meets the band's edge where none of its cards is right by that, so it looks like no card's", async function () {
    let near = 0;
    for (let seed = 11; seed <= 16; seed++) {
      const r = random(seed), some = (n) => (r() * n) | 0, cards = (k, n) => Array.from({ length: n }, (_, i) => ({ key: k + i, w: 240, h: 160, above: 27 })), any = () => (r() < 0.4 ? 'u' + some(6) : 'd' + some(12));
      const bands = [{ key: 'up', title: 'Up', things: cards('u', 6) }, { key: 'down', title: 'Down', things: cards('d', 12) }], own = [{ from: 'up', to: 'd0', n: 1 }, { from: 'u0', to: 'down', n: 1 }];
      const { boxes } = placeBands({ view: VIEW, bands, lines: [...Array.from({ length: 20 }, () => ({ from: any(), to: any(), n: 1 })).filter((l) => l.from !== l.to), ...own] });
      const mid = (key) => { const b = boxes[key], o = boxes[bands.find((q) => q.things.some((t) => t.key === key))?.key] || { x: 0, y: 0 }; return [o.x + b.x + b.w / 2, o.y + b.y + b.h / 2]; };
      for (const [band, card] of [[bands[0], 'd0'], [bands[1], 'u0']]) {
        const [x, y] = mid(band.key), [u, v] = mid(card), part = boxes[band.key].h / 2 / Math.abs(v - y), at = [x + (u - x) * part, y + (v - y) * part];
        for (const { key } of band.things) { const [p, q] = mid(key); if (Math.abs(p - at[0]) < boxes[key].w / 2 && Math.abs(q - at[1]) < boxes[key].h / 2 + 80) near++; }
      }
    }
    assert(near <= 1, `${near} of 12 under a card, or over one`);
  });

  await test('placeBands: an arrow bows round a card that stands between its ends', async function () {
    const map = { view: VIEW, bands: [{ key: 'b', title: 'B', at: [0, 0], w: 1200, h: 1000, things: ['one', 'two', 'three'].map((key, i) => ({ key, w: 240, h: 160, above: 28, at: [480, 80 + 300 * i] })) }], lines: [{ from: 'one', to: 'three', n: 1 }, { from: 'one', to: 'two', n: 1 }], across: false };
    const out = placeBands(map);
    assert(Math.abs(out.bends[0]) > 100 && out.bends[1] === 0 && out.measures.behind === 0, JSON.stringify(out));
    let said = '';
    try { placeBands({ ...map, lines: [{ from: 'one', to: 'gone', n: 1 }] }); } catch (e) { said = e.message; }
    assert(said.includes('gone'), said);
  });

  await test('placeBands: two links that run on through one thing are one arc, by its middle: never more than half a circle, and with no bend of their own', async function () {
    for (let seed = 1; seed <= 12; seed++) {
      const { things, lines, hubs } = anyTypes(seed), given = lines.map((l) => ({ ...l, from: l.from.key, to: l.to.key }));
      const { boxes, bends } = placeBands({ view: VIEW, bands: [{ key: 'B', title: '', bare: true, things: things.map((t) => ({ ...t, fixed: true })) }], lines: given });
      for (const v of hubs) assert(roundness(...v.map((k) => boxes[k])) < 1.6, `board ${seed}: ${v.join(' ')}`);
      eq(bends, lines.map(() => 0));
    }
  });

  await test('placeBands: the same to the byte in both engines', async function () {
    eq([3, 7, 12, 19].map((seed) => print(placeBands(anyMap(seed)))), ['782b9d41', '3c251b3', '1cce303d', 'e6c81860']);
  });
}
