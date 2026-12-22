"Calling C (docs/modules/ffi-call.md): zlib from Kajo, ExternalBytes, the refusals' messages. A host that calls no C (the shells, the iPhone) runs none of the calls; one test asserts that a headless host does call (kajo test on the Mac and on Linux), so no gate passes by skipping everything."
Class {
	#name : #ForeignTest,
	#superclass : #TestCase
}

{ #category : #private }
ForeignTest >> put: n into: aByteArray [
	1 to: 8 do: [:i | aByteArray at: i put: ((n bitShift: (i - 1) * -8) bitAnd: 255)]
]

{ #category : #private }
ForeignTest >> read: aByteArray [
	| n |
	n := 0.
	8 to: 1 by: -1 do: [:i | n := (n bitShift: 8) + (aByteArray at: i)].
	^ n
]

{ #category : #running }
ForeignTest >> calls [
	"Whether this host calls C."
	^ Foreign isAvailable
]

{ #category : #tests }
ForeignTest >> testAHeadlessHostCallsC [
	"kajo test hands the engine on the Mac and on Linux: here C must be called. A shell (View hasShell) hands none, and a serving target refuses without --foreign on."
	| why |
	why := Foreign whyNot.
	why ifNil: [^ self].
	Smalltalk isReleaseImage ifTrue: [^ self assert: why equals: 'a release image calls no C'].
	(why beginsWith: 'a serving target') ifTrue: [^ self].
	(why beginsWith: 'this kajo was started with --foreign off') ifTrue: [^ self].
	self assert: View hasShell.
	self assert: why equals: 'this host calls no C (it handed the VM no engine)'
]

{ #category : #tests }
ForeignTest >> testALengthPastItsBufferIsRefused [
	"Calling C, part 2, part 4: the example at the top of docs/modules/ffi-buffers.md. LibZ's crc32 declares <length: #n of: #buf>, so 100 bytes of a 3-byte String is a ForeignError and C is not called; 3 is the sum."
	| e |
	self calls ifFalse: [^ self].
	e := [LibZ crc32: 0 bytes: 'abc' length: 100. nil] on: ForeignError do: [:x | x].
	self assert: e notNil.
	self assert: e function equals: 'crc32'.
	self assert: (e messageText includesSubstring: '100 bytes where the buffer holds 3').
	self assert: (LibZ crc32: 0 bytes: 'abc' length: 3) equals: 891568578.
	self assert: (LibZ crc32: 0 bytes: 'abc' length: 0) equals: 0
]

{ #category : #tests }
ForeignTest >> testAMarkedBindingSentOffTheMainWorkerIsRefused [
	"Calling C, part 4d (docs/modules/ffi-main-thread.md): a binding marked <mainThread> sent by a Process that is not on the main worker is a ForeignError that says why, at once: in a host that turns no main worker (kajo test) at its resolution, in one that does (a serving target) before C is called."
	| r |
	self calls ifFalse: [^ self].
	self deny: ProcessorScheduler activeProcess isMainAffine.
	r := [MainThreadProbe pid. #called] on: ForeignError do: [:e | e messageText].
	self assert: (r isString and: [r includesSubstring: '<mainThread>'])
]

{ #category : #tests }
ForeignTest >> testCompressAndUncompress [
	| src bound dst len out olen |
	self calls ifFalse: [^ self].
	src := ByteArray new: 1024.
	1 to: src size do: [:i | src at: i put: i \\ 7].
	bound := LibZ compressBound: src size.
	dst := ByteArray new: bound.
	len := ByteArray new: 8.
	self put: bound into: len.
	self assert: (LibZ compress: dst length: len from: src size: src size) equals: 0.
	self assert: (self read: len) < src size.
	out := ByteArray new: src size.
	olen := ByteArray new: 8.
	self put: src size into: olen.
	self assert: (LibZ uncompress: out length: olen from: (dst copyFrom: 1 to: (self read: len)) size: (self read: len)) equals: 0.
	self assert: (self read: olen) equals: src size.
	self assert: out equals: src.
	self assert: (LibZ crc32: 0 bytes: out length: out size) equals: (LibZ crc32: 0 bytes: src length: src size)
]

{ #category : #tests }
ForeignTest >> testCrc32 [
	self calls ifFalse: [^ self].
	self assert: (LibZ crc32: 0 bytes: 'abc' length: 3) equals: 891568578.
	self assert: (LibZ crc32: 0 bytes: 'The quick brown fox jumps over the lazy dog' length: 43) equals: 1095738169.
	self assert: (LibZ crc32: 0 bytes: ByteArray new length: 0) equals: 0
]

{ #category : #tests }
ForeignTest >> testCrc32OfASpan [
	"Calling C, part 4c (docs/modules/ffi-views-errno.md): crc32 of a ByteSpan equals crc32 of the bytes copied out of it, at starts and sizes around a word, of a ByteArray and of a String, small and large (passed where it lies); a length past the span is refused though the object is longer."
	| small big text e |
	self calls ifFalse: [^ self].
	small := ByteArray new: 300. 1 to: 300 do: [:i | small at: i put: i * 7 \\ 256].
	big := ByteArray new: 40000. 1 to: 40000 do: [:i | big at: i put: i * 5 \\ 256].
	text := 'The quick brown fox jumps over the lazy dog'.
	#(1 2 8 9 10) do: [:s |
		#(0 1 7 8 9 200) do: [:z | | sp |
			sp := ByteSpan on: small from: s size: z.
			self assert: (LibZ crc32: 0 bytes: sp length: z) equals: (LibZ crc32: 0 bytes: sp asByteArray length: z).
			sp := ByteSpan on: big from: s + 30000 size: z.
			self assert: (LibZ crc32: 0 bytes: sp length: z) equals: (LibZ crc32: 0 bytes: sp asByteArray length: z)]].
	self assert: (LibZ crc32: 0 bytes: (ByteSpan on: text from: 5 size: 5) length: 5) equals: (LibZ crc32: 0 bytes: 'quick' length: 5).
	e := [LibZ crc32: 0 bytes: (ByteSpan on: small from: 1 size: 10) length: 11. nil] on: ForeignError do: [:x | x].
	self assert: e notNil.
	self assert: (e messageText includesSubstring: '11 bytes where the buffer holds 10')
]

{ #category : #tests }
ForeignTest >> testErrnoOfClose [
	"Calling C, part 4c (docs/modules/ffi-views-errno.md): close of -1 under <errno> leaves EBADF (9 on the Mac and on Linux) in Foreign errno; a binding without <errno> reads nothing and changes nothing; a new Process starts at 0."
	| other |
	self calls ifFalse: [^ self].
	self assert: (ErrnoProbe close: -1) equals: -1.
	self assert: Foreign errno equals: 9.
	self assert: (ErrnoProbe closePlain: -1) equals: -1.
	self assert: Foreign errno equals: 9.
	other := nil.
	[other := Foreign errno] fork.
	[other isNil] whileTrue: [ProcessorScheduler yield].
	self assert: other equals: 0
]

{ #category : #tests }
ForeignTest >> testExternalBytes [
	| b |
	self calls ifFalse: [^ self].
	b := ExternalBytes new: 16.
	self assert: b size equals: 16.
	b replaceFrom: 1 to: 4 with: #[1 2 3 4] startingAt: 1.
	self assert: (b copyFrom: 1 to: 4) equals: #[1 2 3 4].
	b at: 16 put: 200.
	self assert: (b at: 16) equals: 200.
	self should: [b at: 17] raise: ForeignError.
	self should: [b at: 0] raise: ForeignError.
	self should: [b copyFrom: 10 to: 20] raise: ForeignError.
	self should: [b replaceFrom: 1 to: 4 with: #[1 2] startingAt: 1] raise: ForeignError.
	b free.
	self assert: b isFreed.
	self should: [b free] raise: ForeignError.
	self should: [b at: 1] raise: ForeignError.
	self should: [LibC free: b] raise: ForeignError
]

{ #category : #tests }
ForeignTest >> testNoSuchLibraryOrFunctionIsAForeignError [
	| e |
	self calls ifFalse: [^ self].
	e := [LibZ noSuchFunction] on: ForeignError do: [:x | x].
	self assert: e function equals: 'kajo_no_such_function'.
	self assert: (e messageText beginsWith: 'no function ''kajo_no_such_function'' in the library ''libz.').
	e := [ForeignNoLibrary f] on: ForeignError do: [:x | x].
	self assert: e function equals: 'f'.
	self assert: (e messageText beginsWith: 'no library ''libkajo-no-such-library.')
]

{ #category : #tests }
ForeignTest >> testOnMainDoRunsItsBlockOrSaysWhyNot [
	"Calling C, part 4d: ProcessorScheduler onMainDo: answers its block's value where the host turns a main worker, and the Process is not main-affine after it; where the host turns none (kajo test) it is an Error at once that says so. Either way the Process is where it was."
	| r |
	r := [ProcessorScheduler onMainDo: [3 + 4]] on: Error do: [:e | e messageText].
	self assert: (r = 7 or: [r isString and: [r includesSubstring: 'turns no main worker']]).
	self deny: ProcessorScheduler activeProcess isMainAffine
]

{ #category : #tests }
ForeignTest >> testRefusalsAreForeignErrorsThatNameTheFunction [
	| e |
	self calls ifFalse: [^ self].
	e := [LibZ crc32: -1 bytes: 'abc' length: 3] on: ForeignError do: [:x | x].
	self assert: e function equals: 'crc32'.
	self assert: e messageText equals: 'argument 1 of crc32 (UInt64): negative'.
	e := [LibZ crc32: 0 bytes: 3 length: 3] on: ForeignError do: [:x | x].
	self assert: e messageText equals: 'argument 2 of crc32 (ByteArray): not a ByteArray or a String'.
	e := [LibZ crc32: 0 bytes: 'abc' length: 4294967296] on: ForeignError do: [:x | x].
	self assert: e messageText equals: 'argument 3 of crc32 (UInt32): out of range'.
	e := [LibC free: (ExternalAddress basicNew setAddress: 4096 stamp: 1)] on: ForeignError do: [:x | x].
	self assert: e messageText equals: 'argument 1 of free (ExternalAddress): an address of another launch, or freed'
]

{ #category : #tests }
ForeignTest >> testTheForeignPrimitivesThatWriteRefuseTheVMsOwnObjects [
	"Calling C, part 2: the list every later primitive of calling C that writes a slot joins (now 177, the take of a stamp): the VM's own objects (a Process, a Semaphore, a class, a method, a Context) are refused as instVarAt:put: refuses them, and each is as it was. 178, which reads, answers 0 for each."
	| s p writers objects before |
	s := Semaphore new.
	p := [s wait] fork.
	(Delay forMilliseconds: 20) wait.
	writers := {[:x | Foreign primTake: x]}.
	objects := {p. s. ExternalAddress. ForeignTest >> #calls. thisContext}.
	objects do: [:x |
		before := x isContext ifTrue: [nil] ifFalse: [x slotAt: 2].
		writers do: [:w | self should: [w value: x] raise: Error].
		x isContext ifFalse: [self assert: (x slotAt: 2) == before].
		self assert: (Foreign primUses: x) equals: 0].
	s signal
]

{ #category : #tests }
ForeignTest >> testTheTakeOfAStampRefusesTheVMsOwnObjects [
	"Primitive 177 writes a slot: a Process, whose second slot is its state, a Semaphore, a class and a read-only object refuse it, as they refuse instVarAt:put:."
	| a s p |
	a := ExternalAddress basicNew setAddress: 4096 stamp: 5.
	self assert: (Foreign primTake: a) equals: 5.
	self assert: (Foreign primTake: a) equals: 0.
	a setAddress: 4096 stamp: 5.
	a beReadOnly.
	self should: [Foreign primTake: a] raise: Error.
	self assert: a stamp equals: 5.
	s := Semaphore new.
	p := [s wait] fork.
	(Delay forMilliseconds: 20) wait.
	{p. s. ExternalAddress. 'abc'. 3. nil} do: [:x | self should: [Foreign primTake: x] raise: Error].
	s signal
]

{ #category : #tests }
ForeignTest >> testWithNoCallingAMessageSaysWhy [
	| e |
	self calls ifTrue: [^ self].
	e := [LibZ crc32: 0 bytes: 'abc' length: 3] on: ForeignError do: [:x | x].
	self assert: e messageText equals: Foreign whyNot
]
