// A map: a board where all that links join are cards with boards of their own. Only the arrows needed are drawn, one of each card's strong; the strong
// ones make trees. A card is as large as the share of the others that lean on it, and the cards run in bands, arrows downward. A pure function of
// the model: the places are bands.mjs's.
import { holdsBoard, holdsShapes, ownKey } from './model.mjs';
import { byTitle } from './util.mjs';
import { common, isOver } from './seen.mjs';

export const MAP = {
  colored: 4,      // a tree of this many cards has a color
  share: 1 / 3,    // one with more than this share of everything is cut at its root, and its branches are trees of their own
  said: 3,         // an arrow from a band takes the place of this many, or isn't drawn
  sizes: [[3 / 5, 620, 290], [1 / 3, 360, 230], [3 / 20, 290, 190], [0, 240, 160]],   // a card by the share of the others that lean on it
};

const pairOf = (a, b) => a + '\u0000' + b;
/** Whether a way leads from `a` to `b` in `next` (a Map from a key to a Set of keys). */
function way(next, a, b) {
  const met = new Set([a]), todo = [a];
  while (todo.length) for (const k of next.get(todo.pop()) || []) { if (k === b) return true; if (!met.has(k)) { met.add(k); todo.push(k); } }
  return false;
}
/** Everything a way leads to from `a`. */
function reach(next, a) {
  const met = new Set(), todo = [a];
  while (todo.length) for (const k of next.get(todo.pop()) || []) if (!met.has(k)) { met.add(k); todo.push(k); }
  return met;
}

/** The weakest first: the least said out loud, then quietly, then by name. */
const weakest = (p, q) => p.loud - q.loud || p.quiet - q.quiet || byTitle(pairOf(p.from, p.to), pairOf(q.from, q.to));

/**
 * The links between cards that are needed: taken the weakest first, each is left out where its end can be reached without it, along the rest. For links
 * without a circle that is the one answer there is; with one, the strong links are what is left. A pair marked `fixed` stays. Sets `needed` on each.
 */
export function keepNeeded(pairs) {
  const next = new Map();
  for (const p of pairs) { if (!next.has(p.from)) next.set(p.from, new Set()); next.get(p.from).add(p.to); p.needed = true; }
  const fixed = new Set(pairs.filter((p) => p.fixed).map((p) => pairOf(p.from, p.to)));
  for (const p of pairs.filter((x) => !x.fixed).sort(weakest)) {
    if (fixed.has(pairOf(p.from, p.to))) { p.needed = false; continue; }   // the document's own statement joins the two
    const on = next.get(p.from);
    on.delete(p.to);
    if (way(next, p.from, p.to)) p.needed = false; else on.add(p.to);
  }
  return next;
}

/**
 * The one strong arrow of each card, to what it leans on most: of its needed links the heaviest (then the one whose end the fewest lean on, then by
 * name) that runs down (`up(pair)` says which don't) and closes no circle of strong ones. Sets `strong`.
 */
export function pickStrong(pairs, users, up) {
  const next = new Map();   // each card's strong arrow's end
  const most = (p, q) => q.loud - p.loud || q.quiet - p.quiet || users(p.to) - users(q.to) || byTitle(p.to, q.to) || byTitle(p.from, q.from);
  for (const p of pairs.filter((x) => x.needed && !x.fixed && !up(x)).sort(most)) {
    if (next.has(p.from)) continue;
    let at = p.to;
    while (at !== p.from && next.has(at)) at = next.get(at);
    if (at === p.from) continue;
    next.set(p.from, p.to);
    p.strong = true;
  }
  return next;
}

/** The trees the strong arrows make, the largest first: {root, all}. One that holds more than `share` of everything is cut at its root. */
export function trees(keys, strong, share = MAP.share) {
  const kids = new Map();
  for (const [from, to] of strong) { if (!kids.has(to)) kids.set(to, []); kids.get(to).push(from); }
  const tree = (r) => { const all = [r]; for (let i = 0; i < all.length; i++) all.push(...(kids.get(all[i]) || [])); return all; };
  const todo = keys.filter((k) => !strong.has(k)), out = [];
  while (todo.length) {
    const root = todo.pop(), all = tree(root);
    if (all.length > 1 && all.length > share * keys.length) todo.push(...kids.get(root)); else out.push({ root, all });
  }
  return out.sort((p, q) => q.all.length - p.all.length || byTitle(p.root, q.root));
}

/** How large a card is drawn that `users` of the `others` lean on. */
export function sizeFor(users, others) {
  const s = MAP.sizes.find(([share]) => users >= Math.max(share * others, share ? 2 : 0));
  return [s[1], s[2]];
}

/** Whether what stands on a board can be a band's: a card, or a frame that holds no frame, and one card at least. */
export function isBand(model, key) {
  const n = model.node(key);
  if (holdsBoard(n)) return true;
  if (!holdsShapes(n)) return false;
  const kids = model.kids.get('f:' + key).map((k) => model.node(k));
  return kids.some(holdsBoard) && !kids.some(holdsShapes);
}

/**
 * What a map says of `seen` (its links, as the board shows them; seen.mjs), over what stands on the board (`children`). `gone(from, to)`: whether the app
 * refuses every arrow between the two, so no way goes along it.
 *
 * `pairs`: {from, to, seen, loud, quiet, fixed, needed, strong, band (the band whose own arrow says it), tree (the place of its color, or null)}, one for
 * each two things some link joins; `bandArrows`: {from, to, pairs}; `outside`: the keys of what is off the board (the card that holds an end, or the end
 * itself: a statement's, or one on a board over this one); `sizes`: each card's [w, h] by the share that leans on it, whichever links are drawn; `colors`: a
 * Map from a card to the place of its tree's color; `bands`: [{key, side (`into`, `own`, `out`, or null for the document's own), bare (no frame), things}], or null
 * where frames hold frames and no band fits.
 */
