"What TaskGroup>>spawn: starts: a block, the Process that runs it, its promise and its group. The task that any code runs in is found from the frames of its Process (GroupTask active), and nothing is kept for a Process that is no task. Made and asked by its group; code outside holds the promise."
Class {
	#name : #GroupTask,
	#superclass : #Object,
	#instVars : [
		'group',
		'block',
		'promise',
		'process',
		'cancelled',
		'failing',
		'priority'
	]
}

{ #category : #accessing }
GroupTask >> group ^<TaskGroup> [
	^ group
]

{ #category : #accessing }
GroupTask >> process ^<Process | Nil> [
	^ process
]

{ #category : #accessing }
GroupTask >> promise ^<Promise> [
	^ promise
]

{ #category : #accessing }
GroupTask >> setGroup: aTaskGroup block: aBlock signal: aSharedSignal [
	group := aTaskGroup.
	block := aBlock.
	cancelled := false.
	failing := false.
	priority := ProcessorScheduler activeProcess priority.
	promise := Promise basicNew setSignal: aSharedSignal group: aTaskGroup task: self; yourself
]

{ #category : #failing }
GroupTask >> fail: anException ^<Boolean> [
	"Run in the task's own Process for an error that nothing in the task handled (UnhandledError): tell the group. False when the group was told already (an error of its handler) or the task had its value (an error of a whenResolved: block): then it is an error like any other. An ask to stop is taken after this, so that a cancel cannot lose an error the task has begun to tell."
	(failing or: [promise isSettled]) ifTrue: [^ false].
	failing := true.
	[] ensure: [group task: self failedWith: anException detached].
	^ true
]

{ #category : #failing }
GroupTask >> handles: anException ^<Boolean> [
	"Whether the group has a block for this error of the task: then it is handled, and no debugger stops."
	^ (failing or: [promise isSettled]) not and: [(group handlerFor: anException) notNil]
]

{ #category : #running }
GroupTask >> ask [
	"Inside the group's lock: ask the task to stop. The mark comes first: a Process that has had no turn yet refuses the ask, and reads the mark at its first turn. One that waits for its place (atMost:) is over at once."
	cancelled ifTrue: [^ self].
	cancelled := true.
	process isNil ifTrue: [self over] ifFalse: [process primInterrupt: 1]
]

{ #category : #running }
GroupTask >> over [
	"Inside the group's lock, the last thing the task does, however it was left: with neither a value nor an error it was cancelled."
	promise settle: #cancelled with: nil.
	block := nil
]

{ #category : #running }
GroupTask >> runTask [
	"The task's own frame, below everything the block does. The handler mark lets GroupTask active find it without looking at every frame between; busy makes the search of a signal pass over it (Exception>>searchFrom:)."
	<handler>
	| unused1 unused2 busy |
	busy := true.
	cancelled ifFalse: [promise resolve: block value]
]

{ #category : #running }
GroupTask >> start: aSemaphore [
	"Inside the group's lock. With the priority of who spawned it: another task may be the one that starts it (atMost:). The Process begins in ensure: itself, so the task's last act is there before the first send, where an ask can already land."
	process := [self runTask] fork: #ensure: with: [group taskIsOver: self] priority: priority main: false exit: aSemaphore
]

{ #category : #testing }
GroupTask >> hasEnded ^<Boolean> [
	"With no Process it waits for its place (atMost:), or was never started and never will be."
	^ process isNil ifTrue: [promise isSettled] ifFalse: [process isTerminated]
]

{ #category : #testing }
GroupTask >> isAsked ^<Boolean> [
	^ cancelled
]

{ #category : #testing }
GroupTask >> isDead ^<Boolean> [
	"Inside the group's lock: whether the Process ended without a last act: a VM error, or ended where it stood."
	^ self hasEnded and: [promise isSettled not]
]

{ #category : #accessing }
GroupTask class >> active ^<GroupTask | Nil> [
	"The task the running Process is, from its frames, or nil."
	| ctx |
	ctx := thisContext findNextHandlerContextStarting.
	[ctx isNil] whileFalse: [
		(ctx receiver isKindOf: GroupTask) ifTrue: [^ ctx receiver].
		ctx := ctx sender ifNotNil: [:s | s findNextHandlerContextStarting]].
	^ nil
]
