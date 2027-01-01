#!/usr/bin/env python3
"""The rules of this repository that a line of text can show broken, checked in about a second.

    python3 scripts/lint.py                     the whole checkout, what isn't committed yet included
    python3 scripts/lint.py --quiet             the same, and nothing said when it passes (build.sh runs this first)
    python3 scripts/lint.py --landing [COMMIT]  the commit about to land on main (HEAD): its Session: trailer

It prints `file:line: what is wrong, and what to do instead` for each, and exits 1 if there is any. `mise run lint` is the
same. What needs the module graph is the audit's (`./build.sh audit`), what needs the compiler or a run is the build's and the
tests'. Why each rule is a rule is in docs/topics/build.md ("The lint"). LintTests (SkillToolsTests) plants each mistake.

A new rule goes here when a pattern finds it with next to no false hits. One that is broken on purpose somewhere names the
file and the reason in its `allowed`, never a comment in the source.
"""
import os
import re
import subprocess
import sys
from urllib.parse import unquote

CARD_LIMIT = 2500   # characters of a card, less its `paths:` list, which Claude Code leaves out as it loads one
LINE_LIMIT = 160    # characters of a line of a topic's text
GUIDE = "CLAUDE.md"
GUIDE_LIMIT = 17000 # characters of CLAUDE.md, which every request carries
CARDS = ".claude/rules/"
TOPICS = "docs/topics/"
CODE = ("Sources/", "Examples/")

problems = []


def problem(file, line, words):
    problems.append((file, line, words))


# --- Reading ---------------------------------------------------------------------------------------

def git(*arguments):
    return subprocess.run(["git", *arguments], stdout=subprocess.PIPE, stderr=subprocess.PIPE, encoding="utf-8", errors="replace")


def files_here():
    """Every file git sees, those not added yet included, that is there."""
    listed = git("ls-files", "-co", "--exclude-standard", "-z")
    if listed.returncode:
        sys.exit("lint: " + (listed.stderr.strip() or "git ls-files failed"))
    return sorted({f for f in listed.stdout.split("\0") if f and os.path.isfile(f)})


def read(file):
    with open(file, encoding="utf-8", errors="replace") as opened:
        return opened.read()


def blank(text):
    return re.sub(r"[^\n]", " ", text)


SWIFT_TOKEN = re.compile(r'//|/\*|(#*)("""|")')
NESTING = re.compile(r"/\*|\*/")


def comment_end(text, at):
    """Past the block comment that opens at `at`: Swift's nest."""
    depth = 0
    for mark in NESTING.finditer(text, at):
        depth += 1 if mark.group() == "/*" else -1
        if not depth:
            return mark.end()
    return len(text)


def string_end(text, at, hashes, quote):
    """Past the string whose contents begin at `at`, whatever strings its interpolations hold."""
    closing, escape = quote + hashes, "\\" + hashes
    while at < len(text):
        if text.startswith(escape, at):
            at += len(escape)
            if text.startswith("(", at):
                at = interpolation_end(text, at)
            else:
                at += 1
        elif text.startswith(closing, at):
            return at + len(closing)
        elif quote == '"' and text[at] == "\n":
            return at
        else:
            at += 1
    return at


def interpolation_end(text, at):
    depth = 0
    while at < len(text):
        string = re.compile(r'(#*)("""|")').match(text, at)
        if string:
            at = string_end(text, string.end(), string.group(1), string.group(2))
            continue
        depth += {"(": 1, ")": -1}.get(text[at], 0)
        at += 1
        if not depth:
            return at
    return at


def swift_code(text):
    """`text` with its comments and strings blanked, each line where it was: neither can trip a rule or satisfy one."""
    kept, at = [], 0
    while True:
        token = SWIFT_TOKEN.search(text, at)
        if not token:
            kept.append(text[at:])
            return "".join(kept)
        kept.append(text[at:token.start()])
        if token.group() == "//":
            end = text.find("\n", token.end())
            end = len(text) if end < 0 else end
        elif token.group() == "/*":
            end = comment_end(text, token.start())
        else:
            end = string_end(text, token.end(), token.group(1), token.group(2))
        kept.append(blank(text[token.start():end]))
        at = end


SCRIPT_TOKEN = re.compile(r"""//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'""", re.S)


