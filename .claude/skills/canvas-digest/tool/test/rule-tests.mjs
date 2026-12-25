// The tests of the rule (lib/sides.mjs, leaf.mjs, maps.mjs), run by run.js: which links are drawn on which board, how exactly, and what is said once at the sides.
import { checkGraph } from '../lib/check.mjs';
import { isOwn } from '../lib/model.mjs';
import { sidesOf, signature } from '../lib/sides.mjs';
import { SIDE, tallest } from '../lib/leaf.mjs';
import { DEFAULT_VIEW } from '../lib/health.mjs';
import { farOf } from '../lib/sizes.mjs';
import { board, doc, frame, note } from './helpers.mjs';

const range = (n, f) => Array.from({ length: n }, (_, i) => f(i));

export async function ruleTests({ test, assert, eq, KINDS, LOOKS }) {
  const drawn = (d, opts) => sidesOf(d, KINDS, { looks: LOOKS, ...opts });
  const is = { is: 'depends on' }, on = (channel) => ({ channel });
  /**
   * What a board's arrows say: `a -> b` is the document's own, `a => b` one of the tool's that says an edge of the document's again, word for word, and `a ~> b` any other of
   * the tool's; an end in brackets is a pill for what is outside; `x3`: the links it says weigh 3.
   */
  const said = (r, b) => {
    const [first, n] = r.sides.boards[b].edges, ends = (e) => [e.from, e.fromRow, e.to, e.toRow].join('|'), own = new Set(r.model.links.map((l) => ends(l.raw)));
    return r.graph.edges.slice(first, first + n).map((e, i) => {
      const far = farOf(e), end = (key, row) => { const s = row ? `${key}.${row}` : key; return far && far.key === key ? `[${s}]` : s; }, w = r.sides.weights[first + i];
      return `${end(e.from, e.fromRow)} ${r.sides.edges[first + i] != null ? '->' : own.has(ends(e)) ? '=>' : '~>'} ${end(e.to, e.toRow)}${w === 1 ? '' : ` x${w}`}`;
    }).sort();
  };
  const edgeOf = (r, words) => { const [from, to] = words.split(' -> '); return r.graph.edges.find((e) => e.from === from && e.to === to); };
  /** The frames of a board's sides by their titles, each with what its pills stand for. */
  const sidesOn = (r, b) => {
    const out = {}, by = new Map(r.graph.nodes.map((n) => [n.key, n]));
    for (const e of r.graph.edges) { const far = farOf(e), up = far && e.place.pill.in; if (up && (by.get(up).in || 'root') === b) { const t = by.get(up).props.title; (out[t] = out[t] || []).push(far.row ? `${far.key}.${far.row}` : far.key); } }
    for (const k of Object.keys(out)) out[k].sort();
    return out;
  };
  const counts = (r, b) => { const { links, exact, coarse, band, way, refused, unsaid, lost } = r.sides.boards[b]; return { links, exact, coarse, band, way, refused, unsaid, lost }; };

  await test('a link is an arrow on every board it concerns, from its start\'s up to the first that holds both ends and down to its end\'s', async function () {
    const r = drawn(doc([note('n'), board('A', [note('a1'), note('a2'), board('AA', [note('aa')])]), board('B', [note('b1'), board('BB', [note('bb')])])],
      ['a1 -> a2', 'a1 -> aa', 'aa -> a2', 'aa -> bb', 'n -> b1', 'a1 -> b1']));
    eq(said(r, 'AA'), ['[a1] -> aa', 'aa -> [a2]', 'aa -> [bb]'], 'inside: both ends themselves, what is outside in a pill, what is on a board over this one too');
    eq(said(r, 'A'), ['AA ~> [B]', 'AA ~> a2', 'a1 -> [b1]', 'a1 -> a2', 'a1 ~> AA'], 'a board on the way: what is in a card is the card, and a card\'s arrow goes to a card');
    eq(said(r, 'root'), ['A ~> B x2', 'n ~> B'], 'the first that holds both: one arrow between the cards for all the links between what they hold');
    eq(said(r, 'B'), ['[A] ~> BB', '[a1] => b1', '[n] -> b1'], 'who points in is said by itself: the document\'s own edge where it is on a board over this one, else said again');
    eq(said(r, 'BB'), ['[aa] => bb'], 'however many boards are between');
    eq([sidesOn(r, 'AA'), sidesOn(r, 'BB')], [{ 'A →': ['a1'], '→ A': ['a2'], '→ B/BB': ['bb'] }, { 'A/AA →': ['aa'] }], 'a frame for each board something is on, named from the last board the two have in common');
    eq(r.sides.links, { document: 6, exact: 6, coarse: 0, band: 0, way: 0, refused: 0, unsaid: 0, lost: 0 }, 'and every link is drawn exactly somewhere');
  });

  await test('who points in is said by the nearest thing round it that stands for it (layout.stands), else by itself; what is pointed at, exactly', async function () {
    const r = drawn(doc([board('A', [frame('F', [frame('G', [note('m1'), note('m2')])], { layout: { stands: true } }), note('n')]), board('B', [note('b')])], ['m1 -> b', 'm2 -> b', 'n -> b']));
    eq(said(r, 'B'), ['[F] ~> b x2', '[n] => b'], 'the frame says what both in it do, in one arrow');
    eq(said(r, 'A'), ['m1 -> [b]', 'm2 -> [b]', 'n -> [b]']);
    eq([sidesOn(r, 'A'), sidesOn(r, 'B')], [{ '→ B': ['b'] }, { 'A →': ['F', 'n'] }], 'one pill, whatever points at it');
    // the frame says its own link itself, with what those in it do
    eq(said(drawn(doc([board('A', [frame('F', [note('m')], { layout: { stands: true } })]), board('B', [note('b')])], ['m -> b', 'F -> b'])), 'B'), ['[F] => b x2']);
    // a quiet link isn't worth a pill of its start's own: the card of its board says it, or the thing where no card may
    const quiet = [['n -> b', { quiet: true }]], held = (layout) => doc([board('A', [note('n')], { layout }), board('B', [note('b')])], quiet);
    eq([said(drawn(held({})), 'B'), said(drawn(held({ pill: false })), 'B')], [['[A] ~> b'], ['[n] => b']]);
    // and one nothing may stand for is said by the card
    eq(said(drawn(doc([board('A', [note('n', { layout: { pill: false } })]), board('B', [note('b')])], ['n -> b'])), 'B'), ['[A] ~> b']);
  });

  await test('two links the app can\'t tell apart are one arrow of the tool\'s own, and both of the document\'s, for the app to refuse in its words', async function () {
    const r = drawn(doc([board('A', [note('a')]), board('B', [note('b')])], [['a -> b', null, { text: 'asks' }], ['a -> b', null, { text: 'tells' }]])), keys = r.graph.edges.map((e) => e.key).filter((k) => k);
    eq([said(r, 'A'), said(r, 'B'), new Set(keys).size === keys.length], [['a -> [b]', 'a -> [b]'], ['[a] => b x2'], true]);
  });

  await test('an edge said again on its end\'s board has its own words there too, and a key of the tool\'s own', async function () {
    const r = drawn(doc([board('Sales', [note('Ann'), note('Bo')]), board('Support', [note('Cem')])],
      [['Ann -> Cem', { weight: 2 }, { text: 'hands over to' }], ['Bo -> Cem', null, { text: 'asks', channel: 'calls' }], ['Bo -> Cem', null, { text: 'tells', channel: 'writes', color: '#112233' }], ['Bo.desk -> Cem', null, { text: 'rings' }]]));
    const words = (b) => { const [first, n] = r.sides.boards[b].edges; return r.graph.edges.slice(first, first + n).map((e) => [e.from, e.fromRow || '', e.to, e.props.text, e.props.channel || '', e.props.color === '#112233'].join(' ')).sort(); };
    eq(words('Support'), words('Sales'), 'the same words at both sides');
    eq(words('Support').length, 4);
    eq([said(r, 'Support'), sidesOn(r, 'Support')], [['[Ann] => Cem x2', '[Bo.desk] => Cem', '[Bo] => Cem', '[Bo] => Cem'], { 'Sales →': ['Ann', 'Bo', 'Bo.desk'] }]);
    const keys = r.graph.edges.slice(...[r.sides.boards.Support.edges].map(([f, n]) => [f, f + n])[0]).map((e) => e.key);
    eq([keys.every(isOwn), new Set(keys).size], [true, 4]);
    eq([r.sides.links.exact, counts(r, 'Support')], [4, { links: 4, exact: 4, coarse: 0, band: 0, way: 0, refused: 0, unsaid: 0, lost: 0 }]);
  });

  await test('an end at a row is at the row, and has a pill for the row where the app makes one', async function () {
    const d = doc([board('A', [note('a')]), board('B', [note('b')])], ['a.run -> b.stop', 'a.walk -> b.stop', 'a.run -> b']);
    eq(said(drawn(d), 'A'), ['a.run -> [b.stop]', 'a.run -> [b]', 'a.walk -> [b.stop]']);
    eq(said(drawn(d), 'B'), ['[a.run] => b', '[a.run] => b.stop', '[a.walk] => b.stop'], 'at the left as at the right');
    const files = doc([board('A', [frame('F', [note('a')], { layout: { stands: true } })]), board('B', [note('b')])], ['a.run -> b.stop', 'a.walk -> b.stop', 'a.run -> b']);
    eq(said(drawn(files), 'B'), ['[F] ~> b', '[F] ~> b.stop x2'], 'one arrow to a row for all in the frame that says them');
    const plain = drawn(d, { refused: { rowless: new Set(['b']) } });
    eq(sidesOn(plain, 'A'), { '→ B': ['b'] }, 'with none for its rows, the pill is for the thing');
    eq([plain.sides.boards.A.exact, plain.sides.boards.A.coarse], [1, 2], 'and an arrow to it says no row');
  });

  await test('one pill for each thing on a side: its first arrow makes it, the rest share it by that one\'s near end, and what points both ways has two', async function () {
    const r = drawn(doc([board('A', [note('a1'), note('a2')]), board('B', [note('b')])], ['a1 -> b', 'a2 -> b', ['b -> a1', null, is]]));
    const [first, second] = ['a1 -> b', 'a2 -> b'].map((w) => edgeOf(r, w).place.pill), [by] = r.graph.nodes.filter((n) => n.key === first.in);
    assert(by && by.in === 'A' && by.kind === 'frame' && by.props.title === '→ B', 'the pill is in a frame of its own board: ' + JSON.stringify(by));
    eq(second, { share: 'a1' });
    assert(r.graph.edges.indexOf(edgeOf(r, 'a1 -> b')) < r.graph.edges.indexOf(edgeOf(r, 'a2 -> b')), 'the one that makes it is listed first');
    const left = r.graph.edges.find((e) => e.from === 'a1' && e.to === 'b' && e.key);
    eq([left.place.pill.for, isOwn(left.key)], ['a1', true], 'a pill for the start says so, and an arrow of the tool\'s own has a key of the tool\'s own');
    // what points both ways has one at each side, whoever is there to make them
    const both = drawn(doc([note('n'), board('B', [note('b')])], ['n -> b', 'b -> n']));
    eq([said(both, 'B'), sidesOn(both, 'B')], [['[n] -> b', 'b -> [n]'], { 't →': ['n'], '→ t': ['n'] }]);
  });

  await test('links that become one arrow add their weights, and it keeps what tells arrows apart only where they all say the same', async function () {
    const kids = [board('A', [frame('F', range(3, (i) => note('a' + i)), { layout: { stands: true } })]), board('B', [note('b')])];
    const same = drawn(doc(kids, [['a0 -> b', { weight: 2 }, on('calls')], ['a1 -> b', { weight: 5 }, on('calls')], ['a2 -> b', null, on('calls')]]));
    eq(said(same, 'root'), ['A ~> B x8']);
    eq([edgeOf(same, 'A -> B').props.channel, edgeOf(same, 'F -> b').props.channel], ['calls', 'calls']);
    const differ = drawn(doc(kids, [['a0 -> b', null, on('calls')], ['a1 -> b', null, on('writes')], ['a2 -> b', null, { text: 'x', channel: 'calls' }]]));
    eq(Object.keys(edgeOf(differ, 'A -> B').props).filter((k) => k !== 'color'), [], 'and nothing else of what they say');
    // the document's own arrow between the same two says it, and no other is drawn beside it
    const own = drawn(doc([board('A', [note('a')]), board('B', [note('b')])], ['A -> B', 'a -> b']));
    eq(said(own, 'root'), ['A -> B x2']);
  });

  await test('a statement about its two ends is itself on its start\'s board, a link like any other on the boards over it, and is not said on the way down to its end', async function () {
    // the end on the board over the start's: a plain arrow from the card there
    const up = drawn(doc([note('t'), board('A', [note('a')])], [['a -> t', null, { ...is, channel: 'x' }]]));
    eq([said(up, 'A'), said(up, 'root')], [['a -> [t]'], ['A ~> t']]);
    const typed = edgeOf(up, 'a -> t'), plain = edgeOf(up, 'A -> t');
    eq([typed.props, plain.props.is, plain.props.channel], [{ ...is, channel: 'x' }, undefined, 'x'], 'the one with what it says, and no color of its side; the other with what tells arrows apart alone');
    eq(up.sides.links, { document: 1, exact: 1, coarse: 0, band: 0, way: 0, refused: 0, unsaid: 0, lost: 0 });
    // every board over it, none down
    const deep = drawn(doc([board('A', [board('AA', [note('a')])]), board('B', [note('b'), note('c')])], [['a -> b', null, is], ['a -> c', { quiet: true }, is], 'a -> c']));
    eq([said(deep, 'AA'), said(deep, 'A'), said(deep, 'root'), said(deep, 'B')], [['a -> [b]', 'a -> [c]', 'a -> [c]'], ['AA ~> [B] x3'], ['A ~> B x3'], ['[a] => c']], 'where only the link that says nothing of its own is');
    // where its start's own board is the first that holds both, its end is in a pill there, and nothing else says it
    const map = drawn(doc([board('A', [note('a')]), board('B', [note('b')])], [['A -> b', null, is], 'a -> b']));
    eq(said(map, 'root'), ['A -> [b]', 'A ~> B']);
    eq([said(map, 'A'), said(map, 'B'), map.sides.links.exact], [['a -> [b]'], ['[a] => b'], 2], 'which says nothing of b\'s board');
    // among cards it is weighed and left out as the others are
    const cards = drawn(doc([board('A', [note('a')]), board('B', [note('b')]), board('C', [note('c')])], [['a -> b', { weight: 2 }], ['b -> c', { weight: 2 }], ['a -> c', null, is]]));
    eq([said(cards, 'root'), said(cards, 'A')], [['A ~> B x2', 'B ~> C x2'], ['a -> [b] x2', 'a -> [c]']]);
  });

  await test('a quiet link is drawn only where no way through what is drawn leads from its start to its end', async function () {
    const quiet = { quiet: true }, F = (key, kids) => frame(key, kids, { layout: { stands: true } });
    const r = drawn(doc([F('F', [note('f')]), F('G', [note('g')]), F('H', [note('h')]), F('I', [note('i')])], ['f -> g', 'g -> h', ['F -> G', quiet], ['F -> H', quiet], ['F -> I', quiet], ['I -> H', quiet]]));
    eq(said(r, 'root'), ['F -> I', 'I -> H', 'f -> g', 'g -> h'], 'what is in a frame that stands for it is the frame, so F -> G and F -> H are said');
    eq(counts(r, 'root'), { links: 6, exact: 4, coarse: 0, band: 0, way: 2, refused: 0, unsaid: 0, lost: 0 });
    eq(r.sides.links.way, 2, 'and the report says so');
    // the lightest go first, so of a ring of quiet ones the heavier stay, and nothing is lost
    const ring = drawn(doc([note('a'), note('b'), note('c')], [['a -> b', { quiet: true, weight: 3 }], ['b -> c', { quiet: true, weight: 2 }], ['a -> c', quiet]]));
    eq(said(ring, 'root'), ['a -> b x3', 'b -> c x2']);
    // an end that is outside is its board, on that side
    const out = drawn(doc([board('A', [F('F', [note('f')])]), board('B', [note('b1'), note('b2')])], ['f -> b1', ['F -> b2', quiet]]));
    eq(said(out, 'A'), ['f -> [b1]']);
    const loud = drawn(doc([board('A', [F('F', [note('f')])]), board('B', [note('b1'), note('b2')])], ['f -> b1', 'F -> b2']));
    eq(said(loud, 'A'), ['F -> [b2]', 'f -> [b1]'], 'one that isn\'t quiet is always drawn');
    // and a card is the board it holds, not the one it is on: X says nothing of Y beside it, and all of what is on X
    const X = board('X', [note('x')]), Y = board('Y', [note('y')]), beside = drawn(doc([board('A', [note('a')]), X, Y], ['a -> X', ['a -> Y', quiet], ['a -> x', quiet]]));
    eq([said(beside, 'A'), counts(beside, 'A').way, counts(beside, 'A').lost], [['a -> [X]', 'a -> [Y]'], 1, 0]);
    eq(said(drawn(doc([board('A', [note('a')]), X, Y], ['X -> a', ['Y -> a', quiet], ['x -> a', quiet]])), 'A'), ['[X] -> a', '[Y] -> a']);
  });

  await test('a side taller than its window shows well says its longest lists of rows as the things, then its boards with the fewest links as their cards, and so on up', async function () {
    const rows = (key, n) => range(n, (i) => `a${i % 8} -> ${key}.r${i}`), A = board('A', range(8, (i) => note('a' + i)));
    const heightOf = (...pills) => pills.reduce((s, n) => s + SIDE.name + SIDE.top + SIDE.pill * n + SIDE.foot, 0);
    const fits = drawn(doc([A, board('B', [note('b'), note('c')])], [...rows('b', 40), ...rows('c', 45)]));
    eq([fits.sides.boards.A.right.height, fits.sides.boards.A.right.whole, fits.sides.boards.A.pills], [heightOf(85), 0, 85], 'one that fits says every row');
    const tall = drawn(doc([A, board('B', [note('b'), note('c')])], [...rows('b', 40), ...rows('c', 60)]));
    eq([tall.sides.boards.A.right.height, tall.sides.boards.A.right.whole, tall.sides.boards.A.pills], [heightOf(41), 1, 41], 'c, with the most named, is one pill for all its rows');
    eq(said(tall, 'A').filter((x) => x.includes('[c')), range(8, (i) => `a${i} ~> [c] x${i < 4 ? 8 : 7}`), 'which every arrow to a row of it now goes to');
    eq(tall.sides.boards.A.lost, 0);
    const low = drawn(doc([A, board('B', [note('b'), note('c')])], [...rows('b', 40), ...rows('c', 45)]), { view: { w: 1440, h: 860 } });
    eq([low.sides.boards.A.right.height, low.sides.boards.A.right.whole], [heightOf(41), 1], 'the one that fits a window 960 high, in one 860 high');
    // forty boards of one thing are 40 frames: the ones with the fewest links go into a frame of cards
    const boards = range(40, (i) => board('B' + i, [note('b' + i)])), many = drawn(doc([A, board('P', boards)], range(40, (i) => [`a0 -> b${i}`, { weight: 1 + i }]))), side = sidesOn(many, 'A');
    const cards = Object.entries(side).find(([, pills]) => pills.includes('B0'));
    eq(cards[0], '→ P', 'the frame of what holds the cards');
    eq(cards[1].slice().sort(), range(cards[1].length, (i) => 'B' + i).sort(), 'the boards with the fewest links');
    assert(many.sides.boards.A.right.height <= tallest(DEFAULT_VIEW) && many.sides.boards.A.right.folded === cards[1].length, JSON.stringify(many.sides.boards.A.right));
    assert(side['→ P/B39'] && !side['→ P/B0'], 'and the rest exactly as they were');
    // the left is folded as the right is, and says no less: forty boards of three that each point at one thing, with words of their own
    const crowd = drawn(doc([board('P', range(40, (i) => board('T' + i, range(3, (j) => note(`p${i}-${j}`))))), board('D', [note('d')])], range(120, (i) => [`p${Math.floor(i / 3)}-${i % 3} -> d`, { weight: 1 + Math.floor(i / 3) }, { text: 'says ' + i }])));
    const { left } = crowd.sides.boards.D, whose = sidesOn(crowd, 'D'), text = crowd.graph.edges.filter((e) => e.to === 'd' && e.place.pill.for === e.from).map((e) => e.props.text);
    assert(left.height <= tallest(DEFAULT_VIEW) && left.folded > 0 && left.folded < 40 && left.folded === whose['P →'].length, JSON.stringify(left));
    eq([whose['P →'].includes('T0'), whose['P/T39 →']], [true, ['p39-0', 'p39-1', 'p39-2']], 'the boards with the fewest links by their cards, and the rest by who points in');
    eq(text.filter((t) => t).sort(), range(3 * (40 - left.folded), (i) => `says ${3 * left.folded + i}`).sort(), 'whose arrows keep their words');
    eq(counts(crowd, 'D'), { links: 120, exact: 3 * (40 - left.folded), coarse: 3 * left.folded, band: 0, way: 0, refused: 0, unsaid: 0, lost: 0 });
    // a statement's pill is never folded
    const told = drawn(doc([A, board('P', boards)], range(40, (i) => [`a0 -> b${i}`, { weight: 1 + i }, i ? null : is]))), kept = sidesOn(told, 'A');
    eq(kept['→ P/B0'], ['b0']);
  });

  await test('a map draws only what is needed: a link another way says is left out, circles or not, and every one can still be followed', async function () {
    const cards = (names, links) => doc(names.split('').map((k) => board(k, [note('in ' + k)])), links.map(([a, b, weight]) => [`${a} -> ${b}`, { weight: weight || 1 }]));
    const r = drawn(cards('abcd', ['ab', 'bc', 'cd', 'ac', 'ad', 'bd']));
    eq(said(r, 'root'), ['a -> b', 'b -> c', 'c -> d'], 'without a circle there is one answer');
    eq(counts(r, 'root'), { links: 6, exact: 3, coarse: 0, band: 0, way: 3, refused: 0, unsaid: 0, lost: 0 });
    // with circles the weakest go first
    const ring = drawn(cards('abc', [['a', 'b', 9], ['b', 'c', 9], ['c', 'a', 9], ['a', 'c', 2], ['b', 'a', 2]]));
    eq(said(ring, 'root'), ['a -> b x9', 'b -> c x9', 'c -> a x9']);
    const pair = drawn(cards('ab', ['ab', 'ba']));
    eq(said(pair, 'root'), ['a -> b', 'b -> a'], 'two that lean on each other keep both');
    // a card that is outside is one card, so a way leads through it
    const through = drawn(doc([board('M', [board('p', [note('p1')]), board('q', [note('q1')])]), board('O', [note('o')])], ['p1 -> o', 'o -> q1', 'p -> q']));
    eq([said(through, 'M'), counts(through, 'M')], [['[O] ~> q', 'p ~> [O]'], { links: 3, exact: 0, coarse: 2, band: 0, way: 1, refused: 0, unsaid: 0, lost: 0 }]);
  });

  await test('a card\'s strong arrow, which the placer keeps shortest and clearest, goes to what it leans on most; what is drawn tells it from no other, and no card from another', async function () {
    const names = 'abcdefgh'.split(''), d = doc(names.map((k) => board(k, [note(k + k)])), [['a -> d', { weight: 5 }], ['b -> d', { weight: 5 }], ['c -> d', { weight: 5 }], ['e -> h', { weight: 2 }], ['f -> h', { weight: 2 }], ['a -> e', { weight: 1 }]]);
    const r = drawn(d), strong = r.sides.boards.root.map.strong.map((i) => r.graph.edges[i]).map((e) => `${e.from} -> ${e.to}`).sort();
    eq(strong, ['a -> d', 'b -> d', 'c -> d', 'e -> h', 'f -> h']);
    eq([r.graph.edges.map((e) => e.props), r.graph.nodes.filter((n) => n.props)], [Array(6).fill(LOOKS.rest.edge), []]);
  });

  await test('a map\'s cards are as large as the share of the others that lean on them, whichever arrows are drawn', async function () {
    const names = range(20, (i) => 'c' + i), r = drawn(doc(names.map((k) => board(k, [note('n' + k)])), [...range(19, (i) => `c${i + 1} -> c0`), ...range(8, (i) => `c${i + 5} -> c1`), ...range(3, (i) => `c${i + 5} -> c2`), 'c9 -> c3']));
    const { sizes } = r.sides.boards.root.map;
    eq([sizes.c0, sizes.c1, sizes.c2, sizes.c3, sizes.c4], [[620, 290], [360, 230], [290, 190], [240, 160], [240, 160]]);
  });

  await test('a map runs in bands: the document\'s ranks as they are, else what points in, the board\'s own, and what it points at; what is outside is there as a card', async function () {
    const r = drawn(doc([board('M', [board('p', [note('p1')]), board('q', [note('q1')])]), board('N', [note('n1')]), board('O', [note('o1')])], ['n1 -> p1', 'p1 -> q1', 'q1 -> o1']));
    const { bands } = r.sides.boards.M.map;
    eq(bands.map((b) => [b.title, b.side, b.things]), [['Used by', 'into', ['N']], ['M', 'own', ['p', 'q']], ['Uses', 'out', ['O']]]);
    eq(said(r, 'M'), ['[N] ~> p', 'p ~> q', 'q ~> [O]']);
    eq(r.graph.nodes.find((n) => n.key === 'p').in, bands[1].key, 'its own cards are put in a frame of the tool\'s, on the same board');
    const ranked = drawn(doc([frame('low', [board('l1', [note('x')]), board('l2', [note('y')])], { layout: { rank: 2 } }), frame('high', [board('h1', [note('z')])], { layout: { rank: 1 } })], ['x -> y', 'z -> x']));
    eq(ranked.sides.boards.root.map.bands.map((b) => [b.key, b.side, b.rank]), [['high', null, 1], ['low', null, 2]], 'the document\'s frames, the lowest rank first');
    // a map with nothing outside and no frames is one band that needs no frame, and adds none
    const plain = drawn(doc([board('a', [note('a1')]), board('b', [note('b1')])], ['a1 -> b1']));
    eq([plain.sides.boards.root.map.bands[0].bare, plain.graph.nodes.filter((n) => n.in == null).map((n) => n.key)], [true, ['a', 'b']]);
  });

  await test('where everything in a band of the document\'s leans on one thing and three arrows or more would say it, the band\'s own arrow does', async function () {
    // every card of Top leans on `lock`; each has a strong arrow of its own to somewhere heavier
    const top = (n) => frame('Top', range(n, (i) => board('t' + i, [note('tn' + i)])), { layout: { rank: 1 } }), low = frame('Low', [board('lock', [note('ln')]), ...range(4, (i) => board('w' + i, [note('wn' + i)]))], { layout: { rank: 2 } });
    const links = (n) => range(n, (i) => [`tn${i} -> wn${i}`, { weight: 9 }]).concat(range(n, (i) => `tn${i} -> ln`));
    const r = drawn(doc([top(4), low], links(4)));
    eq(said(r, 'root').filter((x) => x.includes('lock')), ['Top ~> lock x4']);
    const inked = doc([top(4), low], links(4), { looks: { map: { band: { edge: { color: '#112233' } } } } });
    eq([r, drawn(inked)].map((x) => [edgeOf(x, 'Top -> lock').props, edgeOf(x, 't0 -> w0').props]), [[{ color: null }, LOOKS.rest.edge], [{ color: '#112233' }, LOOKS.rest.edge]], 'it looks like no card\'s, plain as it comes');
    eq(counts(r, 'root'), { links: 8, exact: 0, coarse: 4, band: 4, way: 0, refused: 0, unsaid: 0, lost: 0 }, 'and each of the four can be followed along it');
    eq(said(drawn(doc([top(2), low], links(2))), 'root').filter((x) => x.includes('lock')), ['t0 ~> lock', 't1 ~> lock'], 'two are drawn as they are');
    const one = links(4).filter(([w]) => w !== 'tn3 -> ln' && !(Array.isArray(w) && w[0] === 'tn3 -> ln')).filter((l) => l !== 'tn3 -> ln');
    eq(said(drawn(doc([top(4), low], one)), 'root').filter((x) => x.includes('lock')).length, 3, 'one card that doesn\'t lean on it, and the band says nothing');
    // a band the tool makes itself has no arrow: it is none of the document's shapes
    const own = drawn(doc([board('M', range(4, (i) => board('t' + i, [note('tn' + i)])).concat(board('lock', [note('ln')]))), board('O', range(4, (i) => note('wn' + i)))], links(4)));
    assert(!own.graph.edges.some((e) => String(e.from).startsWith('digest:')), said(own, 'M').join('; '));
    // the values its links share go with it
    const told = drawn(doc([top(3), low], links(3).map((l) => (Array.isArray(l) ? l : [l, null, on('calls')]))));
    eq(edgeOf(told, 'Top -> lock').props.channel, 'calls');
  });

  await test('on a board of cards and of things, what only joins cards is a map, and what a thing is joined to is a board of things beside it', async function () {
    const r = drawn(doc([board('a', [note('a1')]), board('b', [note('b1')]), note('x'), note('y'), board('lone', [note('l1')])], ['a1 -> b1', 'x -> y']));
    const m = r.sides.boards.root.map;
    eq([m.bands.map((b) => b.things), m.apart], [[['a', 'b', 'lone']], ['x', 'y']], 'a card no link joins stands with the map\'s');
    // but where its rank is something else's too: what shares a rank is one row
    const ranked = (rank) => drawn(doc([frame('F', [board('a', [note('a1')]), board('b', [note('b1')])], { layout: { rank: 0 } }), board('lone', [note('l1')], { layout: { rank: 1 } }), frame('key', [note('k')], { layout: { rank } })], ['a1 -> b1'])).sides.boards.root.map;
    eq([1, 2].map((rank) => [ranked(rank).bands.map((b) => b.things), ranked(rank).apart]), [[[['a', 'b']], ['key', 'lone']], [[['a', 'b'], ['lone']], ['key']]]);
    const joined = drawn(doc([board('a', [note('a1')]), board('b', [note('b1')]), note('x')], ['a1 -> b1', 'x -> b1']));
    eq([joined.sides.boards.root.map, said(joined, 'root')], [undefined, ['a ~> b', 'x ~> b']], 'a thing joined to one of the cards, and it is no map');
  });

  await test('what the app refuses: an edge of the document is left out and said, an arrow of the tool\'s goes from the thing whole, then plain, then not at all', async function () {
    const d = doc([board('A', [note('a')]), board('B', [note('b')])], [['a.run -> b.stop', null, on('calls')], 'a -> b.go']);
    const no = drawn(d, { refused: { edges: new Map([[1, { message: 'no such row', hint: 'try another' }]]) } });
    eq(no.sides.warnings, ['edge "a" -> "b" left out: the app refuses it: no such row (try another)']);
    eq([no.sides.links.refused, said(no, 'root')], [1, ['A ~> B']]);
    const without = (...arrows) => said(drawn(d, { refused: { arrows: new Set(arrows.map(([fromRow, toRow, props]) => signature('B', { from: 'a', fromRow, to: 'b', toRow }, props))) } }), 'B');
    const row = ['run', 'stop', { channel: 'calls' }], whole = [null, null, { channel: 'calls' }], plain = [null, null, {}];
    eq(without(), ['[a.run] => b.stop', '[a] => b.go']);
    eq(without(row), ['[a] => b.go', '[a] ~> b']);
    eq(without(row, whole), ['[a] => b.go', '[a] ~> b'], 'with nothing said of it');
    eq(without(row, whole, plain), ['[a] => b.go']);
    const alone = doc([board('A', [note('a')]), board('B', [note('b')])], ['a -> b']), gone = drawn(alone, { refused: { arrows: new Set([signature('B', { from: 'a', to: 'b' }, {})]) } });
    eq([said(gone, 'A'), said(gone, 'B'), gone.sides.boards.B.refused, gone.sides.links.exact], [['a -> [b]'], [], 1, 1], 'where nothing else says it, it is counted there');
  });

  await test('a node nothing may stand for (layout.pill: false) has no arrow from another board, which is said, and keeps its own', async function () {
    const r = drawn(doc([board('A', [note('a')]), board('B', [note('b', { layout: { pill: false } }), note('c')])], ['a -> b', 'b -> c', 'b -> a']));
    eq([said(r, 'A'), said(r, 'B'), said(r, 'root')], [['[B] ~> a'], ['b -> [a]', 'b -> c'], ['B ~> A']]);
    eq([r.sides.links.unsaid, r.sides.warnings], [1, ['"b": the link to it from another board is left out: nothing stands for it (layout.pill: false)']]);
    const over = drawn(doc([note('n', { layout: { pill: false } }), note('m'), board('B', [note('b')])], ['n -> b', 'm -> b']));
    eq([said(over, 'B'), counts(over, 'B').unsaid, counts(over, 'B').way], [['[m] -> b'], 1, 0], 'nor has it one from a board over its end\'s, which another\'s link to the same end doesn\'t say');
  });

  await test('what the looks say goes into props and never over the document\'s own; a document\'s layout.looks goes over the skill\'s, a member at a time', async function () {
    const kids = [board('A', [note('a'), note('c')]), board('B', [note('b')])], frameOn = (r, b) => r.graph.nodes.find((n) => n.key.startsWith('digest:') && n.in === b).props;
    const r = drawn(doc(kids, [['a -> b', null, { color: '#111111' }], 'c -> b'])), colors = (from) => r.graph.edges.filter((e) => e.from === from).map((e) => e.props.color);
    eq([frameOn(r, 'A'), frameOn(r, 'B')], [{ title: '→ B', ...LOOKS.rest.frame }, { title: 'A →', ...LOOKS.rest.frame }], 'a frame is called what holds the pill\'s shape is called');
    eq([colors('a'), colors('c')], [['#111111', '#111111'], Array(2).fill(LOOKS.rest.edge.color)]);
    const own = drawn(doc(kids, ['a -> b'], { looks: { into: { title: 'from {name}' }, rest: { frame: { locked: true } } } }));
    eq([frameOn(own, 'A'), frameOn(own, 'B'), edgeOf(own, 'a -> b').props], [{ title: '→ B', locked: true }, { title: 'from A', locked: true }, LOOKS.rest.edge]);
  });

  await test('a side\'s frame is of the kind that takes what the looks write on it: the one the document has most, else the first', async function () {
    const holder = (kind, attributes) => ({ kind, drawable: true, holds: 'shapes', attributes: Object.fromEntries(attributes.map((a) => [a, 'text'])) });
    const kinds = [holder('plain', []), holder('box', ['color']), holder('zone', ['color']), ...KINDS.filter((k) => k.holds !== 'shapes')];
    const kids = (extra) => [...extra, board('A', [note('a')]), board('B', [note('b')])], of = (kind, key) => ({ key, kind, props: { title: key } });
    const kindOf = (extra) => sidesOf(doc(kids(extra), ['a -> b']), kinds, { looks: LOOKS }).graph.nodes.find((n) => isOwn(n.key)).kind;
    eq(kindOf([]), 'box', 'the first kind that holds shapes takes no color');
    eq(kindOf([of('zone', 'z'), of('plain', 'p'), of('plain', 'q')]), 'zone');
    const check = (k) => checkGraph(doc(kids([]), ['a -> b']), { kinds: k, looks: LOOKS }).errors;
    eq(check(kinds), []);
    eq(check(kinds.filter((k) => !['box', 'zone'].includes(k.kind))), ["no kind that holds shapes takes color, which the looks write on the frames at a board's sides (canvas kinds lists plain)"]);
  });

  const look = (name) => ({ layout: { look: { frame: { color: name }, edge: { color: name } } } }), gray = LOOKS.rest.edge.color;
  await test('a thing\'s look (layout.look), or what holds it\'s, is on what is drawn for it on other boards: its lines, and the frame of its pills where all in that have the one', async function () {
    const colors = (r, b) => { const [first, n] = r.sides.boards[b].edges; return r.graph.edges.slice(first, first + n).map((e) => `${e.from} -> ${e.to} ${e.props.color}`).sort(); };
    const frames = (r, b) => Object.fromEntries(r.graph.nodes.filter((n) => isOwn(n.key) && n.in === b).map((n) => [n.props.title, n.props.color]).sort());
    const d = doc([board('A', [note('a'), note('a2')], look('red')), board('B', [note('b'), board('BB', [note('bb')])], look('blue')), board('C', [note('c'), note('c2')])], ['a -> b', 'bb -> c', 'c -> a', 'a -> a2']), r = drawn(d);
    eq([frames(r, 'A'), colors(r, 'A')], [{ 'C →': gray, '→ B': 'blue' }, ['a -> a2 undefined', 'a -> b blue', `c -> a ${gray}`]], 'at both sides a line has the color of what is outside, and one within the board none');
    eq([frames(r, 'C'), colors(r, 'C')], [{ 'B/BB →': 'blue', '→ A': 'red' }, ['bb -> c blue', 'c -> a red']], 'a thing with none has that of the board it is on, or of one over that');
    eq(colors(r, 'root'), ['A -> B red', 'B -> C blue', `C -> A ${gray}`], 'on a map, that of what it comes from');
    // the cards of two boards in one frame (each says a quiet link's start): one look for both, and then two
    const two = (other) => drawn(doc([board('A', [note('a')], look('red')), board('E', [note('e')], other), board('C', [note('c')])], [['a -> c', { quiet: true }], ['e -> c', { quiet: true }]]));
    eq([two(look('red')), two(look('blue')), two()].map((x) => [frames(x, 'C'), colors(x, 'C')]), [[{ 't →': 'red' }, ['A -> c red', 'E -> c red']], [{ 't →': gray }, ['A -> c red', 'E -> c blue']], [{ 't →': gray }, ['A -> c red', `E -> c ${gray}`]]], 'a frame of several looks has none, and each line in it its own');
    // a band's own arrow
    const banded = (last) => drawn(doc([frame('Top', range(4, (i) => board('t' + i, [note('tn' + i)], i ? look('red') : last)), { layout: { rank: 1 } }), frame('Low', [board('lock', [note('ln')]), ...range(4, (i) => board('w' + i, [note('wn' + i)]))], { layout: { rank: 2 } })],
      range(4, (i) => [`tn${i} -> wn${i}`, { weight: 9 }]).concat(range(4, (i) => `tn${i} -> ln`))));
    eq([banded(look('red')), banded(look('blue'))].map((x) => edgeOf(x, 'Top -> lock').props), [{ color: 'red' }, { color: null }], 'that of all its cards, where they have one, else none, said so that a redraw takes off the one it had');
    // what it says of one of the two alone, and the document's own words, and a statement's
    const half = drawn(doc([board('A', [note('a')]), board('B', [note('b'), note('b2'), note('b3')], { layout: { look: { edge: { color: 'blue' } } } })], ['a -> b', ['a -> b2', null, { color: '#111111' }], ['a -> b3', null, is]]));
    eq([frames(half, 'A'), colors(half, 'A')], [{ '→ B': LOOKS.rest.frame.color }, ['a -> b blue', 'a -> b2 #111111', 'a -> b3 undefined']]);
  });

  await test('a card at a side is in the frame of its own board where the side says more of that board, else in the frame of what holds it', async function () {
    const A = board('A', [frame('F', [note('a')], { layout: { stands: true } }), note('c'), board('AA', [note('aa')])]), B = board('B', [note('b'), note('b2'), board('BB', [note('bb')])]);
    const at = (links) => sidesOn(drawn(doc([A, B, board('C', [note('z')])], links.map((l) => (l[0] === '?' ? [l.slice(1), { quiet: true }] : l)))), 'B');   // `?`: a quiet link, whose start its board's card says
    eq(at(['a -> b', '?c -> b2']), { 'A →': ['A', 'F'] });
    eq(at(['?c -> b', '?z -> b']), { 't →': ['A', 'C'] });
    eq(at(['b -> a', 'bb -> c']), { '→ A': ['A', 'a'] }, 'at the right too');
    eq(at(['a -> b', '?c -> b2', '?aa -> b', '?z -> b']), { 'A →': ['A', 'AA', 'F'], 't →': ['C'] }, 'a card on it is something of it');
  });

  await test('two frames at a side that would be called alike say more of the way to what they are for, as far as it takes', async function () {
    const named = (key, title, kids) => board(key, kids, { props: { title } }), titles = (r, b) => Object.keys(sidesOn(r, b)).sort();
    // a part called as what holds it: one up from the other
    const parts = named('m', 'Kit', [note('x'), named('m/kit', 'Kit', [frame('F', [note('y')], { layout: { stands: true } })]), named('m/api', 'API', [note('z')])]);
    eq(titles(drawn(doc([parts], ['x -> z', 'y -> z'])), 'm/api'), ['Kit →', 'Kit/Kit →']);
    eq(titles(drawn(doc([parts], ['z -> x', 'z -> y'])), 'm/api'), ['→ Kit', '→ Kit/Kit']);
    // two called alike in two places, and one alone
    const far = doc([named('p', 'P', [named('p/s', 'Same', [note('p1')])]), named('q', 'Q', [named('q/s', 'Same', [note('q1')])]), named('o', 'Other', [note('o1')]), board('T', [note('t')])], ['t -> p1', 't -> q1', 't -> o1']);
    eq(titles(drawn(far), 'T'), ['→ Other', '→ P/Same', '→ Q/Same']);
    // two the document itself calls the same, side by side: each still has a frame of its own, called as they are
    const twins = drawn(doc([named('T1', 'Twin', [note('a')]), named('T2', 'Twin', [note('b')]), board('C', [note('c')])], ['c -> a', 'c -> b', 'b -> c']));
    eq([said(twins, 'C'), sidesOn(twins, 'C'), twins.sides.boards.C.right.frames.length], [['[b] => c', 'c -> [a]', 'c -> [b]'], { '→ Twin': ['a', 'b'], 'Twin →': ['b'] }, 2]);
  });

  await test('the tool\'s own shapes and arrows have the same keys whatever else a document gains', async function () {
    const base = [board('A', [note('a'), note('c')]), board('B', [note('b')])], keys = (r) => r.graph.nodes.concat(r.graph.edges).map((x) => x.key).filter((k) => k && k.startsWith('digest:'));
    const before = keys(drawn(doc(base, ['a -> b']))), after = keys(drawn(doc([...base, board('C', [note('z')])], ['c -> b', 'a -> b', 'z -> a', 'b -> z'])));
    eq(before.filter((k) => !after.includes(k)), []);
    // two things whose names join alike have keys of their own
    const odd = keys(drawn(doc([board('A|B', [note('x')]), board('A', [note('B|x')]), board('T', [note('t')])], ['x -> t', 'B|x -> t'])));
    eq(new Set(odd).size, odd.length);
  });
}
