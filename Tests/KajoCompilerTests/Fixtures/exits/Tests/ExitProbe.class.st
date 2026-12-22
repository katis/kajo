"Calling C, part 2, step 0 a (docs/modules/ffi-buffers.md): a Process in each exit the kernel has (Mutex, Semaphore and Monitor critical:, Smalltalk registry:, a bare ensure: and ifCurtailed:), terminated by the test at a chosen poll; the probes say whether each lock is free and whether each exit block ran once and whole."
Class {
	#name : #ExitProbe,
	#superclass : #Object,
	#classVars : [
		'M',
		'S',
		'Mon',
		'A',
		'B',
		'Sink',
		'Entered',
		'R',
		'V',
		'W'
	]
}

{ #category : #probing }
ExitProbe class >> setUp [
	M := Mutex new.
	S := Semaphore forMutualExclusion.
	Mon := Monitor new.
	A := 0.
	B := 0.
	Entered := 0.
	R := 0.
	V := 0.
	W := 0.
	^ 0
]

{ #category : #probing }
ExitProbe class >> work [
	"A few sends and a loop: polls inside a protected block and inside an exit block."
	1 to: 3 do: [:i | Sink := i printString].
	^ Sink
]

{ #category : #probing }
ExitProbe class >> mutexRun [
	M critical: [self work].
	^ 1
]

{ #category : #probing }
ExitProbe class >> semaphoreRun [
	S critical: [self work].
	^ 1
]

{ #category : #probing }
ExitProbe class >> monitorRun [
	Mon critical: [self work].
	^ 1
]

{ #category : #probing }
ExitProbe class >> registryRun [
	Smalltalk registry: [self work].
	^ 1
]

{ #category : #probing }
ExitProbe class >> ensureRun [
	[R := 1. self work] ensure: [A := A + 1. self work. B := B + 1].
	^ 1
]

{ #category : #probing }
ExitProbe class >> curtailRun [
	[self work] ifCurtailed: [A := A + 1. self work. B := B + 1].
	^ 1
]

{ #category : #probing }
ExitProbe class >> returnRun [
	"The exit block of an ensure: left by a non-local return, run by the unwinder (Context>>resume:through:)."
	self returnThrough.
	^ 1
]

{ #category : #probing }
ExitProbe class >> returnThrough [
	[R := 1. self work. ^ 2] ensure: [A := A + 1. self work. B := B + 1].
	^ 3
]

{ #category : #probing }
ExitProbe class >> curtailReturnRun [
	"The exit block of an ifCurtailed: left by a non-local return, run by the unwinder."
	self curtailThrough.
	^ 1
]

{ #category : #probing }
ExitProbe class >> curtailThrough [
	[R := 1. self work. ^ 2] ifCurtailed: [A := A + 1. self work. B := B + 1].
	^ 3
]

{ #category : #probing }
ExitProbe class >> enterMutex [
	M critical: [Entered := Entered + 1].
	^ 1
]

{ #category : #probing }
ExitProbe class >> enterSemaphore [
	S critical: [Entered := Entered + 1].
	^ 1
]

{ #category : #probing }
ExitProbe class >> enterMonitor [
	Mon critical: [Entered := Entered + 1].
	^ 1
]

{ #category : #probing }
ExitProbe class >> enterRegistry [
	Smalltalk registry: [Entered := Entered + 1].
	^ 1
]

{ #category : #probing }
ExitProbe class >> mutexExcess [
	^ (M instVarAt: 1) excessSignals
]

{ #category : #probing }
ExitProbe class >> semaphoreExcess [
	^ S excessSignals
]

{ #category : #probing }
ExitProbe class >> monitorExcess [
	^ (Mon instVarAt: 1) excessSignals
]

{ #category : #probing }
ExitProbe class >> ranA [
	^ A
]

{ #category : #probing }
ExitProbe class >> ranR [
	"1 once the protected block of ensureRun or returnThrough began: its exit block must then run."
	^ R
]

{ #category : #probing }
ExitProbe class >> ranB [
	^ B
]

{ #category : #probing }
ExitProbe class >> nestedReturnRun [
	"An exit block that calls a method whose own exit block returns (^ 2): the method answers 2 to the outer block, which runs to its end, whatever terminated the Process meanwhile."
	[R := 1. self work] ensure: [A := A + 1. V := self returnFromExit. self work. B := B + 1].
	W := 1.
	^ 1
]

{ #category : #probing }
ExitProbe class >> returnFromExit [
	[self work] ensure: [self work. ^ 2].
	^ 3
]

{ #category : #probing }
ExitProbe class >> nestedHandledRun [
	"As nestedReturnRun, the inner exit block left by an exception's return."
	[R := 1. self work] ensure: [A := A + 1. V := self handledFromExit. self work. B := B + 1].
	W := 1.
	^ 1
]

{ #category : #probing }
ExitProbe class >> handledFromExit [
	^ [[self work] ensure: [self work. Error signal: 'x'. 3]] on: Error do: [:e | e return: 2]
]

{ #category : #probing }
ExitProbe class >> leaveRun [
	"An exit block that returns, under a pending one: a termination while it returns is not lost."
	self leaveFromExit.
	self work.
	W := 1.
	^ 1
]

{ #category : #probing }
ExitProbe class >> leaveFromExit [
	[[self work] ensure: [self work. ^ 2]] ensure: [R := 1. A := A + 1. self work. B := B + 1].
	^ 3
]

{ #category : #probing }
ExitProbe class >> ranV [
	^ V
]

{ #category : #probing }
ExitProbe class >> wentOn [
	"1 once the Process went on past everything: never after a termination."
	^ W
]

{ #category : #probing }
ExitProbe class >> notesRun [
	"The unwinding's own notes take a lock: a Process terminated while it gives that lock back notes its own block."
	Unwinding note: [] for: self.
	Unwinding forget: self.
	^ 1
]

{ #category : #probing }
ExitProbe class >> enterNotes [
	Unwinding blockOf: self.
	^ 1
]

{ #category : #probing }
ExitProbe class >> helperRun [
	"Calling C, part 4e, step 0d: the helper's block, with an exit inside it, on the main worker; the Process is any again after it (W: 1 when it went on past the helper, any)."
	ProcessorScheduler onMainDo: [[R := 1. self work] ensure: [A := A + 1. self work. B := B + 1]].
	ProcessorScheduler activeProcess isMainAffine ifFalse: [W := 1].
	^ 1
]

{ #category : #probing }
ExitProbe class >> helperFree [
	"1 when the helper runs a block on the main worker and leaves its Process any afterwards."
	| inside |
	inside := ProcessorScheduler onMainDo: [ProcessorScheduler activeProcess isMainAffine].
	^ (inside and: [ProcessorScheduler activeProcess isMainAffine not]) ifTrue: [1] ifFalse: [0]
]

