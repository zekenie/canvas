// What must hold of a plan (holds.mjs), of a whole document from its files: node corpus.mjs GRAPH OUT. It says how each link is drawn, and fails with what doesn't hold.
import fs from 'fs';
import { followed, refusedOf, standing } from './holds.mjs';

const [graph, out] = process.argv.slice(2), read = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const document = read(graph), drawing = read(out + '/drawing.json'), measure = read(out + '/measure.json'), kinds = read(out + '/kinds.json'), report = read(out + '/report.json');
const { boards, wrong } = followed(document, drawing, kinds), total = (how) => Object.values(boards).reduce((n, b) => n + b[how], 0);
const bad = [...refusedOf(drawing, kinds), ...wrong, ...standing(drawing, kinds, measure)];
console.log(`${document.edges.length} links, on ${Object.keys(boards).length} boards: said ${total('exact')} times exactly, ${total('coarse')} times by what holds an end and ${total('way')} times by a longer way`);
if (report.totals.lost) bad.push(`the report says a link is lost ${report.totals.lost} times`);
for (const b of bad.slice(0, 20)) console.log('FAIL ' + b);
if (bad.length) { console.log(`${bad.length} in all`); process.exit(1); }
console.log('the app would take it, every link can be followed on every board it concerns, and nothing stands on anything');
