# The module try: design

**Run on 2026-12-25: `RESULTS.md`.** What follows is the design as it was
written before the run. Every file it lists was written
on 2026-12-24 by a study session that built and ran nothing of Kajo.
Where the author was not sure that a line compiles under today's
parser or kernel, a comment at that line says `UNSURE`. A build agent
runs it; this file says exactly what, and what each outcome decides.

It is step N1 of `docs/modules/remote-and-isolates.md` (part 7). The
module it tries is described, in the form the design would have, in
`docs/modules/remote-and-isolates-paper.md`, section 2.

## The question

How does code read, and what does it cost, when it names only what it
was handed?

The design: code is a **module** with an import list. It is made with
what it is handed. Inside it, the imports and the module's own classes
are the only names. A module can be made twice, and the two share
nothing.

## What the try is

A throwaway on today's kernel. No change to the VM, to either compiler
or to `kernel/`. It is **not a boundary**: reflection is whole, and the
rule it plays is Smalltalk code that the module could reach. It tries
how module code reads and what the mechanism costs, and nothing about
safety.

The mechanism is the one the design would use: a module's names are
Bindings. Today that is a class variable, and the compiler looks a
name up in the class variables before the classes
(`docs/modules/kernel-live.md`). So each making of a module gets a
base class whose class variables are the module's names; the module's
classes are its subclasses, defined under names of that making
(`NotesAgent1Note`); and the module's source compiles as it is
written.

| File | What it is |
|---|---|
| `ModuleTry/TryModuleSource.class.st` | A module's source: its name, its imports, the text of its class files |
| `ModuleTry/TryModuleLoader.class.st` | Makes a module with what it is handed; plays the make's rule (no class among a method's literals) |
| `ModuleTry/TryModule.class.st` | One making: its classes by their names in the source; `unload` |
| `ModuleTry/TryDirectory.class.st` | A stand-in for the `Directory` handle, over the file primitives; `/` only reads |
| `ModuleTry/TryFakeDirectory.class.st` | The same protocol over a Dictionary: a fake platform for tests |
| `ModuleTry/TryNameCost.class.st` | The one measurement |
| `ModuleTry/Tests/ModuleTryTest.class.st` | Five tests |
| `modules/NotesAgent/*.class.st` | The module `NotesAgent`: data for the loader, not classes of a package |
| `modules/NotesAgent/module.txt` | Its import list, for a person |

Two things differ from the design, because of today's kernel, and the
files say so where it matters:

- A class variable's name is capitalized, so the import is `Notes`
  where the design writes `notes`.
- A class file names its superclass, so `#superclass : #Object` is
  written; the loader puts the making's base class in Object's place.

## What a build agent runs

In a scratch copy or on a branch of its own, by the house rules
(`docs/PROCESS.md`). The spellings of the commands are from the
documents and are to be checked (`kajo --help`).

1. **Read every `UNSURE` first** and settle each by reading the
   kernel. Fix the files where a guess was wrong, and list each fix in
   `RESULTS.md`.

       grep -rn UNSURE experiments/module-try

2. **Build a development image with the try's package.** A compile
   error here is a finding about the files, not about the design: fix
   and note it.

       kajo build-image -o <scratch>/try.img --with tools --with experiments/module-try/ModuleTry

3. **Run the tests** with the modules' directory as the sources
   directory. Keep the output.

       kajo test <scratch>/try.img --filter ModuleTry --sources experiments/module-try/modules

4. **Write a second module**: one model of the tools as a module (the
   test runner's, which talks to its target only through `DevClient`).
   Its class files go beside `NotesAgent`, its test beside
   `ModuleTryTest`. Make it with the real `DevClient` class and with
   `FakeDevClient`. Count its imports.
5. **Run the measurement** by the rule below, written before the first
   run: `TryNameCost report: 100000000` as a doit in a headless image,
   on an aligned release build, the machine quiet.
6. **Measure two makings**: the time of `TryModuleLoader
   make:with:` for `NotesAgent`, and the old-space bytes before and
   after, for the first and the second making.
7. **Look at it in the tools**: open the browser on the image after one
   making. Write down what it shows for `NotesAgent1Note` and what a
   person would want it to show.
8. **Write `RESULTS.md`**, with what is not met first.

No gate is owed for a directory of `experiments/` beyond what the tier
tool says for the diff; say which it chose.

## The rule for the measurement (written before any number)

`TryNameCost report: n` prints five lines; each has the microseconds
of a loop of `n` rounds that names a class in the literals, then of
the same loop naming it through a class variable.

- The control comes first: the same report with both loops naming the
  literal. Its five ratios give the spread of the machine.
- **Free**: the median of the five ratios (Binding over literal) is
  under 1.05, or inside the control's spread.
- **Dear**: the median is over 1.25.
- **Not decided**: anything between. Then run it under the hot JIT as
  well and say both.
- Interpreted and under the hot JIT are two readings, each with its
  own verdict. The thermal state is on each line.

## What each outcome decides

| What is found | What it decides |
|---|---|
| The five tests pass as written, or with fixes that do not change how the module's source reads | The mechanism (names as Bindings of the module) works on today's compiler; stage 1 can be briefed on it |
| A class variable may not carry the name of a class that exists | Imports need a rule for names, or the compiler needs a module scope before stage 1 can be tried at all: stage 1's first part |
| The module's source needs changes to compile | Each change is a place where the design's reading is wrong; the owner reads the corrected source |
| A name through a Binding is free | The kernel's own code could live in modules one day (stage 4 stays possible) |
| A name through a Binding is dear | Module code pays for every class it names; the root module keeps binding classes directly, and stage 1's brief needs a faster form (a Binding that the make resolves when it cannot change) |
| The second making costs as much memory as the first | Each making has its own methods, as the design says; note the bytes, since a tool's module made for each window would multiply |
| The tools' model as a module needs many imports (say over twenty) | Import lists are long in real code; the design needs a way to hand over a group of names as one, and part 6's rule on "handing over everything" must be looked at again |
| The browser shows `NotesAgent1Note` as a plain class | What stage 1 owes the tools: a class that has a module before its name |
| The owner reads the two modules and says they read right, or not | Whether stage 1 is built. Nothing else in this table can decide that |

## What it cannot decide

Anything about safety. Whether the make can hold the rule on literals.
Visibility: the `#visibility` keys in the module's files are not read
by anything. Lower-case imports. A module file's own form.
