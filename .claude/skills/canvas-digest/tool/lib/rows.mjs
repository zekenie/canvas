// Rows: what nothing joins, or what asked to stand so.

export const UNDER = 64, BESIDE = 40;             // the least between two rows, and between two in a row; the second in a frame, the first on a board
const NAMED = { frame: 134, card: 66, no: 40 };   // the room over a frame for its name, over a card, and over what has none: place.mjs's (`nameRoom` there says why so much)

/** The room a thing (`frame`, `above`) needs over it for its name. */
export const roomOver = (t) => (!t.above ? NAMED.no : t.frame ? NAMED.frame : NAMED.card);

/**
 * Where `items` ({w, h, up}, `up` the room over each for its name) go side by side in their order, under what is `over` them ({w, h}) if anything is, as many in a row as show all of it,
 * and what stands `by` it at a side ({w, h}), largest in the window `view`: {at: [{x, y}], w, h}, from the least corner of it all. The shapes of a row are level at their tops, `beside` apart.
 */
export function inRows(items, view, beside, over = null, by = { w: 0, h: 0 }) {
  const widest = Math.max(...items.map((t) => t.w)), rows = (width) => {
    const at = [];
    let x = 0, w = over ? over.w : 0, h = over ? over.h : 0;
    for (let i = 0; i < items.length;) {
      const row = [];
      for (x = 0; i < items.length && (!row.length || x + items[i].w <= width); i++) { row.push(items[i]); at.push({ x }); x += items[i].w + beside; }
      const y = h || over ? h + Math.max(UNDER, ...row.map((t) => t.up)) : 0;
      for (const p of at.slice(-row.length)) p.y = y;
      w = Math.max(w, x - beside); h = y + Math.max(...row.map((t) => t.h));
    }
    return { at, w, h };
  };
  let best = null, width = -beside;
  for (const t of items) {
    width += t.w + beside;
    const r = rows(Math.max(width, widest)), shown = Math.min(view.w / (by.w + r.w), view.h / Math.max(by.h, r.h));
    if (!best || shown >= best.shown) best = { r, shown };
  }
  return best.r;
}