def script_code(text):
    """JavaScript with its comments and plain strings blanked."""
    return SCRIPT_TOKEN.sub(lambda token: blank(token.group()), text)


def line_of(text, at):
    return text.count("\n", 0, at) + 1


# --- Names a rule bans -----------------------------------------------------------------------------

class Ban:
    """Code that matches `pattern` in the files under `within` is refused with `words`, but under `allowed`, each with why.
    `hint` is what a file that breaks it must hold as text, so that the rest are never taken apart."""

    def __init__(self, pattern, words, within, hint, allowed=(), unless=None, code=swift_code):
        self.pattern, self.words, self.within = re.compile(pattern, re.M), words, within
        self.hint, self.allowed, self.unless, self.code = re.compile(hint), dict(allowed), unless and re.compile(unless), code

    def covers(self, file):
        return file.startswith(self.within) and not file.startswith(tuple(self.allowed))

    def check(self, file, text, kept):
        if not self.hint.search(text):
            return
        code = kept.setdefault(self.code, None) or self.code(text)
        kept[self.code] = code
        if self.unless and self.unless.search(code):
            return
        for hit in self.pattern.finditer(code):
            at = hit.start() + len(hit.group()) - len(hit.group().lstrip())
            problem(file, line_of(code, at), self.words)


BANS = [
    Ban(r"\bTask\.sleep\b|\bThread\.sleep\b|\.sleep\((?:for|until):|(?<![\w.])u?sleep\(|\basyncAfter\b|\bTimer\s*\("
        r"|\bTimer\.(?:scheduledTimer|publish)\b|\bmakeTimerSource\b|\bafterDelay:",
        "a timer of its own: use editor.scheduler.schedule(after:), which a test runs by hand",
        CODE, r"sleep|asyncAfter|Timer|afterDelay", {
            "Sources/Canvas/Editor/Scheduler.swift": "the scheduler itself",
            "Sources/Programs/": "a process's time limit, kept off the main actor and with no editor",
            "Sources/CanvasRPC/": "the wire, which imports nothing and has no editor",
            "Sources/LanguageModels/AnthropicModel.swift": "a busy service's wait, off the main actor with no editor; a test passes its own",
        }),
    Ban(r"\bNSPasteboard\.general\b|\bNSPasteboard\??\s*=\s*\.general\b|\w*[pP]asteboard:\s*\.general\b|\bNSPasteboard\(name:\s*\.general\b",
        "the person's own pasteboard: use editor.pasteboard, and in a test NSPasteboard.withUniqueName()",
        CODE + ("Tests/",), r"\.general\b", {
            "Sources/Clipboard/Clipboard.swift": "where the shipped plugin takes it, so that every editor's is its",
            "Sources/CanvasUI/BoardDocument.swift": "Copy as Image's default, which a test passes its own for",
        }),
    Ban(r"(?<![\w.])(?<!func )(?:NSLog|os_log|debugPrint|dump|Logger|OSLog)\(|\bSwift\.(?:print|debugPrint|dump)\(",
        "a log: only the app and the command line print, so nothing else can print a key",
        CODE, r"NSLog|os_log|debugPrint|dump|Logger|OSLog|Swift\.print", {
            "Sources/InfiniteCanvas/": "the app", "Sources/CanvasCLI/": "the command line, whose output it is",
        }),
    # A file that declares a `print` of its own calls that one: Swift finds the member first.
    Ban(r"(?:^|[;{]|\bin\b|^\s*(?:case\b[^\n]*|default):)[ \t]*print\(",
        "print: only the app and the command line print, so nothing else can print a key",
        CODE, r"print\(", {
            "Sources/InfiniteCanvas/": "the app", "Sources/CanvasCLI/": "the command line, whose output it is",
        }, unless=r"\bfunc print\("),
    Ban(r"\blineSubtracting\b",
        "Core Graphics' lineSubtracting gets an open path wrong: cut a line with Geometry's cuttingOut(_:)",
        CODE, r"lineSubtracting"),
    Ban(r"\bMath\.(?:a?sinh?|a?cosh?|a?tanh?|atan2|hypot|log(?:2|10|1p)?|exp|expm1|pow|cbrt)\b|\blocaleCompare\b",
        "comes out another way in another engine: measure and turn with geom.mjs (len, cosd, sind, atan2d), and order with util.mjs",
        (".claude/skills/canvas-digest/tool/",), r"Math\.|localeCompare", {
            ".claude/skills/canvas-digest/tool/test/": "the tests, which hold geom.mjs to them",
        }, code=script_code),
]


