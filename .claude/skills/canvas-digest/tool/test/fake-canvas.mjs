// A stand-in for the `canvas` command, for driver.sh: answers kinds, measure (estimated sizes), boards, help, query and apply the way the app does, from files.
// FAKE_DIR holds what it keeps: measure.log, query.log and apply.log (the arguments of each), applied.json (the last document drawn, which the query then answers for),
// changed.json (what `:changed` answers, when there is one), refuses.json (the ends of edges measure says the app won't draw: [[from, to], ...]), sizes.json (a measurement of
// the app's, whose nodes are as large as it says and not as estimated). While one of these files is
// there: query-fails (as the app does when it is too slow), measure-refuses, timeout (apply gives no answer in time), refuse (apply refuses with what is in it).
import fs from 'fs';
import { estimateMeasure, rowsOf } from './helpers.mjs';

const dir = process.env.FAKE_DIR, args = process.argv.slice(2), cmd = args[0], has = (f) => fs.existsSync(dir + '/' + f), json = (f) => JSON.parse(fs.readFileSync(dir + '/' + f, 'utf8'));
const kinds = JSON.parse(fs.readFileSync(new URL('./fixtures/kinds.json', import.meta.url), 'utf8'));
const stdin = () => fs.readFileSync(0, 'utf8'), out = (v) => process.stdout.write(JSON.stringify(v) + '\n');
const log = () => fs.appendFileSync(`${dir}/${cmd}.log`, args.filter((a, i) => a !== '--timeout' && args[i - 1] !== '--timeout').join(' ') + '\n');
const fail = (error, status = 1) => { process.stderr.write(JSON.stringify({ error }) + '\n'); process.exit(status); };
if (cmd === 'kinds') out(kinds);
else if (cmd === 'boards') out([{ id: 'board-1', name: 'Untitled' }]);
else if (cmd === 'status') process.stdout.write('build: fake\n');
else if (cmd === 'help') process.stdout.write('help ' + args[1] + '\n');
else if (cmd === 'measure') {
  log();
  if (has('measure-refuses')) fail({ reason: 'refused', message: 'refused', refusals: [{ edge: 0, message: 'an arrow needs two ends' }] }, 2);
  const no = has('refuses.json') ? json('refuses.json') : [], measured = has('sizes.json') ? json('sizes.json').nodes : {};
  const answer = estimateMeasure(JSON.parse(stdin()), kinds, { refuse: (e) => (no.some(([a, b]) => a === e.from && b === e.to) ? { reason: 'refused', message: 'no arrow goes there' } : null) });
  for (const key of Object.keys(answer.nodes)) if (measured[key]) Object.assign(answer.nodes[key], measured[key]);
  out(answer);
} else if (cmd === 'query') {
  log();
  if (has('query-fails')) fail({ reason: 'too_slow', message: 'the query is too slow for a file this big' });
  if (args.some((a) => a.startsWith(':changed'))) out({ rows: has('changed.json') ? json('changed.json') : [] });
  else out({ rows: has('rows.json') ? json('rows.json') : has('applied.json') ? rowsOf(json('applied.json'), kinds) : [] });
} else if (cmd === 'apply') {
  const doc = stdin(), g = JSON.parse(doc);
  log();
  if (has('timeout')) fail({ reason: 'timed_out', message: 'no answer in time', hint: 'the app may still do it' });
  if (has('refuse')) fail({ reason: 'refused', message: 'refused', refusals: json('refuse') });
  if (!args.includes('--dry-run')) fs.writeFileSync(dir + '/applied.json', doc);
  out({ drawing: g.drawing, dryRun: args.includes('--dry-run'), nodes: g.nodes.map((n) => ({ key: n.key, did: 'created' })), edges: g.edges.map((e, i) => ({ edge: i, did: 'created' })), deleted: [], warnings: [{ key: g.nodes[0].key, message: 'a fake warning' }] });
} else { process.stderr.write('fake canvas: ' + cmd + '\n'); process.exit(2); }
