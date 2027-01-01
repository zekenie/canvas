#!/bin/zsh
# Builds the module graph declared in Package.swift with swiftc directly (SwiftPM is broken on
# this machine). Every module becomes a static library plus a .swiftmodule, compiled with only its
# own dependency closure on the include path, as many at once as there are cores (BUILD_JOBS), and
# only as far as a change reaches. Every mode but `agents` first audits Package.swift and the sources, and
# stops if the real graph differs from the declared one; and before that, but where it only reads the
# graph (graph, dot, api, list), it lints the checkout (scripts/lint.py), which takes about a second.
#
#   ./build.sh              build build/InfiniteCanvas.app (release), with the command line in it
#                           (build/canvas links to it) and its Quick Look extensions
#   ./build.sh tests        build every module but the app, test executables included (debug)
#   ./build.sh tests TEST...  build only those test executables, what they're made of, and the
#                           command line (which tests run)
#   ./build.sh agents DIR   put the skills the app carries for agents in DIR (the app's Contents/Resources/agents):
#                           a Claude Code plugin marketplace holding them; compiles and audits nothing
#   ./build.sh bench        build BenchmarkTests (release) and run it: the performance budgets
#   ./build.sh audit        check the graph and every import, compile nothing
#   ./build.sh graph        print each module's layer and role, dependencies and dependents
#   ./build.sh dot          print the graph for Graphviz
#   ./build.sh api MODULE   print a module's public interface (its contract)
#   ./build.sh list NAME    print the names of the modules of a layer, or of a role (default: test)
set -euo pipefail
SELF=${0:A}
cd "${SELF:h}"

die() { print -u2 "build.sh: $*"; exit 1 }

# --- The skills the app carries for agents ---------------------------------------------------------
# The skills (folders of .claude/skills, each an Agent Skills skill) that go into the app, in
# Contents/Resources/agents, and from there to an agent: `canvas install` copies each into the folder
# agents read skills from, and Claude Code gets them as a plugin of the marketplace that folder is
# (it may keep a versioned copy: the build id is the plugin's version). Adding a skill to this list is shipping it. A skill
# listed that isn't there stops the build.
AGENT_SKILLS=(canvas canvas-digest canvas-github canvas-ingest canvas-pr)
# What stays out of the copy, as paths in .claude/skills: tests. (Dotfiles and Python's caches always do, but for
# canvas-ingest/examples/*/.canvas: an example repository keeps its settings and lens there, as every repository does.)
AGENT_SKILL_LEFT_OUT=(canvas-digest/tool/test)
# The marketplace's name and its one plugin's (Claude Code names a skill of the plugin canvas:<skill>,
# so none hides a project's own skill of the same name).
AGENTS_MARKETPLACE=infinite-canvas
AGENTS_PLUGIN=canvas

# Which build this is: the git commit, and, when the tree has changes, a short hash of them: what git
# status says, the diff against the commit, and the contents of the files git doesn't track (and
# doesn't ignore). The app says it (`canvas status`) and the skills carry it, as the plugin's version,
# so a copy of the skills left behind by an update can be told from the app's. git runs without
# optional locks, so a build doesn't make another git command wait (or fail) for the index.
build_id() {
    local commit changes file
    commit=$(git --no-optional-locks rev-parse --short=12 HEAD 2> /dev/null) || { print unknown; return }
    changes=$(git --no-optional-locks status --porcelain 2> /dev/null)
    if [[ -z $changes ]]; then
        print -r -- $commit
    else
        print -r -- "$commit-dirty-$({
            print -r -- $changes
            git --no-optional-locks diff HEAD 2> /dev/null
            git --no-optional-locks ls-files -o --exclude-standard -z 2> /dev/null | while IFS= read -r -d '' file; do
                print -r -- "untracked $file"
                if [[ -L $file ]]; then readlink -- $file; elif [[ -f $file ]]; then shasum -- $file | cut -d' ' -f1; fi
            done
        } | shasum | cut -c1-8)"
    fi
}

