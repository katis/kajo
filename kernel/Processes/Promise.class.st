"A value that is not known yet. value waits for it and answers it, or signals the error that came instead. TaskGroup>>spawn: answers the promise of what its block answers.

A promise is settled once: resolved with a value, broken with an error, or cancelled. value answers when the task has ended, its exit blocks run. Each Process that asks a broken promise gets a copy of the error of its own: the same class and variables, and frames that begin with those of the task that failed. A cancelled one signals TaskCancelled to who asks; no whenResolved: or whenBroken: block runs for it, only one of whenOver:.

valueWithin: gives up after a time: a limit is a cancel with a clock, so the promise is cancelled, for whoever else asks it too, and who gave the limit gets TimedOut.

whenResolved: and whenBroken: do not wait. Sent from the UI's event loop, the block runs there, as an event of its own, unless the group was cancelled meanwhile: no late answer comes to a screen that is gone. Sent from any other Process, it runs in the one that settles the promise, or at once in the sender when that has happened.

whenOver: gives a block that runs, once, however the promise ends: resolved, broken or cancelled, by its task, by a cancel, by the end of its group, or found dead by who waits; it gets the promise. It runs where the others would, and the event loop's rule holds for it too. No ask of the Process that runs it cuts it, or keeps it from its turn, so it is short, as an exit block is: a group waits for it. Use it to give back what was taken for an answer. A subclass that must hear of a cancel sends whenOver: to itself.

value on the event loop would stop the app's screen, so in a development image it is an error there; a release image waits.

Nothing here needs a task behind the promise: Promise new is settled by whoever made it, with resolve: or breakWith:. One that a group should own is made by TaskGroup>>promise, or promiseOf: for a subclass.

Who carries a promise and does not want its value, as a connection does (RemoteConnection), has messages of its own: hearOfEnd: tells it of the end and does not count as asking, and hearNoMore: takes that back; resolveApart: and breakApartWith: settle it and run nobody's block in the sender; beAsked says that its error goes on to somebody. A subclass that has something to do around a wait redefines whileWaiting:."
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
		'asked',
		'carriers'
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
	"Wait until there is something to answer, and answer true; or until aBlock, looked at with each signal, is true, and answer false. No error is signalled inside whileWaiting:, so whoever redefines it sees its block come back, or the Process end."
	| me own answered |
	(UIEventLoop isActive and: [Smalltalk isReleaseImage not]) ifTrue: [^ self error: 'value would stop the UI''s event loop: use whenResolved:'].
	me := ProcessorScheduler activeProcess.
	self whileWaiting: [self waitUntil: [
		asked ifFalse: [self noteAsked].
		own := task notNil and: [task process == me].
		answered := self isOver or: [group notNil and: [group stopsItsBlock]].
		own or: [answered or: aBlock]]].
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

{ #category : #carrying }
Promise >> beAsked ^<Self> [
	"It counts as asked from now on: its error, if it breaks, goes on to somebody by another way."
	[] ensure: [signal critical: [self noteAsked]]
]

{ #category : #carrying }
Promise >> breakApartWith: anException <Exception> ^<Self> [
	"As breakWith:, for a sender that must run nobody's block (resolveApart:)."
	self settleApart: #broken with: anException detached
]

{ #category : #carrying }
Promise >> hasCarrier ^<Boolean> [
	"Whether a block of hearOfEnd: waits for the end."
	^ carriers notNil
]

{ #category : #carrying }
Promise >> hearNoMore: aBlock ^<Self> [
	"Take back a block given with hearOfEnd:. Nothing happens for one that is not there, or once the promise is settled: the blocks are then in the hands of who tells them, outside the lock (tellOver), and each has its turn."
	[] ensure: [signal critical: [state isNil ifTrue: [
		carriers == aBlock ifTrue: [carriers := nil] ifFalse: [
			carriers class == IdentitySet ifTrue: [
				carriers remove: aBlock ifAbsent: [nil].
				carriers isEmpty ifTrue: [carriers := nil]]]]]]
]

{ #category : #carrying }
Promise >> hearOfEnd: aBlock <[Promise, ^Dynamic]> ^<Self> [
	"Run aBlock with the promise once, however it ends, as whenOver: does, for one who carries it: that is not asking, so an error that nobody asks for is still the group's. The block runs in the Process that ends the promise, never on the event loop for the sender's sake, and also when the whole group is cancelled. It is short and waits for nothing. Any number of blocks may be given, and they run in no order; the same one twice is one."
	[] ensure: [ | now |
		signal critical: [(now := state notNil) ifFalse: [
			carriers isNil ifTrue: [carriers := aBlock] ifFalse: [
				carriers class == IdentitySet ifFalse: [carriers := IdentitySet new add: carriers; yourself].
				carriers add: aBlock]]].
		now ifTrue: [aBlock cull: self]]
]

{ #category : #carrying }
Promise >> resolveApart: anObject <Object> ^<Self> [
	"As resolve:, for a sender that must run nobody's block, because others wait for what it does next: with a block of whenResolved: or whenOver: to run, a Process of its own settles the promise and runs it. With none the promise is settled when this answers. Nothing happens when it was settled before."
	self settleApart: #resolved with: anObject
]

{ #category : #carrying }
Promise >> whileWaiting: aBlock <[^Dynamic]> ^<Self> [
	"Evaluate aBlock, which waits until the promise is over or the waiter gives up. Here for a subclass to redefine that has something to do before and after a wait; it evaluates aBlock once and signals no error. A Process that is terminated in its wait does not come back from aBlock."
	aBlock value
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
	(reactions isNil and: [carriers isNil]) ifFalse: [signal ended: self].
	(task isNil and: [group notNil and: [aSymbol ~~ #broken or: [asked]]]) ifTrue: [group letGo: self].
	^ true
]

{ #category : #private }
Promise >> settleApart: aSymbol with: anObject [
	"Whether there is a block to run is read in the step that settles: one given later runs in who gives it."
	| given |
	signal change: [
		(given := state isNil and: [reactions notNil]) ifFalse: [
			((self settle: aSymbol with: anObject) and: [task isNil]) ifTrue: [signal wake]]].
	given ifTrue: [[self settleNow: aSymbol with: anObject] fork]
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
Promise >> tellCarriers: aCollection [
	"There can be very many: one after another, and not one inside the other. One that fails, or ends the Process, leaves the rest their turn; only such ones nest."
	[[aCollection isEmpty] whileFalse: [aCollection removeFirst cull: self]]
		ensure: [aCollection isEmpty ifFalse: [self tellCarriers: aCollection]]
]

{ #category : #private }
Promise >> tellOver [
	"In the Process that ended the promise, in an exit block (SharedSignal>>change:). The carrier first."
	| given heard |
	given := reactions.
	heard := carriers.
	carriers := nil.
	state == #cancelled ifTrue: [reactions := nil].
	heard isNil ifTrue: [^ self tellOver: given from: 1].
	[heard class == IdentitySet
		ifTrue: [self tellCarriers: (OrderedCollection withAll: heard)]
		ifFalse: [heard cull: self]] ensure: [self tellOver: given from: 1]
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
Promise class >> new ^<Instance> [
	^ self basicNew setSignal: SharedSignal new group: nil task: nil; yourself
]
