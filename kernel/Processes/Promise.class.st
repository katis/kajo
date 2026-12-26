"A value that is not known yet. value waits for it and answers it, or signals the error that came instead. TaskGroup>>spawn: answers the promise of what its block answers.

A promise is settled once: resolved with a value, broken with an error, or cancelled. value answers when the task has ended, its exit blocks run. Each Process that asks a broken promise gets a copy of the error of its own: the same class and variables, and frames that begin with those of the task that failed. A cancelled one signals TaskCancelled to who asks; no whenResolved: or whenBroken: block runs for it, only one of whenOver:.

valueWithin: gives up after a time: a limit is a cancel with a clock, so the promise is cancelled, for whoever else asks it too, and who gave the limit gets TimedOut.

whenResolved: and whenBroken: do not wait. Sent from the UI's event loop, the block runs there, as an event of its own, unless the group was cancelled meanwhile: no late answer comes to a screen that is gone. Sent from any other Process, it runs in the one that settles the promise, or at once in the sender when that has happened.

whenOver: gives a block that runs, once, however the promise ends: resolved, broken or cancelled, by its task, by a cancel, by the end of its group, or found dead by who waits; it gets the promise. It runs where the others would, and the event loop's rule holds for it too. No ask of the Process that runs it cuts it, or keeps it from its turn, so it is short, as an exit block is: a group waits for it. Use it to give back what was taken for an answer. A subclass that must hear of a cancel sends whenOver: to itself.

value on the event loop would stop the app's screen, so in a development image it is an error there; a release image waits.

Nothing here needs a task behind the promise: Promise new is settled by whoever made it, with resolve: or breakWith:. One that a group should own is made by TaskGroup>>promise, or promiseOf: for a subclass."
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
	| me own answered |
	(UIEventLoop isActive and: [Smalltalk isReleaseImage not]) ifTrue: [^ self error: 'value would stop the UI''s event loop: use whenResolved:'].
	me := ProcessorScheduler activeProcess.
	self waitUntil: [
		asked ifFalse: [self noteAsked].
		own := task notNil and: [task process == me].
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
Promise >> whenOver: aBlock <[Promise, ^Dynamic]> ^<Self> [
	"Run aBlock with the promise once it is over, however it ended. It counts as asking."
	[] ensure: [self when: #over do: aBlock]
]

{ #category : #asking }
Promise >> whenResolved: aBlock <[Object, ^Dynamic]> ^<Self> [
	"Run aBlock with the value once it is known."
	self when: #resolved do: aBlock
]

{ #category : #private }
Promise >> noteAsked [
	"Inside the signal's lock. A group keeps a broken promise of its own for its end only while nobody has asked it."
	asked := true.
	(state == #broken and: [task isNil and: [group notNil]]) ifTrue: [group letGo: self]
]

{ #category : #private }
Promise >> react [
	"In the Process that settled the promise, after it: run the blocks that waited for the value or the error. Nobody adds one once it is settled."
	| blocks |
	blocks := reactions.
	reactions := nil.
	blocks isNil ifFalse: [blocks do: [:each | each first == state ifTrue: [self run: (each at: 2) for: state onLoop: each last]]]
]

{ #category : #private }
Promise >> run: aBlock for: aSymbol onLoop: aBoolean [
	| argument |
	argument := aSymbol == #over ifTrue: [self] ifFalse: [aSymbol == #broken ifTrue: [value detached] ifFalse: [value]].
	aBoolean ifFalse: [^ aBlock cull: argument].
	UIEventLoop soon: [(group notNil and: [group isCancelled]) ifFalse: [aBlock cull: argument]]
]

{ #category : #private }
Promise >> settle: aSymbol with: anObject [
	"Inside the signal's lock, in a step of change:. False when it was settled before."
	state isNil ifFalse: [^ false].
	value := anObject.
	state := aSymbol.
	reactions isNil ifFalse: [signal ended: self].
	(task isNil and: [group notNil and: [aSymbol ~~ #broken or: [asked]]]) ifTrue: [group letGo: self].
	^ true
]

{ #category : #private }
Promise >> settleNow: aSymbol with: anObject [
	"For who settles a promise from outside: whole, so that no terminate leaves it settled and its waiters asleep. The end of a task's Process is what wakes those of a task."
	| done |
	signal change: [
		done := self settle: aSymbol with: anObject.
		(done and: [task isNil]) ifTrue: [signal wake]].
	done ifTrue: [self react].
	^ done
]

{ #category : #private }
Promise >> tellOver [
	"In the Process that ended the promise, in an exit block (SharedSignal>>change:)."
	| given |
	given := reactions.
	state == #cancelled ifTrue: [reactions := nil].
	self tellOver: given from: 1
]

{ #category : #private }
Promise >> tellOver: given from: start [
	"An error in one block does not keep the next from its turn."
	| index each |
	index := start.
	[index > given size ifTrue: [^ self].
	(each := given at: index) first == #over] whileFalse: [index := index + 1].
	index = given size ifTrue: [^ self run: (each at: 2) for: #over onLoop: each last].
	[self run: (each at: 2) for: #over onLoop: each last] ensure: [self tellOver: given from: index + 1]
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
		self noteAsked.
		now := state notNil and: [aSymbol == #over or: [state == aSymbol]].
		state isNil ifTrue: [
			reactions isNil ifTrue: [reactions := OrderedCollection new].
			reactions add: {aSymbol. aBlock. onLoop}]].
	now ifTrue: [self run: aBlock for: aSymbol onLoop: onLoop]
]

{ #category : #settling }
Promise >> breakWith: anException <Exception> ^<Boolean> [
	"The error that came instead of the value. False, and nothing changes, when the promise was settled before."
	^ self settleNow: #broken with: anException detached
]

{ #category : #settling }
Promise >> cancel ^<Self> [
	"Nobody wants the value any more. The task is asked to stop, and this does not wait for it: its exit blocks run, and a C function it is in returns first. Nothing happens when the promise is settled."
	signal change: [self isSettled ifFalse: [
		task isNil ifTrue: [self settle: #cancelled with: nil] ifFalse: [task ask].
		"With no Process to end, nobody else signals."
		self isSettled ifTrue: [signal wake]]].
	(task notNil and: [task process == ProcessorScheduler activeProcess and: [self isSettled not]])
		ifTrue: [ProcessorScheduler activeProcess terminateUnwinding]
]

{ #category : #settling }
Promise >> resolve: anObject <Object> ^<Boolean> [
	"The value is anObject. False, and nothing changes, when the promise was settled before."
	^ self settleNow: #resolved with: anObject
]

{ #category : #testing }
Promise >> isAsked ^<Boolean> [
	"Whether somebody has sent value, whenResolved:, whenBroken: or whenOver:."
	^ asked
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
	"Whether it broke and nobody has asked (isAsked)."
	^ state == #broken and: [asked not]
]

{ #category : #'instance creation' }
Promise class >> new ^<Promise> [
	^ self basicNew setSignal: SharedSignal new group: nil task: nil; yourself
]
