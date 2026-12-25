// What a plan says of itself: `report.json`, each board's numbers and all of them together, and the few lines an agent can relay.
import { byTitle } from './util.mjs';

const LEGIBLE = 0.2;   // a board a window shows whole at less than this is named: its words can't be made out until it is zoomed into
const NAMED = 5;       // how many boards a line names, and how many warnings are said in full
const SAID = ['links', 'exact', 'coarse', 'band', 'way', 'refused', 'unsaid', 'lost'];

/**
 * The report: {drawing, view, links (what became of each of the document's: drawn `exact`ly, `coarse`ly, by a `band`'s own arrow, left out as another `way` says it,
 * `refused` by the app, `unsaid` as nothing may stand for its end, or `lost`: the best of what its boards make of it), totals, boards (the same of the links said on
 * each), carried, warnings, timings}. No link is lost on any board: one that is would be a fault of the rule's. `ctx`: {sides, model, answers, view, carried, timings}.
 */
export function reportOf({ sides, model, answers, view, carried, timings }) {
  const boards = {}, totals = { boards: answers.length, shapes: 0, arrows: 0, pills: 0, unsaid: 0, lost: 0, behind: 0, on: 0 }, by = new Map(answers.map((a) => [a.board, a]));
  for (const board of model.boards) {
    const said = sides.boards[board], a = by.get(board), h = a.health, shapes = Object.keys(a.boxes).length;
    boards[board] = Object.assign({ name: board === 'root' ? sides.drawing : model.node(board).name, map: !!said.map, shapes }, Object.fromEntries(SAID.map((k) => [k, said[k]])),
      { arrows: said.lines, pills: said.pills }, said.left && { left: said.left, right: said.right },
      { behind: h.behind, on: h.onAll }, h.on.length && { standing: h.on }, { pieces: h.pieces, size: h.size, zoom: h.zoom }, a.redraw && { redraw: a.redraw }, { ms: a.ms });
    totals.shapes += shapes; totals.arrows += said.lines; totals.pills += said.pills; totals.unsaid += said.unsaid; totals.lost += said.lost; totals.behind += h.behind; totals.on += h.onAll;
  }
  return { drawing: sides.drawing, view, links: sides.links, totals, boards, ...(carried.length && { carried }), warnings: sides.warnings, timings };
}

const n = (x, one, many = one + 's') => `${String(x).replace(/\B(?=(\d{3})+$)/g, ',')} ${x === 1 ? one : many}`;
const count = (x) => n(x, '', '').trim();
const some = (list, say) => list.slice(0, NAMED).map(say).join(', ') + (list.length > NAMED ? `, and ${count(list.length - NAMED)} more` : '');

/** The report in a few lines. */
export function summaryOf(rep) {
  const { totals: t, links: l, view: v } = rep, boards = Object.values(rep.boards), lines = [];
  lines.push(`plan: ${n(t.boards, 'board')}, ${n(t.shapes, 'shape')}, ${n(t.arrows, 'arrow')}, ${n(t.pills, 'pill')}, for a window of ${v.w} x ${v.h}${v.from === 'assumed' ? ' (assumed: none was given)' : ''}`);
  const how = [['exact', 'drawn exactly'], ['coarse', 'drawn from or to what holds an end'], ['band', "said by a band's one arrow"], ['way', 'left out, as a longer way says so'], ['refused', 'refused by the app'], ['unsaid', 'to what nothing stands for'], ['lost', 'lost']];
  lines.push(`links: ${count(l.document)}: ${how.filter(([k]) => l[k]).map(([k, words]) => `${count(l[k])} ${words}`).join('; ') || 'none'}`);
  if (t.unsaid) lines.push(`unsaid: ${n(t.unsaid, 'link')} not drawn on a board ${t.unsaid === 1 ? 'it concerns' : 'they concern'}, as nothing can stand there for the other end: ${some(boards.filter((b) => b.unsaid), (b) => `${b.name} (${b.unsaid})`)}`);
  const folded = boards.filter((b) => b.left && (b.left.whole + b.left.folded + b.right.whole + b.right.folded));
  const cards = folded.reduce((s, b) => s + b.left.folded + b.right.folded, 0);
  if (folded.length) lines.push(`sides: too tall as they were on ${n(folded.length, 'board')}, so there ${n(folded.reduce((s, b) => s + b.left.whole + b.right.whole, 0), 'thing')} said whole, not by row, and ${n(cards, 'board')} by ${cards === 1 ? 'its card' : 'their cards'}`);
  const small = boards.filter((b) => b.zoom < LEGIBLE).sort((p, q) => p.zoom - q.zoom || byTitle(p.name, q.name)), apart = boards.filter((b) => b.pieces > 1).sort((p, q) => q.pieces - p.pieces || byTitle(p.name, q.name));
  if (small.length) lines.push(`large: ${n(small.length, 'board')} the window shows whole at less than ${LEGIBLE * 100}%: ${some(small, (b) => `${b.name} (${Math.round(b.zoom * 100)}%)`)}`);
  if (apart.length) lines.push(`apart: ${n(apart.length, 'board')} in pieces with nothing to do with each other: ${some(apart, (b) => `${b.name} (${b.pieces})`)}`);
  if (t.behind) lines.push(`behind: ${n(t.behind, 'arrow')} ${t.behind === 1 ? 'runs' : 'run'} behind a card on the way`);
  if (t.lost) lines.push(`warning: ${n(t.lost, 'link')} can't be followed on a board ${t.lost === 1 ? 'it concerns' : 'they concern'}: ${some(boards.filter((b) => b.lost), (b) => `${b.name} (${b.lost})`)}`);
  if (t.on) lines.push(`warning: ${n(t.on, 'shape')} on another: ${some(boards.filter((b) => b.on), (b) => `${b.name} (${b.on})`)}`);
  const again = boards.filter((b) => b.redraw), sum = (k) => again.reduce((s, b) => s + b.redraw[k].length, 0);
  if (again.length) {
    const kept = again.filter((b) => b.redraw.kept).length, said = [`redraw: ${count(kept)} of ${n(again.length, 'board')} as the file has ${kept === 1 ? 'it' : 'them'}`];
    if (kept < again.length) said.push(`on the rest ${n(sum('new'), 'new shape')}, and ${count(sum('moved'))} moved to make room`);
    const afresh = boards.filter((b) => !b.redraw && b.shapes + b.pills).length;
    if (afresh) said.push(`${n(afresh, 'board')} laid out afresh`);
    if (sum('held')) said.push(`${n(sum('held'), 'shape')} where a person put ${sum('held') === 1 ? 'it' : 'them'}${rep.carried ? `, ${count(rep.carried.length)} of them in another container than the document's` : ''}`);
    lines.push(said.join('; '));
  }
  for (const w of rep.warnings.slice(0, NAMED)) lines.push('warning: ' + w);
  if (rep.warnings.length > NAMED) lines.push(`warning: ${count(rep.warnings.length - NAMED)} more, in report.json`);
  if (rep.timings.totalMs != null) lines.push(`took ${(rep.timings.totalMs / 1000).toFixed(1)} s in ${n(rep.timings.parts, 'process', 'processes')}`);
  return lines.join('\n');
}
