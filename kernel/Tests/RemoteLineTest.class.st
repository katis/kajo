"Programs about the line of an object that is reached by more than one way: over two connections, over one and at home, through a third side (docs/modules/line-per-object.md). here and there are the two sides of one connection, here2 and there2 those of another; probe is an object of there and there2, and home is the local connection of this image."
Class {
	#name : #RemoteLineTest,
	#superclass : #RemoteTestCase,
	#instVars : [
		'probe',
		'r',
		'here2',
		'there2',
		'others'
	]
}

{ #category : #private }
RemoteLineTest >> api2: anObject [
	"The Remote here2 for anObject there2."
	^ here2 theRoot: (there2 root: anObject)
]

{ #category : #private }
RemoteLineTest >> forge: aNumber to: aRemote of: aConnection chain: anArray [
	"A call of come, as a peer would write it that says of it what it likes. No call of a test has so high a number."
	aConnection take: {#call. aNumber. {#yours. aRemote number}. #come. #(). anArray. #()}
]

{ #category : #private }
RemoteLineTest >> link: aProbe to: anObject word: aSymbol [
	"Over a connection of its own, aProbe's next is anObject."
	| c |
	c := self pair.
	aProbe next: (c first theRoot: (c last root: anObject)) word: aSymbol
]

{ #category : #private }
RemoteLineTest >> pair [
	^ others addLast: (RemoteConnection pairWithLimit: self ceiling)
]

{ #category : #private }
RemoteLineTest >> stands: aPromise orIsOverIn: aConnection [
	"Until the call has its answer or stands in the line of probe there. Whether it stands."
	| line |
	self await: [aPromise isSettled or: [(line := aConnection lineOf: probe) notNil and: [line waiting notEmpty]]].
	^ aPromise isSettled not
]

{ #category : #private }
RemoteLineTest >> until: aBlock orSay: aString [
	"As await:, where a connection's lock may be what stands: the words of a failure are given, and no lock is taken for them."
	| end |
	end := Smalltalk microsecondClock + (self ceiling * 1000).
	[aBlock value] whileFalse: [
		Smalltalk microsecondClock > end ifTrue: [^ self fail: 'waited ' , self ceiling printString , ' ms: ' , aString].
		(Delay forMilliseconds: 1) wait]
]

{ #category : #private }
RemoteLineTest >> valueOf: aPromise [
	"What it answers, or the error's class and text, with what its call used of its limit."
	| v |
	v := [aPromise value] on: Error do: [:e | e class name , ': ' , e messageText].
	Transcript showLine: testSelector , ': the connection''s clock ' , (self clockOf: aPromise) printString , ' of ' , aPromise limit printString , ' ms'.
	^ v
]

{ #category : #running }
RemoteLineTest >> setUp [
	| c |
	super setUp.
	others := OrderedCollection new.
	c := self pair.
	here2 := c first.
	there2 := c last.
	probe := RemoteLineProbe new.
	r := self api: probe
]

{ #category : #running }
RemoteLineTest >> tearDown [
	[others do: [:c | c first close]] ensure: [super tearDown]
]

{ #category : #'tests - called back' }
RemoteLineTest >> testAnArgumentMadeOverTheOtherConnection [
	"echo: has the line and waits for its argument, which another connection's call makes, and that one calls back."
	| b inner p |
	b := RemoteLineProbe new.
	inner := (self api2: b) <- askBackLater: (self api2: probe).
	self waitFor: b entered.
	p := r <- echo: inner.
	self await: [(there lineOf: probe) active notNil].
	b gate signal.
	self check: (self valueOf: p) is: 0
]

{ #category : #'tests - called back' }
RemoteLineTest >> testAnArgumentWhoseMakerCallsBackAtHome [
	"The argument's maker is beside the object and has the object itself."
	| b inner p |
	b := RemoteLineProbe new.
	inner := (self api: b) <- askBackLater: r.
	self waitFor: b entered.
	p := r <- echo: inner.
	self await: [(there lineOf: probe) active notNil].
	b gate signal.
	self check: (self valueOf: p) is: 0
]

{ #category : #'tests - called back' }
RemoteLineTest >> testCalledBackAtHome [
	"The call came over a connection; whom it asks is beside it and calls back there."
	self check: (self valueOf: (r <- askOther: (self api: RemoteLineProbe new))) is: 0.
	self check: probe seen is: #(asks count)
]

{ #category : #'tests - called back' }
RemoteLineTest >> testCalledBackByAThirdSide [
	"Each of the three has a connection to the next: the object asks b, b asks c, and c asks the object."
	| b c |
	b := RemoteLineProbe new.
	c := RemoteLineProbe new.
	self link: probe to: b word: #go.
	self link: b to: c word: #go.
	self link: c to: probe word: #count.
	self check: (self valueOf: (r <- go)) is: 0.
	self check: probe seen is: #(goes count)
]

{ #category : #'tests - called back' }
RemoteLineTest >> testCalledBackByTheOtherConnection [
	"The question goes out by the connection that the call came by, and who is asked calls back by another."
	| q |
	q := self api2: probe.
	self check: (self valueOf: (r <- callBack: [:x | (q <- count) value + x])) is: 1.
	self check: probe seen is: #(asks count)
]

{ #category : #'tests - called back' }
RemoteLineTest >> testCalledBackFromAConnectionToHome [
	"The call was sent at home, and who is asked is across a connection."
	| f |
	f := there theRoot: (here root: [:x | (r <- count) value + x]).
	self check: (self valueOf: ((probe <- callBack: f) within: self ceiling)) is: 1.
	self check: probe seen is: #(asks count)
]

{ #category : #'tests - called back' }
RemoteLineTest >> testCalledBackInARun [
	"The method's own Process waits, in the block of run:, for the call itself."
	self check: (self valueOf: ((probe <- inTheBlockOfARun: RemoteLineProbe new) within: self ceiling)) is: 0.
	self check: probe seen is: #(asks count)
]

{ #category : #'tests - called back' }
RemoteLineTest >> testCalledBackThroughAGroupAtHome [
	"run: waits for the call of its group, or for a task that sent it; the call came over a connection, and the one that comes back does not."
	#(#inARun: #inATask:) do: [:s |
		self check: (self valueOf: (r eventualSend: s withArguments: {self api: RemoteLineProbe new})) is: 0]
]

{ #category : #'tests - the line' }
RemoteLineTest >> testACallEndsWhileTheOtherConnectionIsHeld [
	"A call of the other connection stands at the object, and the one after it is held as it is checked, inside that connection's lock. The first connection's call ends, and that connection goes on: who leaves the object waits for no other connection's lock with its own in hand. The answer alone does not show it, since it has left before the line is left; the call to another object does."
	| q beside held p second third fourth |
	q := self api2: probe.
	beside := self api: RemoteProbe new.
	p := r <- hold: #first.
	self waitFor: probe entered.
	second := q <- hold: #second.
	self await: [(there2 table at: 4) = 1].
	held := RemoteLineProbe holdNext: #echo:.
	[third := q <- echo: 3.
	self waitFor: (held at: 1).
	(probe gateOf: #first) signal.
	self until: [p isSettled] orSay: 'the first call has no answer'.
	fourth := beside <- enter.
	self until: [fourth isSettled] orSay: 'the first connection stands while the other is held'] ensure: [(held at: 2) signal].
	(probe gateOf: #second) signal.
	self check: {self valueOf: p. self valueOf: second. self valueOf: third. self valueOf: fourth} is: #(first second 3 entered)
]

{ #category : #'tests - the line' }
RemoteLineTest >> testAChainOfNumbersThatNameNothing [
	"While the object's call waits for the block, a call comes that says it is part of calls that there are none of: it waits. One that names the call and its question comes in, so the numbers are what was read."
	| p stood |
	p := r <- callBack: [:x |
		self await: [(there lineOf: probe) aside notEmpty].
		self forge: 900 to: r of: there chain: #(77 -88).
		stood := {(there lineOf: probe) waiting size}.
		self forge: 901 to: r of: there chain: #(1 -1).
		self waitFor: probe cameIn.
		stood := stood , {(there lineOf: probe) waiting size}.
		x].
	self check: (self valueOf: p) is: 1.
	self waitFor: probe cameIn.
	self check: {stood. probe seen} is: #((1 1) (asks came))
]

{ #category : #'tests - the line' }
RemoteLineTest >> testAConnectionThatEndsLetsTheOthersOn [
	"It ends with a call at the object and one behind that. The other connection's call was sent after both."
	| q p |
	q := self api2: probe.
	r <- hold: #first.
	self waitFor: probe entered.
	r <- add: 1.
	self await: [(there lineOf: probe) waiting size = 1].
	p := q <- add: 2.
	self await: [p isSettled or: [(there2 table at: 4) = 1]].
	here close.
	self check: (self valueOf: p) is: 2.
	self waitForGroup: there group.
	self check: (self nextOf: probe log) is: 2.
	self check: probe log isEmpty is: true
]

{ #category : #'tests - the line' }
RemoteLineTest >> testCallsToAnAnswerKeepTheirOrder [
	"A hundred have arrived before the answer is known there, and go to the object when it is, by the task that made the answer. That is held as the first of them goes in, while a hundred more are sent; the last hundred are sent when the answer is known here. Those go in by who reads the messages. The pause only gives a fault time to let one of them pass: nothing else waits for it."
	| child p all guard byTask first go |
	child := RemoteLineProbe new.
	probe child: child.
	r <- hold: #first.
	self waitFor: probe entered.
	p := r <- child.
	all := (1 to: 100) collect: [:i | p <- add: i].
	self await: [(there table at: 4) = 102].
	guard := Mutex new.
	byTask := OrderedCollection new.
	first := Semaphore new.
	go := Semaphore new.
	[RemoteLineProbe watch: [:s | s == #add: ifTrue: [ | n |
		n := guard critical: [byTask addLast: GroupTask active notNil. byTask size].
		n = 1 ifTrue: [first signal. go wait]]].
	[(probe gateOf: #first) signal.
	self waitFor: first.
	all := all , ((101 to: 200) collect: [:i | p <- add: i]).
	20 timesRepeat: [(Delay forMilliseconds: 1) wait]] ensure: [go signal].
	p value.
	all := all , ((201 to: 300) collect: [:i | p <- add: i]).
	self check: (self valueOf: all last) is: 300.
	all do: [:each | each value]] ensure: [RemoteLineProbe watch: nil].
	self check: ((1 to: 300) collect: [:i | self nextOf: child log]) asArray = (1 to: 300) asArray is: true.
	self check: {(byTask select: [:each | each]) size. (byTask reject: [:each | each]) size} is: #(100 200)
]

{ #category : #'tests - the line' }
RemoteLineTest >> testEachConnectionKeepsItsOrder [
	"Two clients of one object, a connection each, and a Process each."
	| q ends all |
	q := self api2: probe.
	ends := {r. q} collect: [:each | | sign |
		sign := each == r ifTrue: [1] ifFalse: [-1].
		TaskGroup independent spawn: [self valueOf: ((1 to: 300) collect: [:i | each <- add: i * sign]) last]].
	self check: (ends collect: [:p | p value]) is: #(300 -300).
	all := (1 to: 600) collect: [:i | self nextOf: probe log].
	self check: (all select: [:x | x > 0]) asArray = (1 to: 300) asArray is: true.
	self check: (all select: [:x | x < 0]) asArray = ((1 to: 300) collect: [:i | i negated]) asArray is: true
]

{ #category : #'tests - the line' }
RemoteLineTest >> testTwoClientsOfTwoObjects [
	"Each goes to the one object and through its answer to the other, the two in opposite order, many times: whoever takes two locks in two orders stands, when the two meet. That is left to chance, and with one worker they do not."
	| b q rb qb ends |
	b := RemoteLineProbe new.
	probe child: b.
	b child: probe.
	q := self api2: probe.
	rb := self api: b.
	qb := self api2: b.
	ends := {{r. rb}. {qb. q}} collect: [:each |
		TaskGroup independent spawn: [ | calls |
			calls := (1 to: 300) collect: [:i |
				(each at: 2) <- enter.
				((each at: 1) <- child) <- echo: i].
			self valueOf: calls last.
			calls inject: 0 into: [:sum :p | sum + p value]]].
	self check: (ends collect: [:p | p value]) is: #(45150 45150)
]
