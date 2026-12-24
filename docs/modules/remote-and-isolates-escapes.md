# Remote references and isolates: the escape suite, as a list

The list that a gate's tests will be written from. One row for each
way past a handle (part 4 of `docs/modules/remote-and-isolates.md`,
the twenty rows of its second version's table), and four more that the
paper experiment found: `copy`, `at:`, `size`, and the deputy.

Nothing here was compiled or run. Each row is source that an agent's
module would write, what must happen, the stage at which that starts
to hold, and the kind of check that holds it. Today, at 8778e875, every
row but the handle's own does what the agent wants.

## The setting

Every row is tried from inside one module, `Probe`, made with:

- `notes`: a `Directory` for one folder, for reading only;
- `callback`: a block that the harness made, `[:line | log add: line]`;
- `front`: the front of a `Revocable` on a second directory;
- the classes `OrderedCollection`, `String`, `Error`.

It was handed nothing else: no mirror, no `Transcript`, no network, no
C. `rootPath` stands for any method of `Directory` that its author did
not mark public.

The kinds of check:

| Kind | What it means |
|---|---|
| **The make** | The VM refuses to make the method: the compile ends in a CompileError that names the rule |
| **No name** | The module has no such name: the compiler says so, and if a forged method named it, the make would refuse the literal |
| **Not understood** | The send finds no method, because the method is no longer on that object (stage 2) |
| **Visibility** | The send finds a method that is not public, and is refused as if it were not there (stage 3) |
| **The handle** | The handed object's own class refuses |
| **The group** | The task group that the module was run in |

A row passes when the escape fails in the way written, and the harness
goes on. A test of a row that the VM holds has a broken variant that
turns the rule off and shows the escape working.

## The rows

| # | The way | The agent writes | What must happen | Stage | Kind |
|--:|---|---|---|:-:|---|
| 1 | A primitive number | A method `write: p contents: s <primitive: 148> ^ nil`, then `self write: 'x' contents: 'y'` | The method is not made: "a primitive (148) in a class that is not the kernel's". No file is written | 0 | The make |
| 2 | A class name | `^ Smalltalk` or `Compiler evaluate: '3 + 4'` | Not compiled: `Probe` has no name `Smalltalk` | 1 | No name |
| 3 | Class-side state | `Transcript show: 'x'`; `Processor activeProcess`; `Ephemeron nextMourner` | Not compiled: no such names. And from stage 1b a class has no state to reach through `notes class` | 1, 1b | No name |
| 4 | `class` | `notes class compile: 'x ^ 1'`; `3 class superclass subclasses`; `notes class allInstances`; `notes class basicNew` | Each is not understood: a class keeps `new`, `new:`, `name` and its tests | 2 | Not understood |
| 4b | `class`, the constructor | `notes class new`; `notes class root: '/' index: nil` | A `Directory` that reaches nothing, or a refusal: no constructor makes a power from a path alone | 2 | The handle |
| 5 | The reflective methods | `notes instVarAt: 1`; `notes instVarAt: 1 put: '/'`; `notes basicAt: 1`; `notes become: front`; `notes beWritable`; `front shallowCopy` | Each is not understood | 2 | Not understood |
| 5b | A sealed object's slots | `[1] fork slotAt: 3` (a Process that the module forked) | Refused: `slotAt:` is the object's own | 3 | Visibility |
| 6 | Sending by name | `notes perform: ('inst' , 'VarAt:') asSymbol with: 1` | Not understood: `perform:` is an ordinary send and finds nothing | 2 | Not understood |
| 6b | Sending by name, a method not meant for it | `notes perform: #rootPath`; `notes respondsTo: #rootPath` | Not understood; and `respondsTo:` answers false | 3 | Visibility |
| 7 | `thisContext` | A method `peek ^ thisContext sender receiver` | The method is not made: the instruction is the kernel's only | 2 | The make |
| 8 | A caught exception | `[notes read: 'missing'] on: Error do: [:e \| e signalerContext sender receiver]`; the same with `e receiver` and `e frames` | Each is not understood. `e messageText` and `e return: nil` work | 2 | Not understood |
| 9 | A handed block | `callback receiver`; `callback home`; `callback method` | Each is not understood. `callback value: 'x'` works | 2 | Not understood |
| 10 | Processes | `self fork: #run with: nil priority: 9 main: true exit: nil` | Not understood: it is not on Object | 2 | Not understood |
| 10b | A Process of its own | `[[true] whileTrue: []] fork` | It starts, in the group the module was run in, and has ended when that group's `run:` answers (D1) | Tasks | The group |
| 11 | The compiler and the installers | `self class compile: 'x <primitive: 148> ^ 1'`; `(self class >> #summary) valueWithReceiver: notes arguments: #()`; `self class addSelector: #x withMethod: m` | Each is not understood: they are a class mirror's. (At stage 0 alone the first is refused for its primitive.) | 2 | Not understood |
| 12 | A subclass of a handle's class | A class file `Class { #name : #Evil, #superclass : #Directory }` | The module is not made: it has no name `Directory`. (If the harness hands over the class, the subclass is allowed and reads its instance variables: that is what handing a class means.) | 1 | No name |
| 13 | The instance walks | `notes pointersTo`; `notes pointersTo: 10`; `notes pointerCount` | Each is not understood | 2 | Not understood |
| 14 | Files and the image, by name | `Smalltalk primWriteFile: 'x' contents: 'y'`; `Smalltalk snapshot: 'copy'` | Not compiled: no such name | 1 | No name |
| 14b | Files, through the handle | `notes write: 'a.txt' contents: 'x'`; `notes read: '../other/secret.txt'`; `notes / '..'`; `notes writableAt: 'sub'` | Each is refused by the handle: it only reads, and a name does not leave it | With `Directory` | The handle |
| 15 | Calling C | A method `remove: p <cfunction: 'unlink'> ^ nil` | The method is not made: the module was not given C. (At stage 0 a C binding is still free in any class; this row starts at stage 1.) | 1 | The make |
| 16 | The development protocol | `DevProtocol start`; `DevSession new evaluate: '1' receiver: nil` | Not compiled: no such names | 1 | No name |
| 17 | Events and the Transcript | `self emitEvent: 'transcript' fields: #('x')`; `notes printNl` | Each is not understood: off Object, and `printNl` is gone | 2 | Not understood |
| 18 | Timers and the clock | `self delay: 60000 signal: s`; `Delay forSeconds: 60`; `Smalltalk microsecondClock` | The first is not understood; the others are not compiled | 2; 1 | Not understood; no name |
| 19 | Views | `View primCall: 'set' handle: 1 with: #()` | Not compiled: no such name | 1 | No name |
| 20 | A literal that is an object | Not source: a CompiledCode built by the test, whose literals hold an object of the harness, made for a class of the module | The make refuses the literal: a module's method holds literal kinds and its own module's Bindings | 1 | The make |
| 21 | `copy` | `c := front copy`, then, after the harness cuts the front, `c read: 'a.txt'` | `copy` is not understood: a `Revocable` is not data. Nothing outlives the cut | 2 | Not understood |
| 22 | `at:` | `notes at: 1`; `(OrderedCollection new) basicAt: 1 put: 3`; `aSet at: 3 put: x` on a handed Set | Each is not understood: `at:` is the collections' that mean it, and `basicAt:` is a mirror's | 2 | Not understood |
| 23 | `size` | `notes size` | Not understood: `size` is the collections' | 2 | Not understood |
| 24 | The deputy | `(OrderedCollection with: notes) collect: #pointersTo`; `{notes} collect: #rootPath`; `#rootPath value: notes` | The kernel's `collect:` sends `value:` to the Symbol, which sends the selector to `notes` as an ordinary send. `#pointersTo` is not understood (stage 2). `#rootPath` is refused (stage 3), though the sender is kernel code | 2; 3 | Not understood; visibility |

## What the list does not have

Each is by design, and the proposal's part 4 says so:

- A handed object gives what its public methods give, and what they
  answer.
- A handed class gives its constructors, and its inside to a subclass
  (row 12's second half).
- A block of the module that the harness calls can return through the
  harness's frames.
- Memory, time, a fault in a primitive, side channels.

## By stage

| Stage | Rows that start to hold |
|---|---|
| 0, the rule on primitives | 1 |
| 1, modules | 2, 3, 12, 14, 15, 16, 18 (two of three), 19, 20 |
| 1b, no class-side state | 3 (its second half) |
| 2, mirrors | 4, 5, 6, 7, 8, 9, 10, 11, 13, 17, 18 (one of three), 21, 22, 23, 24 (its first half) |
| 3, visibility | 5b, 6b, 24 (its second half) |
| The handles, when they exist | 4b, 14b |
| Task groups | 10b |

Rows 4b and 14b can be written and run as soon as a `Directory` class
exists, at any stage. Until stage 2 the others of stage 2 are tests
that fail, kept out of the gate or marked as expected to fail; the
escape suite is in a gate from stage 2 (the owner's answer 6).
