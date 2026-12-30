"Owns the tasks it starts. When the group ends, everything in it has ended; an error in a task always reaches somebody. The protocol was checked as a model first, and docs/models/task-group.md holds its rules.

	TaskGroup run: [:group | user := group spawn: [db loadUser]. mail := group spawn: [db loadMail]. self show: user value with: mail value]

run: answers what its block answers, once every task has ended. The first error of a task stops the others and is signalled where run: was sent. However the block is left (an error, a return, a terminate), the tasks are stopped and waited for.

TaskGroup run: aBlock within: 10 seconds is the same with a limit: when the time has passed the tasks are stopped and TimedOut is signalled. A failure and a limit stop the tasks, never the block of run:.

TaskGroup independent is a group whose tasks fail alone. onError:do: gives a block for their errors; an error with no block is told to who has asked the task's promise by then, and is written on the Transcript when nobody has. Whoever made the group sends cancel when it is no longer wanted, and wait to know that everything has ended.

What to know:
 - spawn: starts a task and answers its Promise. In a group that has stopped it starts nothing and answers a cancelled promise.
 - [...] fork inside the block of run: goes to no group and outlives it. Write group spawn: [...].
 - A failure does not stop the block of run:, which runs in the sender's own Process. Wait there for a task with the value of its promise: in a group that has stopped it signals the first error. A block that handles that error and goes on still gets the group's error from run:, once the block has ended: the group did fail. A block that waits for anything else a task owed it holds run: for ever.
 - cancel waits for nothing. After it tasks may still run their exit blocks, an onError:do: block or a C function; wait answers when they have ended. Cancelling is not an error: ensure: blocks run, no on:do: sees it.
 - A task that cancels its own group ends in its cancel, after the exit block it is in, if any.
 - The block of onError:do: runs in the task that failed, and no cancel cuts it. It may send cancel, to its own group or another. It should not send wait: two such blocks that cancel and then wait for each other's group wait for ever. Leave the wait to who owns the group.
 - wait, run: and run:within: would stop the app's screen on the UI's event loop, so in a development image they are errors there, as value is; a release image waits. Start a Process that waits, or use whenResolved:.
 - wait is an error for a group the sender runs inside: the group of its task, one whose run: block it is in, and every group around those.
 - Process>>terminate of the Process in run: gives up after Process unwindBudgetMs. Its tasks have been asked to stop by then, and end on their own.
 - atMost: limits how many tasks run at once; the others wait for a place. A task that waits for one that has no place yet can wait for ever: do not spawn in a limited group from its own tasks and then ask the value.
 - An exit block that never ends holds its group.
 - A run: whose group somebody cancels signals nothing for it: it answers what its block answers. A block that asks a cancelled promise gets TaskCancelled.
 - promise answers one that somebody else settles, a call that a task did not make. The group waits for it as for a task; cancel cancels it and waits for nobody. When it broke and nobody has asked it (value, whenResolved:, whenBroken: or whenOver:) by the time the group ends, its error is the group's, as a task's is. promiseOf: does the same for a subclass of Promise.
 - An eventual send (receiver <- message) in the block of a run: or in a task belongs to the group: the group waits for the answer, its cancel ends the call, and an error that nobody asks for is the group's (RemotePromise). One sent by a Process in no group belongs to nobody: ask for its value.
 - A group keeps nothing of a task that has ended, neither the task nor what it answered: whoever holds the promise does.
 - An independent group made in a task is not cancelled with the task. Send cancel in an ensure:. It counts as made inside the task's group: none of its tasks may wait for that one. TaskGroup outermost is inside no group, for what outlives its maker."
Class {
	#name : #TaskGroup,
	#superclass : #Object,
	#instVars : [
		'signal',
		'tasks',
		'leaving',
		'outer',
		'independent',
		'closed',
		'cancelled',
		'handlers',
		'runner',
		'first',
		'taken',
		'promises',
		'clock',
		'limit',
		'running',
		'queue'
	]
}

