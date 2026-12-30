"What RemoteTest and RemoteProgramsTest share: two sides of one connection in this image, here and there. Every wait is for progress: a test that cannot go on is ended by its gate. What was compared is printed."
Class {
	#name : #RemoteTestCase,
	#superclass : #TestCase,
	#instVars : [
		'sides',
		'here',
		'there'
	]
}

{ #category : #private }
RemoteTestCase >> api: anObject [
	"The Remote here for anObject there."
	^ here theRoot: (there root: anObject)
]

{ #category : #private }
RemoteTestCase >> await: aBlock [
	[aBlock value] whileFalse: [ProcessorScheduler yield]
]

{ #category : #private }
RemoteTestCase >> check: actual is: expected [
	Transcript showLine: testSelector , ': ' , actual printString.
	self assert: actual equals: expected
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
RemoteTestCase >> weak: anObject [
	^ (WeakArray new: 1) at: 1 put: anObject; yourself
]

{ #category : #running }
RemoteTestCase >> setUp [
	"The limit is far away: no test here waits for it that does not say so."
	self connectWithLimit: 600 seconds
]

{ #category : #running }
RemoteTestCase >> tearDown [
	sides first close
]

{ #category : #testing }
RemoteTestCase class >> isAbstract [
	^ self == RemoteTestCase
]