# --- Conformances the compiler can't check where they are ------------------------------------------

# A requirement with a default is silently the default's when what was meant to be it is misspelled. The compiler says so only
# in an extension that states the conformance.
STATED_IN_EXTENSIONS = {"ShapeDefinition", "Tool", "Session", "EditorService", "MentionScope", "TransformChannel"}
POINTS = {"ExtensionPoint", "KeyedExtensionPoint"}
PROTOCOL = re.compile(r"\bprotocol\s+(\w+)(?:<[^>{]*>)?\s*:([^{]*)\{")
DECLARED = re.compile(r"^[ \t]*(?:@\w+(?:\([^)\n]*\))?\s+)*(?:(?:public|package|internal|fileprivate|private|final|indirect|nonisolated)\s+)*"
                      r"(?:struct|class|enum|actor)\s+(\w+)\s*(?:<[^{]*?>)?\s*:([^{]*)\{", re.M)


def named(inherited):
    """The protocols an inheritance clause names, without its `where` or what they are generic over."""
    clause = re.split(r"\bwhere\b", inherited)[0]
    while "<" in clause and re.search(r"<[^<>]*>", clause):
        clause = re.sub(r"<[^<>]*>", "", clause)
    return {part.split(".")[-1] for part in re.findall(r"[\w.]+", clause)}


def body_end(code, at):
    depth = 1
    for brace in re.compile(r"[{}]").finditer(code, at):
        depth += 1 if brace.group() == "{" else -1
        if not depth:
            return brace.start()
    return len(code)


def check_conformances(texts):
    refines = {}
    for text in texts.values():
        if "protocol " in text:
            for name, inherited in PROTOCOL.findall(swift_code(text)):
                refines.setdefault(name, set()).update(named(inherited))
    stated = set(STATED_IN_EXTENSIONS)
    while True:
        more = {name for name, parents in refines.items() if parents & stated} - stated
        if not more:
            break
        stated |= more
    mention = re.compile(r"\b(?:%s)\b" % "|".join(sorted(stated | POINTS)))
    for file, text in texts.items():
        if not any(mention.search(inherited) for _, inherited in DECLARED.findall(text)):
            continue
        code = swift_code(text)
        for declaration in DECLARED.finditer(code):
            name, protocols = declaration.group(1), named(declaration.group(2))
            to = sorted(protocols & stated)
            if not to and protocols & POINTS:
                body = code[declaration.end():body_end(code, declaration.end())]
                if re.search(r"\bstatic\s+func\s+(?:check|summary)\b", body):
                    to = sorted(protocols & POINTS)
            if to:
                problem(file, line_of(code, declaration.start(1)),
                        f"{name} conforms to {', '.join(to)} in its own declaration: say it in `extension {name}: {', '.join(to)}`, "
                        "with what implements it, where the compiler flags a near miss")


# --- The docs --------------------------------------------------------------------------------------

# Three backticks with more on the line open no fence but a code span.
FENCE = re.compile(r"\s*(`{3,}(?=[^`]*$)|~{3,})(.*)")
HEADING = re.compile(r"#{1,6}\s+(.*?)\s*#*\s*$")
LINK = re.compile(r"\]\(\s*<?([^)\s>]+)>?(?:\s+\"[^\"]*\")?\s*\)")
CODE_SPAN = re.compile(r"(`+)(?!`).+?(?<!`)\1(?!`)")
ANCHOR = re.compile(r"<\w+[^>]*?\s(?:id|name)=\"([^\"]+)\"")


def prose(file, text):
    """The lines of a page outside its code fences, numbered; a fence that never closes is a problem of its own."""
    fence, opened = None, 0
    for number, line in enumerate(text.split("\n"), 1):
        mark = FENCE.match(line)
        if fence is None and mark:
            fence, opened = mark.group(1), number
        elif fence is not None:
            if mark and mark.group(1)[0] == fence[0] and len(mark.group(1)) >= len(fence) and not mark.group(2).strip():
                fence = None
        else:
            yield number, line
    if fence is not None:
        problem(file, opened, "a code fence that never closes: everything after it reads as code")


