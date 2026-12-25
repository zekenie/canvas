// The commands. Everything that touches a file goes through `io`, which main.js builds for jsc or node.
import { buildModel, kindsRead, kindsTable } from './model.mjs';
import { sidesOf } from './sides.mjs';
import { carriedInto, fileFrom, rowsOf } from './current.mjs';
import { refusalsFrom } from './sizes.mjs';
import { layOut, problemsOf, shareOut } from './plan.mjs';
import { DEFAULT_VIEW, LEAST_VIEW } from './health.mjs';
import { drawingOf } from './emit.mjs';
import { reportOf, summaryOf } from './report.mjs';
import { checkGraph } from './check.mjs';
import { TOOL_DIR } from './util.mjs';

export const USAGE = `digest tool (the driver, ./digest, runs these; the tool never runs canvas). OUT is the folder the driver keeps its files in; kinds.json is
canvas kinds' answer, which every command that reads a document takes.
  check GRAPH --kinds K              what is wrong with the document, {"errors": [...], "warnings": [...]}
  check-text CHECK                   the same as lines, "error: ..." and "warning: ..." ("ok" for none)
  sides GRAPH OUT --kinds K [--view WxH] [--current C --changed D]
                                     OUT/sided.json, the document that is drawn (the sides' frames and the coarse arrows added, what another way says left out), for
                                     canvas measure, and OUT/sides.json, what became of each link; without what OUT/refused.json ({} to begin with) says the app won't draw
  refused OUT --kinds K              adds to OUT/refused.json what OUT/measure.json says the app won't draw of OUT/sided.json, and prints how much of it is new:
                                     while some is, sides and canvas measure are to be done again
  plan OUT --kinds K --most N [--view WxH] [--ranks rows|columns] [--current C --changed D]
                                     the boards as problems, shared out among N processes at the most: OUT/work/1.json, OUT/work/2.json, ...; prints how many
  lay WORK.json ANSWER.json          those boards laid out
  draw OUT --kinds K ANSWER.json...  OUT/drawing.json, the document canvas apply takes, and OUT/report.json; prints the summary
  drawn-by GRAPH, changed-by GRAPH   the query that finds the drawing's shapes, and the one that finds those a person changed
  view BOARDS.json [ID]              the room a board's window has for a board fit to it (canvas boards' view), WxH
  count nodes|rows ANSWER.json       how many nodes canvas measure measured, or rows canvas query answered
  refusals ERROR.json [DRAWING C]    each refusal in canvas's answer, one a line, by its key, or with the document asked about an edge by its ends, and with
                                     the drawing's rows in the file a shape named by its id by what it joins
  applied APPLY.json [DRAWING]       what canvas apply answered, in a few lines
  extract kinds|errors ANSWER.json   what is read of canvas kinds, or how many errors check found
C is canvas query ':drawn-by("NAME")' --brief and D canvas query ':changed("NAME")' --brief: with them the drawing is drawn again in place.`;

function parseFlags(args) {
  const pos = [], flags = {};
  for (let i = 0; i < args.length; i++) {
    if (args[i].startsWith('--')) flags[args[i].slice(2)] = args[++i]; else pos.push(args[i]);
  }
  return { pos, flags };
}

/** --view 1440x900: the window's size, width by height, `LEAST_VIEW` at the least; left out, one no one has measured. */
function viewOf(v) {
  if (!v) return DEFAULT_VIEW;
  const m = /^(\d+(?:\.\d+)?)x(\d+(?:\.\d+)?)$/.exec(v);
  if (!m || !(+m[1] > 0) || !(+m[2] > 0)) throw new Error(`--view takes a width and a height, as in 1440x900, not ${v}`);
  return { w: Math.max(+m[1], LEAST_VIEW.w), h: Math.max(+m[2], LEAST_VIEW.h) };
}

