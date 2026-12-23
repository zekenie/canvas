"""The short map: CLAUDE.md's map with each topic's description cut to its first clause, run in a clone's root."""
import re
text = open('CLAUDE.md', encoding='utf-8').read()
head, found, map_ = text.partition('\n## Map\n')
assert found, 'CLAUDE.md has no map'
def short(line):
    m = re.match(r'(- \[[^\]]+\]\([^)]+\)): (.*)', line)
    if not m: return line
    clause = re.split(r'; |: | \(', m[2])[0]
    words = clause.split(' ')
    return f'{m[1]}: ' + (clause if len(clause) <= 70 else ' '.join(words[:9]) + '…').rstrip('.,')
open('CLAUDE.md', 'w', encoding='utf-8').write(head + '\n## Map\n' + '\n'.join(short(l) for l in map_.split('\n')))
