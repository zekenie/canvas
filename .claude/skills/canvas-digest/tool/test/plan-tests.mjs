// The tests of the plan (lib/plan.mjs and what it runs), run by run.js: documents made up by a fixed rule and those in fixtures, through the whole tool, the app's answers
// estimated. What must hold of a drawing is worked out by holds.mjs, which shares no code with the tool.
import { sidesOf } from '../lib/sides.mjs';
import { kindsTable } from '../lib/model.mjs';
import { refusalsFrom } from '../lib/sizes.mjs';
import { carriedInto, fileFrom, pillId } from '../lib/current.mjs';
import { layOut, problemsOf, shareOut } from '../lib/plan.mjs';
import { drawingOf } from '../lib/emit.mjs';
import { reportOf, summaryOf } from '../lib/report.mjs';
import { DEFAULT_VIEW, healthOf } from '../lib/health.mjs';
import { board, doc, estimateMeasure, frame, framesLeft, insideOf, note, pillsLeft, rowsOf, stillChanged } from './helpers.mjs';
import { followed, refusedOf, standing } from './holds.mjs';
import { roundness, unnamed } from './place-tests.mjs';

const range = (n, f) => Array.from({ length: n }, (_, i) => f(i));
const DRAWN = 'test/fixtures/drawn.json', MADE = 12;

/** A document made up from `seed`, the same in every engine: boards in boards, frames in frames, notes with rows, and links of every sort between them. */
export function madeUp(seed) {
  let s = seed * 7919 + 1;
  const next = (n) => { s = (s * 48271) % 2147483647; return s % n; }, pick = (list) => list[next(list.length)], one = (n) => next(n) === 0;
  const nodes = [], up = new Map(), add = (n, holder) => { nodes.push(holder == null ? n : { ...n, in: holder }); up.set(n.key, holder); return n.key; };
  const boards = [null], notes = [];
  for (let i = 0; i < 4 + next(4); i++) boards.push(add(board('B' + i, [], { props: { title: 'Board ' + i } }), pick(boards)));
  for (const b of boards) {
    const at = [b];
    for (let i = next(3); i > 0; i--) at.push(add(frame(`${b}.f${i}`, [], one(2) ? { layout: { stands: true } } : {}), pick(at)));
    if (b == null && one(2)) continue;   // the drawing's own board of nothing but cards, now and then
    for (let i = 1 + next(5); i > 0; i--) notes.push(add(note(`${b}.n${i}`, { props: { text: 'word '.repeat(next(40)) }, ...(one(12) && { layout: { pill: false } }) }), pick(at)));
  }
  for (const n of nodes) delete n.kids;
  const holds = (a, b) => { for (let k = b; k != null; k = up.get(k)) if (k === a) return true; return false; }, others = nodes.map((n) => n.key), edges = [], told = new Set();
  for (let i = notes.length * 2 + next(8); i > 0; i--) {
    const from = one(8) ? pick(others) : pick(notes), to = one(8) ? pick(others) : pick(notes);
    if (holds(from, to) || holds(to, from)) continue;
    const isNote = (k) => notes.includes(k), props = { ...(one(12) && { is: 'a word' }), ...(one(3) && { channel: pick(['calls', 'reads']) }) }, layout = { ...(one(3) && { weight: 1 + next(9) }), ...(one(4) && { quiet: true }) };
    const e = { from, to, ...(isNote(from) && one(3) && { fromRow: 'row ' + next(4) }), ...(isNote(to) && one(3) && { toRow: 'row ' + next(4) }), ...(Object.keys(props).length && { props }) }, word = JSON.stringify(e);
    if (told.has(word)) continue;   // the app refuses two alike
    told.add(word);
    edges.push({ ...e, ...(Object.keys(layout).length && { layout }) });
  }
  return { drawing: 'made up ' + seed, nodes, edges };
}

/** A short word for a text, for telling whether two engines wrote the same: FNV-1a, over its code units. */
function wordFor(text) {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) h = Math.imul(h ^ text.charCodeAt(i), 0x01000193);
  return (h >>> 0).toString(16);
}

