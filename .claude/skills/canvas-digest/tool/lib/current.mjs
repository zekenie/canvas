// What the file holds of a drawing, for drawing it again in place: where each of its shapes is and what holds it, the pills of its sides by what they
// stand for, and what a person changed.
import { isOwn, kindsTable, ownKey } from './model.mjs';
import { byTitle } from './util.mjs';

export const rowsOf = (answer) => (Array.isArray(answer) ? answer : (answer && answer.rows) || []).filter((r) => r && typeof r.key === 'string');

/** What a pill is known by: the frame it is in (`''` for its board itself), what it stands for and the row of it. */
export const pillId = (holder, key, row) => [holder || '', key, row || ''].join('\u0000');

/** What an arrow is known by from one drawing to the next: the key the tool gave it, or what it joins. */
export const arrowId = ({ key, from, fromRow, to, toRow }) => (isOwn(key || '') ? key : [from, fromRow || '', to, toRow || ''].join('\u0000'));

/**
 * What the file has of a drawing. From `canvas query ':drawn-by("NAME")' --brief` (`answer`): `at`, the box of each of its shapes by its key, in its board's coordinates; `on`, the key of
 * the shape whose board that is (`root`: the drawing's own); `holder`, the key of the drawing's shape that holds it (null: none, it is on the drawing's own board); `pills`, the row's key of
 * each pill by `pillId` of its board, whatever holds it there, and which end of its arrows it is at (`from`, `to`); `arrows`, by that row's key, what goes into it (`arrowId`), the one that
 * made it first; and of the tool's own frames, `own`, which there are in each holder, and `count`, how many pills each has. A shape's row has a place (`at`: [[x, y], [w, h]]), its
 * `board`, by the id of the shape that owns it, the names of all it is `inside`, outermost first, and the key of what holds it (`in`), of the drawing's shapes: of one in a frame that
 * isn't the drawing's, the shape whose board that is on. A pill's row is keyed `pill <an edge's key>` and an arrow's, which has no place, `edge <its key>`: its `connection` names what it
 * joins (`from`, `to`: {id, row}, through any pill) and `via` the pill at an end.
 *
 * From `canvas query ':changed("NAME")' --brief` (`changed`), whose rows say in words how a shape differs from what the drawing last wrote, the keys of those a person `moved`, `resized` and
 * `carried` into another container, and `held`, all of them. The app says of what a frame took along, moved or carried to another board, that it was too: it is where the drawing put it in
 * there, and isn't among them.
 * One they turned into another kind is among none of them: the app draws it anew. What is in a frame of a person's own has the innermost of the drawing's round it as its `holder`; `guests` are
 * those of it that they put there, and `strays` those on a board of a person's own, of which nothing else is told.
 */
export function fileFrom(answer, changed, kinds) {
  const frames = [...kindsTable(kinds).values()].filter((k) => k.holds === 'shapes').map((k) => k.kind), shapes = rowsOf(answer).filter((r) => Array.isArray(r.at)), keyOf = new Map(shapes.map((r) => [r.id, r.key]));
  const how = new Map(rowsOf(changed).filter((r) => Array.isArray(r.changed) && !r.changed.includes('kind')).map((r) => [r.key, r.changed])), says = (r, words) => (how.get(r.key) || []).some((w) => words.includes(w));
  const at = new Map(), on = new Map(), holder = new Map(), pills = new Map(), arrows = new Map(), own = new Map(), count = new Map(), guests = new Set(), framed = [], strays = [];
  // the drawing's own board is the one no shape of it owns that what nobody carried is on
  const home = shapes.find((r) => !keyOf.has(r.board) && !says(r, ['board'])), top = home ? home.board : 'root', deep = (r) => (r.inside || []).length;
  // how many hold what is in a shape of the drawing's; and what is on the drawing's own board: none where that is the file's, and else as many as hold the least deep of it, but one less where one as
  // deep was put in a frame, since all of it is in that then, what the app put in there itself too
  const depths = new Map(shapes.map((r) => [r.key, deep(r) + 1])), loose = shapes.filter((r) => r.board === top && r.in == null), up = Math.min(...loose.map(deep));
  const least = top === 'root' ? 0 : up - (loose.some((r) => deep(r) === up && says(r, frames)) ? 1 : 0);
  for (const r of shapes) {
    const board = keyOf.get(r.board) || (r.board === top ? 'root' : null);
    if (!board) { strays.push(r.key); continue; }
    at.set(r.key, { x: r.at[0][0], y: r.at[0][1], w: r.at[1][0], h: r.at[1][1] });
    on.set(r.key, board);
    holder.set(r.key, r.in == null ? null : r.in);
    // in a frame that isn't the drawing's, where a person put it if it says that that changed, by the name of a kind that holds shapes: else the app did, as the drawing has it there
    if (deep(r) > (r.in == null ? least : depths.get(r.in))) { framed.push(r.key); if (says(r, frames)) guests.add(r.key); }
  }
  for (const key of framed) {
    const b = at.get(key), size = (o) => o.w * o.h, x = b.x + b.w / 2, y = b.y + b.h / 2;
    const round = shapes.filter((f) => frames.includes(f.kind) && on.get(f.key) === on.get(key)).map((f) => ({ key: f.key, b: at.get(f.key) })).filter(({ b: o }) => size(o) > size(b) && x > o.x && x < o.x + o.w && y > o.y && y < o.y + o.h);
    if (round.length) holder.set(key, round.reduce((p, q) => (size(q.b) < size(p.b) ? q : p)).key);
  }
  for (const { key, connection: c } of rowsOf(answer).filter((r) => r.connection)) for (const end of ['from', 'to']) {
    const pill = c.via && c.via[end] && keyOf.get(c.via[end].id), [from, to] = [c.from, c.to].map((e) => e && keyOf.get(e.id)), far = end === 'from' ? from : to;
    if (!pill || !far) continue;
    pills.set(pillId(on.get(pill), far, c[end].row) + end, pill);
    if (!arrows.has(pill)) arrows.set(pill, []);
    // `edge <its key>`, and the pill it made `pill <its key>`
    arrows.get(pill)[key.slice(5) === pill.slice(5) ? 'unshift' : 'push'](arrowId({ key: key.slice(5), from, fromRow: c.from && c.from.row, to, toRow: c.to && c.to.row }));
  }
  for (const [key, up] of holder) {
    if (isOwn(key)) { if (!own.has(up)) own.set(up, []); own.get(up).push(key); }
    if (key.startsWith('pill ')) count.set(up, (count.get(up) || 0) + 1);
  }
  const those = (words) => new Set(shapes.filter((r) => at.has(r.key) && says(r, words)).map((r) => r.key)), put = those(['moved', 'board', ...frames]), taken = those(frames);
  const isAlong = (key) => !taken.has(key) && put.has(holder.get(key)) && on.get(holder.get(key)) === on.get(key), byHand = (words) => new Set([...those(words)].filter((key) => !isAlong(key)));
  const moved = byHand(['moved']), resized = those(['resized']), carried = byHand(['board', ...frames]);
  return { at, on, holder, pills, arrows, own, count, moved, resized, carried, held: new Set([...moved, ...resized, ...carried]), guests, strays };
}

