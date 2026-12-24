# Remote references and isolates: the paper experiments

Two experiments on paper, beside the proposal
(`docs/modules/remote-and-isolates.md`, steps N1 and N2 of its part 7).
The owner agreed on 2026-12-24 to both before anything is built.

Nothing here was compiled or run. The sorting is a reading of
`kernel/Objects/Object.class.st` at 8778e875. The module is source that
no compiler has seen. The numbers are searches over the files.

## 1. Object's methods, sorted

The question: when reflection moves to mirrors (the proposal's stage 2)
and methods become public or the object's own (stage 3), what is left
on Object?

Object has 82 methods today. Each goes on one of three heaps: it
**stays**, it goes to a **mirror**, or it goes **elsewhere** (to the
class that really owns it, or away).

### The count

| Heap | Methods | |
|---|--:|---|
| Stays, public | 48 | What anybody may ask any object |
| Stays, the object's own | 11 | Hooks and helpers that an object sends itself, or the VM sends it |
| To a mirror | 13 | Reflection |
| Elsewhere | 10 | 8 move to their owners, 2 go away |
| | 82 | |

The proposal guessed "a core of maybe 40". It is 59, of which 48 are
public. Twenty of the 48 are the `is...` tests.

### Stays, public (48)

| Group | Methods |
|---|---|
| Identity and equality (6) | `=`, `==`, `~=`, `~~`, `hash`, `identityHash` |
| Its class (3) | `class`, `isKindOf:`, `isMemberOf:` |
| Tests (20) | `isArray`, `isBehavior`, `isBlock`, `isBoolean`, `isCharacter`, `isClass`, `isCollection`, `isCompiledMethod`, `isContext`, `isEmptyOrNil`, `isFloat`, `isFraction`, `isInteger`, `isLiteral`, `isNil`, `isNumber`, `isString`, `isSymbol`, `notNil`, `isReadOnly` |
| Nil handling (4) | `ifNil:`, `ifNil:ifNotNil:`, `ifNotNil:`, `ifNotNil:ifNil:` |
| Printing (5) | `printOn:`, `printString`, `displayOn:`, `displayString`, `asString` |
| Sending by name (5) | `perform:`, `perform:with:`, `perform:with:with:`, `perform:withArguments:`, `respondsTo:` |
| Small conveniences (4) | `->`, `yourself`, `in:`, `value` |
| Development (1) | `halt` |

### Stays, the object's own (11)

`initialize`, `postCopy`, `error:`, `indexError:`, `primitiveFailed`,
`shouldNotImplement`, `subclassResponsibility`, `assert:`,
`doesNotUnderstand:`, `modificationForbiddenAt:value:`,
`methodRemovedByRedefinition`.

The first eight are sent to `self`. The last three are sent by the VM.

### To a mirror (13)

| Method | Primitive | Lines that send it: kernel, tools and checker, tests |
|---|--:|---|
| `instVarAt:` | 91 | 1, 0, 27 |
| `instVarAt:put:` | 92 | 0, 0, 15 |
| `basicAt:` | 1 | 1, 0, 0 |
| `basicAt:put:` | 2 | 1, 0, 0 |
| `basicSize` | 95 | 4, 0, 2 |
| `shallowCopy` | 96 | 1, 0, 1 |
| `become:` | 8 | 3, 0, 2 |
| `setReadOnly:` | 93 | 2, 0, 0 |
| `beReadOnly` | | 0, 0, 3 |
| `beWritable` | | 0, 0, 5 |
| `pointersTo` | (169) | 4, 0, 12 |
| `pointersTo:` | (169) | 5, 10, 14 |
| `pointerCount` | (170) | 0, 2, 11 |

Outside the tests that is 22 lines in the kernel and 12 in the tools
and the checker. The move is small. The tests are most of the users,
and a test module is handed the mirrors.

### Elsewhere (10)

| Method | Goes to | Why |
|---|---|---|
| `at:`, `at:put:`, `size` (1, 2, 95) | The collections that mean them | On Object they read and write the raw indexed slots of any object that has some |
| `copy` | The classes that are data | See the awkward cases |
| `slotAt:` (117) | The sealed classes that use it | 30 lines of the kernel send it, to read their own slots |
| `delay:signal:` (25) | `Delay` | 2 lines send it |
| `emitEvent:fields:` (140) | The object that takes events | 8 lines send it |
| `fork:with:priority:main:exit:` (20) | The task group | 2 lines send it |
| `printNl`, `displayNl` | Away | They write to the Transcript for the caller; nothing sends them |

### The awkward cases

1. **`at:`, `at:put:` and `size` are on Object.** For an Array they are
   its protocol. For a Set built on indexed slots they are a way past
   its rules: `aSet at: 3 put: x` writes its table. They must live on
   the classes whose meaning they are. The senders do not change
   (hundreds of lines send `at:`); a class that relied on inheriting
   them for its own storage must say so with a method of its own.
2. **`slotAt:` is how a sealed class reads itself.** No method of a
   sealed class may name an instance variable, so Behavior, Process and
   their kind read their slots with `self slotAt: n`. It cannot go to a
   mirror: the object needs it. It can only be the object's own, and
   that is stage 3. Until then anyone who holds a Process can read its
   slots. A module does not hold one unless it was handed one or forked
   one.
3. **`copy`.** `copy` is `shallowCopy` and then `postCopy`. A copy has
   the same slots, so it gives no more than the original, with one
   exception that matters: an object whose slots hold a switch. A copy
   of a revocable front, taken before the front is cut, is a front
   that is never cut. If `copy` stays on Object, every class with a
   switch must remember to refuse it, and forgetting is silent. So
   `copy` leaves Object for the classes that are data (collections,
   strings, records). This is the one place where the sort changes how
   ordinary code is written: a new class does not copy unless it says
   it does.
4. **The VM sends three of them.** `doesNotUnderstand:`,
   `modificationForbiddenAt:value:` and `methodRemovedByRedefinition`
   must be found whatever their visibility. The same holds for
   `cannotReturn:` on blocks and the unwinding selectors. Stage 3's
   check needs a rule for sends that the VM makes.
5. **`perform:` stays, and is as safe as the least safe public
   method.** After stage 2 it reaches nothing a plain send could not.
   After stage 3 it reaches public methods only. `respondsTo:` then
   answers for public methods only, or it tells an outsider what an
   object has inside.
6. **`beReadOnly` is an attack as well as a defence.** Whoever holds a
   mutable object could freeze it under its owner, whose next store
   then fails. So freezing is a mirror's, or the owner's. `isReadOnly`
   stays: it only looks.
7. **`halt`** stops the Process that sends it. It stays, and in a
   release image it does nothing, as today.
8. **`value` and `in:` on Object** are conveniences (`x value` answers
   `x`). They reach nothing. They do blur what is a block; that is a
   matter of taste and not of safety.
9. **`printOn:` prints the class's name by default.** A handed object
   tells its class's name to whoever prints it. A class that holds a
   secret writes its own `printOn:`.
10. **The counts are rough.** A line is counted when it has the
    selector's words; a keyword that other selectors share is counted
    too often (`at:`, `in:`, `value`). The mirror heap's selectors are
    not shared, so its counts are close.

### Object's neighbours, by the same rule

Not counted line by line; read from the method lists.

- **BlockClosure** (28 methods): `receiver`, `home` and `method` go to
  a mirror. `fork`, `forkAt:` and `forkedValue` are the task group's
  (the proposal's part 2). The rest stay.
- **Exception** (31): `signalerContext`, `signalContext`,
  `handlerContext`, `receiver` and `frames` go to a mirror.
  `evaluateHandlerIn:`, `searchFrom:`, `outerSearch` and
  `defaultAction` are the exception's own. `messageText`, `signal`,
  `signal:`, `return`, `return:`, `retry`, `retryUsing:`, `pass`,
  `outer`, `resume`, `resume:`, `description` and `isResumable` stay.
- **Behavior** (56) and **Class** (14): `name`, `new`, `new:`,
  `superclass`, `inheritsFrom:`, `includesBehavior:`, `isBehavior`,
  `isMeta`, `printOn:` and `canUnderstand:` stay. Some 60 go to a class
  mirror: the compiler's entries, the method dictionary, the instance
  walks, the subclass lists, the definers, the signatures, the
  categories.
- **Context** (26) and **Process** (17): all of Context is a mirror's
  and the kernel's own. A Process keeps what its owner needs (`terminate`,
  `isTerminated`, `priority`) and gives the debugger's part to a
  mirror.

### What the sort decides

- Stage 2 is small where it was feared large: 13 methods of Object, 34
  lines of users outside the tests.
- The surprise is not reflection. It is `at:`, `size` and `copy`,
  three everyday selectors that are on Object and should not be. They
  are where stage 2 touches ordinary code.
- `slotAt:` shows that stage 3 is not only for failing closed: one
  hole cannot be closed without it.
- The module below adds a fourth finding for stage 3: whether a
  method that is "the object's own" is for the object alone, or for
  its class.
- Not decided here: the five tags' other 450 methods, public or own.
  That is the rest of step N2.

## 2. One module, written by hand

The question: how does code read when it names only what it was handed?

A module that is handed one folder to read, and no network. Its form
is a guess (the file's keys, how a method says it is public); the point
is the reading.

### The module file

```
"NotesAgent/module.st. Never compiled."
Module {
	#name : #NotesAgent,
	#imports : [
		'notes <Directory>',
		'OrderedCollection',
		'WriteStream',
		'String',
		'Error'
	]
}
```

Five names, and the module's own classes, are all there is. `Object`
is the superclass when none is written. Numbers, strings, blocks and
literal arrays are made by the VM as they are today and need no name.

### Its classes

```smalltalk
"NotesAgent/Note.class.st. Never compiled."
Class {
	#name : #Note,
	#instVars : [ 'name <String>', 'firstLine <String>' ]
}

{ #category : #'instance creation', #visibility : #public }
Note class >> name: aString <String> firstLine: aLine <String> ^<Note> [
	^ self new setName: aString firstLine: aLine
]

{ #category : #accessing, #visibility : #public }
Note >> name ^<String> [
	^ name
]

{ #category : #accessing, #visibility : #public }
Note >> firstLine ^<String> [
	^ firstLine
]

{ #category : #initialization }
Note >> setName: aString <String> firstLine: aLine <String> ^<Note> [
	name := aString.
	firstLine := aLine
]
```

```smalltalk
"NotesAgent/Summarizer.class.st. Never compiled."
Class {
	#name : #Summarizer
}

{ #category : #summarizing, #visibility : #public }
Summarizer >> summary ^<String> [
	| found out |
	found := OrderedCollection new.
	notes entries do: [:each | found add: (self noteNamed: each)].
	out := WriteStream on: String new.
	found do: [:note |
		out nextPutAll: note name; nextPutAll: ': '.
		out nextPutAll: note firstLine; cr].
	^ out contents
]

{ #category : #summarizing }
Summarizer >> noteNamed: aName <String> ^<Note> [
	| text |
	text := [notes read: aName]
		on: Error
		do: [:e | ^ Note name: aName firstLine: '(could not be read)'].
	^ Note name: aName firstLine: (self firstLineOf: text)
]

{ #category : #summarizing }
Summarizer >> firstLineOf: aString <String> ^<String> [
	| lines |
	lines := aString lines.
	^ lines isEmpty ifTrue: [''] ifFalse: [lines first]
]
```

It reads as Smalltalk. `notes` reads like an instance variable that
every class of the module has.

Writing five lines found one thing. `self new setName: aString
firstLine: aLine` is how a Smalltalk constructor fills a new object:
the class side sends a setter to another object. `setName:firstLine:`
is not public, so under Newspeak's rule (an object's own methods are
for sends to `self`) that send is refused. The kernel, the tools and
the checker do the same on about 74 lines (a search for `self new`
followed by a keyword message). Three ways out, for stage 3 to choose from: the
setter is public, and then anyone can change a `Note`; or "its own" is
by class and not by object, so that a class and its instances may send
each other's own methods, which keeps the idiom and needs the sender's
class at the send; or a new object is filled another way. The second
is weaker than Newspeak's and fits Smalltalk as it is written.

### What the harness writes

```smalltalk
"In the app's own module. Never compiled."
summarizeNotesWith: source <String> ^<String> [
	| agent |
	^ TaskGroup run: [:group |
		agent := (Module fromSource: source) makeWith: {
			#notes -> (files / 'notes').
			#OrderedCollection -> OrderedCollection.
			#WriteStream -> WriteStream.
			#String -> String.
			#Error -> Error }.
		(agent at: #Summarizer) new summary]
]
```

`files / 'notes'` is read-only (the proposal's part 6: the short form
narrows the most). No network is handed, so there is none. Whatever
the agent's code forks belongs to the group, and has ended when `run:`
answers.

### What the agent cannot write, and what says no

| The agent writes | What happens | Stage |
|---|---|---|
| `Transcript show: 'hello'` | The compiler: "NotesAgent has no name Transcript". The make would refuse the literal anyway | 1 |
| `Smalltalk at: #Compiler` | The same | 1 |
| A method with `<primitive: 148>` | The make refuses it | 0 |
| `thisContext sender` | The make refuses the instruction | 2 |
| `notes instVarAt: 1` | Not understood | 2 |
| `[:x \| x] receiver` on a handed block | Not understood | 2 |
| `notes write: 'a.txt' contents: 'x'` | The handle refuses: it is read-only | The handle |
| `notes read: '../secrets.txt'` | The handle refuses a path that leaves it, as the file primitives do today (HOST-9) | The handle |
| `notes class new` | A `Directory` that reaches nothing | The handle's class |
| `notes rootPath`, a method its author did not mark | Not understood from outside | 3 |
| `#rootPath value: notes`, or `notes perform: #rootPath` | The same: an ordinary send | 3 |
| `aNote setName: 'x' firstLine: 'y'`, from another class | Not understood from outside | 3 |
| Anything to the network | There is no name for it | 1 |

### What a build agent should build, and what it decides

A throwaway, as the task-groups try was. No change to the VM, to the
compilers or to `kernel/`. Ordinary Kajo classes loaded beside the
tools, with a design and results in a directory of `experiments/`.

Build:

1. **A loader.** It reads a module file and its class files. Each
   making defines the classes under names of its own (a number in the
   name), and gives every class of the module the imports and the
   module's class names as class variables, set from what was handed.
   Today the compiler looks a name up in class variables before
   classes, so the module's code compiles as written. A class
   variable's name is capitalized today, so the try writes `Notes`
   where this file writes `notes`, and says what the compiler would
   need for the lower case.
2. **The make's rule, played by Smalltalk.** After each method is
   compiled the loader reads its literals and refuses a class that is
   not one of the module's names. This is not a boundary. It is there
   so that the try refuses what the design would refuse.
3. **A stand-in `Directory`** over the file primitives: `entries`,
   `read:`, `/` (read-only), `writableAt:`, `write:contents:`. And a
   fake one for a test.
4. **Two modules**: `NotesAgent` above, and one model of the tools
   rewritten as a module (the test runner's, which talks only through
   `DevClient`). Each made twice, with a real and a fake platform.
5. **One measurement**, by a rule written first: a loop that names a
   class through a class variable against the same loop with the class
   in the literals, on aligned builds, five interleaved runs.

It decides:

- Whether module code reads right. The owner judges this with both
  modules in hand.
- How long a real import list is. `NotesAgent` has five names; the
  test runner's model will say what a tool needs.
- What a name through a Binding costs, and so whether the kernel's
  own code could ever live in modules.
- What making a module twice costs in time and memory, since each
  making has its own methods.
- What the browser must show for a class that has a module before its
  name.

It does not decide anything about safety: in the try, reflection is
whole and the rule on literals is Smalltalk code that the module could
reach.