def slug(heading):
    """A heading's anchor, as GitHub makes it."""
    words = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", heading).replace("`", "").replace("*", "").lower()
    return re.sub(r"\s", "-", re.sub(r"[^\w\s-]", "", words))


def check_links(pages):
    lines = {page: list(prose(page, read(page))) for page in pages}
    anchors = {}
    for page, kept in lines.items():
        there, seen = set(), {}
        for _, line in kept:
            there.update(ANCHOR.findall(line))
            heading = HEADING.match(line)
            if heading:
                name = slug(heading.group(1))
                there.add(name if name not in seen else f"{name}-{seen[name]}")
                seen[name] = seen.get(name, 0) + 1
        anchors[page] = there
    for page, kept in lines.items():
        for number, line in kept:
            for target in LINK.findall(CODE_SPAN.sub("", line)):
                if re.match(r"[A-Za-z][\w+.-]*:", target):      # a URL, or the app's own shape:…
                    continue
                path, _, anchor = target.partition("#")
                to = os.path.normpath(os.path.join(os.path.dirname(page), unquote(path))) if path else page
                if not os.path.exists(to):
                    problem(page, number, f"a link to {target}, and there is no {to}")
                elif anchor and to in anchors and unquote(anchor) not in anchors[to]:
                    problem(page, number, f"a link to {target}, and {to} has no heading or anchor of that name")


def check_lengths(files):
    for file in files:
        if file == GUIDE:
            length = len(read(file))
            if length > GUIDE_LIMIT:
                problem(file, 1, f"{length:,} characters, over {GUIDE_LIMIT:,}, and every request carries them: move what one subsystem needs to its card or its text")
        elif file.startswith(CARDS) and file.endswith(".md"):
            body = read(file).split("---\n", 2)[-1].strip()
            if len(body) > CARD_LIMIT:
                problem(file, 1, f"a card of {len(body):,} characters without its paths, over {CARD_LIMIT:,}: move what isn't a rule to its text")
        elif file.startswith(TOPICS) and file.endswith(".md"):
            for number, line in enumerate(read(file).split("\n"), 1):
                # A table keeps a row on one line, however long.
                if len(line) > LINE_LIMIT and not line.lstrip().startswith("|"):
                    problem(file, number, f"a line of {len(line)} characters, over {LINE_LIMIT}: break it, so that a search prints only what it hits")


MAPPED = re.compile(r"^- ([a-z0-9-]+): ")


def check_map(files):
    """The map in CLAUDE.md names each card by its file's name, a line each, and no card that isn't there."""
    if GUIDE not in files:
        return
    cards = {f[len(CARDS):-len(".md")] for f in files if f.startswith(CARDS) and f.endswith(".md")}
    lines, named = read(GUIDE).split("\n"), set()
    start = lines.index("## Map") if "## Map" in lines else len(lines)
    for number, line in enumerate(lines[start:], start + 1):
        entry = MAPPED.match(line)
        if entry:
            named.add(entry.group(1))
            if entry.group(1) not in cards:
                problem(GUIDE, number, f"the map names {entry.group(1)}, and there is no {CARDS}{entry.group(1)}.md")
    for card in sorted(cards - named):
        problem(f"{CARDS}{card}.md", 1, f"a card the map in {GUIDE} doesn't name: add its line there, `- {card}: ` and a few words")


def glob_pattern(glob):
    made, depth = [], 0
    for part in re.split(r"(\*\*/|\*\*|[*?{},])", glob):
        if part == "{" or part in ("}", ",") and depth:
            depth += {"{": 1, "}": -1}.get(part, 0)
            made.append({"{": "(?:", "}": ")", ",": "|"}[part])
        else:
            made.append({"**/": r"(?:[^\n]*/)?", "**": r"[^\n]*", "*": r"[^/\n]*", "?": r"[^/\n]"}.get(part, re.escape(part)))
    return "".join(made) + ")" * depth


PATHS = re.compile(r"^paths:[ \t]*([^\n]*)((?:\n(?:[ \t]*-|[ \t]+)[^\n]*)*)", re.M)
PATH_ITEM = re.compile(r"""^[ \t]*-[ \t]+(?:"([^"\n]*)"|'([^'\n]*)'|([^\s#][^\n]*?))[ \t]*(?:[ \t]#[^\n]*)?$""", re.M)
PATH_INLINE = re.compile(r""""([^"]*)"|'([^']*)'|((?:\{[^}]*\}|[^,\[\]\s"'{])+)""")


def card_paths(text):
    """The globs of a card's `paths:`, each with its line: a list an entry a line, or one written inline."""
    head = text.split("---\n", 2)[1] if text.startswith("---\n") else ""
    paths = PATHS.search(head)
    if not paths:
        return []
    inline = PATH_INLINE.finditer(head, paths.start(1), paths.end(1))
    listed = PATH_ITEM.finditer(head, paths.start(2), paths.end(2))
    return [(line_of(head, entry.start(entry.lastindex)) + 1, entry.group(entry.lastindex)) for found in (inline, listed) for entry in found]


def check_paths(files):
    listing, patterns = "\n".join(files), []
    for card in (f for f in files if f.startswith(CARDS) and f.endswith(".md")):
        globs = card_paths(read(card))
        if not globs:
            problem(card, 1, "a card with no paths: it loads in every session; name its sources and tests")
        for number, glob in globs:
            pattern = glob_pattern(glob)
            patterns.append(pattern)
            if not re.search(f"^(?:{pattern})$", listing, re.M):
                problem(card, number, f"the path {glob} matches no file")
    if not patterns:
        return
    carded = re.compile("(?:%s)\\Z" % "|".join(patterns))
    for file in files:
        if file.startswith(CODE) and file.endswith(".swift") and not carded.match(file):
            problem(file, 1, f"no card's paths match it, so whoever opens it is told no rules: add it to its subsystem's in {CARDS}")


# --- The commit that lands -------------------------------------------------------------------------

def check_landing(commit):
    found = git("log", "-1", "--format=%h %s", commit, "--")
    if found.returncode:
        sys.exit(f"lint: no commit {commit}")
    records = git("log", "-1", "--format=%(trailers:key=Session,valueonly,unfold)", commit, "--").stdout.split()
    if not records:
        problem(found.stdout.strip(), 0, "no Session: trailer: a commit that lands on main names its session's record (the history skill, \"Landing\")")
    for record in records:
        if not re.fullmatch(r"history/sessions/[^/]+/", record):
            problem(found.stdout.strip(), 0, f"Session: {record} isn't a record, history/sessions/<record>/")
        elif git("cat-file", "-e", f"{commit}:{record}transcript.md").returncode:
            problem(found.stdout.strip(), 0, f"Session: {record} names a record that isn't in the commit (no transcript.md): add its directory")


# ---------------------------------------------------------------------------------------------------

def check_checkout():
    files = files_here()
    texts = {}
    for file in files:
        bans = [ban for ban in BANS if ban.covers(file)] if file.endswith((".swift", ".mjs", ".js")) else []
        if bans:
            text, kept = read(file), {}
            if file.startswith(CODE):
                texts[file] = text
            for ban in bans:
                ban.check(file, text, kept)
    check_conformances(texts)
    # The records keep what was said as it was said, and the tests' pages are fixtures.
    check_links([f for f in files if f.endswith(".md") and not f.startswith(("history/", "Tests/"))])
    check_lengths(files)
    check_map(files)
    check_paths(files)
    return f"lint passed: {len(files):,} files"


def main(arguments):
    os.chdir(git("rev-parse", "--show-toplevel").stdout.strip() or ".")
    quiet = "--quiet" in arguments
    arguments = [a for a in arguments if a != "--quiet"]
    if arguments and arguments[0] in ("-h", "--help"):
        print(__doc__.strip())
        return 0
    if arguments and arguments[0] == "--landing" and len(arguments) <= 2:
        commit = arguments[1] if len(arguments) == 2 else "HEAD"
        check_landing(commit)
        passed = f"lint passed: {commit} names its session's record"
    elif arguments:
        print(f"lint: unknown arguments: {' '.join(arguments)} (--help says what it takes)", file=sys.stderr)
        return 2
    else:
        passed = check_checkout()
    for file, line, words in sorted(set(problems)):
        print(f"{file}:{line}: {words}" if line else f"{file}: {words}", file=sys.stderr)
    if problems:
        print(f"lint: {len(set(problems))} problem{'s' if len(set(problems)) > 1 else ''}", file=sys.stderr)
        return 1
    if not quiet:
        print(passed)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
