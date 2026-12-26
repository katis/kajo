"A value that is not known yet. value waits for it and answers it, or signals the error that came instead. TaskGroup>>spawn: answers the promise of what its block answers.

A promise is settled once: resolved with a value, broken with an error, or cancelled. value answers when the task has ended, its exit blocks run. Each Process that asks a broken promise gets a copy of the error of its own: the same class and variables, and frames that begin with those of the task that failed. A cancelled one signals TaskCancelled to who asks; no whenResolved: or whenBroken: block runs for it.

valueWithin: gives up after a time: a limit is a cancel with a clock, so the promise is cancelled, for whoever else asks it too, and who gave the limit gets TimedOut.

whenResolved: and whenBroken: do not wait. Sent from the UI's event loop, the block runs there, as an event of its own, unless the group was cancelled meanwhile: no late answer comes to a screen that is gone. Sent from any other Process, it runs in the one that settles the promise, or at once in the sender when that has happened.

value on the event loop would stop the app's screen, so in a development image it is an error there; a release image waits.

Nothing here needs a task behind the promise: Promise new is settled by whoever made it, with resolve: or breakWith:. One that a group should own is made by TaskGroup>>promise."
Class {
	#name : #Promise,
	#superclass : #Object,
	#instVars : [
		'signal',
		'group',
		'task',
		'state',
		'value',
		'reactions',
		'asked'
	]
}