export function mapOf(model, board, seen, children, gone = () => false) {
  const outside = new Set(), byPair = new Map();
  const far = (s, n) => {
    const over = isOver(model, n.board, board);
    const seenAs = s.statement || over ? n : model.node(model.path.get(n.board)[common(model, board, n.board)]);
    outside.add(seenAs.key);
    return seenAs.key;
  };
  for (const s of seen) {
    const from = s.a ? s.a.key : far(s, s.link.a), to = s.b ? s.b.key : far(s, s.link.b);
    const k = pairOf(from, to) + (s.statement ? '\u0001' + s.link.index : '');
    if (!byPair.has(k)) byPair.set(k, { from, to, seen: [], loud: 0, quiet: 0, fixed: s.statement, needed: false, strong: false, band: null, tree: null, gone: !s.statement && gone(from, to) });
    const p = byPair.get(k);
    p.seen.push(s);
    p[s.link.quiet ? 'quiet' : 'loud'] += s.link.weight;
  }
  const pairs = [...byPair.values()], drawn = pairs.filter((p) => !p.gone);
  // what stands here, and who leans on it: every link counts, drawn or not
  const own = [], cardsOf = (key) => (holdsShapes(model.node(key)) ? model.kids.get('f:' + key) : [key]);
  for (const c of children) own.push(...cardsOf(c));
  const users = new Map();
  for (const p of pairs) { if (!users.has(p.to)) users.set(p.to, new Set()); users.get(p.to).add(p.from); }
  const lean = (k) => (users.has(k) ? users.get(k).size : 0), things = own.concat([...outside]);
  const sizes = new Map(things.map((k) => [k, sizeFor(lean(k), things.length - 1)]));

  // the bands: what points in, the document's own, what they point at
  const pull = new Map([...outside].map((k) => [k, [0, 0]]));   // how much more each outside card points in than it is pointed at: out loud, and quietly
  for (const p of pairs) for (const [k, sign] of [[p.from, 1], [p.to, -1]]) if (pull.has(k)) { const v = pull.get(k); v[0] += sign * p.loud; v[1] += sign * p.quiet; }
  const isIn = (k) => { const [loud, quiet] = pull.get(k); return loud > 0 || (loud === 0 && quiet >= 0); };
  const into = [...outside].filter(isIn).sort(byTitle), out = [...outside].filter((k) => !isIn(k)).sort(byTitle);
  let bands = null;
  if (children.every((c) => isBand(model, c))) {
    const mine = [], loose = new Map();   // the document's frames, and what stands on the board itself by its rank
    for (const c of children) {
      const n = model.node(c);
      if (holdsShapes(n)) mine.push({ key: c, side: null, bare: false, rank: n.rank, things: cardsOf(c) });
      else { if (!loose.has(n.rank)) loose.set(n.rank, []); loose.get(n.rank).push(c); }
    }
    for (const [rank, list] of loose) mine.push({ key: ownKey('band', board, rank == null ? 'own' : 'rank ' + rank), side: 'own', bare: rank != null || !outside.size, rank, things: list });
    // ranked ones by their rank, then the rest so that arrows run down: what points out the most first
    const net = new Map(mine.map((b) => { const set = new Set(b.things); let v = 0; for (const p of pairs) if (set.has(p.from) !== set.has(p.to)) v += (set.has(p.from) ? 1 : -1) * (p.loud + p.quiet); return [b, v]; }));
    mine.sort((p, q) => (p.rank == null) - (q.rank == null) || (p.rank == null ? net.get(q) - net.get(p) : p.rank - q.rank) || byTitle(p.key, q.key));
    bands = [].concat(into.length ? [{ key: ownKey('band', board, 'into'), side: 'into', bare: false, things: into }] : [], mine, out.length ? [{ key: ownKey('band', board, 'out'), side: 'out', bare: false, things: out }] : []);
  }
  const level = new Map();
  if (bands) bands.forEach((b, i) => { for (const k of b.things) level.set(k, i); });

  const next = keepNeeded(drawn);
  const strong = pickStrong(drawn, lean, (p) => level.get(p.from) > level.get(p.to));
  const colors = new Map();
  trees(things, strong).filter((t) => t.all.length >= MAP.colored).forEach((t, i) => { for (const k of t.all) colors.set(k, i); });
  for (const p of drawn) if (p.strong && colors.has(p.from)) p.tree = colors.get(p.from);

  // one arrow from a band of the document's, where everything in it leans on a thing outside it and enough of the arrows that aren't strong would say so
  const bandArrows = [];
  for (const b of bands || []) {
    if (b.side || b.things.length < 2) continue;
    const mine = new Set(b.things), all = b.things.map((k) => reach(next, k));
    for (const to of things) {
      if (mine.has(to) || !all.every((r) => r.has(to))) continue;
      const said = drawn.filter((p) => p.needed && !p.strong && !p.fixed && p.to === to && mine.has(p.from));
      if (said.length < MAP.said || gone(b.key, to)) continue;
      for (const p of said) p.band = b.key;
      bandArrows.push({ from: b.key, to, pairs: said });
    }
  }
  return { pairs, bandArrows, outside, sizes, colors, bands, sides: { into, out }, things };
}
