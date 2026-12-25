// What is written on the frames and arrows the rule adds: a side's title, and the look of the thing they are for. It is data (a node's `layout.look`; for one
// without, looks.json's, or a document's `layout.looks` over it, a member at a time), put into `props` as it stands and never over what the document says:
// the tool names no attribute, and no look means anything to it.

const isPlain = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);

/** The skill's looks with a document's over them, a member of a section at a time. */
export function looksOf(base, own) {
  const out = Object.assign({}, base);
  for (const k of Object.keys(own || {})) out[k] = isPlain(own[k]) && isPlain(base[k]) ? Object.assign({}, base[k], own[k]) : own[k];
  return out;
}

/** Whether `v` is a look: the props of a side's frame, of an arrow, or of both. */
export function isLook(v) {
  if (!isPlain(v)) return false;
  const { frame = {}, edge = {}, ...rest } = v;
  return isPlain(frame) && isPlain(edge) && !Object.keys(rest).length;
}

/** The attributes the looks write on a side's frame, beside the title every kind takes: `looks`' own, and those of the document's `nodes` that have one. */
export function frameWords(looks, nodes) {
  const all = [looks.rest, ...nodes.map((n) => (isPlain(n.layout) ? n.layout.look : null))];
  return [...new Set(all.flatMap((l) => Object.keys((l && l.frame) || {})))].filter((w) => w !== 'title');
}

/** The look all of `nodes` have, or null where one has none, or another. */
export function oneLook(nodes) {
  const [first, ...rest] = nodes.map((n) => n.look), said = JSON.stringify(first);
  return first && rest.every((l) => l === first || JSON.stringify(l) === said) ? first : null;
}

/** `props` with what a look says beside it. */
export const dress = (props, look) => Object.assign({}, look || {}, props || {});

/** A title of a side, the name in it. */
export const titled = (words, name) => String(words == null ? '{name}' : words).split('{name}').join(name);