export async function planTests({ test, assert, eq, KINDS, LOOKS, read, record }) {
  const table = kindsTable(KINDS), ANSWER = JSON.parse(read('test/fixtures/kinds.answer.json'));
  /**
   * A document through the whole tool, as the driver takes it: {graph, sides, drawing, report, measure, problems, answers}. `file`: what the file has ({rows, changed}: canvas
   * query's answers); `refuse`, `rowless`, `through`: what the app wouldn't draw, or draws as one (estimateMeasure's); `shared(problems)`: the boards' problems as they reach the processes.
   */
  function draw(document, { view = DEFAULT_VIEW, ranks = null, file = null, refuse, rowless, through, shared = (p) => [p] } = {}) {
    const moved = file ? carriedInto(document, fileFrom(file.rows, file.changed, KINDS), KINDS) : { graph: document, carried: [], warnings: [] };
    let no = {}, sided, measure;
    do {
      sided = sidesOf(moved.graph, KINDS, { looks: LOOKS, view, refused: { edges: new Map(no.edges), arrows: new Set(no.arrows), rowless: new Set(no.rowless) }, isBeside: moved.isBeside, sized: moved.sized, turnOf: moved.turnOf });
      measure = estimateMeasure(sided.graph, KINDS, { refuse, rowless, through });
      no = refusalsFrom(sided.graph, sided.sides, measure, table, no);
    } while (no.more);
    const { model, problems, theirs } = problemsOf({ graph: sided.graph, sides: Object.assign(sided.sides, { carried: moved.carried, warnings: moved.warnings.concat(sided.sides.warnings) }), measure, kinds: KINDS, view, ranks, current: file && file.rows, changed: file ? file.changed : [] }), answers = [];
    for (const part of shared(problems)) answers.push(...layOut(JSON.parse(JSON.stringify(part)), () => 0));
    return { graph: sided.graph, sides: sided.sides, measure, problems, answers, drawing: drawingOf(sided.graph, sided.sides, model, answers, theirs), report: reportOf({ sides: sided.sides, model, answers, view, carried: moved.carried, timings: {} }) };
  }
  const fixture = (name) => JSON.parse(read(`test/fixtures/${name}.graph.json`));
  /**
   * What the file answers once `drawing` is drawn in it, over what it answered `before`, and a person has changed it: `edits`, by key, each {at (on its board, what a frame holds going
   * with it, which the app says moved too), size, up (what holds it), board (where it is another), own (on a `board` of their own, or in a `frame`, the same for all that say so, that is
   * `pad` larger than they are)}. `frames`: those frames of theirs, for the next time.
   */
  const inFile = (drawing, edits = {}, before = null) => {
    const changed = (before ? stillChanged(before.changed, drawing) : []).filter((c) => !edits[c.key]), frames = before ? before.frames.map((f) => ({ ...f })) : [];
    const rows = rowsOf(drawing, KINDS, (all, by) => {
      if (before) {
        changed.push(...pillsLeft(all, before.rows));
        framesLeft(all, before.rows, frames);
      }
      const isIn = (row, key) => { for (let up = row.in; up != null; up = by.get(up).in) if (up === key) return true; return false; };
      for (const [key, { at, size, up, board: on, own }] of Object.entries(edits)) {
        const row = by.get(key), how = [], [dx, dy] = [0, 1].map((i) => (at ? at[i] - row.at[0][i] : 0)), went = [...(on ? ['board'] : []), ...(at ? ['moved'] : [])];
        if (went.length) for (const r of all.filter((r) => r.at && r.board === row.board && (r === row || isIn(r, key)))) {
          r.at[0] = [r.at[0][0] + dx, r.at[0][1] + dy];
          if (r === row) { how.push(...went); continue; }
          if (on) r.board = by.get(on).id;
          if (!edits[r.key]) changed.push({ key: r.key, changed: went });
        }
        if (size) { row.at[1] = size; how.push('resized'); }
        if (up !== undefined) { if (up == null) delete row.in; else row.in = up; how.push('frame'); }
        if (on) row.board = by.get(on).id;
        if (own === 'board') { row.board = 'theirs'; delete row.in; }
        if (own) how.push(own);
        changed.push({ key, changed: how });
      }
      const mine = Object.keys(edits).filter((key) => edits[key].own === 'frame').map((key) => by.get(key));
      if (mine.length) {
        const pad = Math.max(...mine.map((r) => edits[r.key].pad || 16)), least = (i) => Math.min(...mine.map((r) => r.at[0][i])) - pad, most = (i) => Math.max(...mine.map((r) => r.at[0][i] + r.at[1][i])) + pad;
        const box = [[least(0), least(1)], [most(0) - least(0), most(1) - least(1)]], holder = all.find((r) => r.id === mine[0].board), isRound = ([[x, y], [w, h]]) => x <= least(0) && y <= least(1) && x + w >= most(0) && y + h >= most(1);
        const round = all.filter((r) => r.at && r.kind && table.get(r.kind).holds === 'shapes' && r.board === mine[0].board && !mine.includes(r) && isRound(r.at)).sort((p, q) => p.at[1][0] * p.at[1][1] - q.at[1][0] * q.at[1][1])[0];
        for (const r of mine) { r.own = frames.length; if (holder) r.in = holder.key; else delete r.in; }
        frames.push({ in: round ? round.key : holder ? holder.key : null, at: box });
      }
      for (const r of all.filter((r) => r.at)) r.inside = r.board === 'theirs' ? ['theirs'] : insideOf(r, by, frames);
    });
    return { rows, changed, frames };
  };
  const placeOf = (r, key) => r.drawing.nodes.find((n) => n.key === key).place, boxes = (r) => new Map(r.drawing.nodes.map((n) => [n.key, JSON.stringify([n.place.at, n.place.size])]));
  /** What the drawing says is a person's, by shape. */
  const heldOf = (r) => Object.fromEntries(r.drawing.nodes.filter((n) => n.place.held).map((n) => [n.key, n.place.held]));
  /** Which of the document's shapes are not where they were. */
  const stirred = (before, after) => { const was = boxes(before); return [...boxes(after)].filter(([key, box]) => was.has(key) && !key.startsWith('digest:') && was.get(key) !== box).map(([key]) => key); };
  /** The frames of a board whose name has something in its way at a zoom. */
  const shut = (r, p, zoom) => {
    const nodes = r.drawing.nodes.map(({ key, place: { at, size } }) => [key, { x: at[0], y: at[1], w: size[0], h: size[1] }]), { pills } = r.answers.find((a) => a.board === p.board);
    return unnamed(p.things, { ...Object.fromEntries(nodes), ...pills }, zoom, [...p.sides.left, ...p.sides.right]);
  };
  /** What must hold of every drawing: the app would take it, every link can be followed on every board it concerns, nothing stands on anything, and the report counts no less. */
  const holds = (document, r, name = '') => {
    const by = new Map(document.nodes.map((n) => [n.key, n])), on = (key) => { let up = by.get(key).in; while (up != null && table.get(by.get(up).kind).holds !== 'board') up = by.get(up).in; return up; };
    const never = (key) => (by.get(key).layout || {}).pill === false, isUnsaid = (e) => on(e.from) !== on(e.to) && never(e.to);
    // nothing says a start no pill may stand for on a board under its own, where it would be said by itself
    const under = (board, key) => { for (let up = board === 'root' ? null : on(board); board !== 'root'; up = on(up)) { if (up === on(key)) return true; if (up == null) return false; } return false; };
    eq(refusedOf(r.drawing, ANSWER), [], name + ' the app would take it');
    eq(standing(r.drawing, KINDS, r.measure), [], name + ' nothing on anything');
    eq(r.problems.flatMap((p) => shut(r, p, r.report.boards[p.board].zoom)), [], name + ' nothing in the way of a frame\'s name');
    const f = followed(document, r.drawing, KINDS, (e, board) => isUnsaid(e) || (never(e.from) && under(board, e.from)));
    eq(f.wrong, [], name + ' every link can be followed');
    eq(r.report.links.lost, 0, name + ' none lost');
    eq(r.report.links.unsaid, document.edges.filter(isUnsaid).length, name + ' said where nothing may stand for its end');
    for (const [b, said] of Object.entries(r.report.boards)) eq(said.lost, 0, `${name} none lost on ${b}`);
    for (const [b, n] of Object.entries(f.boards)) assert(n.exact >= r.report.boards[b].exact, `${name} drawn exactly on ${b}: ${r.report.boards[b].exact} said, ${n.exact} found`);
    return f;
  };

  // ---- any document ----
  for (const third of [0, 1, 2]) await test(`documents made up by a rule, ${third + 1} of 3: the app would take each drawing, every link can be followed on every board it concerns, and nothing stands on anything`, async function () {
    for (let seed = third; seed < MADE; seed += 3) { const d = madeUp(seed); holds(d, draw(d), d.drawing); }
  });
  for (const name of ['acme', 'frames', 'kitchen', 'tree', 'typed']) await test(`the document ${name}: the same holds`, async function () { const d = fixture(name); holds(d, draw(d), name); });

  await test('a document where nothing stands for anything: each link has its own words on both its boards, and where too many point in, the side is folded and none is lost', async function () {
    const people = (team, names) => board(team, names.map((k) => note(k))), words = (r, on) => r.drawing.edges.filter((e) => e.place.pill && r.drawing.nodes.find((n) => n.key === (e.place.pill.for || e.to)).in !== on
      && r.drawing.nodes.find((n) => n.key === ((e.place.pill.for || e.to) === e.to ? e.from : e.to)).in === on).map((e) => `${e.from} ${e.props.text} ${e.to}`).sort();
    const two = doc([people('Sales', ['Ann', 'Bo']), people('Support', ['Cem', 'Dee'])], [['Ann -> Cem', null, { text: 'hands over to' }], ['Bo -> Cem', null, { text: 'asks' }], ['Dee -> Bo', null, { text: 'tells' }]]), r = draw(two);
    holds(two, r, 'two teams');
    eq([words(r, 'Sales'), words(r, 'Support')], Array(2).fill(['Ann hands over to Cem', 'Bo asks Cem', 'Dee tells Bo']));
    const teams = range(30, (i) => people('T' + i, range(4, (j) => `p${i}-${j}`))), many = doc([...teams, board('D', [note('d')])], range(120, (i) => [`p${Math.floor(i / 4)}-${i % 4} -> d`, { weight: 1 + Math.floor(i / 4) }, { text: 'says ' + i }])), f = draw(many);
    const { left, exact, coarse, lost, unsaid } = f.report.boards.D;
    holds(many, f, 'thirty teams');
    assert(left.folded > 0 && left.folded < 30, JSON.stringify(left));
    eq([exact, coarse, lost, unsaid, words(f, 'D').filter((w) => w.includes(' says ')).length], [4 * (30 - left.folded), 4 * left.folded, 0, 0, exact]);
  });

  await test('what the documents come out as, in this engine as in the other (test/fixtures/drawn.json: node test/run.js record)', async function () {
    const words = {};
    for (const [name, d] of [...['acme', 'frames', 'kitchen', 'tree', 'typed'].map((n) => [n, fixture(n)]), ...[1, 2, 3].map((seed) => ['made up ' + seed, madeUp(seed)])]) words[name] = wordFor(JSON.stringify((draw(d)).drawing));
    if (record) record(DRAWN, words); else eq(words, JSON.parse(read(DRAWN)));
  });

  await test('the drawing is the same however its boards are shared out, and whatever order the document lists things in', async function () {
    const d = madeUp(4), one = draw(d), three = draw(d, { shared: (p) => shareOut(p, 1000).reverse() });
    eq(JSON.stringify(three.drawing), JSON.stringify(one.drawing));
    const turned = draw({ ...d, nodes: d.nodes.slice().reverse() });
    eq([...boxes(turned)].sort(), [...boxes(one)].sort());
    const parts = shareOut(one.problems, 3);
    eq(parts.flat().map((p) => p.board).sort(), one.problems.map((p) => p.board).sort(), 'each board in one part');
  });

  await test('what the app refuses of the tool\'s arrows is drawn more plainly, and what it refuses of the document is left out and said', async function () {
    const d = doc([board('A', [note('a')]), board('B', [note('b'), note('c')])], [['a.r -> b.s', null, { channel: 'calls' }], 'a -> c']);
    // no channel out of a card, nor out of a pill for a start, and none between a and c
    const refuse = (e) => (((e.from === 'A' || (e.place && e.place.pill.for === e.from)) && e.props.channel) || (e.from === 'a' && e.to === 'c') ? { reason: 'no_channel', message: 'no port there' } : null), r = draw(d, { refuse });
    eq(r.report.links, { document: 2, exact: 1, coarse: 0, band: 0, way: 0, refused: 1, unsaid: 0, lost: 0 });
    eq(r.report.warnings, ['edge "a" -> "c" left out: the app refuses it: no port there']);
    eq(r.drawing.edges.map((e) => [e.from, e.fromRow, e.to, e.toRow, e.props.channel]), [['A', undefined, 'B', undefined, undefined], ['a', 'r', 'b', 's', 'calls'], ['a', undefined, 'b', undefined, undefined]], 'the tool\'s own are plain: at the row on its channel, then at the whole, each was refused');
  });

  await test('what is outside a map and the app takes no arrow to isn\'t shown there, nor a frame with nothing in it', async function () {
    const card = (k) => board(k, [note('in ' + k)]), outs = ['O1', 'O2', 'O3'], links = ['in A -> in B', 'in B -> in C', 'in A -> in O1', 'in C -> in O2', 'in O3 -> in A'];
    const plain = ['A', 'B', 'C'].map(card), framed = [frame('F', [frame('G', ['A', 'B'].map(card)), card('C')])];   // in bands; and where none fits
    for (const [kids, gone] of [[plain, outs], [framed, ['O1', 'O3']]]) {
      const r = draw(doc([board('M', kids), ...outs.map(card)], links), { refuse: (e) => (gone.includes(e.from) || gone.includes(e.to) ? 'no' : null) }), name = `without ${gone}`;
      eq([refusedOf(r.drawing, ANSWER), standing(r.drawing, KINDS, r.measure)], [[], []], name);
      const shown = r.drawing.edges.filter((e) => e.place.pill && [e.from, e.to].some((k) => ['A', 'B', 'C'].includes(k))), made = r.drawing.nodes.filter((n) => n.key.startsWith('digest:band|M|') && !n.key.endsWith('|own'));
      eq([shown.map((e) => outs.find((k) => k === e.from || k === e.to)).sort(), made.map((n) => n.key).sort()], [outs.filter((k) => !gone.includes(k)), [...new Set(shown.map((e) => e.place.pill.in))].sort()], name);
    }
  });

  await test('the drawing is the document with places: what the tool doesn\'t read passes through, every arrow is behind the shapes, and who makes a pill comes before who shares it', async function () {
    const d = doc([note('a', { props: { title: 'A', odd: [1] }, extra: 'kept' }), note('b'), board('X', [note('x')])], [['a -> x', { weight: 2 }, { label: 'one' }], 'b -> x'], { ranks: 'rows' }), r = draw(d), a = r.drawing.nodes[0];
    eq([r.drawing.drawing, r.drawing.layout, a.props, a.extra], ['t', { ranks: 'rows' }, { title: 'A', odd: [1] }, 'kept']);
    assert(r.drawing.nodes.every((n) => n.place.at.length === 2 && n.place.size.length === 2), 'each node has its place');
    assert(r.drawing.edges.every((e) => e.place.behind === true), 'each arrow is behind the shapes');
    const at = (from, to) => r.drawing.edges.findIndex((e) => e.from === from && e.to === to);
    eq(r.drawing.edges[at('a', 'x')].layout, { weight: 2 });
    eq([r.drawing.edges[at('a', 'x')].place.pill.for, r.drawing.edges[at('b', 'x')].place.pill.for], ['a', 'b'], 'on the end\'s board: the start is on a board over it');
  });

  // ---- what is laid out how ----
  const middle = (r, k) => { const p = placeOf(r, k); return [0, 1].map((i) => p.at[i] + p.size[i] / 2); }, far = (r, a, b) => { const [p, q] = [middle(r, a), middle(r, b)]; return Math.abs(p[0] - q[0]) + Math.abs(p[1] - q[1]); };
  /** Things joined in a circle, each to the next and to the one `leap` past it. */
  const circle = (n, leap, more) => [range(n, (i) => note('n' + i, more && more(i))), range(n, (i) => [`n${i} -> n${(i + 1) % n}`, `n${i} -> n${(i + leap) % n}`]).flat()];
  await test('things joined to each other alone run down in one band, left to right, in a circle or not, no arrow behind one of them, and what nothing joins stands in rows under them', async function () {
    const org = (n, under) => [range(n, (i) => note('n' + i)), range(n - 1, (i) => `n${Math.floor(i / under)} -> n${i + 1}`)];
    for (const [name, [kids, links]] of [['an org', org(21, 4)], ['a plan', org(9, 1)], ['a circle', circle(10, 3)], ['a hub', org(12, 11)]]) for (const [where, d] of [['on a board', doc(kids, links)], ['in a frame', doc([frame('F', kids)], links)]]) {
      const r = draw(d);
      holds(d, r, `${name} ${where}`);
      eq(r.report.totals.behind, 0, `${name} ${where}`);
      const across = links.map((l) => l.split(' -> ')).map(([a, b]) => Math.sign(middle(r, b)[0] - middle(r, a)[0]));
      assert(across.filter((s) => s > 0).length >= across.filter((s) => s < 0).length, `${name} ${where} is read from left to right: ${across}`);
      if (name === 'an org') for (let i = 1; i < 21; i++) assert(middle(r, 'n' + i)[1] >= middle(r, 'n' + Math.floor((i - 1) / 4))[1] - 1, `n${i} is not over the one it is under, ${where}`);
    }
    const d = doc([...range(12, (i) => note('n' + i)), ...range(3, (i) => note('loose ' + i))], range(11, (i) => `n${Math.floor(i / 3)} -> n${i + 1}`)), r = draw(d), foot = Math.max(...range(12, (i) => placeOf(r, 'n' + i)).map((p) => p.at[1] + p.size[1]));
    holds(d, r);
    const loose = range(3, (i) => placeOf(r, 'loose ' + i).at);
    assert(loose.every(([, y]) => y >= foot + 64 && y === loose[0][1]) && loose[0][0] < loose[1][0] && loose[1][0] < loose[2][0], 'level, in their order, under what is joined: ' + JSON.stringify(loose));
    // it is what is joined that says where things go, however many arrows join them
    const often = (n) => draw(doc(range(3, (i) => note('n' + i)), range(3 * n, (i) => [`n${i % 3} -> n${(i + 1) % 3}`, null, { channel: 'c' + i }]))), at = (x) => range(3, (i) => placeOf(x, 'n' + i));
    eq(at(often(50)), at(often(1)));
  });

  await test('a note that says how two others are related stands beside both', async function () {
    const joins = [[0, 1], [1, 2], [0, 3], [3, 2], [4, 0]], d = doc([...range(5, (i) => note('T' + i)), ...joins.map(([a, b]) => note(`${a} to ${b}`))], joins.flatMap(([a, b]) => [`T${a} -> ${a} to ${b}`, `${a} to ${b} -> T${b}`])), r = draw(d);
    holds(d, r);
    const apart = (a, b) => { const [p, q] = [placeOf(r, a), placeOf(r, b)]; return Math.max(...[0, 1].map((i) => Math.max(p.at[i] - q.at[i] - q.size[i], q.at[i] - p.at[i] - p.size[i]))); };
    for (const [a, b] of joins) for (const end of [a, b]) assert(apart(`${a} to ${b}`, 'T' + end) <= 200, `${a} to ${b} is ${apart(`${a} to ${b}`, 'T' + end)} from T${end}`);
    eq(r.report.totals.behind, 0);
  });

  await test('two arrows the app draws as one line through a note are laid out as one: never more than half a circle, and no bend is said of them', async function () {
    const joins = [[0, 1], [1, 2], [2, 0], [0, 3], [3, 2], [4, 0], [1, 4], [5, 1], [3, 5]], hubs = joins.map(([a, b]) => `${a} to ${b}`), kids = [...range(6, (i) => note('T' + i)), ...hubs.map((k) => note(k))];
    const d = doc(kids, joins.flatMap(([a, b], i) => [`T${a} -> ${hubs[i]}`, `${hubs[i]} -> T${b}`])), r = draw(d, { through: hubs });
    holds(d, r);
    const box = (key) => { const { at: [x, y], size: [w, h] } = placeOf(r, key); return { x, y, w, h }; };
    joins.forEach(([a, b], i) => { const long = roundness(box('T' + a), box(hubs[i]), box('T' + b)); assert(long < 1.6, `${hubs[i]}: ${long} times the way between them`); });
    eq(r.drawing.edges.filter((e) => e.place.bend), []);
    // and where one of the two is on another board, by the middle of its pill: that half doesn't come in level, as every other arrow does there
    const away = doc([board('A', [...range(4, (i) => note('T' + i)), ...range(4, (i) => note('to ' + i))]), board('B', range(4, (i) => note('b' + i)))], [...range(4, (i) => [`T${i} -> to ${i}`, `to ${i} -> b${i}`]).flat(), 'T0 -> T1', 'T1 -> T2', 'T2 -> T3']);
    const s = draw(away, { through: range(4, (i) => 'to ' + i) }), { lines } = s.problems.find((p) => p.board === 'A');
    holds(away, s);
    eq(lines.map((l) => [!!l.through, l.to.y != null]), [...Array(8).fill([true, false]), ...Array(3).fill([false, false])]);
    const { pills } = s.answers.find((a) => a.board === 'A'), corner = placeOf(s, 'digest:right|A|b:B').at;
    range(4, (i) => { const p = pills[pillId('digest:right|A|b:B', 'b' + i)], long = roundness(...['T' + i, 'to ' + i].map((k) => { const { at: [x, y], size: [w, h] } = placeOf(s, k); return { x, y, w, h }; }), { ...p, x: corner[0] + p.x, y: corner[1] + p.y }); assert(long < 1.6, `to ${i}: ${long} times the way between them`); });
  });

  await test('what nothing joins stands in rows, in order, in the window\'s shape, and so does what asks to, whatever joins it', async function () {
    const inRows = (r, keys) => { const at = keys.map((k) => placeOf(r, k).at); for (let i = 1; i < at.length; i++) assert((at[i][1] === at[i - 1][1] && at[i][0] > at[i - 1][0]) || (at[i][1] > at[i - 1][1] && at[i][0] === at[0][0]), `${keys[i]} is after ${keys[i - 1]}: ${JSON.stringify(at)}`); };
    const keys = range(12, (i) => 'n' + (10 + i)), kids = keys.map((k, i) => note(k, i % 5 ? {} : { props: { text: 'word '.repeat(60) } })), four = ['n1', 'n2', 'n3', 'n4'];
    for (const [d, box] of [[doc([frame('F', kids)]), (r) => placeOf(r, 'F').size], [doc(kids), (r) => r.report.boards.root.size]]) {
      const r = draw(d), [w, h] = box(r);
      holds(d, r);
      inRows(r, keys);
      assert(w / h > 1.1 && w / h < 2.2, `for a window of 3 by 2: ${w} x ${h}`);
    }
    inRows(draw(doc([frame('F', four.map((k) => note(k)), { layout: { placement: 'rows' } })], ['n1 -> n2', 'n2 -> n1', 'n2 -> n3'])), four);
  });

  await test('a frame in a row has room over it for its name, in a smaller window too, and rows that stand closer in the file stay', async function () {
    const frames = (n, as = 'f') => range(n, (i) => frame(as + (10 + i), range(1 + i % 3, (k) => note(`${as}${10 + i} ${k}`))));
    for (const [name, d] of [['on a board', doc(frames(12))], ['many', doc(frames(45))], ['in frames', doc(range(3, (i) => frame('F' + i, frames(5, 'f' + i))))], ['under what is joined', doc([...range(6, (i) => note('n' + i)), ...frames(7)], range(5, (i) => `n${i} -> n${i + 1}`))]]) {
      const r = draw(d);
      holds(d, r, name);
      eq(shut(r, r.problems[0], 0.2), [], name + ', seen at 20%');
    }
    const kids = frames(12), first = draw(doc(kids)), top = Math.min(...first.drawing.nodes.map((n) => n.place.at[1])), close = { nodes: first.drawing.nodes.map((n) => (n.in == null && n.place.at[1] > top ? { ...n, place: { ...n.place, at: [n.place.at[0], n.place.at[1] - 60] } } : n)), edges: [] };
    assert(close.nodes.some((n, i) => n.place !== first.drawing.nodes[i].place), 'more than one row');
    for (const more of [[], [frame('new', [note('n')])]]) eq(stirred({ drawing: close }, draw(doc([...kids, ...more]), { file: inFile(close) })), []);
  });

  await test('a frame whose links are all its own is one shape to the board it is on, beside what has links in a circle and pills', async function () {
    const d = doc([board('A', [frame('S', [note('s1'), note('s2'), frame('T', [note('t1'), note('t2')])]), note('x'), note('y')]), board('B', [note('b')])], ['s1 -> s2', 't1 -> t2', 'x -> y', 'y -> x', 'x -> b']), r = draw(d), at = (k) => placeOf(r, k).at;
    holds(d, r);
    for (const [a, b] of [['s1', 's2'], ['t1', 't2']]) assert(at(a)[0] === at(b)[0] || at(a)[1] === at(b)[1], 'one beside the other, or under it');
  });

  await test('ranked things stand in the order of their ranks, down, or across where the document or the caller says columns', async function () {
    const ranked = (more) => doc([frame('Top', [note('t1'), note('t2')], { layout: { rank: 0 } }), frame('Mid', [note('m')], { layout: { rank: 1 } }), frame('Low', [note('l')], { layout: { rank: 2 } })], ['m -> t1', 't2 -> l'], more);
    const way = (r) => { const [a, b, c] = ['Top', 'Mid', 'Low'].map((k) => placeOf(r, k)), after = (p, q, i) => q.at[i] >= p.at[i] + p.size[i]; return [1, 0].filter((i) => after(a, b, i) && after(b, c, i)); };
    eq(way(draw(ranked())), [1], 'down');
    eq(way(draw(ranked({ ranks: 'columns' }))), [0], 'across');
    eq(way(draw(ranked({ ranks: 'columns' }), { ranks: 'rows' })), [1], 'the caller\'s word first');
  });

  /** Things in a frame of a ranked board, each joined to the next through a note of its own, which the document lists after all of them; nothing else is joined to them. */
  const chained = (key, rank, n) => ({ kids: frame(key, [...range(n, (i) => note(`${key}${i}`)), ...range(n - 1, (i) => note(`${key} ${i}-${i + 1}`))], { layout: { rank } }), links: range(n - 1, (i) => [`${key}${i} -> ${key} ${i}-${i + 1}`, `${key} ${i}-${i + 1} -> ${key}${i + 1}`]).flat() });
  await test('a ranked frame whose things are joined, and to each other alone, is laid out its own way and stands in its band as one shape', async function () {
    const w = chained('W', 2, 5), d = doc([frame('Top', [note('t1'), note('t2')], { layout: { rank: 0 } }), frame('Mid', [note('m')], { layout: { rank: 1 } }), w.kids], ['t1 -> m', 't2 -> m', ...w.links]), r = draw(d);
    holds(d, r);
    for (let i = 0; i < 4; i++) { const by = `W ${i}-${i + 1}`, whole = far(r, 'W' + i, 'W' + (i + 1)); assert(far(r, 'W' + i, by) < whole && far(r, by, 'W' + (i + 1)) < whole, by + ' is between the two it joins'); }
    eq(r.report.totals.behind, 0);
    const [mid, own] = [placeOf(r, 'Mid'), placeOf(r, 'W')];
    assert(own.at[1] >= mid.at[1] + mid.size[1], 'in its band');
  });

  await test('a map with a card nothing joins under it is laid out for what of the window that card leaves', async function () {
    const cards = range(24, (i) => 'C' + i), links = range(23, (i) => `in C${Math.floor(i / 2)} -> in C${i + 1}`), map = (more = []) => doc([...cards.map((k) => board(k, [note('in ' + k)])), ...more], links);
    const view = { w: 1440, h: 900 }, zoomOf = (r) => r.report.boards.root.zoom, alone = draw(map(), { view }), r = draw(map([note('loose', { props: { text: 'word '.repeat(200) } })]), { view }), [, tall] = placeOf(r, 'loose').size;
    assert(tall > 600, 'a tall one');
    const left = draw(map(), { view: { w: view.w, h: view.h - (tall + 160) * zoomOf(alone) } });
    assert(zoomOf(r) >= 0.95 * zoomOf(left), `the whole board is seen at ${zoomOf(r)}, and the map alone, in the room the card leaves, at ${zoomOf(left)}`);
  });

  await test('a frame with nothing in it is as large as its name, and as wide as the widest beside it, in whatever way it is laid out', async function () {
    const sizes = (d, keys, r = draw(d)) => { holds(d, r); return keys.map((k) => placeOf(r, k).size); }, names = ['a', 'a longer name than those', 'of three'], frames = (more) => names.map((k) => frame(k, [], more)), wide = Math.ceil(27 + 7.6 * names[1].length) / 0.35;
    const same = Array(3).fill([Math.round(wide), 110]);
    eq(sizes(doc(frames()), names), same, 'in rows');
    eq(sizes(doc([frame('F', frames({ layout: { rank: 1 } }))]), names), same, 'by rank, in a frame');
    eq(sizes(doc([...frames(), note('n'), note('m')], ['n -> m']), names), same, 'under what is joined');
    eq(sizes(doc([...frames(), frame('F', [note('n')])], ['a -> n', 'n -> of three']), names), [[260, 110], same[1], [260, 110]], 'and by itself, where its links put it');
  });

  await test('things with a rank that nothing joins are a list: each rank in rows of its own, in the order of the keys, and under a map as many in one as are no wider', async function () {
    const tops = (r, keys) => keys.map((k) => placeOf(r, k).at[1]), lefts = (r, keys) => keys.map((k) => placeOf(r, k).at[0]), rises = (list) => list.every((v, i) => !i || v > list[i - 1]);
    const low = ['n3', 'n4', 'n5'], d = doc([frame('F', [...low.map((k) => note(k, { layout: { rank: 1 } })), note('n6', { layout: { rank: 0 } })])]), r = draw(d);
    holds(d, r);
    assert(tops(r, low).every((y) => y >= placeOf(r, 'n6').at[1] + placeOf(r, 'n6').size[1]), 'the lower rank first');
    // a map's key: a card and the names of its colors, all of one rank
    const map = [frame('Top', range(9, (i) => board('t' + i, [note('in t' + i)])), { layout: { rank: 0 } }), frame('Low', range(9, (i) => board('l' + i, [note('in l' + i)])), { layout: { rank: 1 } })], links = range(9, (i) => `in t${i} -> in l${i}`);
    const keys = ['key', 'key 1', 'key 2', 'key 3'], key = doc([...map, board('key', [note('about')], { layout: { rank: 2 } }), ...keys.slice(1).map((k) => frame(k, [], { layout: { rank: 2 } })).reverse()], links);
    const down = draw(key), across = draw(key, { ranks: 'columns' }), end = (x, i) => Math.max(...['Top', 'Low'].map((k) => placeOf(x, k).at[i] + placeOf(x, k).size[i]));
    for (const x of [down, across]) { holds(key, x); eq(stirred(x, draw(key, { file: inFile(x.drawing), ranks: x === across ? 'columns' : null })), [], 'and there it stays'); }
    assert(new Set(tops(down, keys)).size === 1 && rises(lefts(down, keys)) && tops(down, keys)[0] > end(down, 1), `one row, under the map: ${JSON.stringify([lefts(down, keys), tops(down, keys)])}`);
    assert(lefts(across, keys).every((x) => x > end(across, 0)), 'at its right where the bands run across');
    const long = 'a color with a long name', far = draw({ ...key, nodes: key.nodes.map((n) => (n.key === 'key 2' ? { ...n, props: { title: long } } : n)) });
    for (const k of keys.slice(1)) assert(placeOf(far, k).size[0] * far.report.boards.root.zoom >= 27 + 7.6 * long.length, `room for the longest name where the window shows all of it, at ${far.report.boards.root.zoom}: ${placeOf(far, k).size}`);
  });

  await test('a map runs in its bands, and a card that is outside has the room the app shows it in', async function () {
    const cards = range(7, (i) => 'C' + i), d = doc([board('M', cards.map((k) => board(k, [note('in ' + k)]))), board('O', [note('o')]), board('P', [note('p')])], [...range(6, (i) => `in C${i} -> in C${i + 1}`), 'in C0 -> o', 'p -> in C6']);
    const r = draw(d), said = r.sides.boards.M, frames = said.map.bands.map((b) => placeOf(r, b.key));
    eq(said.map.bands.map((b) => b.side), ['into', 'own', 'out']);
    for (const i of [1, 2]) assert(frames[i].at[1] >= frames[i - 1].at[1] + frames[i - 1].size[1], 'a band under the one before it');
    const shown = r.drawing.edges.find((e) => e.place.pill && e.place.pill.in === said.map.bands[2].key).place.pill;
    eq(shown.size, said.map.sizes.O, 'shown as large as the map says');
    assert(r.measure.pills.some((p) => p.target === 'O' && p.from === said.map.bands[2].key && p.size[1] > shown.size[1]), 'in more room, with its name');
    holds(d, r);
  });

  // ---- drawing again in place ----
  const settled = doc([board('A', [frame('F', [note('a1'), note('a2')]), note('a3')]), board('B', [note('b1'), note('b2')]), board('C', [note('c1')])], ['a1 -> a2', 'a2 -> a3', 'a1 -> b1', 'a3 -> b2', 'b1 -> c1', 'c1 -> a3']);
  await test('drawn again as it was, nothing changes, on boards of things, of cards, in rows and in bands, with pills and with arrows that bow', async function () {
    const bowed = [['a circle', doc(...circle(14, 3))], ['ranks', doc(...circle(9, 6, (i) => ({ layout: { rank: i % 3 } })))]];
    for (const [name, d] of bowed) assert((draw(d)).drawing.edges.some((e) => e.place.bend), name + ': an arrow bows');
    for (const [name, d] of [...bowed, ['settled', settled], ...['acme', 'frames', 'tree', 'typed'].map((n) => [n, fixture(n)]), ...[2, 5].map((s) => ['made up ' + s, madeUp(s)])]) {
      const first = draw(d), again = draw(d, { file: inFile(first.drawing) });
      eq(JSON.stringify(again.drawing), JSON.stringify(first.drawing), name);
      assert(Object.values(again.report.boards).every((b) => !b.redraw || b.redraw.kept), name + ': every board as the file has it');
    }
  });

  await test('an arrow to a thing as a whole comes in where the app says, for one that has a place for it, wherever the app draws it level', async function () {
    const of = (kind) => (key) => ({ key, kind }), [cls, table] = ['class', 'table'].map(of), kids = [cls('c'), cls('d'), table('t'), table('u'), note('n'), note('m')];
    const { lines } = draw(doc([board('A', kids), board('B', [cls('x')])], ['c -> x', 't -> x', 'n -> x', 'c -> d.go', 't -> d.go', 'n -> d.go', 'c -> t', 'c -> n', 't -> u', 't -> n', 'n -> m'])).problems.find((p) => p.board === 'A');
    const word = (e) => [e.key.split('\u0000')[1] || e.key, e.y, e.whole && 'whole', e.sides && 'at its sides'].filter((w) => w != null && w !== false).join(' ');
    eq(lines.map((l) => [word(l.from), word(l.to)].join(' -> ')).sort(), ['c 8 whole -> d 42', 'c 8 whole -> n', 'c 8 whole -> t 20 whole', 'c 8 whole -> x 20 whole', 'n -> d 42', 'n -> m', 'n -> x 20 whole',
      't -> n', 't -> u', 't 20 whole -> x 20 whole', 't 20 whole at its sides -> d 42']);
  });

  await test('nor where the app would make a pill another width now, as in a file called something else: one that stays keeps its own, and its frame holds that', async function () {
    const first = draw(settled), more = { ...settled, nodes: [...settled.nodes, note('new', { in: 'F' }), note('other', { in: 'B' })], edges: [...settled.edges, { from: 'new', to: 'a3' }, { from: 'other', to: 'b1' }, { from: 'c1', to: 'new' }] };
    for (const by of [-4, 90]) {   // the app makes none under 64 wide
      const wider = ([w, h]) => [w + by, h], fileOf = (r) => { const f = inFile(r.drawing); for (const p of f.rows) if (p.at && p.key.startsWith('pill ')) p.at[1] = wider(p.at[1]); return f; };
      const was = draw(settled, { file: fileOf(first) }), again = draw(settled, { file: fileOf(was) }), r = draw(more, { file: fileOf(was) });
      eq(JSON.stringify(again.drawing), JSON.stringify(was.drawing), 'the same to the byte');
      assert(Object.values(again.report.boards).every((b) => b.redraw.kept), 'every board as the file has it');
      const isThere = (p) => first.measure.pills.some((q) => q.target === p.target && q.from === p.from);
      holds(more, { ...r, measure: { ...r.measure, pills: r.measure.pills.map((p) => (isThere(p) ? { ...p, size: wider(p.size) } : p)) } });
    }
  });

  await test('a pill is the one it was while an arrow of its own goes into it, whichever link comes first now, and where none does another, as wide as the app makes it then', async function () {
    const long = (key) => note(key, { props: { title: key + ' name as long as a pill can say' } }), d = (n, ...links) => doc([board('A', [long('a'), long('c')]), board('B', range(n, (i) => note('b' + (i + 1))))], ['c -> b3', ...links]);
    const first = draw(d(3, 'a -> b2', 'a -> b3')), file = inFile(first.drawing), makerOf = (r) => { const e = r.drawing.edges.find((e) => e.place.pill && e.place.pill.for === 'a' && e.place.pill.in); return `${e.from} -> ${e.to}`; };
    const pill = (f) => f.rows.find((p) => p.key.startsWith('pill digest:link|B|a|')), had = pill(file);
    had.at = [[had.at[0][0] + 80, had.at[0][1]], [200, 40]]; had.said.at = [had.said.at[0] + 80, had.said.at[1]];   // what it stands for was called something shorter when it was drawn
    for (const [links, maker] of [[['a -> b1', 'a -> b2', 'a -> b3'], 'a -> b2'], [['a -> b1', 'a -> b3'], 'a -> b3'], [['a -> b1'], 'a -> b1']]) {
      const now = d(4, ...links), r = draw(now, { file }), after = inFile(r.drawing, {}, file);   // with something new, for which the side is laid out again
      after.rows.reverse();   // in whatever order the app says them
      const again = draw(now, { file: after });
      eq(makerOf(r), maker, 'the arrow that makes it');
      eq(pill(after).at[1][0], maker === 'a -> b1' ? 280 : 200, 'how wide it is in the file');
      eq(JSON.stringify(again.drawing), JSON.stringify(r.drawing), 'the same to the byte');
      assert(again.report.boards.B.redraw.kept, 'the board as the file has it');
    }
  });

  await test('what the document gains goes where there is room, and nothing that was there stirs for it', async function () {
    const first = draw(settled), more = { ...settled, nodes: [...settled.nodes, note('new', { in: 'F' }), note('other', { in: 'B' })], edges: [...settled.edges, { from: 'new', to: 'a3' }, { from: 'other', to: 'b1' }, { from: 'c1', to: 'new' }] };
    const again = draw(more, { file: inFile(first.drawing) });
    eq(stirred(first, again).filter((k) => k !== 'F'), [], 'a frame grows for what it gains; the rest is as it was');
    holds(more, again);
    eq([again.report.boards.A.redraw.new, again.report.boards.B.redraw.new, again.report.boards.C.redraw], [['new'], ['other'], { kept: false, new: [], moved: [], held: [] }], 'and the board whose side alone changed keeps its things');
    const less = { ...settled, nodes: settled.nodes.filter((n) => n.key !== 'a2'), edges: settled.edges.filter((e) => ![e.from, e.to].includes('a2')) };
    eq(stirred(first, draw(less, { file: inFile(first.drawing) })), [], 'nor for what it loses');
  });

  await test('nor on a ranked board, where some share a rank and one frame is laid out its own way', async function () {
    const w = chained('W', 2, 3), kids = [frame('Top', [note('t1'), note('t2')], { layout: { rank: 0 } }), note('p', { layout: { rank: 1 } }), note('q', { layout: { rank: 1 } }), w.kids], links = ['t1 -> p', 'q -> t2', ...w.links];
    const first = draw(doc(kids, links)), was = inFile(first.drawing), more = doc([...kids, note('new', { layout: { rank: 1 } })], [...links, 'new -> p']), again = draw(more, { file: was });
    eq(stirred(first, again), []);
    holds(more, again);
    const inside = doc([...kids.slice(0, 3), { ...w.kids, kids: [...w.kids.kids, note('new')] }], [...links, 'W2 -> new']), r = draw(inside, { file: was });
    eq(stirred(first, r).filter((k) => k !== 'W'), []);
    holds(inside, r);
  });

  await test('nor in a frame of ranked things, when something is new beside it', async function () {
    const kids = [frame('F', [note('p', { layout: { rank: 0 } }), note('q', { layout: { rank: 1 } }), note('r', { layout: { rank: 1 } })]), note('x'), note('y')], links = ['p -> q', 'x -> y', 'y -> x', 'x -> p'], first = draw(doc(kids, links));
    const more = doc([...kids, note('new')], [...links, 'new -> x']), again = draw(more, { file: inFile(first.drawing) });
    eq(stirred(first, again), []);
    holds(more, again);
  });

  await test('among ranks, what grew stays and what it covers makes room, and a frame keeps its margin round a rank that is new in it', async function () {
    const R = (rank, more) => ({ layout: { rank }, ...more }), words = (n) => ({ props: { text: 'word '.repeat(n) } });
    for (const ranks of ['rows', 'columns']) {
      const d = (n) => doc([note('n0', R(1, words(n))), note('n1', R(1)), note('n2', R(1)), note('c', R(2))], ['n0 -> c', 'n1 -> c', 'n2 -> c'], { ranks }), first = draw(d(5)), r = draw(d(300), { file: inFile(first.drawing) });
      assert(placeOf(r, 'n0').size[1] > 3 * placeOf(first, 'n0').size[1], 'much taller');
      eq(placeOf(r, 'n0').at, placeOf(first, 'n0').at, ranks);
      holds(d(300), r, ranks);
      const two = [note('a', R(1)), note('b', R(2))], within = (...kids) => doc([frame('F', kids), note('o')], ['a -> b', 'b -> o'], { ranks }), was = draw(within(...two));
      for (const rank of [0, 1.5, 3]) {
        const e = within(...two, note('new', R(rank))), again = draw(e, { file: inFile(was.drawing) }), [w, h] = placeOf(again, 'F').size;
        for (const k of ['a', 'b', 'new']) { const { at: [x, y], size } = placeOf(again, k); assert(Math.min(x, y, w - x - size[0], h - y - size[1]) >= 36, `${ranks}: ${k} at ${x}, ${y} in ${w} x ${h}, with one new of rank ${rank}`); }
        eq(stirred(was, again).filter((k) => k !== 'F').length, { 0: 2, 1.5: 1, 3: 0 }[rank], `${ranks}: those after one new of rank ${rank} move along`);
        holds(e, again, ranks);
      }
    }
  });

  await test('a card that is new on a map drawn larger than its cards were asked for is as much larger as they are', async function () {
    const kids = range(9, (i) => board('C' + i, [note('n' + i)])), links = range(8, (i) => `n${i} -> n${i + 1}`), first = draw(doc(kids, links)), more = doc([...kids, board('new', [note('n9')])], [...links, 'n8 -> n9']);
    const asked = first.sides.boards.root.map.sizes.C8, [w, h] = placeOf(first, 'C8').size;
    assert(w > 1.2 * asked[0], `${asked[0]} wide asked, ${w} drawn`);
    const again = draw(more, { file: inFile(first.drawing) });
    eq([stirred(first, again), again.sides.boards.root.map.sizes.new, placeOf(again, 'new').size], [[], asked, [w, h]]);
    holds(more, again);
  });

  await test('what a person moved stays where they put it, and what it stands on makes room', async function () {
    const first = draw(settled), b1 = placeOf(first, 'b1'), over = [b1.at[0] + 30, b1.at[1] + 20], away = draw(settled, { file: inFile(first.drawing, { b2: { at: [2500, 900] } }) });
    eq([placeOf(away, 'b2').at, stirred(first, away)], [[2500, 900], ['b2']]);
    const r = draw(settled, { file: inFile(first.drawing, { b2: { at: over } }) });
    eq([placeOf(r, 'b2').at, stirred(first, r)], [over, ['b1', 'b2']], 'b1 was under it');
    holds(settled, r);
    eq(r.report.boards.B.redraw, { kept: false, new: [], moved: ['b1'], held: ['b2'] });
  });

  await test('what a person moved gives way only to another they moved that the document made larger, and what a frame they moved took along isn\'t theirs', async function () {
    const said = (key, long) => note(key, { props: { text: 'word '.repeat(key === long ? 300 : 5) } });
    const of = (long, ...more) => doc([board('A', [frame('F', [said('a1', long), said('a2', long), ...more]), note('a3')]), board('B', [note('b1')])], ['a1 -> a2', 'a2 -> a3', 'a1 -> b1']);
    const first = draw(of()), corner = placeOf(first, 'F').at, on = (key, by) => ({ at: [0, 1].map((i) => corner[i] + placeOf(first, key).at[i] + by) });
    const [over, under] = ['a1', 'a2'].sort((p, q) => placeOf(first, p).at[1] - placeOf(first, q).at[1]);
    for (const [name, edits, theirs] of [['the frame', { F: { at: [2000, 300] } }, ['F']], ['each', { a1: on('a1', 10), a2: on('a2', 10) }, ['a1', 'a2']]]) {
      const file = inFile(first.drawing, edits), r = draw(of(), { file }), grown = draw(of(over), { file }), more = draw(of(null, note('new')), { file }), held = (x) => x.report.boards.A.redraw.held;
      eq([r.report.boards.A.redraw.kept, held(r), held(more), stirred(r, more).filter((k) => k !== 'F')], [true, theirs, theirs, []], name);
      eq([grown.report.boards.A.redraw.moved, held(grown), placeOf(grown, over).at], [[under], theirs.filter((k) => k !== under), placeOf(r, over).at], name + ', and one in it grew over the other');
      holds(of(over), grown, name);
    }
  });

  await test('what a person moved among ranks, rows or columns, leaves the rest where it was, on that redraw and on those after, and so does what is new then', async function () {
    const R = (rank) => ({ layout: { rank } }), kids = [note('a', R(0)), note('b', R(1)), note('c', R(1)), note('d', R(2)), note('e')], links = ['a -> b', 'a -> c', 'b -> d', 'c -> d'];
    for (const ranks of ['rows', 'columns']) {
      const d = doc(kids, links, { ranks }), more = doc([...kids, note('new', R(1))], [...links, 'new -> d'], { ranks }), last = doc([...kids, note('new', R(3))], [...links, 'd -> new'], { ranks }), first = draw(d);
      const once = draw(last, { file: inFile(first.drawing) });
      eq(stirred(first, once).filter((k) => k !== 'e'), [], `${ranks}: a new last rank moves what has none, at most`);
      holds(last, once);
      for (const [key, by] of [['a', [0, 1500]], ['b', [900, -300]], ['c', [0, 900]], ['d', [900, -900]], ['e', [300, 400]]]) {
        const name = `${ranks}: ${key}, moved ${by}`, was = placeOf(first, key).at, at = [was[0] + by[0], was[1] + by[1]], file = inFile(first.drawing, { [key]: { at } }), moved = draw(d, { file });
        eq([placeOf(moved, key).at, stirred(first, moved), moved.report.boards.root.redraw], [at, [key], { kept: true, new: [], moved: [], held: [key] }], name);
        const then = inFile(moved.drawing, {}, file);
        eq(then.changed, [{ key, changed: ['moved'] }], name + ', which is theirs still');
        eq(stirred(moved, draw(d, { file: then })), [], name + ', and drawn once more');
        for (const [when, r] of [['with a new one', draw(more, { file })], ['with a new one after that', draw(more, { file: then })]]) { eq(stirred(moved, r), [], `${name}, ${when}`); holds(more, r, name); }
      }
    }
  });

  await test('a thing a person puts right at the edge of a frame, in ranks or not, stays there, and all in the frame with it, whatever is new beside it', async function () {
    const R = (isRanked, rank) => (isRanked ? { layout: { rank } } : {});
    for (const isRanked of [true, false]) {
      const kids = [frame('F', [note('a', R(isRanked, 0)), note('b', R(isRanked, 1)), note('c', R(isRanked, 1))]), note('o')], links = ['a -> b', 'a -> c', 'b -> o'], d = doc(kids, links), first = draw(d), [x, y] = placeOf(first, 'F').at;
      for (const at of [[3, placeOf(first, 'c').at[1]], [placeOf(first, 'c').at[0], 4]]) {
        const e = doc([...kids, note('new')], [...links, 'new -> o']), file = inFile(first.drawing, { c: { at: [x + at[0], y + at[1]] } }), was = file.rows.find((r) => r.key === 'a').at, [w, h] = file.rows.find((r) => r.key === 'c').at[1];
        if ([[was[0][0] - x, was[0][1] - y, ...was[1]]].some(([p, q, v, u]) => p < at[0] + w && at[0] < p + v && q < at[1] + h && at[1] < q + u)) continue;   // what it stands on would make room
        const r = draw(e, { file });
        eq([placeOf(r, 'c').at, placeOf(r, 'a').at, placeOf(r, 'F').at], [at, placeOf(first, 'a').at, [x, y]], `${isRanked ? 'in ranks' : 'free'}: at ${at}`);
      }
    }
  });

  await test('a frame a person made smaller than what it holds grows once, with the room round it a new one has; one they made to fit stays, and no frame is another size because the board is', async function () {
    const long = (key) => ({ props: { title: key + ' and all of the many things that it is about' } }), kids = [frame('F', [note('a'), note('b')], long('F')), frame('G', [note('c')], long('G')), note('o')], links = ['a -> c', 'c -> o'];
    const d = doc(kids, links), grown = (n) => doc([...kids, ...range(n, (i) => note('new' + i))], [...links, ...range(n, (i) => `new${i} -> ${i ? 'new' + (i - 1) : 'o'}`)]), first = draw(d), [W, H] = placeOf(first, 'F').size;
    const later = draw(grown(9), { file: inFile(first.drawing) });
    assert(later.report.boards.root.zoom < 0.9 * first.report.boards.root.zoom, 'seen smaller');
    eq(stirred(first, later), [], 'a larger board');
    const ends = (r) => [0, 1].map((i) => Math.max(...['a', 'b'].map((k) => placeOf(r, k).at[i] + placeOf(r, k).size[i]))), [w, h] = ends(first);
    for (const [size, then] of [[[w - 60, h - 60], [W, H]], [[w - 5, h + 20], [W, h + 20]], [[w + 5, h + 3], null], [[w + 15, H], null], [[W, h - 9], [W, H]]]) {
      let file = inFile(first.drawing, { F: { size } });
      for (const [when, e] of [['drawn again', d], ['once more', d], ['a larger board', grown(4)], ['larger still', grown(9)]]) {
        const r = draw(e, { file });
        eq([placeOf(r, 'F').size, ...['a', 'b', 'c', 'G'].map((k) => placeOf(r, k))], [then || size, ...['a', 'b', 'c', 'G'].map((k) => placeOf(first, k))], `${size} round ${[w, h]}, ${when}`);
        file = inFile(r.drawing, {}, file);
      }
    }
  });

  await test('a card a person takes out of the tool\'s own band, or brings to the board of a map, stands beside the band from then on', async function () {
    const card = (i) => board('P' + i, [note('p' + i)]), d = doc([board('M', range(7, card)), board('O', [note('o')]), board('N', [card(7), note('n')])], [...range(6, (i) => `p${i} -> p${i + 1}`), 'o -> p0', 'p7 -> p2', 'n -> p7']);
    const first = draw(d), inOf = (r, k) => r.drawing.nodes.find((n) => n.key === k).in, own = inOf(first, 'P2');
    eq([own.startsWith('digest:'), inOf(first, 'P3')], [true, own], 'in a frame of the tool\'s');
    const onMap = (r) => stirred(first, r).filter((k) => inOf(first, k) === own);
    for (const [name, edits] of [['taken out', { P2: { at: [366, 3722], up: 'M' } }], ['brought', { P7: { at: [2400, 200], up: 'M', board: 'M' } }], ['put on another, out of the band', { P2: { at: [30, 30], up: 'M' } }]]) {
      const [key] = Object.keys(edits), file = inFile(first.drawing, edits), r = draw(d, { file }), onM = (x) => stirred(first, x).filter((k) => inOf(first, k) === own || inOf(x, k) === 'M');
      eq([inOf(r, key), placeOf(r, key).at, onM(r)], ['M', edits[key].at, [key]], name);
      holds(name === 'brought' ? { ...d, nodes: d.nodes.map((n) => (n.key === key ? { ...n, in: 'M' } : n)) } : d, r, name);
      eq(JSON.stringify(draw(d, { file: inFile(r.drawing, {}, file) }).drawing), JSON.stringify(r.drawing), name + ', and drawn once more');
    }
    // the band itself is as good as the board
    const at = [placeOf(first, own).at[0] + 900, placeOf(first, own).at[1] + 700], file = inFile(first.drawing, { P7: { at, up: own, board: 'M' } }), r = draw(d, { file });
    eq([inOf(r, 'P7'), heldOf(r), r.report.carried, r.report.warnings, onMap(r)], [own, { P7: ['at', 'in'] }, [{ key: 'P7', in: 'M' }], [], []], 'brought to the band');
    eq(JSON.stringify(draw(d, { file: inFile(r.drawing, {}, file) }).drawing), JSON.stringify(r.drawing), 'brought to the band, and drawn once more');
  });

  await test('what a person puts in a frame for what is outside a board is drawn where the document has it, and said', async function () {
    const map = doc([board('M', range(4, (i) => board('P' + i, [note('p' + i)]))), board('O', [note('o')]), board('U', [note('u')])], [...range(3, (i) => `p${i} -> p${i + 1}`), 'o -> p0', 'p3 -> u']), first = draw(map);
    for (const [key, up] of [['P2', 'digest:band|M|into'], ['P2', 'digest:band|M|out'], ['p2', 'digest:left|P2|b:P1']]) {
      const [x, y] = placeOf(first, up).at, r = draw(map, { file: inFile(first.drawing, { [key]: { at: [x + 40, y + 60], up } }) }), inOf = (d) => d.drawing.nodes.find((n) => n.key === key).in;
      eq([inOf(r), heldOf(r), r.report.warnings], [inOf(first), {}, [`"${key}" is drawn where the document has it: a person put it in a frame the drawing has for what is outside that board`]], up);
      holds(map, r, up);
    }
  });

  await test('a board that is a map no longer, or becomes one, has its cards where they were, the tool\'s bands round them or not', async function () {
    const card = (i) => board('P' + i, [note('p' + i)]), links = [...range(6, (i) => `p${i} -> p${i + 1}`), 'o -> p0', 'p7 -> p2'];
    const d = (kids, more) => doc([board('M', [...range(7, card), ...kids]), board('O', [note('o')]), board('N', [card(7)])], [...links, ...more]), map = d([], []), leaf = d([note('new')], ['new -> p1']);
    const on = (r) => { const at = new Map(rowsOf(r.drawing, KINDS).map((row) => [row.key, row.at])); return range(7, (i) => at.get('P' + i)); }, isMap = (r) => !!r.problems.find((p) => p.board === 'M').map;
    for (const [name, one, other] of [['a map no longer', map, leaf], ['a map now', leaf, map]]) {
      const first = draw(one), r = draw(other, { file: inFile(first.drawing) }), put = { P2: { at: [2400, 200], up: 'M' }, P4: { size: [500, 300] } }, theirs = draw(other, { file: inFile(first.drawing, put) });
      eq([isMap(first), isMap(r)], [one === map, other === map], name);
      eq(on(r).map(([at]) => at), on(first).map(([at]) => at), name);
      eq([on(theirs)[2][0], on(theirs)[4][1]], [[2400, 200], [500, 300]], name + ', and a person was there');
      for (const x of [r, theirs]) holds(other, x, name);
    }
  });

  await test('a size a person gave is kept, of a note, of a frame and of a card of a map', async function () {
    const first = draw(settled), grown = { F: { size: [1500, 900] }, b1: { size: [400, 300] } }, r = draw(settled, { file: inFile(first.drawing, grown) });
    eq([placeOf(r, 'F').size, placeOf(r, 'b1').size], [[1500, 900], [400, 300]]);
    holds(settled, r);
    const map = doc(range(5, (i) => board('C' + i, [note('n' + i)])), range(4, (i) => `n${i} -> n${i + 1}`)), was = draw(map), larger = draw(map, { file: inFile(was.drawing, { C2: { size: [500, 400] } }) });
    eq(placeOf(larger, 'C2').size, [500, 400]);
    holds(map, larger);
  });

  await test('a frame a person made is round what it holds still where the frame it was in has another name, or is gone; while that is there, what they framed stays in it, whatever the document says', async function () {
    const two = ['a', 'b'], rest = [frame('G', [note('y')]), note('z')], links = ['a -> b', 'b -> c', 'c -> d', 'd -> z', 'y -> z'], notes = (...keys) => keys.map((key) => note(key));
    const was = doc([frame('F', notes(...two, 'c', 'd')), ...rest], links), first = draw(was), one = inFile(first.drawing, Object.fromEntries(two.map((key) => [key, { own: 'frame' }])));
    const cases = [['another name', 'H', doc([frame('H', notes(...two, 'c', 'd')), ...rest], links)], ['gone', null, doc([...notes(...two, 'c', 'd'), ...rest], links)],
      ['there', 'F', doc([frame('F', notes('c', 'd')), frame('G', notes('y', ...two)), note('z')], links), was]];
    for (const [how, up, graph, as] of cases) {
      const r = draw(graph, { file: one }), next = inFile(r.drawing, {}, one);
      eq([next.frames[0].in, next.rows.filter((row) => row.own === 0).map((row) => row.key).sort()], [up, two], how);
      holds(as || graph, r, how);
      eq(stirred(r, draw(graph, { file: next })), [], how + ', drawn again');
    }
  });

  await test('a card a person made wider or narrower is as tall as what it holds: the document makes it taller and what is under it goes down, once, and it is as wide as they made it still', async function () {
    const kids = [frame('F', ['top', 'mid', 'low'].map((key) => ({ key, kind: 'class' }))), board('B', range(9, (i) => note('b' + i)))], made = (n) => doc(kids, [...range(n, (i) => `top.m${i} -> b${i % 9}`), 'mid -> b1', 'low -> b2']);
    const first = draw(made(3)), { size: [w, h] } = placeOf(first, 'top');
    for (const by of [1.3, 0.8]) {
      const wide = Math.round(w * by), one = inFile(first.drawing, { top: { size: [wide, h] } }), kept = draw(made(3), { file: one });
      eq([stirred(first, kept).filter((key) => key !== 'F'), placeOf(kept, 'top').size], [['top'], [wide, h]], `${by} as wide, in a frame as wide as it needs`);
      const taller = made(16), grown = draw(taller, { file: inFile(kept.drawing, {}, one) });
      assert(placeOf(grown, 'top').size[1] > h, 'taller');
      eq([placeOf(grown, 'top').size[0], heldOf(grown)], [wide, { top: ['size'] }], `${by} as wide, and taller`);
      holds(taller, grown, `${by} as wide, and taller`);
      const two = inFile(grown.drawing, {}, inFile(kept.drawing, {}, one));
      eq(stirred(grown, draw(taller, { file: two })), [], `${by} as wide, drawn again`);
      eq(placeOf(draw(made(3), { file: two }), 'top').size, [wide, h], `${by} as wide, and as tall as it was`);
    }
  });

  await test('what a person carried into another frame or board is drawn there, with its links, and is said', async function () {
    const first = draw(settled), r = draw(settled, { file: inFile(first.drawing, { a3: { at: [600, 700], up: 'C', board: 'C' }, a2: { at: [900, 900], up: 'A' } }) }), inOf = (k) => r.drawing.nodes.find((n) => n.key === k).in;
    eq([inOf('a3'), inOf('a2'), placeOf(r, 'a3').at, r.report.carried], ['C', 'A', [600, 700], [{ key: 'a2', in: 'A' }, { key: 'a3', in: 'C' }]]);
    const as = { ...settled, nodes: settled.nodes.map((n) => (n.key === 'a3' ? { ...n, in: 'C' } : n.key === 'a2' ? { ...n, in: 'A' } : n)) };
    holds(as, r);
    assert(summaryOf({ ...r.report, timings: { totalMs: null } }).includes('2 of them in another container than the document\'s'), 'said');
  });

  await test('what a person did is theirs run after run: the drawing says it, and drawn once more nothing changes, the same document or another', async function () {
    const more = { ...settled, nodes: [...settled.nodes, note('new', { in: 'F' }), note('other', { in: 'B' })], edges: [...settled.edges, { from: 'new', to: 'b1' }, { from: 'c1', to: 'other' }] }, first = draw(settled), side = 'digest:right|A|b:B';
    const wide = [620, placeOf(first, 'a1').size[1]], tall = [placeOf(first, 'F').size[0] + 500, 900];
    for (const [name, edits, theirs] of [
      ['a thing in a frame made wider', { a1: { size: wide } }, { a1: ['size'] }],
      ['a frame made larger, and one thing moved', { F: { size: tall }, b2: { at: [2500, 900] } }, { F: ['size'], b2: ['at'] }],
      ['one thing moved and made larger, a card moved, and one thing put in another frame', { b1: { at: [900, 1400], size: [400, 300] }, C: { at: [-900, 300] }, a2: { at: [900, 900], up: 'A' } }, { a2: ['at', 'in'], b1: ['at', 'size'], C: ['at'] }],
      ['one put on another board, where the next will stand', { a3: { at: [40, 700], up: 'C', board: 'C' } }, { a3: ['at', 'in'] }],
      ['a frame put on another board, which takes along what it holds', { F: { at: [40, 700], up: 'C', board: 'C' } }, { F: ['at', 'in'] }],
      ['a side moved', { [side]: { at: [placeOf(first, side).at[0] + 300, 90] } }, { [side]: ['at'] }],
    ]) {
      let file = inFile(first.drawing, edits), was = draw(settled, { file });
      eq(heldOf(was), theirs, name);
      for (const [then, d] of [['drawn once more', settled], ['with more', more], ['and that once more', more]]) {
        file = inFile(was.drawing, {}, file);
        const r = draw(d, { file });
        if (then !== 'with more') eq(JSON.stringify(r.drawing), JSON.stringify(was.drawing), `${name}, ${then}`);
        // the sides follow their board, which is as it was in the last alone
        else if (name !== 'a side moved') for (const [key, held] of Object.entries(theirs)) eq([heldOf(r)[key], ...held.map((w) => placeOf(r, key)[w])], [held, ...held.map((w) => placeOf(was, key)[w])], `${name}: ${key}, ${then}`);
        was = r;
      }
    }
  });

  await test('a pill a person moved stays where they put it, in its frame, in another or in none, on that redraw and those after; what is round it makes room, and nothing else stirs for it', async function () {
    const many = (links, more = []) => doc([board('A', [frame('F', [note('a1'), note('a2')]), note('a3'), note('a4')]), board('B', range(7, (i) => note('b' + (i + 1)))), board('C', [note('c1'), note('c2'), note('c3')]), ...more], links);
    const links = ['a1 -> b1', 'a1 -> b2', 'a2 -> b3', 'a3 -> b4', 'a4 -> b5', 'a3 -> c1', 'a4 -> c2', 'b1 -> a1', 'b2 -> a3', 'c3 -> a4', 'a1 -> a3', 'a4 -> a2'], d = many(links), next = many([...links.filter((l) => l !== 'a2 -> b3'), 'a1 -> b6', 'a2 -> b7', 'a4 -> c3']);
    const first = draw(d), was = inFile(first.drawing), at = (key) => was.rows.find((r) => r.key === key), on = (key, by) => ({ at: [0, 1].map((i) => at(key).at[0][i] + by[i]) }), B = at('digest:right|A|b:B').at, foot = B[0][1] + B[1][1];
    const pillsOn = ({ rows }) => { const all = rows.filter((r) => r.at), meet = ([[x, y], [w, h]], [[u, v], [a, b]]) => x < u + a && u < x + w && y < v + b && v < y + h; return all.filter((p) => p.said && all.some((o) => o !== p && o.board === p.board && !p.inside.includes(o.key) && meet(o.at, p.at))).map((p) => p.key); };
    eq(pillsOn(was), []);
    const [p1, p2, c1, l1, l3] = ['pill a1 -> b1', 'pill a1 -> b2', 'pill a3 -> c1', 'pill digest:link|A|b1||a1|', 'pill digest:link|A|c3||a4|'];
    for (const [name, edits, stays, covers = []] of [
      ['to the end of its column', { [p1]: { at: [at(p1).at[0][0], foot - 16] } }],
      ['aside in its frame', { [p1]: on(p1, [170, 25]) }, true],
      ['one at the left, aside', { [l1]: on(l1, [-30, 30]) }, true],
      ['the one pill of its frame, up in it and aside', { [l3]: on(l3, [12, -35]) }, true],
      ['out on the board', { [p1]: { ...on(p1, [900, 0]), up: 'A' } }, true],
      ['two out on the board', { [p1]: { ...on(p1, [900, 0]), up: 'A' }, [p2]: { ...on(p1, [900, 40]), up: 'A' } }, true],
      ['one at the left, into a frame of the document', { [l1]: { at: [at('F').at[0][0] + 20, at('F').at[0][1] + 4], up: 'F' } }, true],
      ['into another of the side\'s frames', { [c1]: { at: [at(p1).at[0][0], foot - 14], up: 'digest:right|A|b:B' } }, true],
      ['on a note of the board', { [p1]: { at: at('a3').at[0].map((v) => v + 30), up: 'A' } }, true, ['a3']],
      ['on a note in a frame', { [p1]: { at: at('a2').at[0].map((v) => v + 30), up: 'F' } }, true, ['a2']],
    ]) {
      let file = inFile(first.drawing, edits), r = draw(d, { file });
      // from the corner of its side's frame, which follows its board
      const [key] = Object.keys(edits), spot = (f) => { const row = f.rows.find((x) => x.key === key), side = f.rows.find((x) => x.key === row.in && x.key.startsWith('digest:')); return [0, 1].map((i) => row.at[0][i] - (side ? side.at[0][i] : 0)).concat(row.in); }, put = spot(file);
      for (const [then, e] of [['the same', d], ['once more', d], ['the next day', next], ['and once more', next]]) {
        const had = r; file = inFile(r.drawing, {}, file);
        eq(pillsOn(file).filter((k) => !edits[k] || then !== 'the same'), [], `${name}, ${then}: no pill on anything`);
        if (then !== 'and once more' && (stays || then !== 'the next day')) eq(then === 'the next day' ? spot(file)[2] : spot(file), then === 'the next day' ? put[2] : put, `${name}, ${then}: where they put it`);
        eq(file.changed, [], `${name}, ${then}: as the document says`);
        r = draw(e, { file });
        if (e === d || then === 'and once more') { eq(JSON.stringify(r.drawing), JSON.stringify(had.drawing), `${name}, ${then}`); assert(r.report.boards.A.redraw.kept, `${name}, ${then}: the board as the file has it`); }
        else { eq(stirred(had, r), then === 'the same' ? covers : [], `${name}, ${then}: the things stay, but what it was put on`); holds(e, r, `${name}, ${then}`); }
      }
    }
    // on a map, a name is as large as they made it, and a card makes room for all of it
    const map = doc([board('A', [board('A1', [note('x'), note('y')]), board('A2', [note('z')])]), note('lone')], ['x -> z', 'y -> lone', 'lone -> z']), before = draw(map), l = 'pill digest:link|A|A1||lone|', own = 'digest:band|A|own', [[x, y]] = inFile(before.drawing).rows.find((r) => r.key === 'A1').at;
    let file = inFile(before.drawing, { [l]: { at: [x - 130, y + 20], size: [180, 90], up: own } }), r = draw(map, { file });
    eq(stirred(before, r), ['A1']);
    for (const then of ['the same', 'once more']) {
      const had = r; file = inFile(r.drawing, {}, file);
      eq(file.rows.find((o) => o.key === l).at, [[x - 130, y + 20], [180, 90]], then);
      eq([pillsOn(file), file.changed], [[], []], then);
      r = draw(map, { file });
      eq(JSON.stringify(r.drawing), JSON.stringify(had.drawing), then);
    }
  });

  await test('a frame of a person\'s own round some of the drawing changes nothing of where the drawing has them, or is where they carried them; what is on a board of their own is drawn again, and said', async function () {
    const first = draw(settled), holderOf = (r, key) => r.drawing.nodes.find((n) => n.key === key).in;
    for (const [name, edits, carried] of [
      ['round one in a frame', { a1: { own: 'frame' } }], ['round one on the board', { a3: { own: 'frame' } }], ['round a side', { 'digest:left|A|b:C': { own: 'frame' } }],
      ['round all there is on the front board', { A: { own: 'frame' }, B: { own: 'frame' }, C: { own: 'frame' } }], ['with one taken out of its frame', { a2: { at: [900, 1200], own: 'frame' } }, 'A'],
    ]) {
      const keys = Object.keys(edits), file = inFile(first.drawing, edits), r = draw(settled, { file });
      eq(heldOf(r), Object.fromEntries(keys.map((key) => [key, ['at', 'in']])), name);
      eq(keys.map((key) => holderOf(r, key)), keys.map((key) => carried || holderOf(first, key)), name);
      eq(stirred(first, r).filter((key) => key !== 'F'), carried ? keys : [], name);
      eq(JSON.stringify(draw(settled, { file: inFile(r.drawing, {}, file) }).drawing), JSON.stringify(r.drawing), name + ', and drawn once more');
      holds(carried ? { ...settled, nodes: settled.nodes.map((n) => (edits[n.key] ? { ...n, in: carried } : n)) } : settled, r, name);
    }
    // one they took out of its frame, which they moved and which then grows over it: it makes room, and is out of it still
    const long = { ...settled, nodes: settled.nodes.map((n) => (n.key === 'a1' ? { ...n, props: { ...n.props, text: 'word '.repeat(600) } } : n)) }, F = [placeOf(first, 'F').at[0] + 9, 28], at = [F[0] + 40, F[1] + placeOf(first, 'F').size[1] + 40];
    const under = draw(long, { file: inFile(first.drawing, { F: { at: F }, a2: { at, own: 'frame' } }) });
    eq([heldOf(under), holderOf(under, 'a2'), String(placeOf(under, 'a2').at) === String(at)], [{ F: ['at'], a2: ['in'] }, 'A', false], 'made room for its own frame');
    const r = draw(settled, { file: inFile(first.drawing, { a2: { own: 'board' }, b2: { at: [2500, 900] } }) });
    eq([heldOf(r), r.drawing.nodes.find((n) => n.key === 'a2').in, r.report.boards.A.redraw.new], [{ b2: ['at'] }, 'F', ['a2']]);
    eq(r.report.warnings, ['"a2" is drawn where the document has it: a person put it on a board the drawing didn\'t make, where its links can\'t be drawn']);
    holds(settled, r);
  });

  await test('a frame of a person\'s round all of the drawing: what they put in it stays theirs once the app has put something new in there too, on the file\'s own board or another', async function () {
    const more = { ...settled, nodes: [...settled.nodes, note('new')] }, edits = Object.fromEntries(['A', 'B', 'C'].map((key) => [key, { own: 'frame', pad: 3000 }])), theirs = { A: ['at', 'in'], B: ['at', 'in'], C: ['at', 'in'] };
    // the same rows where the drawing is on a board of theirs, itself in a frame
    const below = ({ rows, changed }) => ({ changed, rows: rows.map((r) => (r.at ? { ...r, board: r.board === 'root' ? '#theirs' : r.board, inside: ['a frame', 'a board', ...r.inside] } : r)) });
    for (const on of [(file) => file, below]) {
      let file = inFile(draw(settled).drawing, edits), r = draw(more, { file: on(file) });
      eq(heldOf(r), theirs);
      for (const then of ['the same', 'once more']) {
        const had = r; file = inFile(r.drawing, {}, file); r = draw(more, { file: on(file) });
        eq([file.rows.find((o) => o.key === 'new').inside, file.changed.map((c) => c.key)], [['theirs'], ['A', 'B', 'C']]);
        eq([heldOf(r), JSON.stringify(r.drawing) === JSON.stringify(had.drawing)], [theirs, true], then);
      }
    }
    // one in a frame of theirs that is in the drawing's: made so tall that it is out of theirs, and cut again, it is back in there by the app's doing, and stays where it is
    const long = { ...settled, nodes: settled.nodes.map((n) => (n.key === 'a1' ? { ...n, props: { ...n.props, text: 'word '.repeat(200) } } : n)) };
    let file = inFile(draw(settled).drawing, { a1: { own: 'frame' } }), r = draw(long, { file });
    for (const [then, holders] of [['cut again', ['A', 'F']], ['the same', ['A', 'F', 'theirs']], ['once more', ['A', 'F', 'theirs']]]) {
      const had = r; file = inFile(r.drawing, {}, file); r = draw(settled, { file });
      eq(file.rows.find((o) => o.key === 'a1').inside, holders, then);
      if (then !== 'cut again') eq(stirred(had, r), [], then);
    }
  });

  await test('what a person turned into another kind is drawn anew in its place, as large as the document makes it, with all it holds', async function () {
    const first = draw(settled), file = inFile(first.drawing, { F: { size: [300, 200] } }), F = file.rows.find((r) => r.key === 'F');
    file.changed[0].changed.unshift('kind');
    for (const r of file.rows) if (r.in === 'F') { r.board = F.id; file.changed.push({ key: r.key, changed: ['board', 'frame'] }); }
    const r = draw(settled, { file });
    eq([heldOf(r), placeOf(r, 'F').at, stirred(first, r), r.report.boards.A.redraw.new], [{}, placeOf(first, 'F').at, ['F', 'a1', 'a2'], ['a1', 'a2']]);
    holds(settled, r);
  });

  await test('what a person did is the document\'s again where it had to be put elsewhere, as when the ranks are to run the other way', async function () {
    const R = (rank) => ({ layout: { rank } }), kids = [note('a', R(0)), note('b', R(1)), note('c', R(1)), note('d', R(2))], links = ['a -> b', 'a -> c', 'b -> d', 'c -> d'], d = doc(kids, links), first = draw(d);
    const file = inFile(first.drawing, { b: { at: [900, 300] } }), down = draw(d, { file }), across = draw(d, { file, ranks: 'columns' });
    eq([heldOf(down), heldOf(across)], [{ b: ['at'] }, {}]);
    const then = inFile(across.drawing, {}, file);
    eq(then.changed, []);
    eq(JSON.stringify(draw(d, { file: then, ranks: 'columns' }).drawing), JSON.stringify(across.drawing));
  });

  // ---- what it says of itself ----
  await test('a board\'s health: what stands on what, what an arrow runs behind, its pieces, and the zoom it is seen whole at', async function () {
    const thing = (key) => ({ key, w: 100, h: 100, above: 20, minW: 60 }), line = (a, b, e) => ({ from: { key: a }, to: { key: b }, n: 1, e });
    const problem = { view: { w: 1064, h: 564 }, things: ['a', 'b', 'c', 'd', 'e'].map(thing), sides: { left: [], right: [] }, lines: [line('a', 'c', 0), line('a', 'b', 1)], map: null }, at = (x, y) => ({ x, y, w: 100, h: 100 });
    const h = healthOf(problem, { boxes: { a: at(0, 0), b: at(400, 0), c: at(800, 0), d: at(0, 500), e: at(50, 580) }, pills: {}, bends: {} });
    eq([h.behind, h.on, h.onAll, h.pieces, h.size], [1, [['d', 'e']], 1, 1, [900, 700]], 'a -> c runs behind b; d and e, on each other, are joined to nothing, and so no pieces of it');
    eq(healthOf({ ...problem, lines: [line('a', 'b', 0), line('c', 'd', 1)] }, { boxes: { a: at(0, 0), b: at(400, 0), c: at(800, 0), d: at(0, 500), e: at(200, 500) }, pills: {}, bends: {} }).pieces, 2);
    eq(h.zoom, 0.714, '500 of the window\'s height for 700');
    eq(healthOf(problem, { boxes: { a: at(0, 0), b: at(400, 0), c: at(800, 0), d: at(0, 500), e: at(200, 500) }, pills: {}, bends: { 0: 160 } }).behind, 0, 'bent, it runs past b');
    const through = (key) => healthOf({ ...problem, lines: [line('a', 'b', 0), line('b', 'c', 1)].map((l) => ({ ...l, through: key })) }, { boxes: { a: at(0, 300), b: at(400, 0), c: at(800, 300), d: at(110, 110), e: at(200, 580) }, pills: {}, bends: {} }).behind;
    eq([through(), through('b')], [0, 1], 'd is over the straight way from a to b, and in the way of the circle that runs on through b to c');
  });

  await test('an arrow from a whole thing to a pill comes in there level, whichever board it is on, so one far up a long side is behind none of the pills under it', async function () {
    const pill = (key) => ({ key, w: 180, h: 40 }), keys = range(16, (i) => 'p' + i), file = { key: 'file', w: 300, h: 400, above: 28, minW: 100 };
    const problem = (y) => ({ view: DEFAULT_VIEW, things: [file], sides: { left: [], right: keys.map((k) => ({ key: 'of ' + k, minW: 60, above: 28, pills: [pill(k)] })) }, lines: keys.map((k, e) => ({ from: { key: 'file' }, to: { key: k, ...y }, n: 1, e })), map: null });
    const boxes = { file: { x: 500, y: 1400, w: 300, h: 400 }, ...Object.fromEntries(keys.map((k, i) => ['of ' + k, { x: 1000, y: 120 * i, w: 260, h: 96 }])) }, pills = Object.fromEntries(keys.map((k) => [k, { x: 40, y: 40, w: 180, h: 40 }]));
    const [straight, level] = [{}, { y: 20 }].map((y) => healthOf(problem(y), { boxes, pills, bends: {} }).behind);
    assert(straight >= 8 && level === 0, `${straight} behind something straight, ${level} level`);
    const r = draw(doc([board('A', [frame('F', [note('a')]), note('b')]), board('B', range(5, (i) => note('x' + i)))], range(5, (i) => `F -> x${i}`).concat('b -> x0'))), ends = r.problems.find((p) => p.board === 'A').lines.map((l) => l.to);
    assert(ends.length > 5 && ends.every((t) => t.key.includes('\u0000') && t.y === 20), 'the middle of each pill: ' + JSON.stringify(ends));
  });

  await test('the summary, in words an agent can relay', async function () {
    const r = draw(madeUp(3)), text = summaryOf({ ...r.report, timings: { totalMs: 2345, parts: 2 } }), l = r.report.links;
    assert(text.startsWith(`plan: ${r.report.totals.boards} boards, ${r.report.totals.shapes} shapes, `) && text.endsWith('took 2.3 s in 2 processes'), text);
    assert(text.includes(`\nlinks: ${l.document}: ${l.exact} drawn exactly; `) && !text.includes(' lost'), text);
    eq(l.exact + l.coarse + l.band + l.way + l.refused + l.unsaid + l.lost, l.document, 'each link once');
    // what nothing may stand for points at a thing on a board under its own, which has no card to say it by: the summary names the board, as it would one a link is lost on
    const mute = draw(doc([note('n', { layout: { pill: false } }), board('B', [note('b')])], ['n -> b']));
    assert(summaryOf(mute.report).includes('\nunsaid: 1 link not drawn on a board it concerns, as nothing can stand there for the other end: B (1)'), summaryOf(mute.report));
    const { totals, boards } = mute.report, off = summaryOf({ ...mute.report, totals: { ...totals, lost: 2 }, boards: { ...boards, B: { ...boards.B, lost: 2 } } });
    assert(off.includes("\nwarning: 2 links can't be followed on a board they concern: B (2)"), off);
    const many = summaryOf({ ...r.report, warnings: range(9, (i) => 'w' + i) });
    assert(many.includes('\nwarning: w4\nwarning: 4 more, in report.json') && !many.includes('w5'), many);
  });
}
