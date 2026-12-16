"C memory of a known size, made with the C library's malloc and freed with its free, through the same interface as any binding (LibC). Read and written by copies, the bounds checked. Freed by #free, or by a finalizer when forgotten (an Ephemeron, as the view wrappers are). A second free, a use after it and a use in another launch are ForeignErrors."
Class {
	#name : #ExternalBytes,
	#superclass : #ExternalAddress,
	#instVars : [
		'size',
		'cell'
	]
}

{ #category : #accessing }
ExternalBytes >> at: i <Integer> ^<Integer> [
	^ (self copyFrom: i to: i) first
]

{ #category : #accessing }
ExternalBytes >> at: i <Integer> put: aByte <Integer> ^<Integer> [
	self replaceFrom: i to: i with: (ByteArray with: aByte) startingAt: 1.
	^ aByte
]

{ #category : #accessing }
ExternalBytes >> isFreed ^<Boolean> [
	^ stamp = 0 or: [cell stamp = 0]
]

{ #category : #accessing }
ExternalBytes >> size ^<Integer> [
	^ size
]

{ #category : #copying }
ExternalBytes >> copyFrom: start <Integer> to: stop <Integer> ^<ByteArray> [
	"A ByteArray of the bytes start to stop."
	| out |
	self checkFrom: start to: stop.
	out := ByteArray new: stop - start + 1.
	out isEmpty ifTrue: [^ out].
	LibC copyInto: out from: (self + (start - 1)) size: out size.
	^ out
]

{ #category : #copying }
ExternalBytes >> replaceFrom: start <Integer> to: stop <Integer> with: aByteArray <ByteArray> startingAt: first <Integer> ^<Self> [
	"Write bytes first to first + (stop - start) of aByteArray into start to stop."
	| n |
	self checkFrom: start to: stop.
	n := stop - start + 1.
	(first isInteger and: [first >= 1 and: [first + n - 1 <= aByteArray size]])
		ifFalse: [^ ForeignError new function: 'memcpy'; signal: 'not enough bytes to copy'].
	n = 0 ifTrue: [^ self].
	LibC copyTo: (self + (start - 1)) from: (aByteArray copyFrom: first to: first + n - 1) size: n
]

{ #category : #freeing }
ExternalBytes >> free [
	"Free the memory now; any use after this, a second free among them, is a ForeignError. The cell's stamp is taken (set to 0, its old value answered) in one step by Foreign class>>primTake:, which the finalizer takes too, before C's free runs: of two senders, or a sender and the finalizer, exactly one frees, and a termination between the take and the free leaks the memory rather than freeing it twice. Calling C, part 2, part 6: no call may begin on the memory once the stamp is taken (the VM counts the calls in progress under the lock that takes it), and the free waits until none is left (Foreign class>>primUses:), so the memory is whole for every call that began."
	| s |
	s := Foreign primTake: cell.
	stamp := 0.
	s = 0 ifTrue: [^ ForeignError new function: 'free'; signal: 'ExternalBytes used after free'].
	[(Foreign primUses: cell) > 0] whileTrue: [(Delay forMilliseconds: 1) wait].
	LibC free: (ExternalAddress basicNew setAddress: address stamp: s)
]

{ #category : #initialization }
ExternalBytes >> setAddress: anInteger stamp: aStamp size: n [
	"Its own memory is itself: passed as an address, its bytes are its size."
	self setAddress: anInteger stamp: aStamp memory: self.
	size := n.
	cell := ExternalAddress basicNew setAddress: anInteger stamp: aStamp
]

{ #category : #private }
ExternalBytes >> cell [
	^ cell
]

{ #category : #private }
ExternalBytes >> checkFrom: start to: stop [
	self checkLive.
	(start isInteger and: [stop isInteger and: [start >= 1 and: [stop <= size and: [start <= (stop + 1)]]]])
		ifFalse: [^ ForeignError new function: 'memcpy'; signal: 'bytes ' , start printString , ' to ' , stop printString , ' of ' , size printString]
]

{ #category : #private }
ExternalBytes >> checkLive [
	(stamp = 0 or: [cell stamp = 0]) ifTrue: [^ ForeignError new function: 'free'; signal: 'ExternalBytes used after free']
]

{ #category : #'instance creation' }
ExternalBytes class >> new: n <Integer> ^<ExternalBytes> [
	"n bytes of C memory, not cleared."
	| a b |
	(n isInteger and: [n > 0]) ifFalse: [^ ForeignError new function: 'malloc'; signal: 'ExternalBytes new: takes a positive Integer'].
	a := LibC malloc: n.
	a ifNil: [^ ForeignError new function: 'malloc'; signal: 'out of C memory'].
	b := self basicNew setAddress: a address stamp: a stamp size: n.
	Ephemeron key: b value: b cell finalizer: [:c | self release: c].
	^ b
]

{ #category : #'instance creation' }
ExternalBytes class >> release: aCell [
	"The finalizer: free the memory unless it was freed, or is of another launch (an image saved and loaded: nothing to free). The stamp is taken first (Foreign class>>primTake:, as #free takes it), then the memory freed: never twice."
	| s |
	s := Foreign primTake: aCell.
	s = 0 ifTrue: [^ self].
	[LibC free: (ExternalAddress basicNew setAddress: aCell address stamp: s)] on: ForeignError do: [:e | ^ self]
]