export function run(args, io) {
  const { pos, flags } = parseFlags(args);
  const cmd = pos[0];
  const json = (p) => JSON.parse(io.readText(p));
  if (cmd === 'check') {
    io.print(JSON.stringify(checkGraph(json(pos[1]), { kinds: flags.kinds ? json(flags.kinds) : null, looks: json(TOOL_DIR + '/looks.json') })));
    return;
  }
  if (cmd === 'check-text') { io.print(checkText(json(pos[1]))); return; }
  if (cmd === 'drawn-by') { const g = json(pos[1]); io.print(`:drawn-by(${JSON.stringify(String(g.drawing))})`); return; }
  if (cmd === 'changed-by') { const g = json(pos[1]); io.print(`:changed(${JSON.stringify(String(g.drawing))})`); return; }
  // the room the window of a board has for a board fit to it, as `canvas boards` says it (`view`), as WxH: the board whose id is given, else the one in front
  if (cmd === 'view') {
    const boards = json(pos[1]), want = pos[2];
    const list = Array.isArray(boards) ? boards : boards.boards || [];
    const b = list.find((x) => want ? String(x.id) === String(want) : x.frontmost) || (want ? null : list[0]);
    if (b && Array.isArray(b.view) && b.view.length === 2) io.print(`${Math.round(b.view[0])}x${Math.round(b.view[1])}`);
    return;
  }
  if (cmd === 'count') { const a = json(pos[2]); io.print(String(pos[1] === 'nodes' ? Object.keys(a.nodes || {}).length : (a.rows || a || []).length)); return; }
  if (cmd === 'sides') {
    const [, path, out] = pos, kinds = json(flags.kinds), graph = json(path), no = json(out + '/refused.json');
    const moved = flags.current ? carriedInto(graph, fileFrom(json(flags.current), flags.changed ? json(flags.changed) : [], kinds), kinds) : { graph, carried: [], warnings: [] };
    const r = sidesOf(moved.graph, kinds, { looks: json(TOOL_DIR + '/looks.json'), view: viewOf(flags.view), refused: { edges: new Map(no.edges), arrows: new Set(no.arrows), rowless: new Set(no.rowless) }, isBeside: moved.isBeside, sized: moved.sized, turnOf: moved.turnOf });
    io.writeText(out + '/sided.json', JSON.stringify(r.graph));
    io.writeText(out + '/sides.json', JSON.stringify(Object.assign(r.sides, { carried: moved.carried, warnings: moved.warnings.concat(r.sides.warnings) })));
    return;
  }
  if (cmd === 'refused') {
    const out = pos[1], r = refusalsFrom(json(out + '/sided.json'), json(out + '/sides.json'), json(out + '/measure.json'), kindsTable(json(flags.kinds)), json(out + '/refused.json'));
    io.writeText(out + '/refused.json', JSON.stringify(r));
    io.print(String(r.more));
    return;
  }
  if (cmd === 'plan') {
    const out = pos[1], started = io.now(), ranks = flags.ranks || null;
    if (ranks && !['rows', 'columns'].includes(ranks)) throw new Error(`--ranks is rows or columns, not ${ranks}`);
    const view = viewOf(flags.view), { problems, theirs } = problemsOf({
      graph: json(out + '/sided.json'), sides: json(out + '/sides.json'), measure: json(out + '/measure.json'), kinds: json(flags.kinds), view, ranks,
      current: flags.current ? json(flags.current) : null, changed: flags.changed ? json(flags.changed) : [],
    });
    const parts = shareOut(problems, Number(flags.most) || 1);
    parts.forEach((p, i) => io.writeText(`${out}/work/${i + 1}.json`, JSON.stringify(p)));
    io.writeText(out + '/work/plan.json', JSON.stringify({ view: Object.assign({ from: flags.view ? 'given' : 'assumed' }, view), started, parts: parts.length, theirs }));
    io.print(String(parts.length));
    return;
  }
  if (cmd === 'lay') { io.writeText(pos[2], JSON.stringify(layOut(json(pos[1]), io.now))); return; }
  if (cmd === 'draw') {
    const [, out, ...from] = pos, graph = json(out + '/sided.json'), sides = json(out + '/sides.json'), { view, started, parts, theirs } = json(out + '/work/plan.json');
    const model = buildModel(graph, kindsTable(json(flags.kinds)), { own: true }), answers = from.flatMap(json);
    io.writeText(out + '/drawing.json', JSON.stringify(drawingOf(graph, sides, model, answers, theirs), null, 1));
    const report = reportOf({ sides, model, answers, view, carried: sides.carried, timings: { totalMs: io.now() - started, parts, engine: io.engine } });
    io.writeText(out + '/report.json', JSON.stringify(report, null, 1));
    io.print(summaryOf(report));
    return;
  }
  if (cmd === 'refusals') {
    const raw = json(pos[1]), e = raw.error || raw;
    const all = Array.isArray(e.refusals) && e.refusals.length ? e.refusals : [e];
    const drawing = pos[2] ? json(pos[2]) : null, rows = pos[3] ? rowsOf(json(pos[3])) : [];
    io.print(all.map((x) => `${x.key != null ? x.key : x.edge != null ? edgeName(x.edge, drawing) : 'canvas apply'}: ${withNames(x.message, rows)}${x.hint ? ` (${x.hint})` : ''}`).join('\n'));
    return;
  }
  if (cmd === 'applied') { io.print(appliedText(json(pos[1]), pos[2] ? json(pos[2]) : null)); return; }
  if (cmd === 'extract') {
    const answer = json(pos[2]);
    if (pos[1] === 'kinds') io.print(JSON.stringify(kindsRead(answer)));
    else if (pos[1] === 'errors') io.print(String(answer.errors.length));
    else throw new Error(`extract: kinds or errors, not ${pos[1]}`);
    return;
  }
  throw new Error(USAGE);
}

