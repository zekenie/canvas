// Small pure helpers. No Node APIs: this runs under jsc and node alike.

/** Code-unit order: the same in every engine, unlike localeCompare. */
export const byTitle = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

/** The tool's folder (the one above lib/), from this module's own url: the same in jsc and node. */
export const TOOL_DIR = decodeURIComponent(import.meta.url.replace(/^file:\/\//, '').replace(/\/lib\/util\.mjs$/, ''));