# Puts the folder the app carries for agents in $1 (made, or emptied if it is an agents folder this
# build made: the infinite-canvas marketplace, and a build-id at its root; any other folder with
# anything in it is refused, a marketplace of someone's own among them), for build $2.
assemble_agents() {
    local dest=$1 id=$2 skill left
    for skill in $AGENT_SKILLS; do
        [[ -f .claude/skills/$skill/SKILL.md ]] ||
            die "agents: $skill is listed in AGENT_SKILLS (build.sh), and .claude/skills/$skill/SKILL.md isn't there"
    done
    if [[ -e $dest ]]; then
        [[ -d $dest ]] || die "agents: $dest is not a folder"
        [[ -z "$(ls -A -- $dest)" || ( -f $dest/build-id && -f $dest/.claude-plugin/marketplace.json &&
            -n "$(grep -E "\"name\": *\"$AGENTS_MARKETPLACE\"" $dest/.claude-plugin/marketplace.json)" ) ]] ||
            die "agents: $dest has files in it and is not an agents folder (the $AGENTS_MARKETPLACE marketplace with a build-id) that this build made, so it is not emptied"
        rm -rf -- "${dest:?}"/*(DN)
    fi
    mkdir -p $dest/$AGENTS_PLUGIN/skills $dest/.claude-plugin $dest/$AGENTS_PLUGIN/.claude-plugin
    for skill in $AGENT_SKILLS; do
        cp -R .claude/skills/$skill $dest/$AGENTS_PLUGIN/skills/$skill
        for left in $AGENT_SKILL_LEFT_OUT; do
            [[ $left == $skill/* ]] && rm -rf -- "${dest:?}/$AGENTS_PLUGIN/skills/$left"
        done
    done
    local examples="$dest/$AGENTS_PLUGIN/skills/canvas-ingest/examples"   # find's -path: * crosses folders, so the deeper one is named too
    find $dest/$AGENTS_PLUGIN/skills -mindepth 1 \( -name '.*' ! \( -path "$examples/*/.canvas" ! -path "$examples/*/*/.canvas" \) -o -name __pycache__ -o -name '*.pyc' \) -prune -exec rm -rf {} +
    for skill in $AGENT_SKILLS; do print -r -- $id > $dest/$AGENTS_PLUGIN/skills/$skill/build-id; done
    print -r -- $id > $dest/build-id
    cat > $dest/.claude-plugin/marketplace.json <<JSON
{
  "name": "$AGENTS_MARKETPLACE",
  "owner": {
    "name": "Infinite Canvas"
  },
  "metadata": {
    "description": "The skills that come with Infinite Canvas, for agents that work with it through its command line"
  },
  "plugins": [
    {
      "name": "$AGENTS_PLUGIN",
      "source": "./$AGENTS_PLUGIN",
      "version": "$id",
      "description": "Skills for working with Infinite Canvas through its command line: ${(j:, :)AGENT_SKILLS}"
    }
  ]
}
JSON
    cat > $dest/$AGENTS_PLUGIN/.claude-plugin/plugin.json <<JSON
{
  "name": "$AGENTS_PLUGIN",
  "version": "$id",
  "description": "Skills for working with Infinite Canvas through its command line, canvas.",
  "author": {
    "name": "Infinite Canvas"
  }
}
JSON
}

if [[ ${1:-} == agents ]]; then
    (( $# == 2 )) || die "usage: build.sh agents DIR"
    [[ -n $2 ]] || die "agents: DIR is empty, which names no folder"
    [[ ${2:A} != / ]] || die "agents: DIR is /, which is not a folder to put the skills in"
    assemble_agents "${2:A}" "$(build_id)"
    print "agents: ${(j:, :)AGENT_SKILLS} in $2 (build $(<$2/build-id))"
    exit 0
fi

# The rules a line of text can show broken, before anything slower: the audit reads a changed module again.
# Only where this folder is a checkout (and not a folder inside another's), as the lint asks git for the files.
case ${1:-app} in
graph|dot|api|list) ;;
*)
    checkout=$(git rev-parse --show-toplevel 2> /dev/null) || checkout=""
    if [[ -n $checkout && ${checkout:A} == "${PWD:A}" ]]; then
        python3 scripts/lint.py --quiet || die "lint failed (python3 scripts/lint.py runs it alone)"
    fi ;;
esac

# Which layers each layer may depend on (Package.swift's header says the same in prose). Three rungs,
# each importing its own and those below it: core, platform (what every shape gets, whatever its
# kind) and product (the verticals, which nothing imports: no layer but test lists it); between two
# modules of the platform the roles below hold which way an edge goes, and within a role the no-cycle
# check. Tests and their support say what kind of target a line is, not where it sits.
typeset -A MAY_USE=(
    core        "core"
    platform    "core platform"
    product     "core platform"
    testsupport "core testsupport"
    test        "core platform product testsupport"
)
# A platform module's role, the word after its layer (`// layer: platform trait`): what kind of module it
# is, and which platform modules it may use, those of its own role and of the roles below it. Package.swift's header
# defines them. Top to bottom they are action, agent, trait, engine and surface, but that no role lists
# action (only a product uses one) and that engines and surfaces list each other. The other two roles
# are layers' own: a product is a vertical, and a core module is Core.
ROLE_LAYER=platform
typeset -A ROLE_MAY_USE=(
    action  "agent trait engine surface"
    agent   "agent trait engine surface"
    trait   "trait engine surface"
    engine  "engine surface"
    surface "surface engine"
)
ROLES="action, agent, trait, engine or surface"
# The core's private modules (`// layer: core private`): the window and the programs, which only
# another private module and tests may import. They are the core's own, below every plugin, and no
# plugin reaches them.
PRIVATE_LAYER=core
# A module's layer as its line writes it: `core private` for one of those, `platform trait` for a trait.
layer_tag() { print -rn -- "$LAYER[$1]${PRIVATE[$1]:+ private}${ROLE[$1]:+ $ROLE[$1]}" }
# The layers whose targets are executables; the core holds both (the programs are its private
# modules), and every other is libraries.
typeset -A EXECUTABLE_LAYER=(test 1)
typeset -A MIXED_LAYER=(core 1)
# The layers whose targets may be the product, or the tests of it: a line that ends `+ shipped`,
# which links every module the list of what ships names (Package.swift's table, read below). A
# private module may too: the app and its extension are.
typeset -A SHIPPING_LAYER=(test 1 testsupport 1)
# The layers a listed plugin's module is in.
typeset -A PLUGIN_LAYER=(platform 1 product 1)
# Four modules named, for rules that hold of them alone: the app (what `./build.sh` builds); the
# wire, what the app and its command line say to each other, which imports nothing; the command
# line, which imports only the wire, so `canvas` builds without the app; and the window, the one
# private module that may import the editor's host API (@_spi(Host)), as the core's others, test
# support and tests may.
APP_MODULE=InfiniteCanvas
WIRE_MODULE=CanvasRPC
CLI_MODULE=CanvasCLI
WINDOW_MODULE=CanvasUI
# What the command line's executable is called once it's built: in the app's bundle, at
# Contents/Helpers/canvas, and build/canvas, a link to it.
CLI_NAME=canvas
# Public types that would shadow a module (`Observation` breaks @Observable's expansion), or
# Swift's `Task` or `Span`: a public `Task` would shadow it in every module that imports the
# declaring one.
RESERVED_TYPE_NAMES=(Observation Foundation AppKit SwiftUI CoreGraphics Swift Task Span)

# An SDK the compiler accepts: SDKROOT if set, else the newest installed one that type-checks
# (`xcrun --show-sdk-path` picks MacOSX27.0.sdk here, which swiftc 6.3 rejects). The choice is
# cached in build/.sdk; delete it (or build/) after changing toolchains.
pick_sdk() {
    [[ -n ${SDKROOT:-} ]] && { print -r -- $SDKROOT; return }
    [[ -f build/.sdk && -d "$(<build/.sdk)" ]] && { print -r -- "$(<build/.sdk)"; return }
    local tmp=$(mktemp -d -t sdkprobe) xcrun_sdk=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)
    typeset -aU candidates=(${xcrun_sdk:+${xcrun_sdk:A}} /Library/Developer/CommandLineTools/SDKs/MacOSX[0-9]*.sdk(N-nOn:A))
    print 'let x = 1' > $tmp/probe.swift
    for candidate in $candidates; do
        if swiftc -sdk $candidate -typecheck $tmp/probe.swift 2>/dev/null; then
            rm -rf -- "${tmp:?}"; mkdir -p build; print -r -- $candidate > build/.sdk; print -r -- $candidate; return
        fi
    done
    rm -rf -- "${tmp:?}"; die "no installed SDK works with $(swiftc --version 2>&1 | head -1); set SDKROOT"
}

# Package.swift as it is before it's read: an audit's pass is kept by this, so an edit saved while
# this script runs is audited the next time.
MANIFEST_READ=$(stat -f '%Fm %z %N' -- Package.swift)

# --- 1. Read the manifest's target table --------------------------------------------------------
typeset -a NAMES
typeset -A DEPS KIND DIR LAYER ROLE PATH_ARG SUBJECT PRIVATE
# A target's dependencies as its line writes them (LITERAL), and whether it ends `+ shipped`
# (SHIPS): its DEPS are then those and every module the list names.
typeset -A LITERAL SHIPS
# What ships (`let ships = [` ... `]`): each plugin as Module.Type, in order, and where it's written.
typeset -a SHIPPED_PLUGINS=()
typeset -A SHIPPED_AT
integer lineno=0 in_ships=0 ships_read=0
# The parts of a module (`let parts: ... = [` ... `]`): the modules that have them (PARTED), each one's
# parts in the order written (PARTS), what a part, as Module/Part, uses (PART_USES), and where it's
# written.
typeset -a PARTED=()
typeset -A PARTS PART_USES PART_AT
integer in_parts=0 parts_read=0
PARTS_OPEN='let parts: KeyValuePairs<String, [String]> = ['
PARTS_ROW_RE='^[[:space:]]*"([A-Za-z][A-Za-z0-9]*)/([A-Za-z][A-Za-z0-9]*)": \[(("[A-Za-z][A-Za-z0-9]*"(, "[A-Za-z][A-Za-z0-9]*")*)?)\],[[:space:]]*$'
TARGET_RE='^[[:space:]]*\.(target|executableTarget)\(name: "([A-Za-z][A-Za-z0-9]*)", dependencies: \[(("[A-Za-z][A-Za-z0-9]*"(, "[A-Za-z][A-Za-z0-9]*")*)?)\]( \+ shipped)?(, path: "([^"]+)")?\),[[:space:]]*// layer: ([a-z]+)( private)?( [a-z]+)?( of ([A-Za-z][A-Za-z0-9]*))?[[:space:]]*$'
SHIPS_ROW_RE='^[[:space:]]*("[A-Za-z][A-Za-z0-9]*\.[A-Za-z][A-Za-z0-9]*",[[:space:]]*)+$'
while IFS= read -r line || [[ -n $line ]]; do
    lineno+=1
    [[ $line =~ '^[[:space:]]*//' ]] && continue
    if (( in_ships )); then
        if [[ $line == ']' ]]; then
            in_ships=0
        elif [[ $line =~ $SHIPS_ROW_RE ]]; then
            for plugin in ${=${line//[\",]/ }}; do
                (( ${+SHIPPED_AT[$plugin]} )) && die "Package.swift:$lineno: $plugin ships twice (also on line $SHIPPED_AT[$plugin])"
                SHIPPED_PLUGINS+=$plugin
                SHIPPED_AT[$plugin]=$lineno
            done
        elif [[ -n ${line//[[:space:]]/} ]]; then
            die "Package.swift:$lineno: a line of what ships is plugins as \"Module.Type\", each followed by a comma, or a comment on its own:\n    $line"
        fi
    elif (( in_parts )); then
        if [[ $line == ']' ]]; then
            in_parts=0
        elif [[ $line =~ $PARTS_ROW_RE ]]; then
            module=$match[1] part=$match[2]
            (( ${+PART_AT[$module/$part]} )) && die "Package.swift:$lineno: $module/$part is a part twice (also on line $PART_AT[$module/$part])"
            PART_USES[$module/$part]=${${match[3]//\"/}//,/}
            PART_AT[$module/$part]=$lineno
            (( ${+PARTS[$module]} )) || PARTED+=$module
            PARTS[$module]="${PARTS[$module]:+$PARTS[$module] }$part"
        elif [[ -n ${line//[[:space:]]/} ]]; then
            die "Package.swift:$lineno: a line of the parts is \"Module/Part\": [\"A\", \"B\"], the parts of that module it uses, or a comment on its own:\n    $line"
        fi
    elif [[ $line == 'let ships = [' ]]; then
        (( ships_read )) && die "Package.swift:$lineno: what ships is written once"
        in_ships=1 ships_read=1
    elif [[ $line == "$PARTS_OPEN" ]]; then
        (( parts_read )) && die "Package.swift:$lineno: the parts are written once"
        in_parts=1 parts_read=1
    elif [[ $line =~ $TARGET_RE ]]; then
        name=$match[2]
        (( ${+DEPS[$name]} )) && die "Package.swift:$lineno: $name is declared twice"
        NAMES+=$name
        KIND[$name]=$match[1]
        LITERAL[$name]=${${match[3]//\"/}//,/}
        [[ -n $match[6] ]] && SHIPS[$name]=1
        PATH_ARG[$name]=$match[8]
        DIR[$name]=${match[8]:-Sources/$name}
        LAYER[$name]=$match[9]
        [[ -n $match[10] ]] && PRIVATE[$name]=1
        [[ -n $match[11] ]] && ROLE[$name]=${match[11]# }
        [[ -n $match[13] ]] && SUBJECT[$name]=$match[13]
        DEPS[$name]=$LITERAL[$name]
        (( ${+MAY_USE[$LAYER[$name]]} )) || die "Package.swift:$lineno: unknown layer '$LAYER[$name]' (layers: ${(k)MAY_USE})"
        (( ! ${+PRIVATE[$name]} )) || [[ $LAYER[$name] == $PRIVATE_LAYER ]] ||
            die "Package.swift:$lineno: $name is $LAYER[$name] private, but only the core has private modules"
        if [[ $LAYER[$name] == $ROLE_LAYER ]]; then
            (( ${+ROLE[$name]} )) || die "Package.swift:$lineno: $name says no role: // layer: $ROLE_LAYER <role>, one of $ROLES (the file's header defines them)"
            (( ${+ROLE_MAY_USE[$ROLE[$name]]} )) || die "Package.swift:$lineno: $name: unknown role '$ROLE[$name]' (a role is $ROLES)"
        elif (( ${+ROLE[$name]} )); then
            die "Package.swift:$lineno: $name is // layer: $LAYER[$name] $ROLE[$name], but only a $ROLE_LAYER line says a role"
        fi
    elif [[ $line =~ '\.[A-Za-z]+\([[:space:]]*name:' || $line == *[Tt]arget\(* ]]; then
        die "Package.swift:$lineno: this target doesn't match the one-line form at the top of the file:\n    $line"
    elif [[ $line == *'ships = '* ]]; then
        die "Package.swift:$lineno: what ships opens with exactly \`let ships = [\`, on a line of its own:\n    $line"
    elif [[ $line == 'let parts'* ]]; then
        die "Package.swift:$lineno: the parts open with exactly \`$PARTS_OPEN\`, on a line of its own:\n    $line"
    fi
done < Package.swift
(( ${#NAMES} )) || die "no targets in Package.swift"
(( in_ships )) && die "Package.swift: what ships never closes (a line that is only \`]\`)"
(( in_parts )) && die "Package.swift: the parts never close (a line that is only \`]\`)"
(( ${#SHIPPED_PLUGINS} )) || die "Package.swift lists no plugin that ships (\`let ships = [\` ... \`]\`, before the targets)"

# The modules the list names, once each, in its order: what `+ shipped` links.
typeset -aU SHIPPED_MODULES=()
for plugin in $SHIPPED_PLUGINS; do
    module=${plugin%%.*}
    (( ${+DEPS[$module]} )) || die "Package.swift:$SHIPPED_AT[$plugin]: $plugin ships, but there's no module $module"
    (( ${+PLUGIN_LAYER[$LAYER[$module]]} )) || die "Package.swift:$SHIPPED_AT[$plugin]: $plugin ships, but $module is a $LAYER[$module] module: a plugin's is platform or product"
    SHIPPED_MODULES+=$module
done
for name in $NAMES; do
    (( ${+SHIPS[$name]} )) || continue
    (( ${+SHIPPING_LAYER[$LAYER[$name]]} || ${+PRIVATE[$name]} )) || die "$name ($LAYER[$name]) can't say + shipped: only the app, its extension, and the tests of what ships and their support are made of the list"
    for dep in ${=LITERAL[$name]}; do
        (( ${SHIPPED_MODULES[(Ie)$dep]} )) && die "$name lists $dep, which + shipped already links: leave it out of the line"
    done
    DEPS[$name]="${LITERAL[$name]:+$LITERAL[$name] }${SHIPPED_MODULES[*]}"
done
# What depends on a library made of the list is made of it too, and says so.
for name in $NAMES; do
    for dep in ${=LITERAL[$name]}; do
        (( ${+SHIPS[$dep]} && ! ${+SHIPS[$name]} )) && die "$name depends on $dep, which is made of what ships (+ shipped), so its line ends + shipped too"
    done
done
# The list as text, a plugin a line: what the product's executables carry (below: SHIPPED_TEXTS).
SHIPPED_LIST=build/shipped/plugins.txt
mkdir -p ${SHIPPED_LIST:h}
[[ -f $SHIPPED_LIST && "$(<$SHIPPED_LIST)" == "${(F)SHIPPED_PLUGINS}" ]] || print -rl -- $SHIPPED_PLUGINS > $SHIPPED_LIST

# --- 2. Check each target's place, layer and dependencies ----------------------------------------
for name in $NAMES; do
    layer=$LAYER[$name]
    if [[ $layer == test* ]]; then
        [[ $DIR[$name] == Tests/$name ]] || die "$name: $layer targets live in Tests/$name (path: \"Tests/$name\")"
    else
        [[ $DIR[$name] == (Sources|Examples)/$name ]] || die "$name: $layer targets live in Sources/$name or Examples/$name"
    fi
    if [[ ! -d $DIR[$name] ]]; then
        [[ -d Examples/$name ]] && die "$name lives in Examples/$name, so its line needs path: \"Examples/$name\""
        die "$name: no directory $DIR[$name]"
    fi
    srcs=($DIR[$name]/**/*.swift(N))
    (( ${#srcs} )) || die "$name has no Swift sources in $DIR[$name]"
    if (( ${+EXECUTABLE_LAYER[$layer]} )); then
        [[ $KIND[$name] == executableTarget ]] || die "$name: layer $layer must be an .executableTarget"
    elif (( ! ${+MIXED_LAYER[$layer]} )); then
        [[ $KIND[$name] == target ]] || die "$name: layer $layer must be a .target"
    elif [[ $KIND[$name] == executableTarget ]]; then
        (( ${+PRIVATE[$name]} )) || die "$name: an executable on the $layer is private (// layer: $layer private): nothing imports a program"
    fi
    # What its line writes: the modules + shipped adds are the list's, checked where it's read.
    typeset -a deps=(${=LITERAL[$name]})
    typeset -aU distinct=($deps)
    (( ${#deps} == ${#distinct} )) || die "$name lists a dependency twice"
    for dep in $deps; do
        (( ${+DEPS[$dep]} )) || die "$name depends on $dep, which Package.swift doesn't declare"
        [[ $dep != $name ]] || die "$name depends on itself"
        [[ $KIND[$dep] == target ]] || die "$name depends on $dep, an executable"
        (( ${${(A)=MAY_USE[$layer]}[(Ie)$LAYER[$dep]]} )) ||
            die "$name ($layer) may not depend on $dep ($LAYER[$dep]); $layer may use: $MAY_USE[$layer]"
        [[ $layer != $ROLE_LAYER || $LAYER[$dep] != $ROLE_LAYER ]] || (( ${${(A)=ROLE_MAY_USE[$ROLE[$name]]}[(Ie)$ROLE[$dep]]} )) ||
            die "$name ($(layer_tag $name)) may not depend on $dep ($(layer_tag $dep)); of the roles, $ROLE[$name] may use: $ROLE_MAY_USE[$ROLE[$name]]"
        (( ! ${+PRIVATE[$dep]} || ${+PRIVATE[$name]} )) || [[ $layer == test ]] ||
            die "$name ($layer) may not depend on $dep: it is private to the core, so only the core's other private modules and tests import it"
    done
done
for dir in {Sources,Examples,Tests}/*(/N); do
    [[ ${DIR[${dir:t}]:-} == $dir ]] || die "$dir isn't a target in Package.swift"
done
for file in {Sources,Examples,Tests}/*.swift(N); do die "$file isn't in any target's directory"; done
# The modules the rules below name, each where it must be: the app and the command line private
# executables of the core, the window a private library of it, the wire a library of the core.
for name layer kind in $APP_MODULE 'core private' executableTarget $CLI_MODULE 'core private' executableTarget $WINDOW_MODULE 'core private' target $WIRE_MODULE core target; do
    (( ${+DEPS[$name]} )) || die "Package.swift has no $name, which build.sh names (APP_MODULE, CLI_MODULE, WINDOW_MODULE, WIRE_MODULE)"
    [[ $(layer_tag $name) == $layer && $KIND[$name] == $kind ]] || die "$name is a $(layer_tag $name) $KIND[$name]; build.sh takes it for a $layer $kind"
done
# The wire imports nothing and the command line only the wire, so `canvas` builds without the app.
[[ -z $LITERAL[$WIRE_MODULE] ]] || die "$WIRE_MODULE depends on ${LITERAL[$WIRE_MODULE]// /, }: the wire imports nothing, so the command line builds without the app"
for dep in ${=LITERAL[$CLI_MODULE]}; do
    [[ $dep == $WIRE_MODULE ]] || die "$CLI_MODULE depends on $dep: the command line imports only the wire ($WIRE_MODULE), so it builds without the app"
done

# The parts of a module that has them (Package.swift's table): folders of its directory, in an order
# they could be built in. A part uses only parts written above it, so there is no cycle, and names
# all of what those use, so its line says everything it compiles with (the build type-checks it with
# exactly those: build_job's `parts`). Every folder of such a module is a part, so no source is in
# none; the sources beside the folders are the module's own, and may use every part.
for module in $PARTED; do
    (( ${+DEPS[$module]} )) || die "Package.swift:$PART_AT[$module/${PARTS[$module]%% *}]: parts of $module, which isn't a module here"
    typeset -a above=()
    for part in ${=PARTS[$module]}; do
        at=Package.swift:$PART_AT[$module/$part]
        [[ -d $DIR[$module]/$part ]] || die "$at: $module/$part is a part, but there's no folder $DIR[$module]/$part"
        srcs=($DIR[$module]/$part/**/*.swift(N))
        (( ${#srcs} )) || die "$at: $module/$part has no Swift sources in $DIR[$module]/$part"
        typeset -a uses=(${=PART_USES[$module/$part]})
        typeset -aU distinct=($uses)
        (( ${#uses} == ${#distinct} )) || die "$at: $module/$part names a part twice"
        for used in $uses; do
            (( ${above[(Ie)$used]} )) ||
                die "$at: $module/$part uses $used, which isn't a part of $module written above it (a part uses only parts above it)"
            for under in ${=PART_USES[$module/$used]}; do
                (( ${uses[(Ie)$under]} )) ||
                    die "$at: $module/$part uses $used, which uses $under, so its line names $under too (a line says all its part compiles with)"
            done
        done
        above+=$part
    done
    for dir in $DIR[$module]/*(/N); do
        (( ${above[(Ie)${dir:t}]} )) || die "$dir isn't a part of $module in Package.swift's table: every folder of a module that has parts is one"
    done
done

# --- 3. Topological order (stable, in manifest order); a cycle is printed as a path -------------
typeset -a ORDER
typeset -A PLACED
while (( ${#ORDER} < ${#NAMES} )); do
    progressed=0
    for name in $NAMES; do
        (( ${+PLACED[$name]} )) && continue
        ready=1
        for dep in ${=DEPS[$name]}; do (( ${+PLACED[$dep]} )) || { ready=0; break }; done
        (( ready )) && { ORDER+=$name; PLACED[$name]=1; progressed=1 }
    done
    if (( ! progressed )); then
        for node in $NAMES; do (( ${+PLACED[$node]} )) || break; done
        typeset -a walk=($node)
        while true; do
            for dep in ${=DEPS[$node]}; do (( ${+PLACED[$dep]} )) || { node=$dep; break }; done
            if (( ${walk[(Ie)$node]} )); then
                typeset -a cycle=(${walk[${walk[(ie)$node]},-1]} $node)
                die "dependency cycle: ${(j: -> :)cycle}"
            fi
            walk+=$node
        done
    fi
done

# Transitive dependencies: compiling needs their .swiftmodules on -I.
typeset -A CLOSURE
for name in $ORDER; do
    typeset -aU acc=()
    for dep in ${=DEPS[$name]}; do acc+=($dep ${=CLOSURE[$dep]}); done
    CLOSURE[$name]="${acc[*]}"
done
# What a module compiles against, and may name: its dependencies, all the way down. The app and its
# extension link what ships and name none of it, so theirs leaves the list's modules out: a plugin's
# types aren't on their include path at all.
typeset -A VISIBLE
for name in $ORDER; do
    VISIBLE[$name]=$CLOSURE[$name]
    (( ${+SHIPS[$name]} && ${+PRIVATE[$name]} )) || continue
    typeset -aU acc=()
    for dep in ${=LITERAL[$name]}; do acc+=($dep ${=CLOSURE[$dep]}); done
    VISIBLE[$name]="${acc[*]}"
done

# The product's text files (Shipped/*.txt): what the product says in a file, not in a module
# (--ask's prompt, whose examples name the shipped kinds, which no module knows all of), and the list
# of what ships, as text (SHIPPED_LIST, written above from Package.swift's table). Each is put in
# every executable that is the product, as a section of its text segment named for the file (`__`,
# then its name with `-` as `_`), where the core's ShippedText reads it back: no path to look under,
# and no module that holds it. A section's name is at most 16 characters, so a file's is at most 14.
SHIPPED_TEXTS=(Shipped/*.txt(N))
for shipped in $SHIPPED_TEXTS; do
    [[ ${shipped:t:r} =~ '^[a-z][a-z0-9-]{0,13}$' ]] ||
        die "$shipped: a shipped text's name is lowercase letters, digits and hyphens, at most 14 characters (it names a section of the binary)"
    [[ ${shipped:t} != ${SHIPPED_LIST:t} ]] || die "$shipped: that name is the list of what ships, which is Package.swift's table"
done
SHIPPED_TEXTS+=($SHIPPED_LIST)
# The executables that are the product: those whose lines end + shipped.
is_product() { [[ $KIND[$1] != target ]] && (( ${+SHIPS[$1]} )) }
# The executables the app carries: those whose lines say `// layer: core private of <the app>`. An
# app extension runs on its own, started by macOS, so it is bundled apart from the app (staged below).
carried() { (( ${+PRIVATE[$1]} && ${+SUBJECT[$1]} )) }

# A test target named after a module (<M>Tests) tests M on its own: it may use M, what M uses,
# and testsupport modules and the window, so that (say) SelectionTests can't lean on a shape kind. One named
# after a plugin of M rather than M (TitleQueriesTests, of Titles) says so, `// layer: test
# of M`, and is held the same way. A private executable that says `// layer: core private of A` is
# an extension that A carries, and A is the app, the one that carries one. It need not depend on A,
# since an executable can't depend on one.
for name in $NAMES; do
    if (( ${+SUBJECT[$name]} )); then
        subject=$SUBJECT[$name]
        if (( ${+PRIVATE[$name]} )) && [[ $KIND[$name] == executableTarget ]]; then
            [[ -n ${DEPS[$subject]+1} ]] || die "$name is carried by $subject, which isn't a module here"
            [[ $subject == $APP_MODULE ]] ||
                die "$name is carried by $subject, but only the app ($APP_MODULE) carries an extension"
            continue
        fi
        [[ $LAYER[$name] == test ]] || die "$name ($(layer_tag $name)) can't say 'of': only a test says what it tests (// layer: test of <module>), and only an extension what carries it (// layer: core private of <the app>)"
        [[ -n ${DEPS[$subject]+1} ]] || die "$name tests $subject, which isn't a module here"
        [[ $LAYER[$subject] != test* ]] || die "$name tests $subject, a $LAYER[$subject] target: a test is of a module"
        [[ -n ${DEPS[${name%Tests}]+1} ]] && die "$name is named after ${name%Tests}, so it tests that: drop 'of $subject'"
        (( ${${(A)=DEPS[$name]}[(Ie)$subject]} )) || die "$name tests $subject, so it depends on $subject"
    else
        subject=${name%Tests}
        [[ $LAYER[$name] == test && $subject != $name && -n ${DEPS[$subject]+1} ]] || continue
    fi
    for dep in ${=DEPS[$name]}; do
        [[ $dep == $subject || $LAYER[$dep] == testsupport || $dep == $WINDOW_MODULE ]] && continue
        (( ${${(A)=CLOSURE[$subject]}[(Ie)$dep]} )) ||
            die "$name tests $subject, so it may use only $subject, $subject's dependencies, testsupport modules and the window ($WINDOW_MODULE); not $dep"
    done
done

# --- 4. SwiftPM must read the same graph ---------------------------------------------------------
# Package.swift is Swift, so code below the targets (or a target inside /* */) could give SwiftPM
# and Xcode a different graph than the table above. Evaluate it the way SwiftPM does, and require
# the same targets, kinds, paths and dependencies. Cached by the file's content.
check_manifest() {
    local cache=build/manifest
    if ! cmp -s Package.swift $cache/Package.swift || [[ ! -s $cache/package.json ]]; then
        local api=${$(xcrun --find swiftc 2>/dev/null):h:h}/lib/swift/pm/ManifestAPI
        [[ -d $api ]] || api=/Library/Developer/CommandLineTools/usr/lib/swift/pm/ManifestAPI
        [[ -d $api ]] || die "can't find SwiftPM's ManifestAPI, so can't check Package.swift"
        [[ "$(head -1 Package.swift)" =~ '^// swift-tools-version: *([0-9.]+)' ]] || die "Package.swift doesn't start with its swift-tools-version"
        rm -rf -- $cache; mkdir -p $cache
        swiftc -sdk $(pick_sdk) -I $api -L $api -lPackageDescription -Xlinker -rpath -Xlinker $api \
            -package-description-version $match[1] -swift-version 6 Package.swift -o $cache/manifest ||
            die "Package.swift isn't a valid SwiftPM manifest"
        $cache/manifest -fileno 1 > $cache/package.json || die "Package.swift failed when run as SwiftPM runs it"
        cp Package.swift $cache/Package.swift
    fi
    (( ${+commands[jq]} )) || die "reading SwiftPM's evaluation of Package.swift needs jq"
    local table=$(for name in $NAMES; do
        print -r -- $name ${${KIND[$name]/executableTarget/executable}/target/regular} ${PATH_ARG[$name]:-default} ${=DEPS[$name]}
    done)
    # One line per target, as above; any other dependency form or target setting is printed whole.
    local swiftpm=$(jq -r '
        (.package.dependencies[] | "package dependency: \(tojson)"),
        (.package.targets[] |
            [.name, (.type | keys[0]), (.path // "default")]
            + [.dependencies[] | if ((.byName // {}) | keys) == ["name"] then .byName.name else tojson end]
            + [del(.name, .type, .path, .dependencies, .packageAccess, .swiftSettings)
               | with_entries(select(.value != null and .value != [])) | select(length > 0) | tojson]
            | join(" "))' $cache/package.json)
    [[ $table == "$swiftpm" ]] ||
        die "Package.swift, as SwiftPM evaluates it, isn't the one-line table build.sh reads:\n$(diff <(print -r -- $table) <(print -r -- $swiftpm) | grep '^[<>]' | sed 's/^</  table: /; s/^>/  SwiftPM:/')"
}
check_manifest

# --- 5. Audit the sources against the table ------------------------------------------------------
# What the checks read of each module (its imports, and its code without comments) is kept in
# build/audit, and read again only for a module whose sources changed, or when this script or the
# compiler did. A pass is kept too, by every input's name, size and mtime, so auditing what already
# passed costs one stat.
AUDIT=$(mktemp -d -t build-audit)
# However this script ends (an error, ^C, a TERM), what it started stops with it, compilers too, so
# nothing goes on writing into build/ after it. (zsh runs the EXIT trap on a signal only if the
# signal is trapped too.)
typeset -A READING RUNNING  # the audit's reads, and the build's jobs, running: their processes
stop_tree() {  # a process and every process under it
    local child
    for child in ${(f)"$(pgrep -P $1)"}; do [[ -n $child ]] && stop_tree $child; done
    kill -TERM $1
}
stop_all() {
    setopt local_options no_err_exit no_unset
    local pid
    for pid in ${(v)READING} ${(v)RUNNING}; do stop_tree $pid; done 2> /dev/null
    rm -rf -- "$AUDIT"
}
trap stop_all EXIT
trap 'exit 130' INT; trap 'exit 143' TERM; trap 'exit 129' HUP
AUDITED=build/audit
COMPILER=(${(f)"$(swiftc --version 2>&1)"})
SOURCES=(); for name in $NAMES; do SOURCES+=($DIR[$name]/**/*.swift(N)); done
READ_BY="$COMPILER[1]"$'\n'"$(stat -f '%Fm %z %N' -- $SELF)"
typeset -A READS            # each module's sources, as stat prints them
for line in ${(f)"$(stat -f '%Fm %z %N' -- $SOURCES)"}; do
    file=${line#* * }
    READS[${${file#*/}%%/*}]+=$'\n'$line
done
PASSED="$READ_BY"$'\n'"$MANIFEST_READ"
for name in $NAMES; do PASSED+=$'\n'"$name$READS[$name]"; done

# JSON Schema's keywords (draft 2020-12, less those that start with `$`), which schemas write as members'
# names wherever they're built or read.
SCHEMA_KEYWORDS='(prefixItems|items|contains|additionalProperties|properties|patternProperties|dependentSchemas|propertyNames|if|then|else|allOf|anyOf|oneOf|not|unevaluatedItems|unevaluatedProperties|type|const|enum|multipleOf|maximum|exclusiveMaximum|minimum|exclusiveMinimum|maxLength|minLength|pattern|maxItems|minItems|uniqueItems|maxContains|minContains|maxProperties|minProperties|required|dependentRequired|title|description|default|deprecated|readOnly|writeOnly|examples|format|contentEncoding|contentMediaType|contentSchema)'

# Every source line of the files given with its comments removed, as `file:line:code`. The checks
# below read this, so a comment can neither trip them nor satisfy them. The same pass lists imports
# inside #if, in the file $1.
strip_comments() {
    awk -v conditional=$1 '
        FNR == 1 { nested = 0; depth = 0 }
        # A line with no comment on it is all code (most are), and only one that says #if, #endif or import needs its strings told apart.
        !nested && !index($0, "//") && !index($0, "/*") && (!index($0, "\"") || !/#if|#endif|import/) {
            print FILENAME ":" FNR ":" $0
            if (/^[ \t]*#if/) depth++
            else if (/^[ \t]*#endif/) depth--
            else if (depth > 0 && /(^|[^A-Za-z0-9_])import([^A-Za-z0-9_]|$)/) print FILENAME ":" FNR ":" $0 > conditional
            next
        }
        {
            code = ""; bare = ""; quoted = 0          # bare: code without string contents
            for (i = 1; i <= length($0); i++) {
                c = substr($0, i, 1); two = substr($0, i, 2)
                if (nested) {                         # inside /* */, which nests in Swift
                    if (two == "*/") { nested--; i++ } else if (two == "/*") { nested++; i++ }
                    continue
                }
                if (quoted) {
                    code = code c
                    if (c == "\\") { i++; code = code substr($0, i, 1) } else if (c == "\"") quoted = 0
                    continue
                }
                if (two == "//") break
                if (two == "/*") { nested = 1; i++; continue }
                if (c == "\"") quoted = 1
                code = code c; bare = bare c
            }
            print FILENAME ":" FNR ":" code
            if (bare ~ /^[ \t]*#if/) depth++
            else if (bare ~ /^[ \t]*#endif/) depth--
            else if (depth > 0 && bare ~ /(^|[^A-Za-z0-9_])import([^A-Za-z0-9_]|$)/) print FILENAME ":" FNR ":" $0 > conditional
        }' "${@:2}"
}

# Where the id check looks for uses (see Ids, below), from `file:line:code` lines on standard input.
# Not uses: symbols' and a kind's own properties' names. Then, for JSON members named by a schema
# keyword, the colons that can't follow a member's name become semicolons: all of a `case`'s, on its
# line and on the lines its pattern list (ending in a comma) or `where` goes on to, and those of a
# line after one ending in a ternary's `?`; and a ternary's on its own line. Last, a subscript's key,
# and a key before a colon where a member's name can start: the start of a line or of a raw string's
# JSON (`#"`), or after a `[`, a `{` or a comma.
id_uses() {
    sed -E -e 's/(^|[^A-Za-z0-9_])(systemImage|systemName|systemSymbolName|named):[[:space:]]*"[^"]*"/\1\2: ""/g' \
           -e 's/(^|[^A-Za-z0-9_])Property\([[:space:]]*"[^"]*"/\1Property(""/g' \
           -e 's/(^[^:]*:[0-9]+:[[:space:]]*|[[,(=][[:space:]]*)\.(rename|remove|change|fill|handOver)\([[:space:]]*"[^"]*"(,[[:space:]]*to:[[:space:]]*"[^"]*")?/\1.\2(/g' |
    awk '{
        split($0, part, ":"); prefix = part[1] ":" part[2] ":"; code = substr($0, length(prefix) + 1)
        line = code; sub(/^[ \t]+/, "", line); sub(/[ \t]+$/, "", line)
        isCase = code ~ /(^[ \t]*|[{};][ \t]*|[^A-Za-z0-9_](if|guard|while|for)[ \t]+)case([^A-Za-z0-9_]|$)/
        goesOn = part[1] == file && (last == "?" || (inCase && (last == "," || line ~ /^where([^A-Za-z0-9_]|$)/)))
        if (isCase || goesOn || line ~ /^where([^A-Za-z0-9_]|$)/) gsub(/:/, ";", code)
        inCase = isCase || (goesOn && inCase)
        file = part[1]; last = substr(line, length(line), 1)
        print prefix code
    }' |
    sed -E -e 's/(\?[[:space:]]*"[^"]*"[[:space:]]*):/\1;/g' \
           -e "s/([]A-Za-z0-9_)?!])\\[\"$SCHEMA_KEYWORDS\"\\]/\\1[\"\"]/g" \
           -e "s/(^[^:]*:[0-9]+:[[:space:]]*|[[{,][[:space:]]*|#\")\"$SCHEMA_KEYWORDS\"[[:space:]]*:/\\1\"\":/g"
}

# What the checks read of module $1, into build/audit/modules/$1.*: its imports, as the compiler
# parses them (a grep misses `import A; import B`, `@_spi(S) import B`, `import /* x */ B`, an import
# split over two lines, backticks...; this is parse-only, no SDK, no -I, so it's quick), its code
# without comments, the imports inside #if, and where the id check looks for uses.
read_module() {
    local name=$1 read=$AUDITED/modules/$1 srcs=($DIR[$1]/**/*.swift(N))
    rm -f -- $read.*(N)
    swiftc -emit-imported-modules $srcs -o $read.imports 2> $read.errors || return 1
    strip_comments $read.conditional $srcs > $read.code || return 1
    id_uses < $read.code > $read.uses || return 1
    print -r -- "$READ_BY$READS[$name]" > $read.read
}

# Prints `file:line` of a `file:line:code` line.
at() { print -r -- "${1%%:*}:${${1#*:}%%:*}" }
# The lines of $CODE that match the extended regex $1. The words after it: a line that matches holds one of them, so only the lines that
# do are tried (grep takes seconds over all the code for a regex that lists every module, and a tenth of one for a few words).
matching() {
    local word words=()
    for word in "${@:2}"; do words+=(-e $word); done
    if (( ${#words} )); then grep -F $words -- $CODE | grep -E -- $1 || true; else grep -E -- $1 $CODE || true; fi
}

audit_sources() {
    typeset -aU problems=()     # unique: two checks may report the same line

    # Read the modules that changed since they were last read, all at once.
    mkdir -p $AUDITED/modules
    for name in $NAMES; do
        [[ -f $AUDITED/modules/$name.read && "$(<$AUDITED/modules/$name.read)" == "$READ_BY$READS[$name]" ]] && continue
        read_module $name &
        READING[$name]="$!"
    done
    typeset -a unparsed=()
    for name in ${(k)READING}; do wait $READING[$name] || unparsed+=$name; done
    READING=(); unparsed=(${NAMES:*unparsed})
    (( ${#unparsed} )) && die "${(j:, :)unparsed} doesn't parse:\n$(cat $AUDITED/modules/${^unparsed}.errors)"
    CODE=$AUDIT/code
    cat -- $AUDITED/modules/${^NAMES}.code > $CODE

    # The compiler's parse has no -I and no -D, so every import must be unconditional, and nothing
    # may ask whether a project module is on the include path.
    for hit in ${(f)"$(cat -- $AUDITED/modules/${^NAMES}.conditional(N) /dev/null)"}; do
        problems+="$hit  <- an import inside #if; imports must not depend on the build"
    done
    for hit in ${(f)"$(matching "canImport\([[:space:]]*(${(j:|:)NAMES})([^A-Za-z0-9_]|\$)" canImport)"}; do
        problems+="$hit  <- canImport of a project module; depend on it in Package.swift instead"
    done
    for hit in ${(f)"$(matching '@(_exported|_implementationOnly|testable)([^A-Za-z0-9_]|$)' @_exported @_implementationOnly @testable)"}; do
        problems+="$hit  <- this attribute hides or bends a dependency edge; use a plain import"
    done

    # Imports must be exactly the declared dependencies: none missing, none extra.
    import_site() {  # "file:line: " of module $1's import of $2 (or of a line that starts with $2)
        local hits=(${(f)"$(matching "^$DIR[$1]/[^:]*:[0-9]+:((.*[^A-Za-z0-9_])?import([^A-Za-z0-9_].*)?[^A-Za-z0-9_]|[[:space:]\`]*)$2([^A-Za-z0-9_]|\$)")"})
        (( ${#hits} )) || return 0
        print -rn -- "$(at $hits[1]): "
    }
    # What + shipped adds to a line is linked, not imported: the app and its extension import none
    # of it (they name no plugin), and the tests of what ships, and their support, import the modules
    # they call and no more need be said.
    for name in $ORDER; do
        typeset -aU used=()
        for imported in ${(f)"$(<$AUDITED/modules/$name.imports)"}; do
            (( ${+DEPS[$imported]} )) || continue                      # a system module
            used+=$imported
            if (( ${${(A)=LITERAL[$name]}[(Ie)$imported]} )); then
                continue
            elif (( ${+SHIPS[$name]} && ${SHIPPED_MODULES[(Ie)$imported]} )); then
                (( ${+PRIVATE[$name]} )) &&
                    problems+="$(import_site $name $imported)$name imports $imported, a module of what ships: a private module of the core names no plugin (what it takes of one comes through the registry)"
            else
                problems+="$(import_site $name $imported)$name imports $imported, but Package.swift doesn't list it as a dependency of $name"
            fi
        done
        for dep in ${=LITERAL[$name]}; do
            (( ${used[(Ie)$dep]} )) || problems+="$name lists $dep in Package.swift but never imports it"
        done
    done

    # Every plugin that ships is a public struct of its module that can be made with no arguments
    # (a ListedPlugin, or an OutwardPlugin, which is one): the core makes it by its name, so a name
    # with nothing behind it would be found only when the product starts.
    # (One read of the code for every such struct, then each plugin looked up among them.)
    typeset -A LISTED       # a struct's name: the files that declare it so
    for hit in ${(f)"$(matching '^[^:]*:[0-9]+:[[:space:]]*public[[:space:]]+struct[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[[:space:]]*:[^{]*[^A-Za-z0-9_](ListedPlugin|OutwardPlugin)([^A-Za-z0-9_]|$)' ListedPlugin OutwardPlugin)"}; do
        [[ ${hit#*:*:} =~ 'struct[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)' ]] && LISTED[$match[1]]+=" ${hit%%:*}"
    done
    for plugin in $SHIPPED_PLUGINS; do
        [[ " ${LISTED[${plugin#*.}]:-}" == *" $DIR[${plugin%%.*}]/"* ]] ||
            problems+="Package.swift:$SHIPPED_AT[$plugin]: $plugin ships, but ${plugin%%.*} declares no \`public struct ${plugin#*.}: ListedPlugin\` (a plugin made with no arguments)"
    done

    SHADOWING="${(j:|:)NAMES}|${(j:|:)RESERVED_TYPE_NAMES}"
    for hit in ${(f)"$(matching "^[^:]+:[0-9]+:[[:space:]]*(@[A-Za-z]+[[:space:]]+)*(public|open)[[:space:]]+(final[[:space:]]+)?(struct|class|enum|protocol|actor|typealias)[[:space:]]+($SHADOWING)([^A-Za-z0-9_]|\$)" public open)"}; do
        [[ $hit =~ "(struct|class|enum|protocol|actor|typealias)[[:space:]]+($SHADOWING)" ]] || continue
        [[ $match[2] == (Task|Span) ]] && what="Swift's $match[2]" || what="the module $match[2]"
        problems+="$(at $hit): a public type named $match[2] shadows $what"
    done

    # Ids: a module may write another module's ShapeKind, PluginID, ToolID, PropertyKey, ChannelID
    # (Connections') or EdgeTypeID (Topology's) as a string only if it depends on that module. The graph
    # already keeps a module from naming another's types; this keeps it from reaching that module's
    # shapes, tools, plugins, added properties, channels or edge types by string instead. A module owns
    # the ids its non-test code declares: as a static member (`static let kind: ShapeKind = "sticky-note"`,
    # `static let arrow: ToolID = "arrow"`, `static let key: PropertyKey = "title"`,
    # `static let id: ChannelID = "note-link"`, `static let id: EdgeTypeID = "mention"`) or as a
    # plugin's `id` (`var id: PluginID { "sticky-notes" }`). Test fixtures' ids
    # ("box", "card") are ordinary words, so they own nothing. Any other string literal is a use,
    # except an SF Symbol or asset name (the argument of systemImage:, systemName:, systemSymbolName:
    # or named:), which only looks like one, and a kind's own property's name (`Property("title", ...)`,
    # or in a step of its history, `.rename("name", to: "title")`), which is only that kind's; nor is a JSON member named by one of JSON Schema's keywords, which ids
    # may be too (Titles' `title`): a subscript's key (`json["title"]`), or a key before a colon where
    # a member's name can start (`["title": ...]`, `, "title": ...`, `"title" : ...` beginning a line
    # of JSON text), but never in a `case`'s patterns or its `where` (on its line, or the lines a
    # pattern list or a `where` goes on to) or a ternary's (after its `?`, on its line or the next).
    # Any other member's name is a use: a module can't read another's property out of a shape's JSON
    # (`json["locked"]`) without depending on it. (`id_uses`, above, finds where uses can be.) An id
    # spelled as the core's own member every box kind has (`BoxShapeProps.frame`), as Frames' kind is,
    # can't be told from it by its spelling, and every box's props write it: it's an ordinary word, as
    # a fixture's id is, and owns nothing. So is one spelled as a board's own member that records its
    # kinds' versions (`schema`, before format 3), as Types' property is, which every board written by
    # hand in a test, and `canvas kinds --schema`'s answer, say. And one that is an English word every
    # message uses, as Types' `is` is ("a note is a", and the query engine's own "is" in its messages).
    # And one that is a word of the data any test or message may hold, as Colors' `color` is (a field
    # called color, the text "color" searched for). And one that is an English word a label says, as
    # References' plugin is spelled (a column's card's line, "references"). And one that is a word of every answer about a shape's
    # problems (`"class": "wrong"`) and of the query language's own refusals, as the kit's `class` is, and so are `state`, and GitHub's `stack`, `repository` and `asks`, words any message or test's data may hold.
    #
    # The forms a module declares an id in are written once, here: the regex below takes the id's types
    # (`id_declaration`), and the product check, after, reads the same form for ShapeKind, through
    # `declarations`.
    ORDINARY_IDS=(asks class color frame is references repository schema stack state)
    # The tests of what agents run outside the app, the skills' tools, and their support, speak those
    # tools' formats: a digest's kinds and keys and a scan's visibility, whose words are the shipped
    # kinds' and properties' ids as a file writes them. They link no plugin, so that no edit to one
    # reruns them, and the check doesn't read them, as it doesn't read the tools.
    FORMAT_TESTS=(SkillTesting SkillToolsTests)
    id_declaration() {  # a regex for a declaration of an id of one of the types $1 (alternatives, in a group)
        print -r -- '((let|var)[[:space:]]+id|static[[:space:]]+(let|var)[[:space:]]+[A-Za-z_][A-Za-z0-9_]*)[[:space:]]*(:[[:space:]]*('$1')[[:space:]]*(=|\{)|=[[:space:]]*('$1')\((rawValue:)?)[[:space:]]*"[^"\\]+"'
    }
    ID_TYPES=(ShapeKind PluginID ToolID PropertyKey ChannelID EdgeTypeID)
    ID_DECL=$(id_declaration ${(j:|:)ID_TYPES})
    KIND_DECL=$(id_declaration ShapeKind)
    declarations() {  # a line `module<TAB>file:line<TAB>text` for each declaration of regex $1, of one of the types ${@:2}, in a non-test module
        local hit rest owner
        for hit in ${(f)"$(matching $1 "${@:2}")"}; do
            owner=${${hit#*/}%%/*}                  # Sources/Canvas/Model/Identity.swift:3:... -> Canvas
            [[ $LAYER[$owner] == test* ]] && continue
            rest=${hit#*:*:}
            while [[ $rest =~ $1 ]]; do
                print -r -- "$owner"$'\t'"$(at $hit)"$'\t'"$MATCH"
                rest=${rest[MEND+1,-1]}
            done
        done
    }
    typeset -A ID_OWNERS
    for decl in ${(f)"$(declarations $ID_DECL $ID_TYPES)"}; do
        fields=("${(@ps:\t:)decl}")
        id=${${fields[3]%\"}##*\"}
        (( ${ORDINARY_IDS[(Ie)$id]} )) || ID_OWNERS[$id]+=" $fields[1]"
    done
    # An id holds no quote, so a line uses it where it's what stands between two quotes next to
    # each other: one read of every line, each piece between quotes looked up. (An id may hold a
    # space, so its line says it between tabs.)
    if (( ${#ID_OWNERS} )); then
        for id in ${(k)ID_OWNERS}; do print -r -- "id"$'\t'"$id"$'\t'"$ID_OWNERS[$id]"; done > $AUDIT/owners
        for name in $NAMES; do print -r -- "sees $name ${VISIBLE[$name]:-}"; done >> $AUDIT/owners
        problems+=(${(f)"$(cat -- $AUDITED/modules/${^${NAMES:|FORMAT_TESTS}}.uses | grep -F '"' | awk -v owners=$AUDIT/owners -v q="'" '
            BEGIN {
                while ((getline line < owners) > 0) {
                    if (substr(line, 1, 3) == "id\t") { split(line, f, "\t"); owned[f[2]] = f[3] }
                    else { n = split(line, f, " "); for (i = 3; i <= n; i++) seen[f[2], f[i]] = 1 }
                }
            }
            {
                first = index($0, ":"); rest = substr($0, first + 1); second = index(rest, ":")
                file = substr($0, 1, first - 1); at = file ":" substr(rest, 1, second - 1)
                split(file, path, "/"); user = path[2]
                n = split(substr(rest, second + 1), piece, "\"")
                delete done
                for (k = 2; k < n; k++) {
                    id = piece[k]
                    if (!(id in owned) || (id in done)) continue
                    done[id] = 1
                    m = split(owned[id], who, " ")
                    for (i = 1; i <= m; i++)
                        if (who[i] != user && !((user, who[i]) in seen))
                            print at ": \"" id "\" is " who[i] q "s id, but " user " doesn" q "t depend on " who[i]
                }
            }')"})
    fi
    # What a product is: a vertical, a shape that holds something of its own, so it declares a
    # ShapeKind (and nothing imports it: no layer but test may). The scan reads the form above, so a
    # declaration in another form (a typealias, a macro) would be missed, which fails safe.
    typeset -A KIND_AT
    for decl in ${(f)"$(declarations $KIND_DECL ShapeKind)"}; do
        fields=("${(@ps:\t:)decl}"); : ${KIND_AT[$fields[1]]:=$fields[2]: ${${fields[3]%\"}##*\"}}
    done
    for name in $NAMES; do
        [[ $LAYER[$name] != product ]] || (( ${+KIND_AT[$name]} )) ||
            problems+="$name is a product, and a product is a vertical, a kind: $name declares no ShapeKind; what every shape gets, whatever its kind, is platform"
    done
    # The core's host API (what CanvasView calls: input, cursor, drawing) is `@_spi(Host)`. Only the
    # hosting view (the window) and tests may `@_spi(Host) import` it; the core declares it. No plugin may
    # use @_spi at all, so the host API stays out of every plugin's reach. Loading the list of what
    # ships whole, its plugins that reach outside the process (the network, the user's pasteboard) as
    # the product has them, is `@_spi(Product)`: the app's and its extension's alone, so a test can't
    # get the real model or the user's pasteboard by leaving an argument out.
    for hit in ${(f)"$(matching '@_spi[[:space:]]*\(' @_spi)"}; do
        user=${${hit#*/}%%/*}
        if [[ $hit =~ '@_spi[[:space:]]*\([[:space:]]*Product[[:space:]]*\)' ]]; then
            { [[ $LAYER[$user] == core ]] && (( ! ${+PRIVATE[$user]} )) } || [[ $user == $APP_MODULE ]] || carried $user ||
                problems+="$hit  <- only the app and its extension load what ships whole (@_spi(Product)); hand over your own plugins for the ones that reach outside the process: ShippedList.plugins(supplying:)"
            # What loads the list is made of it: without + shipped it would link no plugin and carry no list.
            [[ $user != $APP_MODULE ]] && ! carried $user || (( ${+SHIPS[$user]} )) ||
                problems+="$hit  <- $user loads what ships, so its line in Package.swift ends + shipped"
        else
            [[ $LAYER[$user] == (testsupport|test) || $user == $WINDOW_MODULE ]] || { [[ $LAYER[$user] == core ]] && (( ! ${+PRIVATE[$user]} )) } ||
                problems+="$hit  <- only the window ($WINDOW_MODULE), testsupport and test modules may import SPI (the core's host API)"
        fi
    done
    (( ${#problems} )) && { print -u2 -l -- $problems; die "audit failed (${#problems} problems)" }
    print -r -- "$PASSED" > $AUDITED/passed
}
# One audit at a time reads and writes build/audit; builds of other configurations can run beside it.
zmodload zsh/system zsh/datetime
mkdir -p $AUDITED; : >> $AUDITED/.lock
zsystem flock -f AUDIT_LOCK $AUDITED/.lock
[[ -f $AUDITED/passed && "$(<$AUDITED/passed)" == "$PASSED" ]] || audit_sources
zsystem flock -u $AUDIT_LOCK

# The render layer names no kind, attribute or channel of the app in its code (the contract between the layers): canvas-digest's
# tool reads `canvas kinds` for what a kind holds and which pills stand for it, and passes everything else through. Its check
# (`tool/test/names.js`, over the names `canvas kinds` answers, `tool/test/fixtures/kinds.answer.json`) runs beside the audit, under node,
# else the system's jsc; not in the run that writes that answer (`mise run skill:kinds`, CANVAS_WRITE_KIND_PAGES=1), which the check reads.
DIGEST_TOOL=.claude/skills/canvas-digest/tool
JSC=/System/Library/Frameworks/JavaScriptCore.framework/Versions/Current/Helpers/jsc
if [[ -f $DIGEST_TOOL/test/names.js && ${CANVAS_WRITE_KIND_PAGES:-} != 1 ]]; then
    if (( $+commands[node] )); then
        NAMES_SAID=$(cd $DIGEST_TOOL && node test/names.js 2>&1) || die "the render layer names the app's kinds, attributes or channels: ${NAMES_SAID}"
    elif [[ -x $JSC ]]; then
        NAMES_SAID=$(cd $DIGEST_TOOL && $JSC --module-file test/names.js 2>&1) || die "the render layer names the app's kinds, attributes or channels: ${NAMES_SAID}"
    fi
fi

# --- 6. Read-only modes ---------------------------------------------------------------------------
MODE=${1:-app}
case $MODE in
audit) print "audit passed: ${#NAMES} modules, acyclic, layers and roles respected, SwiftPM agrees, imports and ids match Package.swift, the render layer names no kind, ${#SHIPPED_PLUGINS} plugins ship${PARTED:+ (the parts of ${(j:, :)PARTED} are checked by a build, not here)}"; exit 0 ;;
graph)
    # A line's own dependencies; what + shipped links is the product's membership, not a design
    # dependency, so it's said once, as the list, after the modules.
    for name in $ORDER; do
        typeset -a users=()
        for other in $ORDER; do (( ${${(A)=LITERAL[$other]}[(Ie)$name]} )) && users+=$other; done
        print "${(r:16:)$(layer_tag $name)} ${(r:17:)name} -> ${${LITERAL[$name]:-(nothing)}// /, }${SHIPS[$name]:+ + shipped}    <- ${${(j:, :)users}:-(nothing)}"
    done
    print "\nshipped (${#SHIPPED_PLUGINS} plugins, in order): ${(j:, :)SHIPPED_PLUGINS}"
    for module in $PARTED; do
        print "\nparts of $module, each with the parts it uses:"
        for part in ${=PARTS[$module]}; do print "  ${(r:10:)part} -> ${${PART_USES[$module/$part]:-(nothing)}// /, }"; done
    done
    exit 0 ;;
dot)
    print "digraph modules {\n  rankdir=BT; node [shape=box];"
    for name in $ORDER; do
        print "  \"$name\" [label=\"$name\\\\n$(layer_tag $name)${SHIPS[$name]:+\\\\n+ shipped}\"];"
        for dep in ${=LITERAL[$name]}; do print "  \"$name\" -> \"$dep\";"; done
    done
    print "}"; exit 0 ;;
list)
    for name in $ORDER; do [[ $LAYER[$name] == ${2:-test} || ${ROLE[$name]:-} == ${2:-test} ]] && print $name; done; exit 0 ;;
app|tests|api|bench) ;;
*) die "unknown mode '$MODE'" ;;
esac

# --- 7. Compile ---------------------------------------------------------------------------------
SDK=$(pick_sdk)
ARCH=$(uname -m)
CONFIG=release; [[ $MODE == (tests|api) ]] && CONFIG=debug
OUT=build/$CONFIG
: >> build/.$CONFIG.lock; zsystem flock build/.$CONFIG.lock    # one build of a configuration at a time
SWIFTC=(swiftc -sdk $SDK -target $ARCH-apple-macosx14.0 -swift-version 6 -wmo -warnings-as-errors
        -enable-upcoming-feature MemberImportVisibility)
[[ $CONFIG == release ]] && SWIFTC+=(-O) || SWIFTC+=(-Onone -g -D DEBUG)
# Products built by another compiler, or with other flags, are stale.
FLAGS="$COMPILER[1]: ${SWIFTC[*]}"
mkdir -p $OUT
[[ -f $OUT/.flags && "$(<$OUT/.flags)" == "$FLAGS" ]] || { rm -rf -- "${OUT:?}"; mkdir -p $OUT; print -r -- "$FLAGS" > $OUT/.flags }
# Libraries with no dates in them, so a module rebuilt the same comes out byte for byte the same.
export ZERO_AR_DATE=1

typeset -aU WANTED=()
case $MODE in
app)   WANTED=($APP_MODULE ${=CLOSURE[$APP_MODULE]})
       for name in $NAMES; do
           if [[ $name == $CLI_MODULE ]] || carried $name; then WANTED+=($name ${=CLOSURE[$name]}); fi
       done ;;
tests) if (( $# > 1 )); then
           for name in ${@:2}; do
               [[ ${LAYER[$name]:-} == test ]] || die "no test executable $name (./build.sh list test names them)"
               WANTED+=($name ${=CLOSURE[$name]})
           done
           WANTED+=($CLI_MODULE ${=CLOSURE[$CLI_MODULE]})
       else
           for name in $NAMES; do [[ $name == $APP_MODULE ]] || WANTED+=$name; done
       fi ;;
bench) WANTED=(BenchmarkTests ${=CLOSURE[BenchmarkTests]}) ;;
api)   target=${2:?usage: build.sh api MODULE}; (( ${+DEPS[$target]} )) || die "no module $target"
       WANTED=($target ${=CLOSURE[$target]}) ;;
esac

# Whether the command `$@` last ran with exactly these inputs: the command, and the files in
# INPUTS, by name, size and mtime (compared for equality, so a file added, removed, or restored with
# an older mtime counts), as the file $STAMP keeps them. If not, forgets that it ran, and leaves
# what $STAMP should say once it has in $RAN_WITH.
typeset -a INPUTS
up_to_date() {
    RAN_WITH="${(j: :)${(q)@}}"$'\n'"$(stat -f '%Fm %z %N' -- $INPUTS)"
    [[ -f $STAMP && "$(<$STAMP)" == "$RAN_WITH" ]] && return 0
    rm -f -- $STAMP
    return 1
}

# Moves the files a compile left in the directory $1 into the directory $2, but only those that
# differ: a file that came out the same keeps its mtime, so whatever was built from it stays built.
# With `only`, what $2 holds that $1 didn't make goes (an object of a source that's gone).
keep_changed() {
    local file
    if [[ ${3:-} == only ]]; then
        for file in $2/*(DN.); do [[ -e $1/${file:t} ]] || rm -f -- $file; done
    fi
    for file in $1/*(DN.); do cmp -s -- $file $2/${file:t} || mv -f -- $file $2/; done
    rm -rf -- $1
}

# A module is built in up to three jobs, each run only if what it's built from changed:
#   interface  its .swiftmodule, from its sources and its dependencies' interfaces: what compiling
#              anything that imports it reads. The bodies of its functions are skipped (as in the
#              job swiftc splits off itself), so it's quick, and what depends on the module starts
#              compiling long before the module's own code is done. In release that's also why
#              other modules can inline only what it keeps of the module (public static lets'
#              values), never what cross-module optimization makes of its functions: nothing is
#              @inlinable, and the benchmarks measured no difference.
#   object     its code, from the same, an object per source at fixed paths, so the same inputs make
#              the same bytes; a library's are archived (lib<name>.a), in the order of its sources.
#              Every source is compiled each time, in debug too (why it isn't incremental is below):
#              in release the module whole (LLVM's work spread over OBJECT_THREADS threads), in debug
#              in batches of BATCH_SOURCES, all at once. In debug an executable's job emits its
#              module too, which its link names for the debugger (as swiftc -g does when it compiles
#              and links at once).
#   link       an executable, from its objects and every library it depends on, and, for one that
#              is the product, the product's text files (SHIPPED_TEXTS).
#   parts      for a module that has parts (Package.swift's table), each part type-checked with only
#              its own sources and those of the parts its line names, all at once, the first that
#              fails in the table's order said: a part that names anything else of the module doesn't
#              compile, as a module that names one it doesn't depend on doesn't. Nothing is made, and
#              nothing waits for it; a part is checked again when a source it compiles with changed.
# What comes out the same as before isn't replaced (keep_changed), so an edit that leaves a module's
# interface as it was (inside a function) compiles none of the modules that depend on it, and one
# that changes nothing it compiles to (a touch, a checkout) links nothing again either. Every
# library links whole (-force_load), even one nothing references by symbol (say, a module that only
# adds protocol conformances), so no code that nothing names is dropped (where `as? any Capability`
# would then quietly fail). Each prints "compiled" or "linked" when it did.
OBJECT_THREADS=4
# About how many sources a debug batch holds. A batch is a process of its own that reads every module
# imported, so batches cost CPU (a build from nothing, a quarter more than a module at a time) and
# save time where a module is large: `./build.sh tests CompositionTests` after an edit to one of its
# 238 sources takes 33 s, and 61 with the module compiled whole.
BATCH_SOURCES=40
# No compile goes by what an earlier one left, so whatever was edited, a build links only what was
# compiled against the sources and the interfaces as they are. Debug was incremental for a while: the
# Swift driver (-incremental) compiled what its records of the last build said an edit reached, and
# tests crashed or misread memory, since the records leave things out:
#   - a type whose own words are as they were, though its layout isn't: a stored property gets its
#     type from another type's method or typealias, or an associated type is worked out in an
#     extension, and that changed. Sources that use it kept the old layout, in other modules too;
#   - what the compiler takes from inside one source's functions into another's code: the type behind
#     a `some` result, whether a didSet reads oldValue;
#   - in a checkout copied with its build folder, everything: they name an imported module by its
#     absolute path, so the copy watched the other checkout's.
# Fails the job if module $1's sources ($2...) aren't as they were when this build began (READS): an
# interface and an object compiled from different edits would link, and run wrong.
as_begun() {
    [[ $'\n'"$(stat -f '%Fm %z %N' -- ${@:2})" == "${READS[$1]:-}" ]] && return 0
    print -u2 "build.sh: $1's sources changed while it built; build again"
    return 1
}
build_job() {
    local name=${1%:*} stage=${1##*:} dir=$OUT/${1%:*} dep src
    [[ -n ${DIR[$name]:-} ]] || { print -u2 "build.sh: no module $name (job $1)"; return 1 }
    local srcs=($DIR[$name]/**/*.swift(N)) includes=(${(@)${=VISIBLE[$name]}/#/-I$OUT/})
    INPUTS=($srcs); for dep in ${=VISIBLE[$name]}; do INPUTS+=($OUT/$dep/$dep.swiftmodule); done
    case $stage in
    interface)
        local emit=($SWIFTC -parse-as-library -emit-module -Xfrontend -experimental-skip-non-inlinable-function-bodies-without-types
                    -module-name $name -emit-module-path $dir/interface/$name.swiftmodule $includes $srcs)
        STAMP=$dir/.interface
        [[ -e $dir/$name.swiftmodule ]] || rm -f -- $STAMP
        up_to_date $emit && return 0
        rm -rf -- $dir/interface; mkdir -p $dir/interface
        $emit || return 1
        as_begun $name $srcs || return 1
        keep_changed $dir/interface $dir
        print -r -- "$RAN_WITH" > $STAMP ;;
    object)
        local entry=(-parse-as-library) objects=() products=($dir/lib$name.a) module=()
        if [[ $KIND[$name] != target ]]; then
            products=($dir/objects)
            [[ -n ${(M)srcs:#*/main.swift} ]] && entry=()
            # In debug, the executable's own module too, for the debugger (the link says where it is).
            if [[ $CONFIG == debug ]]; then
                module=(-emit-module -emit-module-path $dir/object/module/$name.swiftmodule)
                products+=($dir/$name.swiftmodule)
            fi
        fi
        # Each source's object, named by its place in the list, so two sources of one name don't collide.
        for src in $srcs; do objects+=$dir/object/$(( ${#objects} + 1 )).o; done
        local flags=($SWIFTC) how=(-num-threads $OBJECT_THREADS) batches=$(( ${#srcs} / BATCH_SOURCES + 1 ))
        if [[ $CONFIG == debug ]]; then     # the batches at once, and an executable's module beside them
            flags=(${SWIFTC:#-wmo}); how=(-enable-batch-mode -driver-batch-count $batches -j $(( batches + 1 )))
        fi
        local compile=($flags $entry -c $how $module -module-name $name $includes
                       -output-file-map $dir/object/objects.json $srcs)
        STAMP=$dir/.object
        local product; for product in $products; do [[ -e $product ]] || rm -f -- $STAMP; done
        up_to_date $compile && return 0
        # (`incremental` held the driver's records while debug was incremental.)
        rm -rf -- $dir/object $dir/incremental; mkdir -p $dir/object
        { print '{'; for src in $srcs; do print -r -- "  \"$src\": {\"object\": \"$objects[1]\"},"; shift objects; done; print '  "": {}'; print '}' } > $dir/object/objects.json
        $compile || return 1
        as_begun $name $srcs || return 1
        rm -f -- $dir/object/objects.json
        if [[ $KIND[$name] == target ]]; then
            objects=($dir/object/*.o(Nn))
            libtool -static -o $dir/object/lib$name.a $objects || return 1
            rm -f -- $objects
            keep_changed $dir/object $dir
        else
            [[ -d $dir/object/module ]] && keep_changed $dir/object/module $dir
            mkdir -p $dir/objects
            keep_changed $dir/object $dir/objects only
        fi
        print -r -- "$RAN_WITH" > $STAMP
        print compiled ;;
    parts)
        local part used checking=()
        local -A checked        # a part being checked: its process
        for part in ${=PARTS[$name]}; do
            local with=()
            for used in $part ${=PART_USES[$name/$part]}; do with+=($DIR[$name]/$used/**/*.swift(N)); done
            INPUTS=($with); for dep in ${=VISIBLE[$name]}; do INPUTS+=($OUT/$dep/$dep.swiftmodule); done
            local check=($SWIFTC -parse-as-library -typecheck -module-name $name $includes $with)
            STAMP=$dir/.part.$part
            up_to_date $check && continue
            print -r -- "$RAN_WITH" > $dir/.part.$part.ran
            $check > $dir/.part.$part.out 2>&1 &
            checked[$part]="$!"; checking+=$part
        done
        local failed=()
        for part in $checking; do wait $checked[$part] || failed+=$part; done
        (( ${#checking} )) || return 0
        as_begun $name $srcs || return 1
        # Each part that passed is checked, whichever failed beside it.
        for part in ${checking:|failed}; do mv -f $dir/.part.$part.ran $dir/.part.$part; rm -f $dir/.part.$part.out; done
        if (( ${#failed} )); then
            part=$failed[1]
            cat $dir/.part.$part.out >&2
            print -u2 "build.sh: $name/$part doesn't compile with only the parts it uses (${${PART_USES[$name/$part]:-none}// /, }): it names something of another part of $name, or of the sources beside the parts. Package.swift's table of parts says what each may use."
            return 1
        fi
        print checked ;;
    link)
        local libs=() objects=($dir/objects/*.o(Nn)) debugger=() entry=()
        # An app extension has no main: it starts in Foundation's NSExtensionMain, as Xcode links one.
        carried $name && entry=(-Xlinker -e -Xlinker _NSExtensionMain)
        INPUTS=($objects)
        if [[ $CONFIG == debug ]]; then
            debugger=(-Xlinker -add_ast_path -Xlinker $dir/$name.swiftmodule)
            INPUTS+=($dir/$name.swiftmodule)
        fi
        for dep in ${=CLOSURE[$name]}; do
            libs+=(-Xlinker -force_load -Xlinker $OUT/$dep/lib$dep.a)
            INPUTS+=($OUT/$dep/lib$dep.a)
        done
        # The product's text files and its list of plugins, each a section of the binary (above:
        # SHIPPED_TEXTS).
        local texts=() shipped
        if is_product $name; then
            for shipped in $SHIPPED_TEXTS; do
                texts+=(-Xlinker -sectcreate -Xlinker __TEXT -Xlinker __${${shipped:t:r}//-/_} -Xlinker $shipped)
                INPUTS+=($shipped)
            done
        fi
        # The linker marks a product with the SDK it was built against, which macOS goes by for what an app of that age
        # gets of the new; it takes SDKROOT's, else the newest installed, whatever -sdk says.
        local link=(env SDKROOT=$SDK $SWIFTC $objects $libs $debugger $entry $texts -o $dir/$name)
        STAMP=$dir/.linked
        [[ -e $dir/$name ]] || rm -f -- $STAMP
        up_to_date $link && return 0
        $link || return 1
        print -r -- "$RAN_WITH" > $STAMP
        print linked ;;
    esac
    return 0
}

# The jobs, and what each waits for: a module's interface and object, its dependencies' interfaces;
# an executable's link, its object and its dependencies' objects.
typeset -A WAITING USERS     # a job: how many jobs it still waits for; the jobs that wait for it
typeset -a READY=()
typeset -A COST              # a job: the milliseconds it took the last time it did something
add_job() {
    local job=$1 dep took=$OUT/${1%:*}/.${1##*:}.took; shift
    COST[$job]=0; [[ -f $took ]] && COST[$job]=$(<$took)
    WAITING[$job]=$#
    for dep; do USERS[$dep]+=" $job"; done
    (( $# )) || READY+=$job
}
for name in $ORDER; do
    (( ${WANTED[(Ie)$name]} )) || continue
    # Braces around each name: `$name:link` would be $name lowercased (zsh's :l), then "ink". Arrays,
    # so ${^...} of no dependencies is no jobs.
    deps=(${=DEPS[$name]}); closure=(${=CLOSURE[$name]}); visible=(${=VISIBLE[$name]})
    if [[ $KIND[$name] == target ]]; then
        add_job ${name}:interface ${^deps}:interface
        add_job ${name}:object ${^deps}:interface
    else
        add_job ${name}:object ${^visible}:interface
        add_job ${name}:link ${name}:object ${^closure}:object
    fi
    (( ${+PARTS[$name]} )) && add_job ${name}:parts ${^deps}:interface
done

# Runs the jobs, as many at once as there are cores (BUILD_JOBS to change that), each as soon as
# what it waits for is done, interfaces first (everything else waits for them), then the longest by
# what each took the last time it did something, so a long compile never waits for a slot behind
# short ones (it was TypesTests', last of the tests to start and the last done). Each one's output is
# printed once it's done; the first failure lets what's running finish, starts nothing more, and
# fails the build. BUILD_TIMES=1 prints, at the end, each job that took a tenth of a second or more
# (one that finds itself up to date takes less), slowest first, with when it began: where a build's
# time goes.
JOBS=${BUILD_JOBS:-$(sysctl -n hw.ncpu)}
[[ $JOBS == <1-> ]] || die "BUILD_JOBS is how many jobs run at once, 1 or more; not '$JOBS'"
mkfifo $AUDIT/done
exec {DONE}<>$AUDIT/done    # each job writes "job status" here as it ends
typeset -a COMPILED=() LINKED=()
typeset -aU FAILED=()
typeset -A SHOWN            # a module: the output of its jobs last printed (two often say the same)
typeset -A BEGAN TOOK       # a job: when it began, and how long it took
BUILD_BEGAN=$EPOCHREALTIME
integer running=0 finished=0 ms
typeset -a ranked
while true; do
    if (( ! ${#FAILED} )); then
        ranked=()
        for job in ${READY:#*:interface}; do ranked+="${(l:10::0:)COST[$job]} $job"; done
        for job in ${(M)READY:#*:interface} ${${(O)ranked}#* }; do
            (( running < JOBS )) || break
            READY=(${READY:#${(b)job}}); running+=1
            log=$OUT/${job%:*}/.${job##*:}; mkdir -p ${log:h}
            # With errexit and nounset off, and the job in a subshell of its own, so it always says
            # how it ended, even after an error zsh won't go on from.
            ( unsetopt err_exit no_unset; ( build_job $job > $log.did 2> $log.log ); print -r -- "$job $?" >&$DONE ) &
            RUNNING[$job]="$!"; BEGAN[$job]=$EPOCHREALTIME
        done
    fi
    (( running )) || break
    # A job says how it ended as its last act, so once none is left alive, what's to read is there.
    until read -r -t 2 -u $DONE job rc; do
        for pid in ${(v)RUNNING}; do kill -0 $pid 2> /dev/null && continue 2; done
        read -r -t 1 -u $DONE job rc && break
        die "${(j:, :)${(k)RUNNING}} ended without saying how (build.sh's own mistake)"
    done
    running+=-1; finished+=1; unset "RUNNING[$job]"; TOOK[$job]=$(( EPOCHREALTIME - BEGAN[$job] ))
    log=$OUT/${job%:*}/.${job##*:}
    if [[ -s $log.log ]]; then
        text=$(<$log.log)
        [[ ${SHOWN[${job%:*}]:-} == "$text" ]] || print -u2 -r -- "$text"
        SHOWN[${job%:*}]=$text
    fi
    if (( rc )); then
        FAILED+=${job%:*}
        continue
    fi
    case "$(<$log.did)" in
    compiled) COMPILED+=${job%:*} ;;
    linked) LINKED+=${job%:*} ;;
    esac
    if [[ -s $log.did ]]; then (( ms = TOOK[$job] * 1000 )); print -r -- $ms > $log.took; fi
    for user in ${=USERS[$job]:-}; do
        WAITING[$user]=$(( WAITING[$user] - 1 ))
        (( WAITING[$user] )) || READY+=$user
    done
done
exec {DONE}>&-
if [[ ${BUILD_TIMES:-0} != 0 ]]; then
    for job in ${(k)TOOK}; do
        (( TOOK[$job] >= 0.1 )) || continue
        printf '%7.2fs  at %6.2fs  %s\n' $TOOK[$job] $(( BEGAN[$job] - BUILD_BEGAN )) $job
    done | sort -rn >&2
    printf 'build took %.2fs\n' $(( EPOCHREALTIME - BUILD_BEGAN )) >&2
fi
(( ${#FAILED} )) && die "${(j:, :)FAILED} failed to build"
(( finished == ${#WAITING} )) || die "$(( ${#WAITING} - finished )) jobs never ran (build.sh's own mistake)"
COMPILED=(${ORDER:*COMPILED}); LINKED=(${ORDER:*LINKED})
if (( ${#COMPILED} + ${#LINKED} )); then
    print -u2 "built ${${(j:, :)COMPILED}:-nothing}${LINKED:+; linked ${(j:, :)LINKED}}"
else
    print -u2 "built nothing (up to date)"
fi

case $MODE in
bench)
    $OUT/BenchmarkTests/BenchmarkTests
    ;;
api)
    xcrun swift-synthesize-interface -sdk $SDK -target $ARCH-apple-macosx14.0 -module-name $target \
        -I$OUT/$target ${(@)${=CLOSURE[$target]}/#/-I$OUT/}
    ;;
app)
    APP=build/InfiniteCanvas.app
    # Which app this build is, to macOS. A checkout's build is the app, com.example.InfiniteCanvas,
    # which owns board files. A linked git worktree's is a copy of it, an app of its own: an
    # identifier and a name that say which worktree, and board files claimed as an alternate, so it
    # opens them (Open With, `open -a`, a drag onto it) and a double-click never picks it. Every
    # checkout's build was the one app once, and of several registered under one identifier macOS
    # opens whichever it picks, by no rule that was found: board files opened in an old build in
    # some worktree. The types' identifiers are the same in every copy (the sources spell them),
    # so files, the pasteboard and drags pass between them. The app exports both it declares; a
    # copy imports the board's, so the app's declaration is the one macOS goes by, and exports the
    # other as the app does: the sources make that one with `UTType(exportedAs:)`, which complains
    # in the log of an app that doesn't export it.
    APP_BASE_ID=com.example.InfiniteCanvas
    APP_ID=$APP_BASE_ID APP_NAME="Infinite Canvas" COPY="" rows_exported=""
    # A worktree by git's own answer, when this folder is a checkout (and not a folder inside
    # another's): a linked worktree's git directory is one of the repository's, and its name there
    # is what git calls the worktree, which no two of a repository share. A clone is no copy, nor
    # is a folder with no git: its build is the app.
    checkout=$(git rev-parse --show-toplevel 2> /dev/null) || checkout=""
    if [[ -n $checkout && ${checkout:A} == "${PWD:A}" ]]; then
        git_dir=$(git rev-parse --git-dir) git_common=$(git rev-parse --git-common-dir)
        if [[ ${git_dir:A} != "${git_common:A}" ]]; then COPY=${git_dir:A:t}; fi
    fi
    if [[ -n $COPY ]]; then
        # An identifier is letters, digits, hyphens and periods.
        APP_ID+=.worktree.${COPY//[^A-Za-z0-9-]/-}
        APP_NAME+=" ($COPY)"
        rows_exported=$'\n    </array>\n    <key>UTExportedTypeDeclarations</key>\n    <array>'
    fi
    # The bundle changes only where its files do, each replaced by a new file (so a copy of the app
    # that's running keeps its own): macOS checks an executable it hasn't seen the first time it
    # runs, which costs a launch a quarter of a second, and an app that didn't change skips that.
    typeset -a bundled=()
    integer replaced=0      # how many of the bundle's files this build replaced
    install_changed() {  # copies the file $1 to $2, in the bundle, if they differ; what was there is moved to $3, when that's given
        bundled+=$2
        cmp -s -- $1 $2 && return
        cp -- $1 $2.new
        if [[ -n ${3:-} && -e $2 ]]; then mv -- $2 $3; fi
        mv -f -- $2.new $2
        replaced+=1
    }
    mkdir -p $APP/Contents/MacOS $APP/Contents/Helpers build/.running
    # The app is signed as its identifier: ad hoc, to run on this Mac, and with the identifier as all
    # that makes code the app (its designated requirement). The linker signs what it links as that one
    # build, by its hash, so to macOS every build was another app; and macOS keeps an app's Open Recent
    # for the app it was made for, so each new build, once opened, had the list emptied (sharedfilelistd
    # logs "verification of … as owner failed, remove all items"). It's signed as a copy, on its own:
    # the same files sign to the same bytes, so an app that didn't change isn't replaced.
    cp -- $OUT/InfiniteCanvas/InfiniteCanvas $AUDIT/InfiniteCanvas.signed
    codesign --force --sign - --identifier $APP_ID --requirements "=designated => identifier \"$APP_ID\"" \
        $AUDIT/InfiniteCanvas.signed 2> $AUDIT/codesign.log || die "signing the app failed:\n$(<$AUDIT/codesign.log)"
    # An app that's running while a build replaces it has the list emptied too, the next time it opens
    # a document: macOS checks it against its file, which is another build by then. It looks for the
    # file where the one that's running is now, so that one is moved aside, and stays there for as
    # long as anything runs it.
    install_changed $AUDIT/InfiniteCanvas.signed $APP/Contents/MacOS/InfiniteCanvas build/.running/InfiniteCanvas.$(date +%s).$$
    for file in build/.running/*(N.); do
        [[ -n "$(/usr/sbin/lsof -t -- $file 2> /dev/null)" ]] || rm -f -- $file
    done
    # The command line goes with the app, so the two always speak the same protocol.
    install_changed $OUT/$CLI_MODULE/$CLI_MODULE $APP/Contents/Helpers/$CLI_NAME
    ln -sf InfiniteCanvas.app/Contents/Helpers/$CLI_NAME build/$CLI_NAME
    BUILD_ID=$(build_id)
    cat > $AUDIT/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>${${${APP_NAME//&/&amp;}//</&lt;}//>/&gt;}</string>
    <key>CFBundleIdentifier</key>
    <string>$APP_ID</string>
    <key>CFBundleExecutable</key>
    <string>InfiniteCanvas</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1</string>
    <key>InfiniteCanvasBuild</key>
    <string>$BUILD_ID</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>Shows your meetings on the boards you make from your calendar. Adds only the blocks you choose to put there.</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Infinite Canvas Board</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>${${COPY:+Alternate}:-Owner}</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>com.example.InfiniteCanvas.board</string>
            </array>
            <key>NSDocumentClass</key>
            <string>BoardDocument</string>
        </dict>
    </array>
    <key>UT${${COPY:+Imported}:-Exported}TypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>com.example.InfiniteCanvas.board</string>
            <key>UTTypeDescription</key>
            <string>Infinite Canvas Board</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.json</string>
            </array>
            <key>UTTypeIcons</key>
            <dict>
                <key>UTTypeIconBadgeName</key>
                <string>AppIcon</string>
                <key>UTTypeIconText</key>
                <string>BOARD</string>
            </dict>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>canvasboard</string>
                </array>
            </dict>
        </dict>$rows_exported
        <dict>
            <key>UTTypeIdentifier</key>
            <string>com.example.InfiniteCanvas.contents-rows</string>
            <key>UTTypeDescription</key>
            <string>Infinite Canvas Shapes</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.data</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST
    install_changed $AUDIT/Info.plist $APP/Contents/Info.plist
    # The icon, made ahead of time from Icon/AppIcon.svg (`python3 Icon/tools/icon.py build`): rendering
    # an SVG takes a browser, which no build should need. It's board files' badge too (the board
    # type's UTTypeIcons): macOS draws its own document page with the icon on it and BOARD under
    # it. Without one a board took its parent's, public.json's, a plain page.
    mkdir -p $APP/Contents/Resources
    install_changed Icon/AppIcon.icns $APP/Contents/Resources/AppIcon.icns
    # The skills for agents (Contents/Resources/agents), put together as `./build.sh agents` does and
    # installed file by file, so what didn't change isn't replaced.
    assemble_agents $AUDIT/agents $BUILD_ID
    for file in $AUDIT/agents/**/*(.DN); do
        installed=$APP/Contents/Resources/agents/${file#$AUDIT/agents/}
        mkdir -p ${installed:h}
        install_changed $file $installed
    done
    # Quick Look's preview of a board file (space in the Finder) and its thumbnail (its icon), an
    # extension each (Contents/PlugIns), each the one executable the app carries with its extension
    # point, its principal class and what it says to that point. Quick Look runs an extension only
    # in the sandbox, so each is signed with that entitlement: ad hoc, to run on this Mac, as the app
    # is. Each is signed as a copy, then what changed is installed: ad hoc, the same files sign to the
    # same bytes. Opening the app registers them.
    typeset -a appexes=()
    for name in $NAMES; do
        if carried $name; then appexes+=$name; fi
    done
    (( ${#appexes} == 1 )) || die "the app carries one extension, the Quick Look one; it has ${#appexes}"
    cat > $AUDIT/appex.entitlements <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.app-sandbox</key>
    <true/>
</dict>
</plist>
PLIST
    for appex point principal attributes in \
        QuickLookPreview com.apple.quicklook.preview PreviewProvider \
            '<key>QLIsDataBasedPreview</key><true/><key>QLSupportsSearchableItems</key><false/>' \
        QuickLookThumbnail com.apple.quicklook.thumbnail ThumbnailProvider \
            '<key>QLThumbnailMinimumDimension</key><integer>32</integer>'
    do
        staged=$AUDIT/$appex.appex
        mkdir -p $staged/Contents/MacOS
        cp -- $OUT/$appexes[1]/$appexes[1] $staged/Contents/MacOS/$appexes[1]
        cat > $staged/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$appex</string>
    <key>CFBundleIdentifier</key>
    <string>$APP_ID.$appex</string>
    <key>CFBundleExecutable</key>
    <string>$appexes[1]</string>
    <key>CFBundlePackageType</key>
    <string>XPC!</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key>
        <string>$point</string>
        <key>NSExtensionPrincipalClass</key>
        <string>$appexes[1].$principal</string>
        <key>NSExtensionAttributes</key>
        <dict>
            <key>QLSupportedContentTypes</key>
            <array>
                <string>com.example.InfiniteCanvas.board</string>
            </array>
            $attributes
        </dict>
    </dict>
</dict>
</plist>
PLIST
        codesign --force --sign - --entitlements $AUDIT/appex.entitlements $staged 2> $AUDIT/codesign.log ||
            die "signing $appex.appex failed:\n$(<$AUDIT/codesign.log)"
        for file in $staged/**/*(.DN); do
            installed=$APP/Contents/PlugIns/$appex.appex/${file#$staged/}
            mkdir -p ${installed:h}
            install_changed $file $installed
        done
    done
    for file in $APP/**/*(.DN); do (( ${bundled[(Ie)$file]} )) || { rm -f -- $file; replaced+=1 }; done
    find $APP/Contents/Resources -type d -empty -delete 2> /dev/null || true
    # macOS reads a bundle again (its Info.plist, its icon) only when the bundle's own date moves,
    # and replacing the files in it doesn't move it: a build that changed the bundle touches it, or
    # the Dock keeps showing what an earlier build was (the generic icon, from before the app had one).
    if (( replaced )); then touch $APP; fi
    # Copies of the app that are gone. Every checkout's build is a copy of the app, and macOS
    # registers one, with its Quick Look extensions, when it's opened; removing a worktree
    # unregisters nothing. LaunchServices hands Quick Look one copy's extension, whichever it picks,
    # and when it picks a copy that's gone it hands over none, however many copies that are still
    # there have theirs registered: a board file shows as its JSON. So a build that changed the app,
    # and the first one here, unregisters every registered copy whose folder is gone: LaunchServices
    # takes a second to list them, which a build that changed nothing doesn't spend. When one of
    # them had extensions, what was handed none has to ask again: a host (the Finder) asks only when
    # an extension is registered, so the copies still there register theirs again, and Quick Look's
    # thumbnail agent keeps to what it found until it restarts, so it's restarted (launchd starts it
    # again the next time a thumbnail is asked for).
    forget_copies_gone() {
        : > build/.copies
        local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
        [[ -x $lsregister ]] || return 0
        # Each copy LaunchServices has of the app (an app's bundle with the app's identifier, or a
        # copy's, which starts with it; above) on a volume that's mounted, a line: whether it has
        # extensions, its identifier, its path, tabs between. And `unread` when the dump has no
        # bundle's path or identifier where this looks for them: its form is documented nowhere,
        # and reading nothing from it would be this bug again, unsaid.
        local copies line rest copy id holder appex renamed="" was="" had_extensions=0
        typeset -a gone=() there=()
        copies=$($lsregister -dump Bundle 2> /dev/null | awk -v app=$APP_BASE_ID '
            function copy() {
                if ((id == app || index(id, app ".") == 1) && path ~ /\.app$/ && !unmounted) print (plugins ? "extensions" : "none") "\t" id "\t" path
                path = ""; id = ""; plugins = 0; unmounted = 0
            }
            /^-+$/ { copy(); next }
            /^path: / && path == "" { paths++; path = $0; sub(/^path: +/, "", path); sub(/ \(0x[0-9a-f]+\)$/, "", path) }
            /^identifier: / && id == "" { ids++; id = $0; sub(/^identifier: +/, "", id) }
            /^mount state: / && !/: +mounted$/ { unmounted = 1 }
            /^plugin Identifiers: / { plugins = 1 }
            END { copy(); if (NR && !(paths && ids)) print "unread" }') || return 0
        for line in ${(f)copies}; do
            if [[ $line == unread ]]; then
                print -u2 "build.sh: lsregister's dump isn't in the form forget_copies_gone reads, so copies of the app that are gone stay registered (they can hide its Quick Look extensions)"
                return 0
            fi
            rest=${line#*$'\t'}; id=${rest%%$'\t'*} copy=${rest#*$'\t'}
            if [[ -e $copy ]]; then
                # This build, registered as another app (the one app every checkout's build was,
                # before a worktree's was a copy with an identifier of its own): until it's next
                # opened macOS goes on taking the bundle for what it registered, one more of the
                # app to pick from, so that's forgotten like a copy that's gone, and opening this
                # one registers what it is.
                if [[ ${copy:A} == "${APP:A}" && $id != "$APP_ID" ]]; then
                    renamed=$copy was=$id; gone+=$copy
                    if [[ $line == extensions$'\t'* ]]; then had_extensions=1; fi
                elif [[ $line == extensions$'\t'* ]]; then
                    there+=$copy
                fi
                continue
            fi
            # Gone, and not only out of reach: the nearest folder above it that's there can be
            # listed (one the shell isn't let into, Desktop or Documents without permission, can't).
            holder=${copy:h}
            while [[ ! -e $holder ]]; do holder=${holder:h}; done
            ls -- $holder > /dev/null 2>&1 || continue
            gone+=$copy
            if [[ $line == extensions$'\t'* ]]; then had_extensions=1; fi
        done
        (( ${#gone} )) || return 0
        if ! $lsregister -u $gone > /dev/null 2>&1; then
            print -u2 "build.sh: lsregister -u failed, so ${#gone} of the app's copies that are gone, or registered as what they aren't, stay registered"
            return 0
        fi
        if [[ -n $renamed ]]; then
            gone=(${gone:#${(b)renamed}})
            print "Unregistered this build as $was: it's $APP_ID now, and opening it registers that"
        fi
        if (( ${#gone} )); then print "Unregistered ${#gone} of the app's copies whose folders are gone"; fi
        (( had_extensions )) || return 0
        for copy in $there; do
            for appex in $copy/Contents/PlugIns/*.appex(N); do pluginkit -a $appex > /dev/null 2>&1 || true; done
        done
        # The agent alone, its path from the start: a bare name would match any command line with
        # the name in it (a `log stream` watching the agent).
        pkill -KILL -U $UID -f '^/System/Library/Frameworks/QuickLookThumbnailing\.framework/Support/com\.apple\.quicklook\.ThumbnailsAgent' || true
        print "One had Quick Look extensions: the copies still here registered theirs again, and Quick Look's thumbnail agent was restarted"
    }
    if (( replaced )) || [[ ! -e build/.copies ]]; then forget_copies_gone; fi
    print "Built $APP${COPY:+ ($APP_NAME, this worktree's copy of the app)}, with its Quick Look extensions, ${#AGENT_SKILLS} skills for agents (${(j:, :)AGENT_SKILLS}), and build/$CLI_NAME (its command line); build $BUILD_ID"
    ;;
esac
