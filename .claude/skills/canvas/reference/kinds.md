# The kinds

<!-- Generated from `canvas kinds` by the kind-pages test (Tests/CompositionTests/KindPagesTests.swift).
Don't edit it: `mise run skill:kinds` writes it again. -->

Generated from `canvas kinds`, the app's own answer, so it is what the installed plugins say today; `mise run skill:kinds` writes it again. [language.md](language.md)
says what the words in it do; `canvas kinds <kind> --schema` adds a kind's JSON Schema.

## `api`

Called API, placed by the API tool

- **size**: `420x78`
- **named**: `named`

| attribute | takes |
|---|---|
| `deprecated` | true\|false |
| `diff` | added\|removed\|modified |
| `endpoints` | lines ([+ \| - \| ~] METHOD /whole/path/{param} [(Body)] [→ [status] [Response]]; a path alone a header) or JSON [JSON] |
| `locked` | true\|false |
| `private` | true\|false |
| `server` | a line (host[/path] [bearer \| basic \| apikey NAME \| oauth2]) or JSON {auth, host} |
| `version` | text |

**edges**: at its rows only (`"T".row`), on `calls`, `writes`, `reads`, `none`

**via**: `reference` (needs `public`) can stand for it

## `calendar-day`

Called Day

- **size**: `176x316`
- **smallest**: `96x96`; a `size:` under it is refused
- **holds**: `board`; `in "X"` names it
- **named**: `named`

| attribute | takes |
|---|---|
| `locked` | true\|false |
| `private` | true\|false |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `class`

Called Class, placed by the Class tool

- **size**: `260x32`
- **named**: `named`

| attribute | takes |
|---|---|
| `diff` | added\|removed\|modified |
| `locked` | true\|false |
| `methods` | lines ([+ \| - \| ~] name[(argument[: Type], …)] [→ Type]) or JSON [{arguments, diff, id, name, returns, summary, unread, was}] |
| `private` | true\|false |

| edges leave by | channels |
|---|---|
| top | `calls`, `writes`, `reads` |
| right | `calls`, `writes`, `reads` |
| bottom | `calls`, `writes`, `reads` |
| left | `calls`, `writes`, `reads` |

**edges at its rows** (`"T".row`): `calls`, `writes`, `reads`

**via**: `reference` (needs `public`) can stand for it

## `data-type`

Called Type, placed by the Type tool

- **size**: `260x32`
- **named**: `named`

