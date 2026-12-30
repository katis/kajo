"What RemoteTest calls: it notes what comes, waits at a gate, and counts how many of its calls are inside at once."
Class {
	#name : #RemoteProbe,
	#superclass : #RemoteObject,
	#instVars : [
		'log',
		'entered',
		'gate',
		'child',
		'held',
		'lineRule',
		'inside',
		'most'
	]
}

{ #category : #accessing }
RemoteProbe >> child: anObject [
	child := anObject
]

{ #category : #accessing }
RemoteProbe >> entered [
	^ entered
]

{ #category : #accessing }
RemoteProbe >> gate [
	^ gate
]

{ #category : #accessing }
RemoteProbe >> held [
	"The promise in the last answer of pairOf:, or that callAfterReturn: answered with."
	^ held
]

{ #category : #accessing }
RemoteProbe >> lineRule [
	^ lineRule
]

{ #category : #accessing }
RemoteProbe >> lineRule: aSymbolOrNil [
	lineRule := aSymbolOrNil
]

{ #category : #accessing }
RemoteProbe >> log [
	^ log
]

{ #category : #accessing }
RemoteProbe >> most [
	^ most
]

{ #category : #accessing }
RemoteProbe >> setUp [
	log := SharedQueue new.
	entered := Semaphore new.
	gate := Semaphore new.
	inside := 0.
	most := 0
]

{ #category : #'not remote' }
RemoteProbe >> hidden [
	^ 1
]

{ #category : #remote }
RemoteProbe >> add: x [
	<remote>
	log nextPut: x.
	^ x
]

{ #category : #remote }
RemoteProbe >> askAndLook: aBlock [
	"How many calls are inside once the answer is here."
	<remote>
	(aBlock <- value: 1) value.
	^ inside
]

{ #category : #remote }
RemoteProbe >> askNotAndLook: aBlock [
	"Sends and goes on: nothing of what the block does may come in meanwhile."
	<remote>
	inside := inside + 1.
	aBlock <- value: 1.
	1 to: 200 do: [:i | ProcessorScheduler yield].
	inside := inside - 1.
	^ most
]

{ #category : #remote }
RemoteProbe >> callAfterReturn: aRemote [
	"The answer is a promise: the line is free while it is made."
	<remote>
	^ held := aRemote <- wait
]

{ #category : #remote }
RemoteProbe >> child [
	<remote>
	^ child
]

{ #category : #remote }
RemoteProbe >> childWith: anObject [
	<remote>
	^ child
]

{ #category : #remote }
RemoteProbe >> dieHere [
	"As a VM error ends a Process: where it stands, and nothing of it runs."
	<remote>
	ProcessorScheduler activeProcess primTerminate
]

{ #category : #remote }
RemoteProbe >> each: aCollection do: aBlock [
	<remote>
	^ aCollection collect: [:x | (aBlock <- value: x) value]
]

{ #category : #remote }
RemoteProbe >> echo: x [
	<remote>
	^ x
]

{ #category : #remote }
RemoteProbe >> endHere [
	<remote>
	ProcessorScheduler activeProcess terminate
]

{ #category : #remote }
RemoteProbe >> enter [
	<remote>
	^ #entered
]

{ #category : #remote }
RemoteProbe >> fail [
	<remote>
	^ self error: 'no'
]

{ #category : #remote }
RemoteProbe >> letGo [
	<remote>
	gate signal.
	^ #letGo
]

{ #category : #remote }
RemoteProbe >> overlap [
	"most: how many calls were inside at once."
	<remote>
	inside := inside + 1.
	most := most max: inside.
	1 to: 20 do: [:i | ProcessorScheduler yield].
	inside := inside - 1
]

{ #category : #remote }
RemoteProbe >> overlap: aRemote times: anInteger [
	"The same of another object, through the reference that came."
	<remote>
	((1 to: anInteger) collect: [:i | aRemote <- overlap]) do: [:p | p value]
]

{ #category : #remote }
RemoteProbe >> pairOf: other [
	"The answer holds the promise of another call."
	<remote>
	^ {held := other <- wait}
]

{ #category : #remote }
RemoteProbe >> poll [
	<remote: #noLine>
	gate wait.
	^ #polled
]

{ #category : #remote }
RemoteProbe >> size [
	<remote>
	^ 42
]

{ #category : #remote }
RemoteProbe >> slowly [
	<remote>
	[entered signal. gate wait] ensure: [log nextPut: #ended].
	log nextPut: #saved.
	^ #saved
]

{ #category : #remote }
RemoteProbe >> tell: aRemote [
	"Asks and does not wait."
	<remote>
	aRemote <- fail.
	^ #told
]

{ #category : #remote }
RemoteProbe >> wait [
	<remote>
	entered signal.
	gate wait.
	^ #waited
]

{ #category : #remote }
RemoteProbe >> zero [
	<remote>
	^ 1 / 0
]

{ #category : #'instance creation' }
RemoteProbe class >> new [
	^ self basicNew setUp; yourself
]
