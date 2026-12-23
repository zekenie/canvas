"""Outlines: Swift's language server as a plugin, and CLAUDE.md's line telling Claude to read a file's outline first. Run in a clone's root."""
import os, shutil
shutil.copytree(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'outlines', 'swift-lsp'), '.claude/skills/swift-lsp')
text = open('CLAUDE.md', encoding='utf-8').read()
assert '\n## Build and test\n' in text, 'CLAUDE.md has no Build and test section'
open('CLAUDE.md', 'w', encoding='utf-8').write(text.replace('\n## Build and test\n', '''
## Reading the code

Before reading a Swift file you don't know, get its outline from Claude Code's `LSP` tool (`ToolSearch` with `select:LSP` loads it):
`documentSymbol` lists what the file declares and on which lines, about a tenth of the file's size. Then read only the lines you need.
Use it for outlines only, and find where a name is used with grep: the server keeps no index.

## Build and test
''', 1))
