#!/usr/bin/env python3
# classes.py <kinds.txt> <out dir>: the structures of piece 2 as Kajo classes,
# once for each place a layout could be kept (scripts/image.sh reads the
# images' sizes):
#   plain     the classes, untyped variables, nothing kept
#   kinds     and a class-side method that answers the kinds' bytes
#   offsets   and one that answers the kinds, the size and every offset
#   symbols   and one that answers the fields' types as an Array of Symbols
#   typed     as plain, the variables declared with their types
#   none, one one method for all of them: an empty Array, and an Array of the
#             kinds' bytes (what a table or a variable a class holds)
import os, sys
NAMES = {1: "Int8", 2: "UInt8", 3: "Int16", 4: "UInt16", 5: "Int32", 6: "UInt32", 7: "Int64", 8: "UInt64", 9: "Float32", 10: "Double", 11: "ExternalAddress"}
SIZE = {1: 1, 2: 1, 3: 2, 4: 2, 5: 4, 6: 4, 9: 4, 7: 8, 8: 8, 10: 8, 11: 8}
def field(k, i):  # -> (next, size, alignment, bytes, type's name)
    c = k[i]
    if c in SIZE: return i + 1, SIZE[c], SIZE[c], NAMES[c]
    if c == 14:
        n = k[i + 1] | k[i + 2] << 8
        j, s, a, t = field(k, i + 3)
        return j, n * s, a, f"{t}x{n}"
    size, al, i = 0, 1, i + 1
    while k[i] != 13:
        i, s, a, _ = field(k, i)
        size, al = (size + a - 1) // a * a + s, max(al, a)
    return i + 1, (size + al - 1) // al * al, al, "Inner"
src, out = sys.argv[1:]
for form in ["plain", "kinds", "offsets", "symbols", "typed", "none", "one"]:
    os.makedirs(f"{out}/{form}", exist_ok=True)
    total, every = 0, []
    for l in open(src):
        name, ks = l.split()
        k = [int(x) for x in ks.split(",")]
        i, at, al, offs, types = 1, 0, 1, [], []
        while k[i] != 13:
            i, s, a, t = field(k, i)
            at = (at + a - 1) // a * a
            offs.append(at); types.append(t); at += s; al = max(al, a)
        size = (at + al - 1) // al * al
        cls = "Trial" + name.replace("_", "").capitalize()
        ivs = [f"f{n + 1}" + (f" <{t if t in NAMES.values() else 'Object'}>" if form == "typed" else "") for n, t in enumerate(types)]
        t = "Class {\n\t#name : #%s,\n\t#superclass : #Object,\n\t#instVars : [ %s ]\n}\n" % (cls, ", ".join(f"'{v}'" for v in ivs))
        two = lambda v: [v & 255, v >> 8]
        lit = {"kinds": "#[" + " ".join(map(str, k)) + "]",
               "offsets": "#[" + " ".join(map(str, k + two(size) + [x for o in offs for x in two(o)])) + "]",
               "symbols": "#(" + " ".join("#" + t for t in types) + ")"}.get(form)
        every.append("#[" + " ".join(map(str, k)) + "]")
        if lit:
            total += lit.count(" ") + 1
            t += "\n{ #category : #layout }\n%s class >> layout [\n\t^ %s\n]\n" % (cls, lit)
        open(f"{out}/{form}/{cls}.class.st", "w").write(t)
    if form in ("kinds", "offsets"): print(f"{form}: {total} bytes of literals")
    if form in ("none", "one"):
        body = " ".join(every) if form == "one" else ""
        open(f"{out}/{form}/TrialLayouts.class.st", "w").write("Class {\n\t#name : #TrialLayouts,\n\t#superclass : #Object\n}\n\n{ #category : #layout }\nTrialLayouts class >> all [\n\t^ #(%s)\n]\n" % body)
        if form == "one": print(f"one: {len(body)} characters of source")
    # What a sealed image still answers.
    if form == "kinds":
        open(f"{out}/{form}/UndefinedObject.extension.st", "w").write(
            "Extension { #name : #UndefinedObject }\n\n{ #category : #try }\nUndefinedObject >> run: w of: workers [\n"
            "\tw = 0 ifTrue: [Transcript showLine: 'stat keeps ' , TrialStat layout printString , '; its variables have types: ' , (Smalltalk typesOf: TrialStat) printString].\n\t^ 1\n]\n")