/**
 * What of each shape a person changed is theirs, by its key: `at`, where they put it, from the top-left of the frame that holds it, or from its board's origin; `size`; and `in`, where they
 * put it in another container than the document's (`carried`: `carriedInto`'s), or, `at`, in a frame of their own, which holds it only while it is there. `model`: of the document that is
 * drawn; where that has a shape elsewhere than the file, neither place nor container is anyone's.
 */
export function theirsOf(file, model, carried) {
  const put = new Set(carried.map((c) => c.key)), theirs = {};
  for (const key of file.held) {
    const n = model.node(key);
    if (!n) continue;
    const b = file.at.get(key), corner = n.frames.length ? file.at.get(n.parent) : { x: 0, y: 0 }, isHere = file.holder.get(key) === n.parent && file.on.get(key) === n.board, isGuest = file.guests.has(key);
    theirs[key] = Object.assign({}, isHere && (isGuest || file.moved.has(key)) && { at: [b.x - corner.x, b.y - corner.y] }, file.resized.has(key) && { size: [b.w, b.h] },
      isHere && (isGuest || put.has(key)) && { in: put.has(key) || 'at' });
  }
  return theirs;
}

/**
 * The document with each shape a person carried into another container where the file has it, whatever the document says: {graph, carried, isBeside, sized, turnOf, warnings}.
 * `carried`: {key, in} of each (`in` null: the drawing's own board), the frame round a map's own cards being as good as the board. One whose holder is not a node of the document, or that
 * would hold itself, stays where the document has it. `isBeside(key, band)`: whether a card is on the board itself, beside a band of the tool's that would hold it: the file has it there and the band, so a person took it out,
 * or they carried it to the board. `sized`: a Map from each shape they gave a size to its [w, h]. `turnOf(board, end, arrow)`: which of the arrows with one pill at that `end` is to make it, the
 * least first: the app keeps a pill for the one that made it (0) and for any other that goes into it already (1), and for one that doesn't (2) it draws another. `warnings`: what they put on a board of their own, or in a frame of the tool's
 * for what is outside a board, neither of which a document can say.
 */
export function carriedInto(document, file, kinds) {
  const table = kindsTable(kinds), nodes = document.nodes || [], by = new Map(nodes.map((n) => [n.key, n])), to = new Map(), outside = [];
  const upOf = (key) => (to.has(key) ? to.get(key) : (by.get(key) || {}).in || null);
  for (const key of [...file.carried].filter((k) => by.has(k)).sort(byTitle)) {
    const into = file.holder.get(key), up = into === ownKey('band', file.on.get(key), 'own') ? file.holder.get(into) : into, holder = up == null ? null : by.get(up);
    if (up != null && isOwn(up)) { outside.push(key); continue; }
    if (up === (by.get(key).in || null) || (up != null && !(holder && table.get(holder.kind) && table.get(holder.kind).holds))) continue;
    let p = up;
    while (p != null && p !== key) p = upOf(p);
    if (p !== key) to.set(key, up);
  }
  const moved = (n) => { const c = Object.assign({}, n); if (to.get(n.key) == null) delete c.in; else c.in = to.get(n.key); return c; };
  const isBeside = (key, band) => (file.holder.has(band) ? file.holder.get(key) === file.holder.get(band) : to.has(key)), sized = new Map([...file.resized].map((key) => [key, [file.at.get(key).w, file.at.get(key).h]]));
  const turnOf = (board, end, e) => { const pill = file.pills.get(pillId(board, e[end], e[end + 'Row']) + end), i = pill == null ? -1 : file.arrows.get(pill).indexOf(arrowId(e)); return i < 0 ? 2 : Math.min(i, 1); };
  return { graph: to.size ? Object.assign({}, document, { nodes: nodes.map((n) => (to.has(n.key) ? moved(n) : n)) }) : document, carried: [...to].map(([key, up]) => ({ key, in: up })), isBeside, sized, turnOf,
    warnings: [[file.strays.filter((key) => by.has(key)), "on a board the drawing didn't make, where its links can't be drawn"], [outside, 'in a frame the drawing has for what is outside that board']]
      .flatMap(([keys, where]) => keys.map((key) => `"${key}" is drawn where the document has it: a person put it ${where}`)) };
}
