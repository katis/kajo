"Short programs with the arrow, each run with a RemoteShop of this image as the receiver and with one on the other side of a connection: they must answer the same (decision 153: a fake in a test and the real peer cannot differ). And the programs that a line for each object could stand still in: which answer, and which only the limit ends, with a text that says what stands in the way."
Class {
	#name : #RemoteProgramsTest,
	#superclass : #RemoteTestCase,
	#instVars : [
		'shop',
		'api',
		'other',
		'apiOther'
	]
}

{ #category : #private }
RemoteProgramsTest >> both: aBlock answer: expected [
	"aBlock evaluated with a receiver here (api is the shop itself) and with one there."
	| local |
	shop := RemoteShop new.
	other := RemoteShop new.
	api := shop.
	apiOther := other.
	local := aBlock value.
	self meetThePeer.
	self check: {local. aBlock value} is: {expected. expected}
]

{ #category : #private }
RemoteProgramsTest >> meetThePeer [
	shop := RemoteShop new.
	other := RemoteShop new.
	api := self api: shop.
	apiOther := here root: other.
	apiOther := there theRoot: apiOther
]

{ #category : #private }
RemoteProgramsTest >> nameOf: aBlock [
	"What aBlock answers, or the error it signals."
	^ [aBlock value] on: Error do: [:e | e class name , ': ' , e messageText]
]

{ #category : #private }
RemoteProgramsTest >> orderOfPuts: n [
	| q |
	q := (1 to: n) collect: [:i | api <- put: i].
	q do: [:p | p value].
	^ (api <- each: [:x | x]) value asArray = (#(1 2) , (1 to: n) asArray)
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> returnOut [
	(api <- each: [:x | ^ x]) whenBroken: [:e | nil].
	(api <- count) value.
	^ #fellThrough
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> testAliased [
	"The Array is changed after it was sent."
	self both: [ | a |
		a := {1. 2}.
		(api <- keep: a) value.
		a at: 1 put: 9.
		(api <- kept) value] answer: #(1 2)
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> testCancelled [
	"count stands behind save in the line: when it has answered, save is over, and the gate opens for nobody."
	self both: [ | p |
		p := api <- save.
		self waitFor: shop entered.
		p cancel.
		(api <- count) value.
		shop gate signal.
		(api <- count) value.
		shop log isEmpty] answer: true
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> testCannotPass [
	self both: [self nameOf: [(api <- keep: 3 -> 4) value key]] answer: 'RemoteRefused: an instance of Association does not pass: its class does not say how'
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> testForgotToWait [
	"What the block does is seen only by who waits. The gate holds the call back until shown was read."
	self both: [ | shown p seen |
		shown := 0.
		api <- save.
		p := api <- each: [:x | shown := shown + 1].
		seen := shown.
		shop gate signal.
		p value.
		{seen. shown}] answer: #(0 2)
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> testOrderOfMany [
	self both: [self orderOfPuts: 300] answer: true
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> testPollThenPut [
	self both: [ | p |
		p := api <- next.
		api <- put: 3.
		p value] answer: 1
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> testRefusedLate [
	"The refusal comes at the send, not at value, so a handler around value does not see it."
	self both: [self nameOf: [ | p |
		p := api <- keep: Object new.
		[p value. #kept] on: Error do: [:e | #handled]]] answer: 'RemoteRefused: an instance of Object does not pass: its class does not say how'
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> testReturnOut [
	self both: [self returnOut] answer: #fellThrough
]

{ #category : #'tests - here and there' }
RemoteProgramsTest >> testWarning [
	self both: [[(api <- warn) value] on: Warning do: [:w | w return: #caught]] answer: #warned
]

{ #category : #'tests - the line' }
RemoteProgramsTest >> testBlockCallsBack [
	"For each item, ask the shop something."
	self both: [(api <- each: [:x | (api <- count) value + x]) value asArray] answer: #(3 4)
]

{ #category : #'tests - the line' }
RemoteProgramsTest >> testCalledBack [
	self both: [(api <- ask: other) value] answer: 2
]

{ #category : #'tests - the line' }
RemoteProgramsTest >> testLaterPromise [
	"The argument is a promise that a later call to the same object would settle. Nothing but the limit ends it: it is given once both calls stand."
	| p q r e |
	self meetThePeer.
	p := Promise new.
	q := api <- keep: p.
	r := api <- count.
	self await: [(there lineOf: shop) waiting size = 1].
	r within: 1.
	e := self errorOf: [p resolve: r value].
	self check: e class is: TimedOut.
	self check: e messageText is: 'no answer to call 2 #count after 1 ms; call 1 waits for a promise of this side that nobody has settled'.
	p resolve: 7.
	self check: q value is: 7
]

{ #category : #'tests - the line' }
RemoteProgramsTest >> testLongPollInLine [
	"put: stands behind the poll that waits for it, because the mark was forgotten."
	| p q |
	self meetThePeer.
	p := api <- nextInLine.
	q := api <- put: 3.
	self await: [(there lineOf: shop) waiting size = 1].
	self check: there waits is: #('call 2 #put: waits for the line of RemoteShop, behind call 1 #nextInLine').
	p within: 1.
	self check: (self nameOf: [p value]) is: 'TimedOut: no answer to call 1 #nextInLine after 1 ms'.
	self check: q value is: 3
]

{ #category : #'tests - the line' }
RemoteProgramsTest >> testNoPutIsLost [
	self meetThePeer.
	self check: (self orderOfPuts: 2000) is: true.
	self check: (api <- count) value is: 2002
]

{ #category : #'tests - the line' }
RemoteProgramsTest >> testTwoMeet [
	"Each serves a call and asks the other, which is no part of the chain that is waited for. The limit is given once both stand, and one of them is enough."
	| p q |
	self meetThePeer.
	p := api <- meet: other.
	q := apiOther <- meet: shop.
	self waitFor: shop entered.
	self waitFor: other entered.
	shop gate signal.
	other gate signal.
	self await: [here waits size = 2 and: [there waits size = 2]].
	p within: 1.
	self check: (self nameOf: [p value]) is: 'TimedOut: no answer to call 1 #meet: after 1 ms; call -1 #meet: has the line of RemoteShop and waits for the answer to call 2 #count; call -2 #count waits for the line of RemoteShop, behind call -1 #meet:'.
	self check: q value is: 2
]
