"A call that arrived over a connection, and then its answer, for as long as a message of the other side may name it. chain has the numbers of the calls it was sent from, outermost first."
Class {
	#name : #RemoteCall,
	#superclass : #Object,
	#instVars : [
		'connection',
		'id',
		'selector',
		'chain',
		'target',
		'arguments',
		'holes',
		'method',
		'needsNoLine',
		'export',
		'task',
		'cancelled',
		'pending',
		'turn',
		'waitsOn',
		'result',
		'passes',
		'kind',
		'raw',
		'references',
		'passedOn',
		'finished',
		'settled',
		'failure',
		'value'
	]
}

{ #category : #accessing }
RemoteCall >> chain [
	^ chain
]

{ #category : #accessing }
RemoteCall >> chainForSends [
	^ chain , {id}
]

{ #category : #accessing }
RemoteCall >> connection [
	^ connection
]

{ #category : #accessing }
RemoteCall >> export [
	^ export
]

{ #category : #accessing }
RemoteCall >> export: anExportOrNil [
	export := anExportOrNil
]

{ #category : #accessing }
RemoteCall >> id [
	^ id
]

{ #category : #accessing }
RemoteCall >> selector [
	^ selector
]

{ #category : #accessing }
RemoteCall >> setConnection: aConnection id: anInteger selector: aSymbol chain: anArray [
	connection := aConnection.
	id := anInteger.
	selector := aSymbol.
	chain := anArray.
	holes := #().
	needsNoLine := false.
	cancelled := false.
	finished := false.
	passes := false.
	settled := false
]

{ #category : #accessing }
RemoteCall >> task: aPromise [
	task := aPromise
]

{ #category : #answer }
RemoteCall >> failure [
	^ failure
]

{ #category : #answer }
RemoteCall >> failure: anError [
	failure := anError
]

{ #category : #answer }
RemoteCall >> isSettled [
	^ settled
]

{ #category : #answer }
RemoteCall >> kind [
	"How the answer went by reference."
	^ kind
]

{ #category : #answer }
RemoteCall >> outcome [
	"What the call failed with, or nil. A Process that ended before it had an answer has none, whoever ended it."
	^ failure ifNil: [finished ifTrue: [nil] ifFalse: [RemoteError named: 'TaskCancelled' text: 'the call was ended before it answered']]
]

{ #category : #answer }
RemoteCall >> passes [
	"Whether the answer went by reference, so that it takes messages."
	^ passes
]

{ #category : #answer }
RemoteCall >> raw [
	^ raw
]

{ #category : #answer }
RemoteCall >> references [
	^ references
]

{ #category : #answer }
RemoteCall >> result [
	^ result
]

{ #category : #answer }
RemoteCall >> settleWith: anErrorOrNil [
	"Only the answer is kept."
	failure := anErrorOrNil.
	settled := true.
	target := nil.
	arguments := nil.
	holes := nil.
	method := nil.
	raw := nil.
	references := nil.
	passedOn := nil.
	failure isNil ifFalse: [result := nil]
]

{ #category : #answer }
RemoteCall >> value [
	"Inside the lock: the promise of the answer as the called side has it, for a call that has it as an argument, and for who finds it in an answer; made for the first. Somebody may have given it a block, so it is settled apart."
	value isNil ifTrue: [
		value := Promise new.
		settled ifTrue: [failure isNil ifTrue: [value resolve: result] ifFalse: [value breakWith: failure]]].
	^ value
]

{ #category : #answer }
RemoteCall >> valueOrNil [
	^ value
]

{ #category : #line }
RemoteCall >> needsNoLine [
	^ needsNoLine
]

{ #category : #line }
RemoteCall >> turn [
	"What it waits on for its place in the line."
	^ turn ifNil: [turn := Semaphore new]
]

{ #category : #line }
RemoteCall >> waitsForItselfThrough: aCall [
	"Whether the receiver waits for an answer that aCall is part of making: aCall was sent for the receiver (its chain holds the receiver's number), and what the receiver waits for is a call of that chain, or aCall itself, or a call that was sent to the answer of one of them. aCall's own number counts: a method that sends to its own object and waits is waiting for the very call that arrives. Over a connection the two sides number with opposite signs, so a number of the other side's is never one of this side's questions."
	^ waitsOn notNil and: [(aCall chain includes: id) and: [waitsOn needsAnyOf: aCall chainForSends]]
]

{ #category : #line }
RemoteCall >> waitsOn [
	^ waitsOn
]

{ #category : #line }
RemoteCall >> waitsOn: aPromiseOrNil [
	waitsOn := aPromiseOrNil
]

{ #category : #pending }
RemoteCall >> addPending: aCall [
	"aCall was sent to the answer."
	pending isNil ifTrue: [pending := OrderedCollection new].
	pending addLast: aCall
]

{ #category : #pending }
RemoteCall >> dropPending: aCall [
	"Whether it was there."
	pending isNil ifTrue: [^ false].
	(pending includes: aCall) ifFalse: [^ false].
	pending remove: aCall.
	^ true
]

{ #category : #pending }
RemoteCall >> takePending [
	| all |
	all := pending ifNil: [#()].
	pending := nil.
	^ all
]

{ #category : #printing }
RemoteCall >> printOn: aStream [
	aStream nextPutAll: 'call '; print: id; nextPutAll: ' '; print: selector
]

{ #category : #running }
RemoteCall >> arguments [
	^ arguments
]

{ #category : #running }
RemoteCall >> arguments: anArray holes: aCollection [
	"holes: {a collection. a key in it. the promise whose value belongs there}, for each argument that is not known yet."
	arguments := anArray.
	holes := aCollection
]

{ #category : #running }
RemoteCall >> cancel [
	"Inside the lock: the promise of its task, to be cancelled outside the lock, or nil when it has none yet (RemoteConnection>>start: looks again)."
	cancelled := true.
	^ task
]

{ #category : #running }
RemoteCall >> evaluate [
	"This frame is how active finds the call (busy is temp 3, as in GroupTask>>runTask)."
	<handler>
	| unused1 unused2 busy |
	busy := true.
	[self run] on: Error do: [:e | failure := RemoteError from: e]
]

{ #category : #running }
RemoteCall >> isCancelled [
	^ cancelled
]

{ #category : #running }
RemoteCall >> isToRun [
	"Neither refused, nor broken with what it was sent to, nor cancelled."
	^ failure isNil and: [cancelled not]
]

{ #category : #running }
RemoteCall >> method: aMethod needsNoLine: aBoolean [
	method := aMethod.
	needsNoLine := aBoolean
]

{ #category : #running }
RemoteCall >> passOn [
	"To a block, which runs. To what a promise becomes, or over the Remote's own connection: sent in this call's place in the line, so in the order of the calls, and then the line goes on. Nobody else has that promise, unless a receiver with an eventualSend:withArguments: of its own answers one it had (then its limit and its end are this call's all the same), so it ends with this call, wherever a cancel lands: the send is one exit block, and what follows it is watched from before it. It has no limit of its own: this call has one, which its sender may have changed, and ends it. What else a receiver sends as it takes the message keeps its limit."
	| receiver |
	target class == BlockClosure ifTrue: [^ target valueWithArguments: arguments].
	receiver := (RemoteConnection is: target a: Promise) ifTrue: [target value] ifFalse: [target].
	^ [[] ensure: [
		passedOn := receiver eventualSend: selector withArguments: arguments.
		passedOn class == RemotePromise ifTrue: [passedOn hasNoLimit]].
	connection leaveLine: self.
	passedOn value] ifCurtailed: [passedOn isNil ifFalse: [passedOn cancel]]
]

{ #category : #running }
RemoteCall >> passedOn [
	"The promise of the message that this call sent on, or nil. Kept here, since the Process that waits for it may die where it stands."
	^ passedOn
]

{ #category : #running }
RemoteCall >> run [
	"The method that runs is the one whose mark was read: one compiled again meanwhile is for the next call. An answer that is a promise frees the line and is waited for."
	holes do: [:h | (h at: 1) at: (h at: 2) put: (h at: 3) value].
	result := method isNil ifTrue: [self passOn] ifFalse: [method valueWithReceiver: target arguments: arguments].
	[RemoteConnection is: result a: Promise] whileTrue: [
		connection leaveLine: self.
		result := result value].
	references := OrderedCollection new.
	raw := connection flatten: result into: references.
	(raw class == Array and: [(raw at: 1) == #reference]) ifTrue: [
		passes := true.
		kind := raw at: 3].
	finished := true
]

{ #category : #running }
RemoteCall >> target [
	^ target
]

{ #category : #running }
RemoteCall >> target: anObject [
	target := anObject
]

{ #category : #current }
RemoteCall class >> active [
	"The call the running Process serves, from its frames, or nil (as GroupTask class>>active)."
	| ctx |
	ctx := thisContext findNextHandlerContextStarting.
	[ctx isNil] whileFalse: [
		(ctx receiver isKindOf: RemoteCall) ifTrue: [^ ctx receiver].
		ctx := ctx sender ifNotNil: [:s | s findNextHandlerContextStarting]].
	^ nil
]
