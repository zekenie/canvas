// The tests of what stands round the rule and the plan, run by run.js: what `check` refuses, the commands the driver runs, and the names the tool must not know.
import { checkGraph } from '../lib/check.mjs';
import { run } from '../lib/cli.mjs';
import { sidesOf } from '../lib/sides.mjs';
import { sizesFrom } from '../lib/sizes.mjs';
import { TOOL_DIR } from '../lib/util.mjs';
import { board, doc, estimateMeasure, frame, note, rowsOf } from './helpers.mjs';
import { LIB_MODULES, namesIn, offences, OWN_WORDS, say, scan } from './names-lib.mjs';

const KINDS_FILE = TOOL_DIR + '/test/fixtures/kinds.json', DOCUMENTS = ['acme', 'frames', 'kitchen', 'tree', 'typed'];

export async function checkTests({ test, assert, eq, KINDS, LOOKS, read, list }) {
  const errorsOf = (d) => checkGraph(d, { kinds: KINDS, looks: LOOKS }).errors;
  const small = () => doc([note('F'), frame('Fr', [note('A')]), note('B')], ['A -> B']);
  /** The errors of the small document once `edit` has been at it. */
  const after = (edit) => { const d = small(); edit(d, Object.fromEntries(d.nodes.map((n) => [n.key, n]))); return errorsOf(d); };
  const says = (errors, words) => assert(errors.some((e) => e.includes(words)), `no error says "${words}": ${JSON.stringify(errors)}`);

  await test('check: the structure it refuses, naming keys', async function () {
    eq(errorsOf(small()), []);
    for (const name of DOCUMENTS) eq(errorsOf(JSON.parse(read(`test/fixtures/${name}.graph.json`))), [], name);
    says(after((d) => d.nodes.push(note('A'))), 'two nodes have the key "A" (nodes[2] and nodes[4])');
    eq(after((d) => d.nodes.push(note(''), { kind: 'sticky-note' })).filter((e) => e.includes('has no key')).length, 2, 'an empty key, and none');
    says(after((d, n) => { n.A.in = 'Nowhere'; }), '"A" is in Nowhere, which is not a node\'s key');
    says(after((d, n) => { n.A.in = 'B'; }), '"A" is in "B", and the kind sticky-note holds no shapes or board');
    says(after((d, n) => { n.Fr.in = 'Fr'; }), '"Fr" is in itself');
    says(after((d, n) => { n.Fr.in = 'A'; n.A.kind = 'frame'; }), '"in" runs in a circle: "Fr" is in "A" is in "Fr"; a shape cannot be inside itself');
    says(after((d) => d.edges.push({ from: 'A', to: 'Ghost' })), 'edges[1] A -> Ghost: to "Ghost" is not a node\'s key');
    says(after((d) => d.edges.push({ from: 'A' })), 'edges[1]: to is the key of a node, not undefined');
    says(after((d) => { d.edges[0].fromRow = 7; }), 'edges[0] A -> B: fromRow is a row\'s name, not 7');
    says(after((d, n) => { n.B.kind = 'arrow'; }), '"B": a document can\'t draw the kind arrow: it joins two shapes');
    says(after((d, n) => { n.B.kind = 'blob'; }), '"B": the app has no kind blob (canvas kinds lists api, arrow,');
    says(after((d, n) => { delete n.B.kind; }), '"B" has no kind');
    says(after((d) => { delete d.drawing; }), 'drawing is the drawing\'s name');
    says(after((d) => d.nodes.push(board('root'))), '"root" names the drawing\'s own board');
    says(after((d) => d.nodes.push(note('digest:left|x'))), 'nodes[4] has the key "digest:left|x", and a key that begins with "digest:" is the tool\'s own');
    says(errorsOf([]), 'the document is a JSON object with nodes');
  });

  await test('check: the layout hints it reads, and those that are gone, each with what took its place', async function () {
    says(after((d) => { d.layout = { ranks: 'sideways' }; }), 'layout.ranks is rows or columns');
    says(after((d) => { d.layout = { placement: 'grid' }; }), 'layout.placement is rows, or left out, not "grid"');
    says(after((d) => { d.layout = { looks: 'blue' }; }), 'layout.looks is an object');
    says(after((d, n) => { n.B.layout = { rank: 'high' }; }), '"B": layout.rank is a number, not "high"');
    for (const look of ['blue', { color: 'blue' }, { node: {} }, { edge: 'blue' }]) says(after((d, n) => { n.B.layout = { look }; }), `"B": layout.look is an object of a frame's props and an edge's (reference/graph.md, Looks), not ${JSON.stringify(look)}`);
    says(after((d, n) => { n.B.layout = { placement: 'stars' }; }), '"B": layout.placement is rows, or left out, not "stars"');
    says(after((d, n) => { n.Fr.layout = { stands: 'yes' }; }), '"Fr": layout.stands is true or false');
    says(after((d, n) => { n.B.layout = { stands: true }; }), '"B": layout.stands is for a node that holds shapes, and the kind sticky-note holds none');
    says(after((d) => d.nodes.push(board('X', [], { layout: { stands: true } }))), '"X": layout.stands is for a node that holds shapes, and the kind subboard holds a board');
    says(after((d) => { d.edges[0].layout = { quiet: 1 }; }), 'edges[0] A -> B: layout.quiet is true or false');
    for (const weight of [0, -0.5, 1e7, 'heavy']) says(after((d) => { d.edges[0].layout = { weight }; }), 'edges[0] A -> B: layout.weight is a number above 0 and at most 1,000,000');
    says(after((d) => { d.layout = { clustered: true }; }), 'layout.clustered is gone: every link is an arrow');
    says(after((d, n) => { n.B.layout = { pill: true }; }), '"B": layout.pill: true is gone: a pill stands for whatever a link reaches on another board');
    says(after((d) => { d.edges[0].layout = { cut: true }; }), 'layout.cut is gone');
    says(after((d) => { d.edges[0].layout = { direct: true }; }), 'layout.direct is gone');
    for (const held of [['at', 'color'], 'at', [['at']], true]) says(after((d, n) => { n.B.place = { held }; }), `"B": place.held is a list of any of "at", "size", "in", not ${JSON.stringify(held)}`);
    for (const held of [['in', 'at'], [], null]) eq(after((d, n) => { n.B.place = { at: [0, 0], held }; }), [], 'what the drawing says a person decided');
    eq(after((d, n) => { d.layout = { ranks: 'columns', placement: 'rows', looks: {} }; n.B.layout = { rank: 2, pill: false, placement: 'rows', look: { edge: { color: 'blue' } } }; n.Fr.layout = { stands: true }; d.edges[0].layout = { weight: 3, quiet: true }; }), [], 'all that is left');
  });

  await test('check refuses nothing that is the app\'s to refuse: titles may repeat, props are not read, an edge may repeat', async function () {
    const odd = { nonsense: [1, { 2: 3 }], title: 42, size: 'a lot' };
    eq(errorsOf(doc([note('a', { props: { title: 'Same' } }), note('b', { props: { title: 'Same' } }), frame('c', [note('d', { props: odd })])], ['a -> b', 'a -> b', ['a -> b', null, { is: ['nothing'] }], 'c -> d'])), []);
  });

  await test('what the measurement lacks is said by its key', async function () {
    const throws = (fn) => { try { fn(); } catch (e) { return e.message; } return ''; }, sizes = sizesFrom({ nodes: { a: { size: [300, 200], rows: { x: 40 } } }, pills: [{ target: 'b', row: 'r', from: 'side', size: [90, 40] }] });
    eq(sizes.node('a'), { w: 300, h: 200, above: 0, minW: 0, rows: { x: 40 }, level: null });
    eq(sizes.pill('side', 'b', 'r'), { w: 90, h: 40 });
    eq(throws(() => sizes.node('z')), 'the measurement has no size for "z": measure again');
    eq(throws(() => sizes.pill('side', 'b', null)), 'the measurement has no size for the pill for "b": measure again');
  });

  await test('the documents in reference/graph.md are JSON, and the first is one the tool takes, drawn as its text says', async function () {
    const [document, looks, drawing] = [...read('../reference/graph.md').matchAll(/```json\n([\s\S]*?)```/g)].map((m) => JSON.parse(m[1]));
    eq([errorsOf(document), Object.keys(looks), Object.keys(drawing)], [[], Object.keys(LOOKS), ['drawing', 'nodes', 'edges']]);
    const { graph } = sidesOf(document, KINDS, { looks: LOOKS });
    eq(graph.edges.map((e) => [e.from, e.fromRow, e.to, e.toRow, e.place && e.place.pill.in].join(' ')), ['module:Billing  module:Mail  ', 'class:Invoice send class:Mailer deliver digest:right|module:Billing|b:module:Mail',
      'file:billing/invoice.py  class:Mailer deliver digest:left|module:Mail|b:module:Billing'], 'three arrows');
  });

  await test('the tool names no kind, attribute or channel of the app, and the check that says so sees each kind of quote', async function () {
    const { names, bad } = scan((p) => read(p.slice(TOOL_DIR.length + 1)));
    eq(bad.map(say), []);
    for (const name of ['frame', 'sticky-note', 'subboard', 'reference', 'text', 'description', 'private', 'fieldValues', 'frame-link', 'note-link', 'subboard-link']) assert(names[name], name + ' is one of the app\'s');
    eq(namesIn([{ kind: 'x', identity: ['said'], apart: ['lane'] }]), { x: 'kind', said: 'attribute', lane: 'attribute' });
    eq(OWN_WORDS.filter((w) => names[w]), [], 'how ranks run is the tool\'s own, though a table\'s columns are spelled so');
    const found = (source) => offences('x.mjs', source, names).map((o) => o.line + ':' + o.text);
    eq(found("var a = 'frame';\nvar b = \"text\";\nvar c = `private`;"), ['1:frame', '2:text', '3:private']);
    eq(found("// 'frame' in a comment\n/* \"text\" too */\nvar a = 'a frame in words'; var b = x.private; var r = /frame/;"), [], 'comments, longer strings, property names and regular expressions are none');
    if (list) eq(list('lib').filter((f) => f.endsWith('.mjs')).map((f) => f.slice(0, -4)), LIB_MODULES, 'the modules it reads are those in lib/');
  });

  /** The commands over files in memory: `files` by path, `said(...args)` what a command prints, or what it refuses with. */
  const commands = (files) => {
    const io = { readText(p) { if (p in files) return files[p]; if (p.startsWith(TOOL_DIR)) return read(p.slice(TOOL_DIR.length + 1)); throw new Error('no file ' + p); }, writeText(p, s) { files[p] = s; }, print(s) { io.out.push(s); }, warn() {}, now: () => 1000, engine: 'test', out: [] };
    return { files, json: (p) => JSON.parse(files[p]), async said(...args) { io.out = []; try { await run(args, io); } catch (e) { return 'refused: ' + e.message; } return io.out.join('\n'); } };
  };
  const document = doc([board('One', [note('a'), note('b')]), board('Two', [note('c')]), note('n')], ['a -> b', 'a -> c', ['n -> c', { weight: 3 }]]);

  await test('the commands, as the driver runs them: check, sides, refused, plan, lay, draw', async function () {
    const c = commands({ '/g.json': JSON.stringify(document), '/o/refused.json': '{}' }), kinds = ['--kinds', KINDS_FILE];
    eq(JSON.parse(await c.said('check', '/g.json', ...kinds)), { errors: [], warnings: [] });
    c.files['/chk.json'] = JSON.stringify({ errors: ['one'], warnings: ['two'] });
    eq(await c.said('check-text', '/chk.json'), 'error: one\nwarning: two');
    eq(await c.said('extract', 'errors', '/chk.json'), '1');
    eq(await c.said('sides', '/g.json', '/o', ...kinds), '');
    c.files['/o/measure.json'] = JSON.stringify(estimateMeasure(c.json('/o/sided.json'), KINDS));
    eq(await c.said('refused', '/o', ...kinds), '0', 'the app refuses none');
    eq(c.json('/o/refused.json'), { edges: [], arrows: [], rowless: [], more: 0 });
    const laid = async (...flags) => {
      const parts = Number(await c.said('plan', '/o', ...kinds, '--most', '3', ...flags)), answers = [];
      assert(parts >= 1 && parts <= 3, parts + ' parts');
      for (let i = 1; i <= parts; i++) { eq(await c.said('lay', `/o/work/${i}.json`, `/o/work/${i}.laid`), ''); answers.push(`/o/work/${i}.laid`); }
      return c.said('draw', '/o', ...kinds, ...answers);
    };
    const summary = await laid('--view', '1200x800');
    assert(summary.startsWith('plan: 3 boards, ') && summary.includes('for a window of 1200 x 800') && summary.includes('\nlinks: 3: 3 drawn exactly'), summary);
    const report = c.json('/o/report.json');
    eq([report.drawing, report.view, report.links.document, report.timings.engine], ['t', { from: 'given', w: 1200, h: 800 }, 3, 'test']);
    eq(c.json('/o/drawing.json').nodes.filter((n) => !n.key.startsWith('digest:')).length, document.nodes.length);
    // the drawing is in the file, and a person moved a note: it is held there
    c.files['/cur.json'] = JSON.stringify({ rows: rowsOf(c.json('/o/drawing.json'), KINDS, (rows, by) => { by.get('b').at[0] = [2000, 1500]; }) });
    c.files['/chg.json'] = JSON.stringify([{ key: 'b', changed: ['moved'] }]);
    const again = ['--current', '/cur.json', '--changed', '/chg.json'];
    await c.said('sides', '/g.json', '/o', ...kinds, ...again);
    const said = await laid(...again);
    assert(said.includes('for a window of 1440 x 960 (assumed: none was given)') && said.includes('\nredraw: 3 of 3 boards as the file has them; 1 shape where a person put it\n'), said);
    eq(c.json('/o/drawing.json').nodes.find((x) => x.key === 'b').place.at, [2000, 1500]);
    // between panes at both its sides a window has next to no room: a board is laid out for one a little larger
    await c.said('sides', '/g.json', '/o', ...kinds, '--view', '22x600');
    const thin = await laid('--view', '22x600');
    assert(thin.includes('for a window of 300 x 600') && c.json('/o/drawing.json').nodes.every((x) => [...x.place.at, ...x.place.size].every(Number.isFinite)), thin);
    // what is wrong is said
    eq(await c.said('plan', '/o', ...kinds, '--view', 'wide'), 'refused: --view takes a width and a height, as in 1440x900, not wide');
    eq(await c.said('plan', '/o', ...kinds, '--ranks', 'up'), 'refused: --ranks is rows or columns, not up');
    assert((await c.said('nonsense')).startsWith('refused: digest tool (the driver'), 'the usage');
  });

  await test('the commands that read what canvas answers: the queries, the window, refusals and apply\'s answer in words', async function () {
    const c = commands({
      '/g.json': JSON.stringify({ ...document, drawing: 'my "own"' }), '/d.json': JSON.stringify({ edges: [{ from: 'a', to: 'b' }, { from: 'c', to: 'd' }, { from: 'e', to: 'f' }] }),
      '/boards.json': JSON.stringify([{ id: 1, view: [800, 600] }, { id: 2, frontmost: true, view: [1200.4, 700] }]),
      '/no.json': JSON.stringify({ error: { reason: 'refused', message: 'no', refusals: [{ key: 'file:a', message: 'a title is needed', hint: 'give it one' }, { edge: 2, message: 'no channel' }] } }),
      '/ap.json': JSON.stringify({ drawing: 'x', dryRun: false, nodes: [{ key: 'a', did: 'created' }, { key: 'b', did: 'updated', overrode: ['moved'] }, { key: 'c', did: 'updated' }], edges: [{ edge: 0, did: 'created' }], deleted: [{ key: 'z' }], warnings: [{ key: 'b', message: 'a note is long' }, { edge: 1, message: 'odd' }] }),
      '/m.json': JSON.stringify({ nodes: { a: {}, b: {} } }), '/q.json': JSON.stringify({ rows: [1, 2, 3] }),
    });
    eq([await c.said('drawn-by', '/g.json'), await c.said('changed-by', '/g.json')], [':drawn-by("my \\"own\\"")', ':changed("my \\"own\\"")']);
    eq([await c.said('view', '/boards.json'), await c.said('view', '/boards.json', '1'), await c.said('view', '/boards.json', '9')], ['1200x700', '800x600', '']);
    eq([await c.said('count', 'nodes', '/m.json'), await c.said('count', 'rows', '/q.json')], ['2', '3']);
    eq(await c.said('refusals', '/no.json'), 'file:a: a title is needed (give it one)\nedge 2: no channel');
    eq(await c.said('refusals', '/no.json', '/d.json'), 'file:a: a title is needed (give it one)\nedge from "e" to "f": no channel', 'an edge by its ends, given the document it was asked about');
    eq(await c.said('applied', '/ap.json', '/d.json'), 'applied x: shapes 1 created, 2 updated; edges 1 created; 1 deleted\noverrode a person\'s change on 1 shape(s): b (moved)\nwarning: b: a note is long\nwarning: edge from "c" to "d": odd');
    eq(JSON.parse(await c.said('extract', 'kinds', KINDS_FILE)), KINDS, 'what is read of the kinds is all there is of the copy the tests use');
  });
}