| attribute | takes |
|---|---|
| `color` | text (a color's name or #RRGGBB) |
| `diff` | added\|removed\|modified |
| `fields` | lines ([+ \| - \| ~] name[?] [Type] [≥ n] [≤ n] [= default] [// summary] \| "value" \| = Type \| // words) or JSON [{default, diff, id, limits, modifiers, name, names, note, optional, summary, type, was}] |
| `formulas` | JSON {…} (a formula for each value; on a type, for every shape of it) |
| `is` | JSON [text] (<Title> of a type or shape) |
| `locked` | true\|false |
| `private` | true\|false |
| `rules` | lines ([+ \| - \| ~] unique (a, b), check (…), exclude …) or JSON {…} |
| `schema` | text |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `database`

Called Database, placed by the Database tool

- **size**: `640x400`
- **smallest**: `96x64`; a `size:` under it is refused
- **holds**: `shapes`; `in "X"` names it
- **named**: `named`

| attribute | takes |
|---|---|
| `asks` | text |
| `locked` | true\|false |
| `private` | true\|false |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `frame`

Called Frame, placed by the Frame tool

- **size**: `640x400`
- **smallest**: `96x64`; a `size:` under it is refused
- **holds**: `shapes`; `in "X"` names it
- **named**: `named`

| attribute | takes |
|---|---|
| `asks` | text |
| `color` | text (a color's name or #RRGGBB) |
| `fieldValues` | JSON {…} (@[Title] mentions) |
| `formulas` | JSON {…} (a formula for each value; on a type, for every shape of it) |
| `is` | JSON [text] (<Title> of a type or shape) |
| `locked` | true\|false |
| `private` | true\|false |

| edges leave by | channels |
|---|---|
| right | `frame-link`, `calls` |
| bottom | `frame-link`, `calls` |
| left | `frame-link`, `calls` |

**via**: `reference` (needs `public`) can stand for it

## `github-item`

Called GitHub Item

- **size**: `360x97`
- **named**: `named`

| attribute | takes |
|---|---|
| `locked` | true\|false |
| `private` | true\|false |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `github-search`

Called Search

- **size**: `360x162`
- **smallest**: `240x66`; a `size:` under it is refused
- **named**: `named`

| attribute | takes |
|---|---|
| `locked` | true\|false |
| `private` | true\|false |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `inbox`

Called Inbox, placed by the Inbox tool

- **size**: `300x110`
- **smallest**: `300x110`; a `size:` under it is refused
- **holds**: `shapes`; `in "X"` names it
- **named**: `named`

| attribute | takes |
|---|---|
| `asks` | text |
| `color` | text (a color's name or #RRGGBB) |
| `fieldValues` | JSON {…} (@[Title] mentions) |
| `formulas` | JSON {…} (a formula for each value; on a type, for every shape of it) |
| `is` | JSON [text] (<Title> of a type or shape) |
| `locked` | true\|false |
| `private` | true\|false |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `prompt-card`

Called Prompt, placed by the Prompt tool

- **size**: `360x46`
- **named**: `named`

| attribute | takes |
|---|---|
| `effort` | text |
| `locked` | true\|false |
| `models` | JSON [text] |
| `picks` | true\|false |
| `private` | true\|false |
| `text` | text (@[Title] mentions) |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `pull-request`

Called Pull Request

- **size**: `360x121`
- **holds**: `board`; `in "X"` names it
- **named**: `named`

| attribute | takes |
|---|---|
| `drawn` | text |
| `locked` | true\|false |
| `private` | true\|false |
| `says` | text (≤ 48) |
| `saysAbout` | text |
| `time-slot` | text |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `reference`

Called Reference, placed by the Reference tool

- **size**: `120x40`
- **named**: `none`

| attribute | takes |
|---|---|
| `all` | true\|false |
| `locked` | true\|false |
| `look` | pill\|mirror |
| `query` | text (≤ 8192) (a query; given alone, it takes off the words) |
| `scale` | number 0.1…4 |
| `words` | text (≤ 500) (what the pill says, with a query:) |

**edges**: none

## `repository`

Called Repository

- **size**: `360x90`
- **named**: `named`

| attribute | takes |
|---|---|
| `locked` | true\|false |
| `private` | true\|false |
| `says` | text (≤ 48) |
| `saysAbout` | text |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `skill`

Called Skill, placed by the Skill tool

- **size**: `468x240`
- **smallest**: `240x120`; a `size:` under it is refused
- **holds**: `shapes`; `in "X"` names it
- **named**: `named`

| attribute | takes |
|---|---|
| `asks` | text |
| `locked` | true\|false |
| `private` | true\|false |

| edges leave by | channels |
|---|---|
| right | `skill-try`, `calls` |

**via**: `reference` (needs `public`) can stand for it

## `skill-file`

Called Skill File

- **size**: `420x100`
- **named**: `named`

| attribute | takes |
|---|---|
| `formulas` | JSON {…} (a formula for each value; on a type, for every shape of it) |
| `locked` | true\|false |
| `private` | true\|false |
| `text` | text |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `stack`

Called Stack

- **size**: `360x243`
- **smallest**: `240x173`; a `size:` under it is refused
- **named**: `named`

| attribute | takes |
|---|---|
| `heading` | text |
| `locked` | true\|false |
| `private` | true\|false |
| `says` | text (≤ 48) |
| `saysAbout` | text |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `state`

Called State, placed by the State tool

- **size**: `70x39`
- **named**: `named`

| attribute | takes |
|---|---|
| `diff` | added\|removed\|modified |
| `locked` | true\|false |
| `private` | true\|false |
| `start` | true\|false |
| `text` | text |

**edges**: none

**via**: `reference` (needs `public`) can stand for it

## `sticky-note`

Called Sticky note, placed by the Note tool

- **size**: `260x200`
- **named**: `named`

| attribute | takes |
|---|---|
| `autofill` | true\|false |
| `color` | text (a color's name or #RRGGBB) |
| `fieldValues` | JSON {…} (@[Title] mentions) |
| `formulas` | JSON {…} (a formula for each value; on a type, for every shape of it) |
| `is` | JSON [text] (<Title> of a type or shape) |
| `locked` | true\|false |
| `private` | true\|false |
| `relationship` | true\|false |
| `rules` | lines ([+ \| - \| ~] unique (a, b), check (…), exclude …) or JSON {…} |
| `schema` | text |
| `text` | text (@[Title] mentions) |

| edges leave by | channels |
|---|---|
| top | `note-link`, `calls` |
| right | `note-link`, `calls` |
| bottom | `note-link`, `calls` |
| left | `note-link`, `calls` |

**via**: `reference` (needs `public`) can stand for it

## `subboard`

Called Subboard, placed by the Subboard tool

- **size**: `240x160`
- **holds**: `board`; `in "X"` names it
- **named**: `named`

| attribute | takes |
|---|---|
| `autofill` | true\|false |
| `color` | text (a color's name or #RRGGBB) |
| `description` | text (@[Title] mentions) |
| `fieldValues` | JSON {…} (@[Title] mentions) |
| `formulas` | JSON {…} (a formula for each value; on a type, for every shape of it) |
| `is` | JSON [text] (<Title> of a type or shape) |
| `locked` | true\|false |
| `private` | true\|false |
| `time-slot` | text |

| edges leave by | channels |
|---|---|
| top | `subboard-link`, `note-link`, `frame-link`, `calls` |
| right | `subboard-link`, `note-link`, `frame-link`, `calls` |
| bottom | `subboard-link`, `note-link`, `frame-link`, `calls` |
| left | `subboard-link`, `note-link`, `frame-link`, `calls` |

**via**: `reference` (needs `public`) can stand for it

## `table`

Called Table, placed by the Table tool

- **size**: `260x44`
- **named**: `named`

| attribute | takes |
|---|---|
| `columns` | lines ([+ \| - \| ~] name type [null] [unique] [default …] [pk] [→ table.column]) or JSON [{default, diff, id, name, nullable, onDelete, onUpdate, primaryKey, type, unique, unread, was}] |
| `diff` | added\|removed\|modified |
| `locked` | true\|false |
| `private` | true\|false |
| `rules` | lines ([+ \| - \| ~] unique (a, b), check (…), exclude …) or JSON [{diff, id, text, was}] |

**edges**: at its rows only (`"T".row`), on `foreign-key`, `none`

**via**: `reference` (needs `public`) can stand for it

## `arrow`

Called Arrow

Not drawn on its own: it joins two shapes: write edge "A" -> "B".

- **named**: `none`

| attribute | takes |
|---|---|
| `autofill` | true\|false |
| `behind` | true\|false |
| `bend` | number |
| `channel` | text |
| `color` | text (a color's name or #RRGGBB) |
| `diff` | added\|removed\|modified |
| `endArrowhead` | true\|false |
| `endRule` | JSON {needed, onlyOne} |
| `fieldValues` | JSON {…} (@[Title] mentions) |
| `formulas` | JSON {…} (a formula for each value; on a type, for every shape of it) |
| `is` | JSON [text] (<Title> of a type or shape) |
| `labelPosition` | number 0…1 |
| `locked` | true\|false |
| `startArrowhead` | true\|false |
| `text` | text (@[Title] mentions) |

**edges**: none
