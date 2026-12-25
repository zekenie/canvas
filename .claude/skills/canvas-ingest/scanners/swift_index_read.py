#!/usr/bin/env python3
"""Swift's reader, second half: reads an index store (the one Xcode or `swift build` writes, or the folder of them
swift_index_build.py writes, a store a module) through libIndexStore, in one pass, and adds to the scan:
    uses     which file uses which: for every file, the symbols it defines (USRs), and for every explicit reference, the
             file that defines the symbol
    cards    a class card for each type in each file it is written in, and one for a file's free functions, a row a method
    calls    what a row of one card asks of a row of another (swift_classes.py)
Tests' files have no card and no call.
    swift_index_read.py <store> <scan.json> <repo>"""
import ctypes as C, json, os, sys, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from swift_classes import Index, cards_and_calls

STORE, MODEL, REPO = sys.argv[1], sys.argv[2], sys.argv[3]
lib = C.CDLL('/Library/Developer/CommandLineTools/usr/lib/libIndexStore.dylib')

class StrRef(C.Structure):
    _fields_ = [('data', C.c_void_p), ('length', C.c_size_t)]
def s(ref):
    return C.string_at(ref.data, ref.length).decode('utf-8', 'replace') if ref.length else ''

V = C.c_void_p
CALLBACK = C.CFUNCTYPE(C.c_bool, V, V)
def function(name, result, *arguments):
    f = getattr(lib, name)
    f.restype, f.argtypes = result, list(arguments)
    return f
store_create = function('indexstore_store_create', V, C.c_char_p, C.POINTER(V))
reader_create = function('indexstore_record_reader_create', V, V, C.c_char_p, C.POINTER(V))
reader_dispose = function('indexstore_record_reader_dispose', None, V)
each_occurrence = function('indexstore_record_reader_occurrences_apply_f', C.c_bool, V, V, CALLBACK)
occurrence_symbol = function('indexstore_occurrence_get_symbol', V, V)
occurrence_roles = function('indexstore_occurrence_get_roles', C.c_uint64, V)
occurrence_place = function('indexstore_occurrence_get_line_col', None, V, C.POINTER(C.c_uint), C.POINTER(C.c_uint))
each_relation = function('indexstore_occurrence_relations_apply_f', C.c_bool, V, V, CALLBACK)
relation_roles = function('indexstore_symbol_relation_get_roles', C.c_uint64, V)
relation_symbol = function('indexstore_symbol_relation_get_symbol', V, V)
symbol_usr = function('indexstore_symbol_get_usr', StrRef, V)
symbol_name = function('indexstore_symbol_get_name', StrRef, V)
symbol_kind = function('indexstore_symbol_get_kind', C.c_int, V)

# roles of an occurrence, and of its relations (an occurrence's roles hold its relations' too)
DECL, DEF, REF, IMPLICIT = 1 << 0, 1 << 1, 1 << 2, 1 << 8
CHILDOF, CALLEDBY, EXTENDEDBY, ACCESSOROF, CONTAINEDBY = 1 << 9, 1 << 13, 1 << 14, 1 << 15, 1 << 16
RELATED = CHILDOF | CALLEDBY | EXTENDEDBY | ACCESSOROF | CONTAINEDBY

# One store, or a folder of them: a store holds its records in v5/records
paths = [STORE] if os.path.isdir(os.path.join(STORE, 'v5')) else \
    sorted(os.path.join(STORE, d) for d in os.listdir(STORE) if os.path.isdir(os.path.join(STORE, d, 'v5')))
assert paths, f'no store at {STORE}'

model = json.load(open(MODEL))
by_base = collections.defaultdict(list)
for f in model['files']:
    by_base[os.path.basename(f['rel'])].append((f['module'], f['rel']))

records = []         # (a record's name, its store), in the stores' order
err = V()
for path in paths:
    store = store_create(path.encode(), C.byref(err))
    assert store, f'no store at {path}'
    for dp, dn, fn in os.walk(os.path.join(path, 'v5', 'records')):
        records += [(f, store) for f in fn]

