// What is written on the shapes and arrows the rule adds or tells apart: a side's title, a color each. It is data (looks.json, or a document's
// `layout.looks` over it, a member at a time), put into `props` as it stands and never over what the document says: the tool names no attribute.

const isPlain = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);

/** The skill's looks with a document's over them, a member of a section at a time. */
export function looksOf(base, own) {
  const out = Object.assign({}, base);
  for (const k of Object.keys(own || {})) out[k] = isPlain(own[k]) && isPlain(base[k]) ? Object.assign({}, base[k], own[k]) : own[k];
  return out;
}

/** The attributes the looks write on a side's frame, beside the title every kind takes. */
export const frameWords = (looks) => [...new Set([looks.into, ...(looks.out.each || []), looks.out.rest].flatMap((l) => Object.keys((l && l.frame) || {})))].filter((w) => w !== 'title');

/** `props` with what a look says beside it. */
export const dress = (props, look) => Object.assign({}, look || {}, props || {});

/** A title of a side, the name in it. */
export const titled = (words, name) => String(words == null ? '{name}' : words).split('{name}').join(name);
