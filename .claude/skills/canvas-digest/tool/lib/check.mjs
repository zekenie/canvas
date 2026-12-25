// The checks on a graph document before anything is measured or drawn: only what the layout needs to read it. Everything else the app refuses
// (a value, a title, a type, a channel), and the tool prints the app's words.
import { buildModel, readGraph, kindsTable, sideKind } from './model.mjs';
import { frameWords, looksOf } from './looks.mjs';

/**
 * graph, and options {kinds: `canvas kinds`' answer, looks: the skill's looks.json}. Returns {errors, warnings}: errors stop the run. Refuses, naming keys, what
 * `readGraph` does, and looks no kind of frame takes. Warns of the links nothing can draw (the app's own refusals come with the measurement).
 */
export function checkGraph(graph, opts) {
  const kinds = kindsTable(opts.kinds), read = readGraph(graph, kinds);
  if (read.errors.length) return { errors: read.errors, warnings: [] };
  try {
    sideKind(kinds, graph.nodes, frameWords(looksOf(opts.looks, (graph.layout || {}).looks), graph.nodes));
    return { errors: [], warnings: buildModel(graph, kinds).warnings };
  } catch (e) { return { errors: [e.message], warnings: [] }; }
}
