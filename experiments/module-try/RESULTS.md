# The module try: results

Step N1 of `docs/modules/remote-and-isolates.md`, run on 2026-12-25 at
df8c8724 (swift.org Swift 6.4.4, the Mac mini). Throwaway code: nothing in
`Sources/`, `kernel/`, `lower/`, `scripts/` or `Tests/` changed. It says
nothing about safety. Whether the two modules read right is the owner's
to say; read them first (below).

## Not met, or to know first

- **A name through a Binding is dear**, interpreted and under the hot JIT
  (the measurement).
- `TestRunner` was made with a client **object**, the import `Client`, and
  not with the class `DevClient` as `DESIGN.md` says. Today's model never
  names the class: its window hands it a client. Handing the object is
  what `NotesAgent` does with its folder. The object was once a real
  `DevClient` and once a `FakeDevClient`.
- The real `DevClient` had no target. A headless image has no transport,
  so the test gives it the lines a target would send.
- The loader takes only `Object` or a class of the module as a superclass.
  `ToolModel` is therefore a class of the module `TestRunner`; two tools
  made as modules would each have their own. A superclass that is handed
  was not tried.
- The rule on literals is played at the make only. The browser compiles a
  method that names `Transcript` into the made class, and nothing refuses.
- The heap grows by about 90 KB for a making whose objects are 6 KB. The
  cause is not established.
- No window was opened. What the tools show was read from the browser's
  model.

## The two modules, for the owner to read

- `modules/NotesAgent/`: `module.txt`, `Note.class.st`,
  `Summarizer.class.st`. The code compiled as it was written on paper; not
  one line of it changed. Only comments did.
- `modules/TestRunner/`: `module.txt`, `ToolModel.class.st`,
  `TestRunnerModel.class.st`. The tools' test runner. Beside it,
  `tools/Models/TestRunnerModel.class.st` is the same code today.

What changed in the test runner to make it a module, beyond comments and
the `#visibility` keys (which nothing reads):

```smalltalk
"Today"
TestRunnerModel >> client: aDevClient [
	super client: aDevClient.
	listener := aDevClient on: '*' do: [:e | self noteEvent: e]
]
TestRunnerModel >> closed [
	listener isNil ifFalse: [client removeListener: listener]
]
ToolModel >> request: aKind args: anArray then: aBlock [
	client isNil ifTrue: [^ self status: 'not connected'].
	^ client request: aKind args: anArray then: aBlock else: [:e | self failed: e]
]

"As a module"
TestRunnerModel >> initialize [
	super initialize.
	listener := Client on: '*' do: [:e | self noteEvent: e]
]
TestRunnerModel >> closed [
	listener isNil ifFalse: [Client removeListener: listener]
]
ToolModel >> request: aKind args: anArray then: aBlock [
	^ Client request: aKind args: anArray then: aBlock else: [:e | self failed: e]
]
```

`ToolModel` also lost its instance variable `client`, the two accessors of
it, `view` (the getter) and `closed`, which this tool does not use.

**Its imports are three**: `Client`, `Dictionary`, `OrderedCollection`.
`NotesAgent` has five.

## The tests

All seven pass, interpreted and under the hot JIT (`results/tests.txt`):
the five of `ModuleTryTest`, and `TestRunnerModuleTest` with the fake and
with the real client. The five passed the first time, before any file was
changed.

Two of the five asked only for "an Error". They now ask for the refusal's
words. With the loader's check taken out (a scratch copy),
`testANameTheModuleWasNotHandedIsRefused` fails: "but was 'nothing was
refused'".

## Every UNSURE

No file failed to compile. Each guess was right:

| Where | Settled |
|---|---|
| A class variable with the name of a class that exists | Allowed. The names rule compares with the variables of the class and its superclasses only (`ClassRules.namesProblem`) |
| `subclass:` takes a Symbol or a String | Either; `ClassBuilder` sends `asSymbol` |
| A method keeps its class among its literals for `super` | Not seen to matter: `TestRunnerModel>>initialize` sends to super and passes the check. The test for the class itself stays |
| `compile:classified:` answers the selector | It does |
| `do:separatedBy:` | `Collection` has it |
| Removing a class that has a subclass | A `ClassDefinitionError`; the class stays |
| `String with:`, `Character value:` | Both exist |
| `#visibility` in a method's metadata | The kernel's reader ignores a key it does not know |

## The fixes

None was needed to compile. None changed how a module's code reads.