{ #category : #accessing }
Promise >> error ^<Exception | Nil> [
	"What broke it, or nil. Read it; value signals a copy."
	^ state == #broken ifTrue: [value] ifFalse: [nil]
]

{ #category : #accessing }
Promise >> setSignal: aSharedSignal group: aTaskGroupOrNil task: aTaskOrNil [
	signal := aSharedSignal.
	group := aTaskGroupOrNil.
	task := aTaskOrNil.
	asked := false
]

{ #category : #accessing }
Promise >> task ^<GroupTask | Nil> [
	^ task
]

{ #category : #asking }
Promise >> answer [
	"What value answers or signals, once the promise is over or its group has stopped the block of run: that asks."
	group ifNotNil: [:g | g raiseInBlock ifNotNil: [:e | ^ e signal]].
	state == #resolved ifTrue: [^ value].
	state == #broken ifTrue: [^ value detached signal].
	^ TaskCancelled new signal
]

{ #category : #asking }
Promise >> value ^<Dynamic> [
	"Wait until the value is known and answer it. A broken promise signals its error here, a cancelled one TaskCancelled. In the block of a run: whose group has stopped for an error, that error."
	self waitUnless: [false].
	^ self answer
]

{ #category : #asking }
Promise >> valueWithin: milliseconds <Integer> ^<Dynamic> [
	"As value, for at most so long (10 seconds is a number of milliseconds). Then the promise is cancelled and this signals TimedOut; it does not wait for the task to end."
	| limit answered |
	limit := Delay forMilliseconds: milliseconds.
	answered := [
		limit start: signal semaphore.
		self waitUnless: [limit hasPassed]] ensure: [limit stop].
	answered ifTrue: [^ self answer].
	self cancel.
	^ TimedOut new after: milliseconds; signal
]

{ #category : #asking }
Promise >> waitUnless: aBlock [
	"Wait until there is something to answer, and answer true; or until aBlock, looked at with each signal, is true, and answer false."
	| own answered |
	(UIEventLoop isActive and: [Smalltalk isReleaseImage not]) ifTrue: [^ self error: 'value would stop the UI''s event loop: use whenResolved:'].
	own := false.
	signal critical: [asked := true].
	self waitUntil: [
		own := task notNil and: [task process == ProcessorScheduler activeProcess].
		answered := self isOver or: [group notNil and: [group stopsItsBlock]].
		own or: [answered or: aBlock]].
	own ifTrue: [^ self error: 'a task cannot wait for its own value'].
	^ answered
]

{ #category : #asking }
Promise >> whenBroken: aBlock <[Exception, ^Dynamic]> ^<Self> [
	"Run aBlock with the error if the promise breaks. The error is a copy that was not signalled: read it, or signal it."
	self when: #broken do: aBlock
]

{ #category : #asking }
Promise >> whenResolved: aBlock <[Object, ^Dynamic]> ^<Self> [
	"Run aBlock with the value once it is known."
	self when: #resolved do: aBlock
]

{ #category : #private }
Promise >> react [
	"Run the blocks that waited for this, once the promise is settled."
	| blocks |
	signal critical: [blocks := reactions. reactions := nil].
	blocks ifNotNil: [:all | all do: [:each | each first == state ifTrue: [self run: (each at: 2) onLoop: each last]]]
]

{ #category : #private }
Promise >> run: aBlock onLoop: aBoolean [
	| answer |
	answer := state == #broken ifTrue: [value detached] ifFalse: [value].
	aBoolean ifFalse: [^ aBlock cull: answer].
	UIEventLoop soon: [(group notNil and: [group isCancelled]) ifFalse: [aBlock cull: answer]]
]

{ #category : #private }
Promise >> settle: aSymbol with: anObject [
	"Inside the signal's lock. False when it was settled before."
	state isNil ifFalse: [^ false].
	value := anObject.
	state := aSymbol.
	^ true
]

{ #category : #private }
Promise >> settleNow: aSymbol with: anObject [
	"For who settles a promise from outside: whole, so that no terminate leaves it settled and its waiters asleep. The end of a task's Process is what wakes those of a task."
	| done |
	[] ensure: [
		signal critical: [done := self settle: aSymbol with: anObject].
		(done and: [task isNil]) ifTrue: [signal semaphore signal]].
	done ifTrue: [self react].
	^ done
]

{ #category : #private }
Promise >> waitUntil: aBlock [
	"With a group, its wait: that sees to a task that died."
	^ group isNil ifTrue: [signal waitUntil: aBlock] ifFalse: [group waitUntil: aBlock]
]

{ #category : #private }
Promise >> when: aSymbol do: aBlock [
	| now onLoop |
	onLoop := UIEventLoop isActive.
	signal critical: [
		asked := true.
		now := state == aSymbol.
		state isNil ifTrue: [
			reactions isNil ifTrue: [reactions := OrderedCollection new].
			reactions add: {aSymbol. aBlock. onLoop}]].
	now ifTrue: [self run: aBlock onLoop: onLoop]
]

{ #category : #settling }
Promise >> breakWith: anException <Exception> ^<Boolean> [
	"The error that came instead of the value. False, and nothing changes, when the promise was settled before."
	^ self settleNow: #broken with: anException detached
]

{ #category : #settling }
Promise >> cancel ^<Self> [
	"Nobody wants the value any more. The task is asked to stop, and this does not wait for it: its exit blocks run, and a C function it is in returns first. Nothing happens when the promise is settled."
	[] ensure: [signal critical: [
		task isNil
			ifTrue: [(self settle: #cancelled with: nil) ifTrue: [signal semaphore signal]]
			ifFalse: [self isSettled ifFalse: [task ask. signal semaphore signal]]]].
	(task notNil and: [task process == ProcessorScheduler activeProcess and: [self isSettled not]])
		ifTrue: [ProcessorScheduler activeProcess terminateUnwinding]
]

{ #category : #settling }
Promise >> resolve: anObject <Object> ^<Boolean> [
	"The value is anObject. False, and nothing changes, when the promise was settled before."
	^ self settleNow: #resolved with: anObject
]

{ #category : #testing }
Promise >> isBroken ^<Boolean> [
	^ state == #broken
]

{ #category : #testing }
Promise >> isCancelled ^<Boolean> [
	^ state == #cancelled
]

{ #category : #testing }
Promise >> isOver ^<Boolean> [
	"Inside the signal's lock: whether value need not wait: a promise with a task is over when its Process has ended."
	^ state notNil and: [task isNil or: [task hasEnded]]
]

{ #category : #testing }
Promise >> isResolved ^<Boolean> [
	"Whether the value is known. Not true of a broken or a cancelled promise."
	^ state == #resolved
]

{ #category : #testing }
Promise >> isSettled ^<Boolean> [
	^ state notNil
]

{ #category : #testing }
Promise >> isUnheard ^<Boolean> [
	"Whether it broke and nobody has sent value, whenResolved: or whenBroken:."
	^ state == #broken and: [asked not]
]

{ #category : #'instance creation' }
Promise class >> new ^<Promise> [
	^ self basicNew setSignal: SharedSignal new group: nil task: nil; yourself
]