/** check's answer in words: an `error: ` or `warning: ` line each, or `ok`. */
export function checkText(res) {
  const lines = res.errors.map((e) => 'error: ' + e).concat(res.warnings.map((w) => 'warning: ' + w));
  return (lines.length ? lines : ['ok']).join('\n');
}

/**
 * An edge the app names by its place in the apply document's list, which is drawing.json's (makers of pills first, then their sharers), not the graph
 * document's: with drawing.json at hand it is named by its ends; without it, by the number.
 */
export function edgeName(index, drawing) {
  const e = drawing && drawing.edges && drawing.edges[index];
  return e ? `edge from ${JSON.stringify(e.from)} to ${JSON.stringify(e.to)}` : `edge ${index}`;
}

/**
 * What the app says of a shape it names by its id alone, an arrow or a pill that the document no longer says, with what a person knows it by: what it joins or stands for, and what it is
 * in. `rows`: the drawing's in the file.
 */
export function withNames(message, rows) {
  const bare = (id) => String(id).replace(/^#/, ''), by = new Map(rows.map((r) => [bare(r.id), r])), joins = rows.filter((r) => r.connection).map((r) => r.connection);
  const end = (c, which) => JSON.stringify((by.get(bare(c[which].id)) || c[which]).key || c[which].title || '');
  return String(message).replace(/#([\w-]+)/g, (all, id) => {
    const row = by.get(id);
    if (!row) return all;
    const c = row.connection, into = joins.flatMap((j) => ['from', 'to'].filter((which) => j.via && j.via[which] && bare(j.via[which].id) === id).map((which) => end(j, which)))[0];
    const what = c ? `from ${end(c, 'from')} to ${end(c, 'to')}` : into ? `the pill for ${into}` : JSON.stringify(row.key);
    return `${all} (${[what, ...((row.inside || []).length ? ['in ' + row.inside.join(' / ')] : [])].join(', ')})`;
  });
}

/** What `canvas apply` answered, in a few lines: counts by what was done, what was deleted, and each warning with the key it names. */
export function appliedText(res, drawing) {
  const count = (list) => { const c = {}; for (const x of list || []) c[x.did] = (c[x.did] || 0) + 1; return Object.keys(c).sort().map((k) => `${c[k]} ${k}`).join(', ') || 'none'; };
  const lines = [`${res.dryRun ? 'dry run' : 'applied'} ${res.drawing}: shapes ${count(res.nodes)}; edges ${count(res.edges)}; ${(res.deleted || []).length} deleted`];
  const over = (res.nodes || []).filter((n) => n.overrode && n.overrode.length);
  if (over.length) lines.push(`overrode a person's change on ${over.length} shape(s): ${over.slice(0, 5).map((n) => `${n.key} (${n.overrode.join(', ')})`).join('; ')}${over.length > 5 ? '; ...' : ''}`);
  for (const w of res.warnings || []) lines.push(`warning: ${w.key != null ? w.key + ': ' : w.edge != null ? edgeName(w.edge, drawing) + ': ' : ''}${w.message}`);
  return lines.join('\n');
}
