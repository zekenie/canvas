# Shipped

What the product says in a file, not in a module: text that names the shipped kinds, edge types and
words, which no one module knows all of.

`build.sh` puts every `*.txt` here, and the list of the plugins that ship (which isn't a file here:
it's the table in `Package.swift`, written out as `plugins`), in each executable that is the product (the app, its Quick Look
extension, and the tests of what ships), as a section of the binary, and the core reads one back by
its name: `ShippedText.named("ask-prompt")`. Nothing looks for a file at run time. A file's name is
lowercase letters, digits and hyphens, at most 14 characters, since it names a section.

| File | What it is | Read by |
|---|---|---|
| `ask-prompt.txt` | `canvas query --ask`'s system prompt, byte for byte: no comments, and it ends with its last line's one line break. | `QueryTranslationPlugin()` |
| `ask-rule.txt` | The one line added to that prompt when the query is stored and run later (a reference's). The translator takes it without its line break. | `QueryTranslationPlugin()` |
| `ask-bound.txt` | What that prompt adds for a stored query bound to a shape (a rule's chip, run for each shape the rule checks): sections after `## <name>` lines, `line` (one line added after `ask-rule.txt`'s, `{type}`, `{shapes}`, `{ends}` and `{sentence}` filled in), `ends` (what `{ends}` is for arrows), `words` and `end words` (the `:scope` words' lines added to the request's vocabulary, the second for arrows). The prototype's words (`scripts/language-rules/chips_eval.py`), whose live check is that script. | `QueryTranslationPlugin()` |
| `ask-accepts.txt` | The one line added after `ask-rule.txt`'s when the query's words say which shapes a container accepts (`TranslationContext.accepting(holder:)`, a constraint's): `{holder}` is the container's name as shown. The translator takes it without its line break. Its live check is the `accepts` cases of `scripts/query-prompts`. | `QueryTranslationPlugin()` |
| `ask-formula.txt` | The system prompt a person's words are made into a formula with (`editor.formulaWords`): what the request's blocks are, how names are read, the language and its functions, and how to choose. Its table of functions is held to the code's (`FormulaFunctionTable`). Its live check is `scripts/formula-prompts`. | `FormulaWordsPlugin()` |
| `ask-rule-calc.txt` | What is added after `ask-formula.txt` when the words are a rule's sentence, just written: the formula that checks it, or `CANNOT` where any of it has to be judged. Its live check is the cases of `scripts/language-rules/calc-cases.tsv` (`mise run eval:rules:calc`). | `RuleFormulasPlugin()` |
| `ask-github.txt` | The system prompt the words typed in the GitHub field are made into a card with: what the request's blocks are, what it can look up, how to look and how to choose. What its answers can say is held to `AskReply` (GitHub). Its live check is `scripts/github-prompts` (`mise run eval:github-words`). | `GitHubAskingPlugin()` |
| `rule-prompt.txt` | The words a shape's rules are asked in: sections after `## <name>` lines (`preface`, `rule`, `together`, `each`), `{noun}`, `{number}`, `{type}` and `{says}` filled in, each question followed by `true:`, `false:` and `flags when:`. Its live check is `scripts/language-rules/rules_eval.py`. | `LanguageRulesPlugin()` |

## Changing the prompt

1. Edit `ask-prompt.txt`.
2. List each query-like example it writes in one of the two lists in
   `Tests/CompositionTests/QueryPrompt.swift` (`runnableExamples`, `illustrativeExamples`):
   QueryPromptTests hold every one to the language on the story file.
3. Nothing copies it: `canvas query-guide` says it to an agent as it is.
4. Evaluate it against the model: `scripts/query-prompts/README.md`.