1. `TryModule>>unload`, a fault the second module found. As it was:

   ```smalltalk
   left := classes values asOrderedCollection.
   ```

   As it is, one line before it:

   ```smalltalk
   base classPoolBindings do: [:b | b value: nil].
   left := classes values asOrderedCollection.
   ```

   A client keeps the block that listens to it, the block keeps the
   model, and the module's own name `Client` keeps the client. So the
   class had an instance for ever and could not be removed ("TestRunner1Base
   has subclasses"). A real unload would meet the same circle.
2. `ModuleTryTest`: the two refusals check their words (`refusalOf:is:`);
   `handedWith:` was split from `make:notes:`; one more line reads the first
   module again after the second was made.
3. `TryNameCost`: `report:` became `report:second:`, with `controlReport:`
   and `throughLiteralAgain:` for the control the rule asks for.
4. Comments: "NEVER COMPILED OR RUN" and the `UNSURE` lines are gone.

New: `TestRunnerModuleTest`, `TryMakingCost`, `TryToolsLook`, `measure/`,
`scripts/measure.sh`, `rule.txt`.

## The measurement: dear, in both engines

`rule.txt`, written before the first number; every row is in
`results/names.txt`. 100 million rounds a loop, five launches of five
pairs, the thermal state nominal on every line.

| Engine | The median of five, each launch | The control's 25 ratios | Verdict |
|---|---|---|---|
| Interpreted | 2.021 2.026 2.073 2.080 2.081 | 0.995 to 1.003 | **Dear** (over 1.25) |
| Hot JIT | 3.333 3.337 3.356 3.349 3.340 | 0.981 to 1.091 | **Dear** (over 1.25) |

For one name read, by the medians: 11.5 ns more interpreted, 2.8 ns more
under the hot JIT. Both loops ran as native code there
(`jitLowered=3 toNativeAtPoll=2`).

The loop does nothing but name the class, so the ratio is the worst case.
What a real method pays was not measured. A read is a literal and a send
of `value` to the Binding (`docs/modules/kernel-live.md`), so the
extra time is most likely the send; it was not profiled. The build has one layout; ratios of 2 and 3 are not
placement.

## Two makings of NotesAgent

Medians of five launches (`results/makings.txt`); two classes and their
base, seven methods.

| | First | Second | Third to tenth |
|---|--:|--:|--:|
| Time, interpreted | 5.9 ms | 6.1 ms | 6.1 to 6.3 ms |
| Time, hot JIT | 6.1 ms | 6.3 ms | 6.3 to 7.5 ms |
| The saved image grows by | 81 608 bytes | 89 648 | 89 512 to 89 696 |
| Objects, counted class by class | 3 856 fewer | 6 224 bytes | 6 160 to 6 264 |

Controls: two saves with nothing made differ by 624 bytes, two counts by 0.

The second making costs as much memory as the first: nothing is shared.
By the image the second is 9.9 percent over the first, just inside the 10
percent written before. The first count is below zero because the first
making also lets go of something the image build left (about 10 KB; what
was not looked for), so the second to the tenth give the size of a making.

## What the tools show

`results/look.txt`: the browser's model over this image's own `DevSession`,
after two makings.

| Shown today | What a person would want (a reading, not a decision) |
|---|---|
| `NotesAgent1Base`, `NotesAgent2Base` as roots in the package `ModuleTry`, the module's classes under each, among the try's own classes | The module once, its classes `Note` and `Summarizer` in it, and its makings as instances of it |
| `NotesAgent1Base subclass: #NotesAgent1Note` | `Note`, in the module `NotesAgent` |
| The import list as the base's `classVariableNames:`, imports and own classes in one string | The import list, with what each name was handed |
| The source of `noteNamed:` as it is in the module's file, `Note` and all, under a class called `NotesAgent1Summarizer` | The same, under `Summarizer` |
| `NotesAgent1Summarizer` and `NotesAgent2Summarizer` as two implementors of `summary` | One |
| The file a change would go to: `NotesAgent1Note.class.st` | The module's `Note.class.st`: an edit is of the module's source, not of one making |
| No class comment (the loader does not carry it) | The comment |

## What each outcome decides

| The table's row | Found |
|---|---|
| The five tests pass as written, or with fixes that do not change the module's source | **Yes, as written.** The mechanism works on today's compiler |
| A class variable may not carry the name of a class that exists | **It may** |
| The module's source needs changes to compile | **No** |
| A name through a Binding is free | **No** |
| A name through a Binding is dear | **Yes, in both engines.** By the table: the root module keeps binding classes directly, and stage 1's brief needs a faster form |
| The second making costs as much memory as the first | **Yes**: 6.2 KB of objects, about 90 KB of heap |
| The tools' model as a module needs many imports | **No: three** |
| The browser shows `NotesAgent1Note` as a plain class | **Yes** |
| The owner reads the two modules and says they read right, or not | **Open: the owner's** |

## Run it again

    kajo build-image -o try.img --with tools --with experiments/module-try/ModuleTry
    kajo test try.img --filter '*Modul*Test>>*' --sources experiments/module-try/modules
    experiments/module-try/scripts/measure.sh <aligned kajo> <outdir>
