"A Semaphore on which any number of Processes wait, each for something of its own. Whoever changes what they wait for signals it once (for a task that ends, the VM does: the Semaphore is the exit Semaphore of every Process of a TaskGroup); at each signal every waiter looks again. What they look at is read and changed inside critical:. One waiter, the leader, waits on the Semaphore itself, the others on one of their own; a leader that woke, or whose Process is terminated, wakes them all, and the first to look again leads. A signal nobody needed does no harm.

A Process that ends with its last act says so before (explain), and who signals by hand signals with wake. So a signal that nobody told of is a Process that died with no last act: owed, the signals told of less the signals taken, is then below zero (isUnexplained), and only then does anybody look for the dead. Every doubt makes owed too low, which costs a look, and never too high, which would lose a death. The rules are TheWait.swift's in the model.

change: is a step that can end promises: whole, and followed by their whenOver: blocks."
Class {
	#name : #SharedSignal,
	#superclass : #Object,
	#instVars : [
		'semaphore',
		'lock',
		'leader',
		'followers',
		'owed',
		'ended'
	]
}

{ #category : #accessing }
SharedSignal >> critical: aBlock <[^Dynamic]> ^<Dynamic> [
	^ lock critical: aBlock
]

{ #category : #accessing }
SharedSignal >> semaphore ^<Semaphore> [
	^ semaphore
]

{ #category : #accessing }
SharedSignal >> setUp [
	semaphore := Semaphore new.
	lock := Mutex new.
	followers := OrderedCollection new.
	owed := 0
]

{ #category : #changing }
SharedSignal >> change: aBlock [
	"aBlock inside the lock, and then the whenOver: blocks of the promises it has ended, here, in the Process that ended them. All of it whole: an ask that landed between the two would lose the blocks."
	[] ensure: [self changeInExit: aBlock]
]

{ #category : #changing }
SharedSignal >> changeInExit: aBlock [
	"As change:, for who is in an exit block already."
	| over |
	lock critical: [
		aBlock value.
		over := ended.
		ended := nil].
	over isNil ifFalse: [self tell: over]
]

{ #category : #changing }
SharedSignal >> ended: aPromise [
	"Inside change:'s critical section: aPromise is over, and somebody gave it blocks."
	ended isNil ifTrue: [ended := OrderedCollection new].
	ended addLast: aPromise
]

{ #category : #changing }
SharedSignal >> tell: promises [
	"The cancel of a group can end very many: one after another, and not one inside the other. An error in one block does not keep the next from its turn."
	[[promises isEmpty] whileFalse: [promises removeFirst tellOver]]
		ensure: [promises isEmpty ifFalse: [self tell: promises]]
]

{ #category : #signals }
SharedSignal >> explain [
	"Inside critical: a signal will come of a Process that is about to end, and here it says so."
	owed := owed + 1
]

{ #category : #signals }
SharedSignal >> explained: aNumber [
	"Inside critical: somebody has looked at every Process, and found so many dead. What is still not accounted for was no Process (a Delay), or was counted twice."
	owed := owed + aNumber max: 0
]

{ #category : #signals }
SharedSignal >> isUnexplained ^<Boolean> [
	"Inside critical: whether a signal was taken that nobody had told of."
	^ owed < 0
]

{ #category : #signals }
SharedSignal >> wake [
	"Inside critical: whoever waits looks again."
	semaphore signal.
	owed := owed + 1
]

{ #category : #waiting }
SharedSignal >> enter: aSemaphore [
	"Inside critical: what a waiter with aSemaphore of its own waits on now."
	leader isNil ifTrue: [leader := aSemaphore. ^ semaphore].
	followers addLast: aSemaphore.
	^ aSemaphore
]

{ #category : #waiting }
SharedSignal >> leave: aSemaphore took: aBoolean [
	"Inside critical. A leader takes the signals that came meanwhile with it, since every waiter looks again now anyway: a thousand ends are not a thousand looks. Each is counted before it is taken: an ask between the two makes the count too low, the other way round too high."
	leader == aSemaphore ifFalse: [^ followers isEmpty ifFalse: [followers remove: aSemaphore ifAbsent: [nil]]].
	aBoolean ifTrue: [owed := owed - 1].
	[semaphore excessSignals > 0] whileTrue: [
		owed := owed - 1.
		semaphore wait].
	followers isEmpty ifFalse: [
		followers do: [:each | each signal].
		followers := OrderedCollection new].
	leader := nil
]

{ #category : #waiting }
SharedSignal >> waitUntil: aBlock <[^Boolean]> [
	"Wait until aBlock, evaluated inside critical:, answers true. A Process terminated meanwhile stops waiting. took is set right after the wait, with no send between, as in Semaphore>>critical:."
	| own turn took |
	took := false.
	[[lock critical: [
		own isNil ifFalse: [
			self leave: own took: took.
			took := false].
		aBlock value
			ifTrue: [turn := nil]
			ifFalse: [
				own isNil ifTrue: [own := Semaphore new].
				turn := self enter: own]].
	turn isNil] whileFalse: [
		turn wait.
		took := true]]
			ifCurtailed: [own isNil ifFalse: [lock critical: [self leave: own took: took]]]
]

{ #category : #'instance creation' }
SharedSignal class >> new [
	^ self basicNew setUp; yourself
]