# The callbacks are made once: a record's occurrences gather into `occurrences`, an occurrence's relations into `relations`
symbols = {}         # a record's symbols: pointer -> (usr, name, kind)
occurrences, relations = [], []
def symbol(pointer):
    found = symbols.get(pointer)
    if found is None:
        found = symbols[pointer] = (s(symbol_usr(pointer)), s(symbol_name(pointer)), symbol_kind(pointer))
    return found
def on_relation(_, r):
    relations.append((relation_roles(r), symbol(relation_symbol(r))))
    return True
RELATION = CALLBACK(on_relation)
def on_occurrence(_, o):
    roles = occurrence_roles(o)
    line = related = None
    if roles & (DECL | DEF):
        at, column = C.c_uint(), C.c_uint()
        occurrence_place(o, C.byref(at), C.byref(column))
        line = (at.value, column.value)
    if roles & RELATED and roles & (DECL | DEF | REF):
        each_relation(o, None, RELATION)
        related = relations[:]
        del relations[:]
    occurrences.append((roles, symbol(occurrence_symbol(o)), line, related))
    return True
OCCURRENCE = CALLBACK(on_occurrence)

index = Index()
defs = {}            # usr -> (module, rel)
file_refs = {}       # (module, rel) -> {usr: name}
unplaced = []
for rec, store in sorted(records, key=lambda r: r[0]):
    base = rec.rsplit('-', 1)[0]
    reader = reader_create(store, rec.encode(), C.byref(err))
    if not reader:
        print('unreadable', rec); continue
    symbols.clear()
    del occurrences[:]
    each_occurrence(reader, None, OCCURRENCE)
    reader_dispose(reader)
    cands = by_base.get(base, [])
    if len(cands) > 1:
        # one name in several modules: the one whose name the defined symbols carry most
        defined = [y[0] for r, y, _, _ in occurrences if r & (DECL | DEF)] or [y[0] for r, y, _, _ in occurrences]
        score = lambda c: sum(u.count(f"{len(c[0])}{c[0]}") for u in defined)
        ranked = sorted(cands, key=score, reverse=True)
        cands = ranked[:1] if ranked and score(ranked[0]) > (score(ranked[1]) if len(ranked) > 1 else 0) else []
    if len(cands) != 1:
        unplaced.append(rec); continue
    key = cands[0]
    refs = file_refs.setdefault(key, {})
    for roles, (usr, name, kind), line, related in occurrences:
        if roles & (DECL | DEF):
            defs.setdefault(usr, key)
            # what a macro or the compiler makes is no method of the code's: an accessor still stands for its property
            if not roles & IMPLICIT or any(how & ACCESSOROF for how, _ in related or ()):
                index.define(usr, name, kind, key, line)
            for how, (other, _, _) in related or ():
                if how & CHILDOF: index.parent[usr] = other
                if how & ACCESSOROF: index.accessor[usr] = other
        if roles & REF:
            if not roles & IMPLICIT:
                refs[usr] = name
            for how, (other, _, _) in related or ():
                if how & EXTENDEDBY: index.extends[other] = usr
                if how & (CALLEDBY | CONTAINEDBY) and not roles & IMPLICIT:
                    index.uses[(other, usr)] += 1

edges = collections.defaultdict(set)
for key, refs in file_refs.items():
    for u, n in refs.items():
        d = defs.get(u)
        if d and d != key:
            edges[(key, d)].add(n)
model['uses'] = [{'from': list(a), 'to': list(b), 'names': sorted(ns)} for (a, b), ns in sorted(edges.items())]
model['cards'], model['calls'] = cards_and_calls(index, model, REPO)
json.dump(model, open(MODEL, 'w'), indent=1)
print(f"records {len(records)}, files placed {len(file_refs)}, unplaced {len(unplaced)} {unplaced[:5]}, edges {len(model['uses'])}, "
      f"cards {len(model['cards'])}, calls {len(model['calls'])}")
