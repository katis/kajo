"A Semaphore on which any number of Processes wait, each for something of its own. Whoever changes what they wait for signals it once (for a task that ends, the VM does: the Semaphore is the exit Semaphore of every Process of a TaskGroup); at each signal every waiter looks again. What they look at is read and changed inside critical:. One waiter, the leader, waits on the Semaphore itself, the others on one of their own; a leader that woke, or whose Process is terminated, wakes them all, and the first to look again leads. A signal nobody needed does no harm."
Class {
	#name : #SharedSignal,
	#superclass : #Object,
	#instVars : [
		'semaphore',
		'lock',
		'leader',
		'followers'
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
	followers := OrderedCollection new
]

{ #category : #waiting }
SharedSignal >> enter: aSemaphore [
	"Inside critical: what a waiter with aSemaphore of its own waits on now."
	leader isNil ifTrue: [leader := aSemaphore. ^ semaphore].
	followers addLast: aSemaphore.
	^ aSemaphore
]

{ #category : #waiting }
SharedSignal >> leave: aSemaphore [
	"Inside critical: and in an exit block, so no terminate cuts it. A leader takes the signals that came meanwhile with it, since every waiter looks again now anyway: a thousand ends are not a thousand looks."
	leader == aSemaphore ifFalse: [^ followers remove: aSemaphore ifAbsent: [nil]].
	[semaphore excessSignals > 0] whileTrue: [semaphore wait].
	followers do: [:each | each signal].
	followers := OrderedCollection new.
	leader := nil
]

{ #category : #waiting }
SharedSignal >> waitOnceWith: aSemaphore until: aBlock [
	"Whether aBlock answers true; when not, after one signal."
	| turn |
	^ [
		turn := lock critical: [aBlock value ifTrue: [nil] ifFalse: [self enter: aSemaphore]].
		turn isNil ifTrue: [true] ifFalse: [turn wait. false]]
			ensure: [lock critical: [self leave: aSemaphore]]
]

{ #category : #waiting }
SharedSignal >> waitUntil: aBlock <[^Boolean]> [
	"Wait until aBlock, evaluated inside critical:, answers true. A Process terminated meanwhile stops waiting."
	| own |
	(lock critical: aBlock) ifTrue: [^ self].
	own := Semaphore new.
	[self waitOnceWith: own until: aBlock] whileFalse
]

{ #category : #'instance creation' }
SharedSignal class >> new [
	^ self basicNew setUp; yourself
]
