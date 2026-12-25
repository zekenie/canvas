// The document `canvas apply` draws: the one `sides` wrote, each node with where it goes and how large it is, and each edge with its pill and its bend. A
// place is from the top-left of the frame that holds the shape, or from its board's origin, and may be negative. What of it a person decided it says with `held`: the app leaves that as the
// file has it, and it goes on being theirs.
import { pillsOf } from './board.mjs';
import { holdsShapes, isOwn } from './model.mjs';

/**
 * Which of what is a person's (`theirs`: one shape's of `theirsOf`, or undefined) is where a shape is drawn, and as large: a list of `at`, `size`, `in`. A card (`isCard`) as wide as they
 * made it is theirs, however tall what it holds makes it now.
 */
function heldOf(theirs, { x, y, w, h }, isCard) {
  if (!theirs) return [];
  const is = (v, ...now) => !!v && now.every((n, i) => Math.round(v[i]) === n), isAt = is(theirs.at, x, y);
  return [isAt && 'at', (isCard ? is(theirs.size, w) : is(theirs.size, w, h)) && 'size', (theirs.in === 'at' ? isAt : theirs.in) && 'in'].filter(Boolean);
}

/** `graph` with every place, from what solve.mjs answered of each board (`answers`), `sides`, the model of `graph`, and what is a person's (`theirsOf`). */
export function drawingOf(graph, sides, model, answers, theirs) {
  const by = new Map(answers.map((a) => [a.board, a])), boxOf = (key) => by.get(model.node(key).board).boxes[key];
  // a side's frame whose pills a person took out of it, all of them, has no place
  const nodes = graph.nodes.filter((raw) => !isOwn(raw.key) || boxOf(raw.key)).map((raw) => {
    const b = boxOf(raw.key), held = heldOf(theirs[raw.key], b, !holdsShapes(model.node(raw.key)));
    return Object.assign({}, raw, { place: Object.assign({ at: [b.x, b.y], size: [b.w, b.h] }, held.length && { held }) });
  });
  const edges = [];
  for (const [board, said] of Object.entries(sides.boards)) {
    const [first, count] = said.edges, own = graph.edges.slice(first, first + count), { pills, idOf } = pillsOf(own), { pills: at, homes, bends } = by.get(board);
    own.forEach((raw, i) => {
      const place = {}, pill = raw.place && raw.place.pill;
      if (pill) {
        const id = pill.in && pills.get(idOf(raw)).id, b = id && at[id];
        place.pill = b ? Object.assign({ at: [b.x, b.y] }, pill) : pill;
        if (homes[id]) place.pill.in = homes[id]; else if (homes[id] === null) delete place.pill.in;   // on the board itself
      }
      if (bends[first + i]) place.bend = bends[first + i];
      place.behind = true;   // painted behind the shapes, so a line that must pass a card goes under it and never over its words
      edges.push(Object.assign({}, raw, { place }));
    });
  }
  return Object.assign({ drawing: graph.drawing }, graph.layout && { layout: graph.layout }, { nodes, edges });
}
