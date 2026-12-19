---
paths:
  - "Sources/LanguageRules/**"
  - "Tests/LanguageRulesTests/**"
  - "Tests/CompositionTests/LanguageRulesShippedTests.swift"
  - "Tests/CompositionTests/RuleFormulasShippedTests.swift"
  - "Tests/CompositionTests/RuleFormulasLiveTests.swift"
  - "Shipped/ask-rule-calc.txt"
  - "Shipped/rule-prompt.txt"
  - "scripts/language-rules/**"
---

# Language rules

Rules in English on types: where a type keeps them (`$rules`, a directive Types holds aside), the shapes that are checked (`ignoredRules`, the property a kind opts into), what a rule sees of a shape (`RuleContext`), the words it is asked in (`Shipped/rule-prompt.txt`), a rule with a formula, worked out and never asked, written by hand, by an agent or by the model from its sentence, the checks (`RuleChecks`) and their warnings, the one writer of rules and ignores (`RuleWriter`), the panel (a type's Rules tab, a checked shape's Rules section in the Issues tab, the light) and the menus that do what its buttons do, and the prototype's evaluations.

Related: [decision models](decision-models.md), [types](types.md), [validation](validation.md), [queries](queries.md), [topology](topology.md), [command line](command-line.md), [detail panel](detail-panel.md), [context menus](context-menus.md), [keyboard navigation](keyboard-navigation.md) ([every topic](../../CLAUDE.md#map)).

In the guide, `docs/plugin-system.md`: [Language rules](../../docs/plugin-system.md#language-rules). The design, with its frames: the doc "Language rules" (its Plan tab).

Details: [docs/topics/language-rules.md](../../docs/topics/language-rules.md), 50k characters. Search it for the names you're changing (`grep -n RuleChecks docs/topics/language-rules.md`); don't read it whole.

## Don't break

- `draft` is a formula left half written: with words and no formula the rule is the model's still, with neither it checks nothing (`Rule.isJudged`).
- A shape is checked (`RuleChecks`, an `EditorService`) when its kind holds `ignoredRules`, it is of a type, it is no type, and its chain has rules.
- A failure for want of a key fails every call waiting, none is made, and the key saved (`.decisionModelKeyDidChange`) asks again; `retry()` asks again what failed.
- A rule gets no walker of its own: Validation owns walking issues (`RuleWalk.swift`).
- Every formula that can't be read is a `bad_formula` of its own, with its column; one that reads and names nothing is a warning.
- The live evaluations are `scripts/language-rules`, never run by `./test.sh`.

## Sections

[Architecture](../../docs/topics/language-rules.md#architecture) · [Testing](../../docs/topics/language-rules.md#testing)