{ #category : #accessing }
TaskGroup >> atMost: aNumber <Integer> ^<Self> [
	"At most so many tasks run at once from now on; the others start as places come free, in the order they were spawned."
	aNumber < 1 ifTrue: [^ self error: 'atMost: takes a number of 1 or more'].
	[] ensure: [signal critical: [limit := aNumber. self startQueued]]
]

{ #category : #accessing }
TaskGroup >> outer ^<TaskGroup | Nil> [
	"The group this one was made in: the one whose run: block its maker was in, or else the one of its maker's task."
	^ outer
]

{ #category : #accessing }
TaskGroup >> promise ^<Promise> [
	"A promise with no task behind it, that belongs to the group: whoever has it settles it, with resolve: or breakWith:. Cancelled already in a group that has stopped."
	^ self promiseOf: Promise
]

{ #category : #accessing }
TaskGroup >> promiseOf: aPromiseClass <Promise class> ^<Promise> [
	"As promise, one of aPromiseClass, a subclass of Promise with variables of its own to set. The group makes it, so it has the group's lock from the start and nobody can ask or settle it with another."
	| p |
	p := aPromiseClass basicNew setSignal: signal group: self task: nil; yourself.
	[] ensure: [signal critical: [
		closed ifTrue: [p settle: #cancelled with: nil] ifFalse: [promises add: p]]].
	^ p
]

{ #category : #accessing }
TaskGroup >> setIndependent: aBoolean [
	self setIndependent: aBoolean outer: TaskGroup enclosing
]

{ #category : #accessing }
TaskGroup >> setIndependent: aBoolean outer: aTaskGroupOrNil [
	independent := aBoolean.
	signal := SharedSignal new.
	leaving := OrderedCollection new.
	closed := false.
	cancelled := false.
	taken := false.
	handlers := #().
	promises := IdentitySet new.
	running := 0.
	queue := OrderedCollection new.
	outer := aTaskGroupOrNil
]

{ #category : #errors }
TaskGroup >> handlerFor: anException [
	handlers do: [:each | (each first handles: anException) ifTrue: [^ each last]].
	^ nil
]

{ #category : #errors }
TaskGroup >> hear: anError told: aBoolean [
	"An error that run: does not signal: the group's block for it, or a report, but for one that who asked is told."
	(self handlerFor: anError)
		ifNil: [aBoolean ifFalse: [anError reportUnhandled]]
		ifNotNil: [:handler | handler cull: anError]
]

{ #category : #errors }
TaskGroup >> onError: anExceptionClass <Exception class | ExceptionSet> do: aBlock <[Exception, ^Dynamic]> ^<Self> [
	"aBlock runs with each error of a task that anExceptionClass handles, in that task, before it ends; the first block given that fits. An error of a task that died of a VM error is only reported: its Process is gone."
	independent ifFalse: [^ self error: 'onError:do: is for an independent group; run: signals the first error'].
	signal critical: [handlers := handlers , {{anExceptionClass. aBlock}}]
]

{ #category : #errors }
TaskGroup >> raiseInBlock [
	"The error value signals in the block of run: of a group that has stopped for one, or nil: a copy, and it counts as raised from now on."
	self stopsItsBlock ifFalse: [^ nil].
	taken := true.
	^ first detached
]

{ #category : #errors }
TaskGroup >> record: anError [
	"Inside the lock: whether anError is the one that run: signals. It is when it is the first, and it stops the group."
	(independent or: [closed]) ifTrue: [^ false].
	first := anError.
	self stop.
	^ true
]

{ #category : #errors }
TaskGroup >> seeTo: aDeadTask [
	"Inside the lock: the task's place is free and its promise breaks, unless it had its value. The error, when it is to be reported."
	| e told |
	self forget: aDeadTask.
	aDeadTask promise isSettled ifTrue: [^ nil].
	e := Error new messageText: 'a task ended without unwinding (a VM error, or its Process was ended where it stood)'; yourself.
	told := self tellsWhoAsked: aDeadTask.
	aDeadTask promise settle: #broken with: e.
	^ ((self record: e) or: [told]) ifTrue: [nil] ifFalse: [e]
]

{ #category : #errors }
TaskGroup >> seeToTheDead [
	"A signal came that nobody had told of. A task that died of a VM error, or was ended where it stood, told nobody: it is a failure like any other, found by whoever waits. Whole, as a task's own failure is. Another waiter may have looked meanwhile."
	[] ensure: [
		| dead unheard |
		dead := OrderedCollection new.
		unheard := OrderedCollection new.
		signal changeInExit: [signal isUnexplained ifTrue: [
			self tasksDo: [:t | t isDead ifTrue: [dead add: t]].
			signal explained: dead size.
			dead do: [:t | (self seeTo: t) ifNotNil: [:e | unheard add: e]].
			self startQueued]].
		unheard do: [:e | e reportUnhandled].
		dead do: [:t | t promise react]]
]

{ #category : #errors }
TaskGroup >> seeToTheUnasked [
	"In an exit block, where the group ends: a promise that broke and that nobody asked is a failure like a task's."
	| unheard |
	promises isEmpty ifTrue: [^ self].
	unheard := OrderedCollection new.
	signal changeInExit: [ | open |
		open := IdentitySet new.
		promises do: [:p | p isUnheard ifTrue: [unheard add: p error] ifFalse: [open add: p]].
		promises := open.
		unheard := unheard reject: [:e | self record: e]].
	unheard do: [:e | self hear: e told: false]
]

{ #category : #errors }
TaskGroup >> stopsItsBlock ^<Boolean> [
	"Whether the running Process is in the block of this run: and the group has stopped for an error."
	^ first notNil and: [runner == ProcessorScheduler activeProcess]
]

{ #category : #errors }
TaskGroup >> task: aTask failedWith: anError [
	"Run in the task, in an exit block: no ask cuts it. The promise breaks and, in a run:, the first error stops the others, in one step. Any other error goes to the group's block for it, to who asked, or is reported."
	| raised told |
	signal changeInExit: [
		told := self tellsWhoAsked: aTask.
		aTask promise settle: #broken with: anError.
		raised := self record: anError].
	raised ifFalse: [self hear: anError told: told].
	aTask promise react
]

{ #category : #errors }
TaskGroup >> tellsWhoAsked: aTask ^<Boolean> [
	"Inside the lock, as the promise breaks: whether somebody has asked it, who is told. In a run: the error is the group's all the same."
	^ independent and: [aTask promise isAsked]
]

{ #category : #private }
TaskGroup >> add: aTask [
	"Inside the lock."
	aTask next: tasks.
	tasks isNil ifFalse: [tasks previous: aTask].
	tasks := aTask
]

{ #category : #private }
TaskGroup >> allEnded [
	"Inside the lock: whether every task has ended. One that died, and that nobody has seen to, has not. The clock of a limit counts only once the group has stopped."
	(tasks isNil or: [closed not and: [tasks == clock and: [tasks next isNil]]]) ifFalse: [^ false].
	[leaving isEmpty] whileFalse: [
		leaving first isTerminated ifFalse: [^ false].
		leaving removeFirst].
	^ promises allSatisfy: [:p | p isSettled]
]

{ #category : #private }
TaskGroup >> dequeue: aTask [
	"Inside the lock: one that was cancelled as it waited for a place."
	self remove: aTask.
	queue remove: aTask ifAbsent: [nil]
]

{ #category : #private }
TaskGroup >> forget: aTask [
	"Inside the lock: a task whose Process does nothing more; its place is free."
	self remove: aTask.
	aTask == clock ifTrue: [clock := nil] ifFalse: [running := running - 1]
]

{ #category : #private }
TaskGroup >> letGo: aPromise [
	"Inside the lock: a promise with no task that is over, and that nobody need hear of at the group's end."
	promises remove: aPromise ifAbsent: [nil]
]

{ #category : #private }
TaskGroup >> remove: aTask [
	"Inside the lock. Nothing happens for one that is not there."
	| next previous |
	next := aTask next.
	previous := aTask previous.
	previous isNil ifTrue: [tasks == aTask ifFalse: [^ self]. tasks := next] ifFalse: [previous next: next].
	next isNil ifFalse: [next previous: previous].
	aTask next: nil; previous: nil
]

{ #category : #private }
TaskGroup >> startNow: aTask [
	running := running + 1.
	aTask start: signal semaphore
]

{ #category : #private }
TaskGroup >> startQueued [
	"Inside the lock, and in an exit block: start tasks while there are places."
	[queue notEmpty and: [running < limit]] whileTrue: [self startNow: queue removeFirst]
]

{ #category : #private }
TaskGroup >> stop [
	"Inside the lock, in a step of change:: from now on nothing starts, and every task has its mark and its ask before anybody waits for one. A promise with no task is over at once: the signal wakes who waits for it."
	| open |
	closed := true.
	queue := OrderedCollection new.
	self tasksDo: [:t | t ask].
	open := promises.
	promises := IdentitySet new.
	open do: [:p | (p settle: #cancelled with: nil) ifFalse: [promises add: p]].
	signal wake
]

{ #category : #private }
TaskGroup >> taskIsOver: aTask [
	"The task's last act, in its exit block: its place is free, and the group forgets it. Its Process has still to end, and wait answers after that: the group keeps the Process until somebody finds it ended, and it says here that its signal will come."
	signal changeInExit: [
		aTask over.
		self forget: aTask.
		[leaving notEmpty and: [leaving first isTerminated]] whileTrue: [leaving removeFirst].
		leaving size > 32 ifTrue: [leaving := leaving reject: [:p | p isTerminated]].
		leaving addLast: aTask process.
		signal explain.
		self startQueued]
]

{ #category : #private }
TaskGroup >> tasksDo: aBlock [
	"Inside the lock: with each task whose last act is not done. aBlock may remove the one it gets."
	| task next |
	task := tasks.
	[task isNil] whileFalse: [
		next := task next.
		aBlock value: task.
		task := next]
]

{ #category : #private }
TaskGroup >> waitUntil: aBlock [
	"Wait until aBlock, evaluated inside the lock, and see to a task that died meanwhile. No wait looks at every task for one: a signal that nobody told of says that there is one."
	| dead |
	[signal waitUntil: [ | so |
		so := aBlock value.
		(dead := signal isUnexplained) or: [so]].
	dead] whileTrue: [self seeToTheDead]
]

{ #category : #running }
TaskGroup >> cancel ^<Self> [
	"Stop every task, and start no other. Waits for nothing, whoever sends it."
	| sender |
	[] ensure: [
		signal changeInExit: [ | me |
			me := ProcessorScheduler activeProcess.
			cancelled := true.
			self tasksDo: [:t | t process == me ifTrue: [sender := t]].
			self stop].
		self seeToTheUnasked].
	"A Process cannot ask itself. This is what an ask makes it run: an exit block it is in, an onError:do: block among them, is finished first."
	sender ifNotNil: [:t | t process terminateUnwinding]
]

{ #category : #running }
TaskGroup >> spawn: aBlock <[^Dynamic]> ^<Promise> [
	"Start aBlock as a task of the group and answer the promise of what it answers. In a group that has stopped nothing starts, and the promise is cancelled."
	| task |
	task := GroupTask basicNew setGroup: self block: aBlock signal: signal; yourself.
	[] ensure: [signal critical: [self start: task]].
	^ task promise
]

{ #category : #running }
TaskGroup >> wait ^<Self> [
	"Wait until every task has ended. An error for a group the sender runs inside, and on the UI's event loop."
	TaskGroup wouldStopTheEventLoop ifTrue: [^ self error: 'wait would stop the UI''s event loop: send it in another Process'].
	(self encloses: TaskGroup enclosing) ifTrue: [^ self error: 'wait: the sender runs inside this group, which cannot end before it does'].
	self waitUntil: [self allEnded]
]

{ #category : #'running a block' }
TaskGroup >> close [
	"The exit of run:, in its ensure:: cancel, and then the wait."
	signal changeInExit: [self stop].
	self waitUntil: [self allEnded].
	self seeToTheUnasked.
	runner := nil
]

{ #category : #'running a block' }
TaskGroup >> encloses: aTaskGroupOrNil ^<Boolean> [
	| g |
	g := aTaskGroupOrNil.
	[g isNil] whileFalse: [
		g == self ifTrue: [^ true].
		g := g outer].
	^ false
]

{ #category : #'running a block' }
TaskGroup >> evaluate: aBlock [
	"The frame by which TaskGroup enclosing finds that a Process is in the block of this run: (marked as GroupTask>>runTask is; busy is temp 3 here too, after the argument)."
	<handler>
	| unused2 busy |
	busy := true.
	^ aBlock cull: self
]

{ #category : #'running a block' }
TaskGroup >> run: aBlock within: millisecondsOrNil [
	"The block, the wait, the exit. An error that was recorded and that nobody was given, because this was left another way, is reported."
	| answer |
	TaskGroup wouldStopTheEventLoop ifTrue: [^ self error: 'run: would stop the UI''s event loop: send it in another Process'].
	runner := ProcessorScheduler activeProcess.
	^ [
		[millisecondsOrNil ifNotNil: [:ms | self startClock: ms].
		answer := self evaluate: aBlock.
		self waitUntil: [self allEnded].
		[] ensure: [self seeToTheUnasked]] ensure: [self close].
		first isNil ifTrue: [answer] ifFalse: [
			taken := true.
			first detached signal]]
			ifCurtailed: [(first notNil and: [taken not]) ifTrue: [first reportUnhandled]]
]

{ #category : #'running a block' }
TaskGroup >> start: aTask [
	"Inside the lock, and in an exit block: read whether the group has stopped, register, start if there is a place."
	closed ifTrue: [^ aTask promise settle: #cancelled with: nil].
	self add: aTask.
	limit isNil ifTrue: [^ self startNow: aTask].
	queue addLast: aTask.
	self startQueued
]

{ #category : #'running a block' }
TaskGroup >> startClock: milliseconds [
	"The limit of run:within: is a task of the group that waits, so that the exit of run: stops it and waits for it like any other. It fails for the group without an error of its own: no debugger stops."
	[] ensure: [signal critical: [
		clock := GroupTask basicNew setGroup: self block: [
			(Delay forMilliseconds: milliseconds) wait.
			signal change: [self record: (TimedOut new after: milliseconds; yourself)]] signal: signal; yourself.
		self add: clock.
		clock start: signal semaphore]]
]

{ #category : #testing }
TaskGroup >> isCancelled ^<Boolean> [
	"Whether somebody sent cancel. A run: that was left, by any way, is not cancelled."
	^ cancelled
]

{ #category : #'instance creation' }
TaskGroup class >> independent ^<TaskGroup> [
	"A group whose tasks fail alone. Who makes it sends it cancel."
	^ self basicNew setIndependent: true; yourself
]

{ #category : #'instance creation' }
TaskGroup class >> new [
	^ self error: 'TaskGroup run: [:group | ...], or TaskGroup independent'
]

{ #category : #'instance creation' }
TaskGroup class >> outermost ^<TaskGroup> [
	"An independent group that is inside no other, whoever makes it: for something many use and nobody's task owns, such as a connection. Who makes it sends it cancel."
	^ self basicNew setIndependent: true outer: nil; yourself
]

{ #category : #'instance creation' }
TaskGroup class >> run: aBlock <[TaskGroup, ^Dynamic]> ^<Dynamic> [
	"Evaluate aBlock with a group and answer its value when everything in the group has ended. The first error of a task stops the others and is signalled here."
	^ (self basicNew setIndependent: false; yourself) run: aBlock within: nil
]

{ #category : #'instance creation' }
TaskGroup class >> run: aBlock <[TaskGroup, ^Dynamic]> within: milliseconds <Integer> ^<Dynamic> [
	"As run:, for at most so long (10 seconds is a number of milliseconds): then every task is stopped and TimedOut is signalled here, once they have ended."
	^ (self basicNew setIndependent: false; yourself) run: aBlock within: milliseconds
]

{ #category : #private }
TaskGroup class >> enclosing ^<TaskGroup | Nil> [
	"The group the running Process is in: the innermost run: whose block it is in, or else its task's."
	| ctx |
	ctx := thisContext findNextHandlerContextStarting.
	[ctx isNil] whileFalse: [
		(ctx receiver isKindOf: TaskGroup) ifTrue: [^ ctx receiver].
		(ctx receiver isKindOf: GroupTask) ifTrue: [^ ctx receiver group].
		ctx := ctx sender ifNotNil: [:s | s findNextHandlerContextStarting]].
	^ nil
]

{ #category : #private }
TaskGroup class >> wouldStopTheEventLoop ^<Boolean> [
	"Whether a wait here is refused: on the UI's event loop, in a development image."
	^ UIEventLoop isActive and: [Smalltalk isReleaseImage not]
]
