"The promise of an eventual send. A message sent to it with the arrow leaves at once and names the answer to come (pipelining), so three calls that need each other are on their way before the first is answered.

It belongs to the task group it was sent in: a run: waits for it, a cancel of the group cancels it, and an error that nobody asks for is the group's. A cancel, whoever sent it, ends the call where it runs, and so does resolve: or breakWith: by hand: nobody waits for the answer any more. When the method has answered with a promise it is over, and though the caller still waits for that, a cancel does not go behind it: others may have it.

An answer that has not come within the connection's limit (30 seconds unless it was made with another) breaks it with TimedOut, whose text says what stands in the way as far as this side knows. within: gives one call a limit of its own. A message to a promise that is no call's has the limit too, counted from its send, also when it is a task of this image that takes long.

The variables from id on are read and written inside the connection's lock, but for sources and limit, where a late reading does no harm."
Class {
	#name : #RemotePromise,
	#superclass : #Promise,
	#instVars : [
		'connection',
		'id',
		'selector',
		'limit',
		'age',
		'sources',
		'arrived',
		'home',
		'answer',
		'failure',
		'lent'
	]
}

{ #category : #accessing }
RemotePromise >> connection [
	^ connection
]

{ #category : #accessing }
RemotePromise >> id [
	^ id
]

{ #category : #accessing }
RemotePromise >> selector [
	^ selector
]

{ #category : #accessing }
RemotePromise >> setConnection: aConnection id: anInteger selector: aSymbol sources: aCollection [
	connection := aConnection.
	id := anInteger.
	selector := aSymbol.
	sources := aCollection
]

{ #category : #asking }
RemotePromise >> valueWithin: milliseconds <Integer> ^<Dynamic> [
	"The connection's limit does not cut this one short."
	limit := self limit max: (age ifNil: [0]) + milliseconds + 1000.
	^ super valueWithin: milliseconds
]

{ #category : #asking }
RemotePromise >> whileWaiting: aBlock [
	"A call that waits says so to the line it stands in, where the calls that this answer needs may then come in. Only for a call of the same connection: another's numbers mean other calls."
	| call |
	call := connection isNil ifTrue: [nil] ifFalse: [RemoteCall active].
	(call isNil or: [call connection ~~ connection]) ifTrue: [^ super whileWaiting: aBlock].
	connection step: call asideFor: self.
	super whileWaiting: aBlock.
	connection stepBack: call
]

{ #category : #eventual }
RemotePromise >> eventualSend: aSymbol withArguments: anArray ^<Promise> [
	"To the answer, when there is one."
	| p |
	self isSettledByHand ifTrue: [^ value eventualSend: aSymbol withArguments: anArray].
	connection isNil ifFalse: [^ connection send: aSymbol arguments: anArray to: self].
	self isSettled ifFalse: [^ super eventualSend: aSymbol withArguments: anArray].
	"It never left: the connection had ended, or its group had stopped."
	self beAsked.
	p := RemotePromise ownedBy: TaskGroup enclosing.
	self isBroken ifTrue: [p breakWith: self error] ifFalse: [p cancel].
	^ p
]

{ #category : #limit }
RemotePromise >> hasNoLimit [
	"Another promise's limit ends this one (RemoteCall>>passOn)."
	limit := 1 bitShift: 60
]

{ #category : #limit }
RemotePromise >> isLateAfter: milliseconds [
	"The connection's clock has gone on by so much. The first time it is looked at counts nothing, so a limit is never short; time is counted and not read, so an image that was saved goes on with what was left."
	age := age isNil ifTrue: [0] ifFalse: [age + milliseconds].
	^ self isSettled not and: [age >= self limit]
]

{ #category : #limit }
RemotePromise >> limit ^<Integer> [
	"Milliseconds for the answer: the call's own, or the connection's."
	^ limit ifNil: [connection isNil ifTrue: [0] ifFalse: [connection limit]]
]

{ #category : #limit }
RemotePromise >> within: milliseconds <Integer> ^<Self> [
	"This call's own limit, counted from its send, for one whose answer takes longer than the connection allows, or must come sooner: (api <- export) within: 5 * 60 seconds."
	limit := milliseconds
]

{ #category : #private }
RemotePromise >> addLent: anInteger [
	"Inside the connection's lock: a promise with this number went along as an argument."
	lent isNil ifTrue: [lent := OrderedCollection new].
	lent addLast: anInteger
]

{ #category : #private }
RemotePromise >> arrived: anObject home: aBoolean [
	"home: the value is an object of this side. What is sent to it through this promise still goes the long way, behind what was sent before."
	answer := anObject.
	home := aBoolean.
	arrived := true
]

{ #category : #private }
RemotePromise >> arrivedValue [
	^ answer
]

{ #category : #private }
RemotePromise >> failure [
	"What it is being broken with, known a moment before it is broken."
	^ failure
]

{ #category : #private }
RemotePromise >> failure: anError [
	failure := anError
]

{ #category : #private }
RemotePromise >> forgetSources [
	sources := nil
]

{ #category : #private }
RemotePromise >> hasArrived [
	^ arrived == true
]

{ #category : #private }
RemotePromise >> isHome [
	^ home == true
]

{ #category : #private }
RemotePromise >> isSettledByHand [
	"Whether somebody gave it a value before the answer came, which ends the call as a cancel does."
	^ self isResolved and: [self hasArrived not]
]

{ #category : #private }
RemotePromise >> needsAnyOf: anArray [
	"Whether this waits for a call whose number is in anArray: its own, or one whose answer it was sent to or was given, and so on. Each is looked at once. Another Process may end one meanwhile."
	| seen next p |
	(anArray includes: id) ifTrue: [^ true].
	sources isNil ifTrue: [^ false].
	seen := IdentitySet new.
	next := OrderedCollection new add: self; yourself.
	[next isEmpty] whileFalse: [
		p := next removeLast.
		(seen includes: p) ifFalse: [
			seen add: p.
			(anArray includes: p id) ifTrue: [^ true].
			p sources ifNotNil: [:all | next addAll: all]]].
	^ false
]

{ #category : #private }
RemotePromise >> sources [
	^ sources
]

{ #category : #private }
RemotePromise >> takeLent [
	"Inside the connection's lock, once: the numbers of addLent:, or nil."
	| all |
	all := lent.
	lent := nil.
	^ all
]

{ #category : #'instance creation' }
RemotePromise class >> ownedBy: aTaskGroupOrNil [
	^ aTaskGroupOrNil isNil ifTrue: [self new] ifFalse: [aTaskGroupOrNil promiseOf: self]
]
