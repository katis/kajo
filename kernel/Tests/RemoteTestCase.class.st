"What RemoteTest and RemoteProgramsTest share: two sides of one connection in this image, here and there. Every wait is for progress. One that is not met within the ceiling fails and says where both sides stand; the ceiling is no part of what a test shows. What was compared is printed."
Class {
	#name : #RemoteTestCase,
	#superclass : #TestCase,
	#instVars : [
		'sides',
		'here',
		'there',
		'developer',
		'letGo'
	]
}

{ #category : #private }
RemoteTestCase >> api: anObject [
	"The Remote here for anObject there."
	^ here theRoot: (there root: anObject)
]

{ #category : #private }
RemoteTestCase >> await: aBlock [
	"Until aBlock is true, looked at a millisecond apart, with a ceiling that says where both sides stand. It sleeps between its looks: a wait that yielded, again and again, kept the young collection of a Process that allocates from ending when the VM had two workers (decision 168; the fault is the scheduler's, and older)."
	| end |
	end := Smalltalk microsecondClock + (self ceiling * 1000).
	[aBlock value] whileFalse: [
		Smalltalk microsecondClock > end ifTrue: [^ self fail: 'waited ' , self ceiling printString , ' ms: ' , self whereTheyStand].
		(Delay forMilliseconds: 1) wait]
]

{ #category : #private }
RemoteTestCase >> ceiling [
	"Milliseconds for what must come, under any load."
	^ 300 seconds
]

{ #category : #private }
RemoteTestCase >> check: actual is: expected [
	Transcript showLine: testSelector , ': ' , actual printString.
	self assert: actual equals: expected
]

{ #category : #private }
RemoteTestCase >> clockOf: aPromise [
	"What the connection's clock has counted for a call, in milliseconds: nil when no turn of it looked at the call. Read for a test's print; the promise tells nobody."
	^ aPromise instVarAt: (RemotePromise allInstVarNames indexOf: #age)
]

{ #category : #private }
RemoteTestCase >> collectUntil: aBlock [
	"At most 60 full collections; whether aBlock came true. The Delay lets the finalization Process run, whose priority is lower than a test's."
	1 to: 60 do: [:i |
		aBlock value ifTrue: [^ true].
		here flush.
		there flush.
		Smalltalk garbageCollect.
		(Delay forMilliseconds: 1) wait].
	^ aBlock value
]

{ #category : #private }
RemoteTestCase >> connectWithLimit: milliseconds [
	sides isNil ifFalse: [sides first close].
	sides := RemoteConnection pairWithLimit: milliseconds.
	here := sides first.
	there := sides last
]

{ #category : #private }
RemoteTestCase >> errorOf: aBlock [
	^ aBlock on: Error do: [:e | e]
]

{ #category : #private }
RemoteTestCase >> idle [
	"Until neither side has a call or a promise under way."
	here flush.
	there flush.
	self await: [((here table copyFrom: 3 to: 5) , (there table copyFrom: 3 to: 5)) allSatisfy: [:n | n = 0]]
]

{ #category : #private }
RemoteTestCase >> isOfThisTest: aDebugStop [
	"A stop is listed a moment before it has noted its frames: then not yet."
	| frames mine |
	mine := self class name , '>>'.
	frames := aDebugStop notedSummary at: 'frames' ifAbsent: [#()].
	^ frames anySatisfy: [:f | (f at: 'method') beginsWith: mine]
]

{ #category : #private }
RemoteTestCase >> letTasksGo [
	"What the developer does here with a task that an error stopped: end it."
	((Debugger stops reject: [:s | letGo includes: s]) select: [:s | self isOfThisTest: s]) do: [:s |
		letGo add: s.
		s command: #terminateReplyTo:session: arguments: #() replyTo: {OrderedCollection new. nil}]
]

{ #category : #private }
RemoteTestCase >> nextOf: aSharedQueue [
	self await: [aSharedQueue isEmpty not].
	^ aSharedQueue next
]

{ #category : #private }
RemoteTestCase >> stopDeveloper [
	"Ask it to end, as terminate does, and wait for its end."
	developer ifNotNil: [:d |
		self await: [d isTerminated or: [d primInterrupt: 1]].
		self await: [d isTerminated]].
	developer := nil
]

{ #category : #private }
RemoteTestCase >> waitFor: aSemaphore [
	"The test is the only one that waits on it."
	self await: [aSemaphore excessSignals > 0].
	aSemaphore wait
]

{ #category : #private }
RemoteTestCase >> waitForGroup: aTaskGroup [
	| ended |
	ended := Semaphore new.
	[aTaskGroup wait. ended signal] fork.
	self waitFor: ended
]

{ #category : #private }
RemoteTestCase >> waitUntilGone: before [
	"Until every Process that is not in before, a list of those that were there, has ended."
	self await: [(ProcessorScheduler primAllProcesses anySatisfy: [:p |
		(p isNil or: [p isTerminated]) not and: [(before anySatisfy: [:q | q == p]) not]]) not]
]

{ #category : #private }
RemoteTestCase >> weak: anObject [
	^ (WeakArray new: 1) at: 1 put: anObject; yourself
]

{ #category : #private }
RemoteTestCase >> whereTheyStand [
	^ {here. there. RemoteConnection local} inject: '' into: [:text :c | text , c table printString , ' ' , c waits printString , ' ']
]

{ #category : #running }
RemoteTestCase >> setUp [
	"The limit is a ceiling here too: no test waits for it that does not say so. In a target that serves, an error that nobody handles stops its task for a debugger, and whoever waits for the task waits until the developer lets it go. A Process stands in for the developer, for the stops of this test only, as in TaskGroupTest."
	letGo := OrderedCollection new.
	Debugger stopsErrors ifTrue: [developer := [[true] whileTrue: [self letTasksGo. (Delay forMilliseconds: 1) wait]] fork].
	self connectWithLimit: self ceiling
]

{ #category : #running }
RemoteTestCase >> tearDown [
	[sides first close] ensure: [self stopDeveloper]
]

{ #category : #testing }
RemoteTestCase class >> isAbstract [
	^ self == RemoteTestCase
]
