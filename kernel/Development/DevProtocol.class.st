"The development protocol's target side (module 9b, docs/modules/development-protocol.md, ADR 0011): one Process at the highest priority takes the requests the host's transport checked (primitive 160, canonical JSON with its connection), and each request runs in a Process of its own as a <devProtocol> method of the connection's DevSession; its answer, or the error it signalled, is the reply (primitive 161 to the host, which routes a reply to its connection by its conn). Adding a request is adding a method: protocol.describe lists them, the kind from the selector (processRetrySend: is process.retrySend), the argument names from the method's own. A request with <debuggable> lets an unhandled error stop its Process for the debugger instead of replying with it. Development images only: in a release image nothing here starts."
Class {
	#name : #DevProtocol,
	#superclass : #Object,
	#classInstVars : [
		'semaphore',
		'process',
		'sessions',
		'pending',
		'lock',
		'kinds',
		'argumentNames',
		'reaper'
	]
}

{ #category : #describing }
DevProtocol class >> argumentNamesOf: aSelector [
	"The request's argument names: the method's own argument names (from its source), kept per method (a recompiled method is another one)."
	| m names |
	m := DevSession lookupSelector: aSelector.
	m isNil ifTrue: [^ #()].
	names := self critical: [argumentNames isNil ifFalse: [argumentNames at: m ifAbsent: [nil]]].
	names isNil ifFalse: [^ names].
	names := (Smalltalk sourceOf: m)
		ifNil: [(1 to: m numArgs) collect: [:i | 'arg' , i printString]]
		ifNotNil: [:src | ((Parser parse: src) arguments collect: [:a | a first asString]) asArray].
	^ self critical: [
		argumentNames isNil ifTrue: [argumentNames := IdentityDictionary new].
		argumentNames at: m ifAbsentPut: [names]]
]

{ #category : #describing }
DevProtocol class >> commentOf: aCompiledMethod [
	"The method's first comment, the request's description."
	| src i j |
	src := Smalltalk sourceOf: aCompiledMethod.
	src isNil ifTrue: [^ ''].
	i := src indexOf: $".
	i = 0 ifTrue: [^ ''].
	j := src indexOfSubstring: '"' startingAt: i + 1.
	j = 0 ifTrue: [^ ''].
	^ src copyFrom: i + 1 to: j - 1
]

{ #category : #describing }
DevProtocol class >> describe [
	"Every request: kind, selector, arguments, comment, and whether its errors stop for the debugger. Made from the request methods themselves (Types 3: a selector looked up again could be a method removed meanwhile, which the type checker reported as CompiledMethod | Nil)."
	| methods |
	self rebuildKinds.
	methods := Dictionary new.
	(Pragma allNamed: #devProtocol) do: [:p |
		(p method methodClass == DevSession) ifTrue: [methods at: (self kindOf: p method selector) put: p method]].
	^ (methods keys asArray sort: [:a :b | a <= b]) collect: [:k | | sel m o |
		m := methods at: k.
		sel := m selector.
		o := JsonObject new.
		o at: 'kind' put: k; at: 'selector' put: sel; at: 'arguments' put: (self argumentNamesOf: sel);
			at: 'comment' put: (self commentOf: m); at: 'debuggable' put: (m hasPragma: #debuggable).
		o]
]

{ #category : #describing }
DevProtocol class >> hostEngine [
	"What runs this image's code, as the host said it (primitive 172, ShellVM.engine; serving under the JIT, docs/modules/jit-serving.md): interpreter, jit-hot, jit-all, jit-product, compiled or module. The host's fact: no request sets it; interpreter in a release image and with no shell."
	^ self primHostEngine ifNil: ['interpreter']
]

{ #category : #describing }
DevProtocol class >> kindOf: aSelector [
	"process.retrySend for processRetrySend:: the first keyword, split before its first capital, the capital lowered."
	| word colon i b |
	word := aSelector asString.
	colon := word indexOf: $:.
	colon > 0 ifTrue: [word := word copyFrom: 1 to: colon - 1].
	i := 1.
	[i <= word byteSize and: [((word byteAt: i) between: 65 and: 90) not]] whileTrue: [i := i + 1].
	i > word byteSize ifTrue: [^ word].
	b := ByteArray new: 1.
	b at: 1 put: (word byteAt: i) + 32.
	^ (word copyFrom: 1 to: i - 1) , '.' , b asString , (word copyFrom: i + 1 to: word byteSize)
]

{ #category : #describing }
DevProtocol class >> rebuildKinds [
	| d |
	d := Dictionary new.
	(Pragma allNamed: #devProtocol) do: [:p |
		(p method methodClass == DevSession) ifTrue: [d at: (self kindOf: p method selector) put: p method selector]].
	kinds := d
]

{ #category : #describing }
DevProtocol class >> requestCount [
	"How many requests there are, protocol.describe's size without its entries: session.open's answer counted them by making the whole description, 4.1 s of a fresh image's first open under the sanitizer (check time, docs/modules/check-time.md, part 3)."
	self rebuildKinds.
	^ kinds size
]

{ #category : #describing }
DevProtocol class >> selectorOf: aKind [
	"The selector of the request aKind, or nil; the table is made again when it misses (a request just added)."
	kinds isNil ifTrue: [self rebuildKinds].
	^ kinds at: aKind ifAbsent: [
		self rebuildKinds.
		kinds at: aKind ifAbsent: [nil]]
]

{ #category : #events }
DevProtocol class >> emit: aKind with: aJsonObject [
	"An event to every session (no conn): the kind, the time and the fields."
	| o |
	self isServing ifFalse: [^ nil].
	o := JsonObject new.
	o at: 'v' put: 1; at: 'kind' put: aKind; at: 'ts' put: Smalltalk microsecondClock.
	aJsonObject keysAndValuesDo: [:k :v | o at: k put: v].
	^ self primEmit: (Json writePieces: o)
]

{ #category : #primitives }
DevProtocol class >> primEmit: aString [
	"A line to the host's transport as it is: a reply (with its conn) or an event; a String, or an Array of Strings and ByteArrays the host joins (module 9c: a line longer than one object can be)."
	<primitive: 161>
	^ nil
]

{ #category : #primitives }
DevProtocol class >> primEmit: aString for: aSemaphore [
	"primEmit: of a reply to a request that came under aSemaphore's registration (primRegister:). The host sends it on only while aSemaphore is the one registered with it: a request of a saved image is not answered in the resumed one, where its connection number is another client's."
	<primitive: 161>
	^ nil
]

{ #category : #primitives }
DevProtocol class >> primHostEngine [
	"The engine the host said runs this VM's code, a String; fails with no shell."
	<primitive: 172>
	^ nil
]

{ #category : #primitives }
DevProtocol class >> primNextRequestFor: aSemaphore [
	"{connection. canonical JSON} of the oldest request, or nil; nil too while aSemaphore is not the one registered with the host (a protocol Process of a saved image takes no request of the new host's)."
	<primitive: 160>
	^ nil
]

{ #category : #primitives }
DevProtocol class >> primRegister: aSemaphore [
	"The Semaphore the host signals once per request; fails without a transport or in a release image."
	<primitive: 159>
	^ nil
]

{ #category : #primitives }
DevProtocol class >> primRegistered [
	"The Semaphore registered with the host now, or nil; fails (nil) without a transport or in a release image."
	<primitive: 159>
	^ nil
]

{ #category : #replies }
DevProtocol class >> reply: aReplyTo error: aString [
	"aReplyTo is {connection. the request's id. the Semaphore the request came under}."
	^ self primEmit: '{"v":1,"kind":"reply","conn":' , aReplyTo first printString , ',"id":' , (Json write: (aReplyTo at: 2))
		, ',"ok":false,"error":' , (Json write: aString) , '}' for: (aReplyTo at: 3)
]

{ #category : #replies }
DevProtocol class >> reply: aReplyTo pieces: anArray [
	"The reply whose result is written already."
	^ self primEmit: {'{"v":1,"kind":"reply","conn":' , aReplyTo first printString , ',"id":' , (Json write: (aReplyTo at: 2)) , ',"ok":true,"result":'}
		, anArray , #('}') for: (aReplyTo at: 3)
]

{ #category : #replies }
DevProtocol class >> reply: aReplyTo result: anObject [
	"The result is written in pieces (Json writePieces:), so a reply may be longer than one object can be (module 9c)."
	^ self reply: aReplyTo pieces: (Json writePieces: anObject)
]

{ #category : #requests }
DevProtocol class >> finishActive: aValue [
	"The active request's reply, unless someone else took it (a stopped Process, a debugger command). A result that cannot be written is an error reply, never no reply (module 9c). The result is written before the reply is taken, so a request whose Process is ended while it writes still pends: it is answered (run:'s ensure: block, the reaper), and an image saved then ends it when it resumes."
	| pieces entry |
	self sessionOfActive isNil ifTrue: [^ nil].
	pieces := [Json writePieces: aValue] on: Error do: [:e |
		^ self finishActiveWithError: 'the reply could not be written: ' , e messageText].
	entry := self takeReplyOf: ProcessorScheduler activeProcess.
	entry isNil ifFalse: [self reply: entry first pieces: pieces]
]

{ #category : #requests }
DevProtocol class >> finishActiveWithError: aString [
	| entry |
	entry := self takeReplyOf: ProcessorScheduler activeProcess.
	entry isNil ifFalse: [self reply: entry first error: aString]
]

{ #category : #requests }
DevProtocol class >> reapEndedRequests [
	"The net under every request (the review fixes, part 2, item 1). A terminated request Process answers from run:'s ensure: block; a VMError (a stack overflow, memory) ends a Process without unwinding, so while any request is pending this Process looks every 100 ms for a pending request whose Process has ended and answers it with an error: no request waits for its client's timeout and pending does not leak. It ends when nothing is pending (run: starts it again), so an idle image has no such wake-up."
	| ended done |
	done := false.
	[done] whileFalse: [
		(Delay forMilliseconds: 100) wait.
		ended := OrderedCollection new.
		lock critical: [
			pending keys do: [:p | p isTerminated ifTrue: [ended add: (pending removeKey: p)]].
			pending isEmpty ifTrue: [reaper := nil. done := true]].
		ended do: [:entry | self reply: entry first error: 'the request''s Process ended without a reply (a VMError: the host''s log names it)']]
]

{ #category : #requests }
DevProtocol class >> run: aSelector in: aSession with: anArray replyTo: aReplyTo [
	"A request's Process: the method, then its reply. Errors are the reply, unless the request is <debuggable>."
	| value method |
	"A request that came under another registration than this one's (its image was saved before it ran): its client is gone and nothing is run."
	(lock critical: [
		(aReplyTo at: 3) == semaphore ifTrue: [
			pending at: ProcessorScheduler activeProcess put: (Array with: aReplyTo with: aSession).
			reaper isNil ifTrue: [reaper := [self reapEndedRequests] forkAt: 1].
			true]]) == true ifFalse: [^ nil].
	method := DevSession lookupSelector: aSelector.
	"Types 3: the request's method can be gone since take: chose it (another request removed it): an error reply, never a doesNotUnderstand in the request's Process."
	method isNil ifTrue: [^ self finishActiveWithError: 'the request''s method ' , aSelector printString , ' is gone'].
	[(method hasPragma: #debuggable)
		ifTrue: [value := aSession perform: aSelector withArguments: anArray]
		ifFalse: [value := [aSession perform: aSelector withArguments: anArray] on: Error do: [:e |
			self finishActiveWithError: e printString.
			^ nil]].
	self finishActive: value]
		ensure: [self finishActiveWithError: 'the request''s Process ended without a reply']
]

{ #category : #requests }
DevProtocol class >> sessionOfActive [
	"The DevSession whose request the active Process runs, or nil."
	| entry |
	lock isNil ifTrue: [^ nil].
	entry := lock critical: [pending at: ProcessorScheduler activeProcess ifAbsent: [nil]].
	^ entry ifNotNil: [:e | e last]
]

{ #category : #requests }
DevProtocol class >> take: anArray under: aSemaphore [
	"One request from the transport: {connection. canonical JSON}. A reply names the registration the request came under (aSemaphore, this Process's own)."
	| conn request id kind args session selector names values |
	conn := anArray first.
	request := [Json read: (anArray at: 2)] on: Error do: [:e | ^ self reply: (Array with: conn with: nil with: aSemaphore) error: 'unreadable request: ' , e messageText].
	id := request at: 'id'.
	kind := request at: 'kind'.
	args := (request at: 'args') ifNil: [JsonObject new].
	kind = 'session.open' ifTrue: [
		session := DevSession conn: conn client: (args at: 'client') package: (args at: 'package').
		lock critical: [sessions at: conn put: session].
		^ self reply: (Array with: conn with: id with: aSemaphore) result: session info].
	kind = 'session.close' ifTrue: [
		lock critical: [sessions removeKey: conn ifAbsent: [nil]].
		^ nil].
	session := lock critical: [sessions at: conn ifAbsent: [nil]].
	session isNil ifTrue: [^ self reply: (Array with: conn with: id with: aSemaphore) error: 'no session on this connection'].
	selector := self selectorOf: kind.
	selector isNil ifTrue: [^ self reply: (Array with: conn with: id with: aSemaphore) error: 'unknown request ' , kind , ': protocol.describe lists the requests'].
	names := self argumentNamesOf: selector.
	args keys do: [:k |
		(names includes: k) ifFalse: [
			^ self reply: (Array with: conn with: id with: aSemaphore)
				error: kind , ' has no argument ' , k , ' (its arguments: ' , (names inject: '' into: [:a :n | a isEmpty ifTrue: [n] ifFalse: [a , ', ' , n]]) , ')']].
	values := (names collect: [:n | args at: n]) asArray.
	[self run: selector in: session with: values replyTo: (Array with: conn with: id with: aSemaphore)] forkAt: 1
]

{ #category : #requests }
DevProtocol class >> takeReplyOf: aProcess [
	"{replyTo. session} of the request aProcess runs, removed: whoever takes it answers the request."
	lock isNil ifTrue: [^ nil].
	^ lock critical: [pending removeKey: aProcess ifAbsent: [nil]]
]

{ #category : #serving }
DevProtocol class >> critical: aBlock [
	"aBlock under the protocol's lock (the review fixes, item 10: the argument names table is written by the protocol Process and by request Processes); without a lock (not serving) aBlock alone."
	lock isNil ifTrue: [^ aBlock value].
	^ lock critical: aBlock
]

{ #category : #serving }
DevProtocol class >> forkServing [
	"The protocol Process of the Semaphore just registered, at the highest priority."
	| s |
	s := semaphore.
	^ [self serve: s] forkAt: 2
]

{ #category : #serving }
DevProtocol class >> isProtocolProcess: aProcess [
	"Whether aProcess is the protocol Process (the review fixes, item 15)."
	^ process notNil and: [process == aProcess]
]

{ #category : #serving }
DevProtocol class >> isServing [
	^ process notNil
]

{ #category : #serving }
DevProtocol class >> registration [
	"The Semaphore registered with the host, which names this serving: a request carries the one it came under and only that serving answers it. Nil when nothing serves."
	^ semaphore
]

{ #category : #serving }
DevProtocol class >> resumeAfterSnapshot [
	"A saved image resumed in a new VM. The old host's connections are gone and the new host numbers its own from 1 again, so nothing of the old serving goes on (calling C from apps, part 3, step 0b): the protocol Process ends (it may stand inside a request it was taking), the sessions and the pending requests are let go, and a new Semaphore is registered with this host when it opened a transport, with a protocol Process of its own (the requests the host took meanwhile are signalled then). Then the request Processes the image was saved with are ended: they unwind (their ensure: blocks run) and answer nobody. The active Process, a request that saved the image, goes on and answers nobody; a request whose Process stands stopped for the debugger was answered when it stopped and keeps its stop. With no transport (a plain kajo run) nothing serves."
	| old |
	process isNil ifTrue: [^ self].
	"Started in this VM already (the host's start ran before the list was told): this serving is the new host's."
	self primRegistered == semaphore ifTrue: [^ self].
	process terminate.
	lock critical: [
		old := pending keys asArray.
		sessions := Dictionary new.
		pending := IdentityDictionary new.
		semaphore := nil "no request that has not run yet runs now (run:in:with:replyTo:)"].
	Smalltalk registry: [
		semaphore := Semaphore new.
		(self primRegister: semaphore) == self
			ifTrue: [process := self forkServing]
			ifFalse: [process := nil. semaphore := nil]].
	old do: [:p | p == ProcessorScheduler activeProcess ifFalse: [p terminate]]
]

{ #category : #serving }
DevProtocol class >> serve: aSemaphore [
	"The protocol Process: one request per signal of the Semaphore registered with the host."
	[true] whileTrue: [
		aSemaphore wait.
		(self primNextRequestFor: aSemaphore) ifNotNil: [:r |
			[self take: r under: aSemaphore] on: Error do: [:e | Transcript show: 'protocol: ' , e printString; cr]]]
]

{ #category : #serving }
DevProtocol class >> sessionCount [
	"How many sessions the transport told of are open (the review fixes, item 6: every end of a connection the image was told of reaches it as session.close)."
	lock isNil ifTrue: [^ 0].
	^ lock critical: [sessions size]
]

{ #category : #serving }
DevProtocol class >> start [
	"Serve the development protocol when the host opened a transport (kajo run --protocol, the macOS shell, a development app): the protocol Process at the highest priority. Whether unhandled errors stop their Process is the host's setting (Debugger stopsErrors), which a serving host makes; it does not depend on this Process. Answers whether it serves; false in a release image or without a transport."
	Smalltalk isReleaseImage ifTrue: [^ false].
	"Under the registry, as the resumed image's registration is: a start beside it finds the old serving or the new one, never the moment between."
	^ Smalltalk registry: [self startServing]
]

{ #category : #serving }
DevProtocol class >> startServing [
	"start's work, sent under Smalltalk registry:."
	process notNil ifTrue: [^ true].
	lock := Mutex new.
	sessions := Dictionary new.
	pending := IdentityDictionary new.
	kinds := nil.
	reaper := nil.
	semaphore := Semaphore new.
	(self primRegister: semaphore) == self ifFalse: [semaphore := nil. ^ false].
	process := self forkServing.
	Smalltalk joinResumeList: self.
	^ true
]

{ #category : #sources }
DevProtocol class >> noteChangeOf: aSelector in: aBehavior [
	"A method was compiled (Behavior>>compile:): when a development session's request did it, the method's package is the session's (module 9b). Its author mark is in its source (DevSession>>methodCompile:...: the development answers)."
	| session |
	session := self sessionOfActive.
	session isNil ifTrue: [^ nil].
	Smalltalk notePackage: session package of: aSelector in: aBehavior
]

{ #category : #sources }
DevProtocol class >> packageOfActiveSession [
	^ self sessionOfActive ifNotNil: [:s | s package]
]
