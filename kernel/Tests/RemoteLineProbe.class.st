"What RemoteLineTest calls. Every method that matters notes itself in present while it is inside, under a Mutex, so that seen, the most that were inside at once, is what was there and not what two Processes made of one count. hold: reads total as it comes in and writes one more as it goes, so an update that is lost shows."
Class {
	#name : #RemoteLineProbe,
	#superclass : #RemoteProbe,
	#instVars : [
		'guard',
		'present',
		'seen',
		'total',
		'gates',
		'cameIn',
		'next',
		'word'
	],
	#classInstVars : [
		'watch',
		'hashed'
	]
}

{ #category : #accessing }
RemoteLineProbe >> cameIn [
	^ cameIn
]

{ #category : #accessing }
RemoteLineProbe >> gateOf: aSymbol [
	^ gates at: aSymbol
]

{ #category : #accessing }
RemoteLineProbe >> next: anObject word: aSymbol [
	"What go sends, and to whom."
	next := anObject.
	word := aSymbol
]

{ #category : #accessing }
RemoteLineProbe >> present [
	^ guard critical: [present asArray]
]

{ #category : #accessing }
RemoteLineProbe >> seen [
	^ guard critical: [seen]
]

{ #category : #accessing }
RemoteLineProbe >> setUp [
	super setUp.
	guard := Mutex new.
	present := OrderedCollection new.
	seen := #().
	total := 0.
	cameIn := Semaphore new.
	gates := Dictionary new at: #first put: Semaphore new; at: #second put: Semaphore new; yourself
]

{ #category : #accessing }
RemoteLineProbe >> total [
	^ total
]

{ #category : #private }
RemoteLineProbe >> as: aSymbol do: aBlock [
	"aBlock, with aSymbol noted as inside."
	guard critical: [
		present addLast: aSymbol.
		present size > seen size ifTrue: [seen := present asArray]].
	^ aBlock ensure: [guard critical: [present remove: aSymbol]]
]

{ #category : #private }
RemoteLineProbe >> identityHash [
	"A connection asks it of an object that it gives out, inside its lock."
	RemoteLineProbe hashing: self.
	^ super identityHash
]

{ #category : #remote }
RemoteLineProbe >> answerLater: other [
	"Once the gate is open, with the promise of another call."
	<remote>
	entered signal.
	gate wait.
	^ other <- enter
]

{ #category : #remote }
RemoteLineProbe >> askBack: other [
	<remote>
	^ (other <- count) value
]

{ #category : #remote }
RemoteLineProbe >> askBackLater: other [
	"Once the gate is open: the test opens it when the other one is where it should be."
	<remote>
	entered signal.
	gate wait.
	^ (other <- count) value
]

{ #category : #remote }
RemoteLineProbe >> askOther: other [
	"Another object calls this one back."
	<remote>
	^ self as: #asks do: [(other <- askBack: self) value]
]

{ #category : #remote }
RemoteLineProbe >> askOwnAnswer [
	"It sends itself a call, sends a second one to that call's answer, and waits for the second."
	<remote>
	^ self as: #asks do: [((self <- child) <- count) value]
]

{ #category : #remote }
RemoteLineProbe >> callBack: aBlock [
	<remote>
	^ self as: #asks do: [(aBlock <- value: 1) value]
]

{ #category : #remote }
RemoteLineProbe >> callBackLater: aBlock [
	"Nothing was asked of anybody before the gate is open."
	<remote>
	^ self as: #asks do: [
		entered signal.
		gate wait.
		(aBlock <- value: 1) value]
]

{ #category : #remote }
RemoteLineProbe >> come [
	<remote>
	^ self as: #came do: [cameIn signal. #came]
]

{ #category : #remote }
RemoteLineProbe >> count [
	<remote>
	^ self as: #count do: [total]
]

{ #category : #remote }
RemoteLineProbe >> go [
	"One link of a chain."
	<remote>
	^ self as: #goes do: [(next eventualSend: word withArguments: #()) value]
]

{ #category : #remote }
RemoteLineProbe >> hold: aSymbol [
	<remote>
	^ self as: aSymbol do: [ | n |
		n := total.
		entered signal.
		(gates at: aSymbol) wait.
		total := n + 1.
		aSymbol]
]

{ #category : #remote }
RemoteLineProbe >> inARun: other [
	"The wait is run:'s own, for the call that its group has."
	<remote>
	| p |
	^ self as: #asks do: [
		TaskGroup run: [:g | p := other <- askBack: self].
		p value]
]

{ #category : #remote }
RemoteLineProbe >> inATask: other [
	"The call is sent and waited for by a task, and the method waits for the task."
	<remote>
	^ self as: #asks do: [TaskGroup run: [:g | (g spawn: [(other <- askBack: self) value]) value]]
]

{ #category : #remote }
RemoteLineProbe >> inTheBlockOfARun: other [
	"The wait is the method's own Process's, for the call itself."
	<remote>
	^ self as: #asks do: [TaskGroup run: [:g | (other <- askBack: self) value]]
]

{ #category : #remote }
RemoteLineProbe >> sendHold: aSymbol to: other [
	<remote>
	^ (other <- hold: aSymbol) value
]

{ #category : #holding }
RemoteLineProbe class >> hashing: aProbe [
	| h |
	h := hashed.
	(h notNil and: [(h at: 4) == aProbe]) ifTrue: [
		hashed := nil.
		h at: 3 put: ProcessorScheduler activeProcess.
		(h at: 1) signal.
		(h at: 2) wait]
]

{ #category : #holding }
RemoteLineProbe class >> holdHashOf: aProbe [
	"As holdNext:, for the next time that aProbe is asked its identityHash: a connection that is about to give it out for the first time."
	^ hashed := {Semaphore new. Semaphore new. nil. aProbe}
]

{ #category : #holding }
RemoteLineProbe class >> holdNext: aSymbol [
	"The next call of aSymbol is held as it is checked, which is inside the lock of its connection. Answers {a Semaphore signalled when it is there. the one that lets it go. the Process that is held, once it is}."
	| h |
	h := {Semaphore new. Semaphore new. nil}.
	self watch: [:s | s == aSymbol ifTrue: [
		self watch: nil.
		h at: 3 put: ProcessorScheduler activeProcess.
		(h at: 1) signal.
		(h at: 2) wait]].
	^ h
]

{ #category : #holding }
RemoteLineProbe class >> lookupSelector: aSymbol [
	watch ifNotNil: [:b | b value: aSymbol].
	^ super lookupSelector: aSymbol
]

{ #category : #holding }
RemoteLineProbe class >> watch: aBlockOrNil [
	"aBlock with the selector of each call that is checked, in the Process that takes it to the object's line and inside the lock of its connection."
	watch := aBlockOrNil
]
