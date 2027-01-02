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
RemoteLineTest >> aside: aBlock orSay: aString [
	"aBlock in a Process of its own, and the wait for its end: what it does may need a lock that is stuck, and then the test fails with its words and does not stand there itself. An error of aBlock is the test's, at once: it is not waited for to the ceiling and then said of a lock."
	| done error |
	done := false.
	[[aBlock value] on: Error do: [:e | error := e].
	done := true] fork.
	self until: [done] orSay: aString.
	error isNil ifFalse: [self fail: 'the block that was set aside raised ' , error printString]
]

{ #category : #private }
RemoteLineTest >> assertThat: aHold holdsTheLockOf: aConnection [
	"aHold is one of RemoteLineProbe's. Its Process owns the lock of aConnection, which is read past the two that tell nobody, as in clockOf:. Without this a call that was held outside the lock would show nothing and pass."
	| lock |
	lock := aConnection instVarAt: (RemoteConnection allInstVarNames indexOf: #lock).
	self assert: (aHold at: 3) notNil.
	self assert: (lock instVarAt: (Mutex allInstVarNames indexOf: #owner)) == (aHold at: 3) description: 'what the test holds is not inside the lock of its connection'
]

{ #category : #private }
RemoteLineTest >> awaitOneIn: aConnection [
	"Until a call has the line of probe there: it runs, or it has stepped aside for what it waits for."
	| line |
	self await: [(line := aConnection lineOf: probe) notNil and: [line active notNil or: [line aside notEmpty]]]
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
RemoteLineTest >> pause [
	20 timesRepeat: [(Delay forMilliseconds: 1) wait]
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

{ #category : #private }
RemoteLineTest >> whileTheOtherIsHeld: aBlock [
	"A call of the other connection is held as it is checked, inside that connection's lock. aBlock has a call of the first connection give up the line of probe or take it back, and answers when it has: then a call to another object over the first connection is answered, so nobody waits for the other's lock with the first's in hand. That the lock is held all the while is looked at before and after. No lock is taken for a failure's words, and none by this Process while the other is held."
	| beside held third after |
	beside := self api: RemoteProbe new.
	third := self api2: probe.
	held := RemoteLineProbe holdNext: #echo:.
	[third := third <- echo: 3.
	self waitFor: (held at: 1).
	self assertThat: held holdsTheLockOf: there2.
	aBlock value.
	self aside: [after := beside <- enter] orSay: 'nothing can be sent over the first connection while the other is held'.
	self until: [after isSettled] orSay: 'the first connection stands while the other is held'.
	self assertThat: held holdsTheLockOf: there2] ensure: [(held at: 2) signal].
	self check: (self valueOf: after) is: #entered.
	^ third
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

{ #category : #'tests - arguments' }
RemoteLineTest >> testABlockWaitsForTheOtherClientsAnswer [
	"The first client's call waits for its argument. The second's has all it needs, and waits for a block that waits for the first one's answer. The pause gives a fault time to let the second begin: nothing else waits for it."
	| later a b |
	later := Promise new.
	a := r <- echo: later.
	self awaitOneIn: there.
	b := (self api2: probe) <- callBack: [:x | a value. x].
	self await: [(there2 table at: 4) = 1].
	self pause.
	later resolve: 7.
	self check: {self valueOf: a. self valueOf: b} is: #(7 1)
]

{ #category : #'tests - arguments' }
RemoteLineTest >> testAnAnswerIsAnArgumentOfTheOtherClients [
	"The second client gives the object the answer of the first one's call, which waits for an argument itself. The pauses give a fault time to let the second in between: nothing else waits for them."
	| later a b |
	later := Promise new.
	a := r <- echo: later.
	self awaitOneIn: there.
	b := (self api2: probe) <- echo: a.
	self await: [(there2 table at: 4) = 1].
	self pause.
	later resolve: 7.
	self check: {self valueOf: a. self valueOf: b} is: #(7 7)
]

{ #category : #'tests - arguments' }
RemoteLineTest >> testAnArgumentMadeBesideAMethodThatHasBegun [
	"testAnArgumentMadeOverTheOtherConnection, with the call that waits for the argument sent from a block that a method of the same object waits for."
	| b p |
	b := RemoteLineProbe new.
	p := r <- callBack: [:x | | inner e |
		inner := (self api2: b) <- askBackLater: (self api2: probe).
		self waitFor: b entered.
		e := r <- echo: inner.
		self await: [(there table at: 4) = 2].
		b gate signal.
		e value + x].
	self check: (self valueOf: p) is: 1.
	self check: probe seen is: #(asks count)
]

{ #category : #'tests - arguments' }
RemoteLineTest >> testOrderWhileArgumentsAreWaitedFor [
	"The first connection's call waits for its argument, and so does one of the second; then the first sends another, which waits for nothing. It stays behind the one before it. The pauses give a fault time to let it pass: nothing else waits for them."
	| first second a b c |
	first := Promise new.
	second := Promise new.
	a := r <- add: first.
	self awaitOneIn: there.
	b := (self api2: probe) <- add: second.
	self await: [(there2 table at: 4) = 1].
	self pause.
	c := r <- add: 2.
	self await: [(there table at: 4) = 2].
	self pause.
	first resolve: 1.
	self pause.
	second resolve: 3.
	self check: {self valueOf: a. self valueOf: b. self valueOf: c} is: #(1 3 2).
	self check: (((1 to: 3) collect: [:i | self nextOf: probe log]) reject: [:x | x = 3]) asArray is: #(1 2)
]

{ #category : #'tests - called back' }
RemoteLineTest >> testAnArgumentMadeOverTheOtherConnection [
	"echo: has the line and waits for its argument, which another connection's call makes, and that one calls back."
	| b inner p |
	b := RemoteLineProbe new.
	inner := (self api2: b) <- askBackLater: (self api2: probe).
	self waitFor: b entered.
	p := r <- echo: inner.
	self awaitOneIn: there.
	b gate signal.
	self check: (self valueOf: p) is: 0.
	self check: probe seen is: #(count)
]

{ #category : #'tests - called back' }
RemoteLineTest >> testAnArgumentWhoseMakerCallsBackAtHome [
	"The argument's maker is beside the object and has the object itself."
	| b inner p |
	b := RemoteLineProbe new.
	inner := (self api: b) <- askBackLater: r.
	self waitFor: b entered.
	p := r <- echo: inner.
	self awaitOneIn: there.
	b gate signal.
	self check: (self valueOf: p) is: 0.
	self check: probe seen is: #(count)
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
RemoteLineTest >> testCalledBackByItsOwnSend [
	"The method sends to its own object and waits: the call it waits for is the one that arrives. At home both are in one line. Over a connection the first is in the connection's line and the second at home, two lines until the object has one. Last, the method waits for a call that it sent to the answer of a call to its own object: the one that arrives is the maker of that answer."
	| other |
	self check: (self valueOf: ((probe <- askBack: probe) within: self ceiling)) is: 0.
	self check: probe seen is: #(count).
	probe := RemoteLineProbe new.
	r := self api: probe.
	self check: (self valueOf: (r <- askBack: r)) is: 0.
	probe := RemoteLineProbe new.
	other := RemoteLineProbe new.
	probe child: other.
	self check: (self valueOf: ((probe <- askOwnAnswer) within: self ceiling)) is: 0.
	self check: other seen is: #(count)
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
	"run: waits for the call of its group, or for a task that sent it; the call came over a connection, and the one that comes back does not. A probe for each, since seen keeps what the one before it saw."
	#(#inARun: #inATask:) do: [:s |
		probe := RemoteLineProbe new.
		r := self api: probe.
		self check: (self valueOf: (r eventualSend: s withArguments: {self api: RemoteLineProbe new})) is: 0.
		self check: probe seen is: #(asks count)]
]

{ #category : #'tests - called back' }
RemoteLineTest >> testCalledBackWhileAnOuterCallReturns [
	"The first call asks a and waits. a sends the object a second call and answers without asking for its value, so the first wants its place back while the second has the line. The second asks b and waits, and b calls the object back only when the line shows both: the second stands aside and the first is among those that return. The call back is what the innermost waits for and comes in. The order is made by reading the line and no sleep decides it; when it does not come about the test says so apart."
	| later made first a b at |
	at := RemoteExport allInstVarNames indexOf: #returning.
	made := false.
	b := [:x | | line end |
		end := Smalltalk microsecondClock + (self ceiling * 1000).
		[made or: [Smalltalk microsecondClock > end]] whileFalse: [
			line := there lineOf: probe.
			made := line notNil and: [line aside size = 2 and: [(line instVarAt: at) notEmpty]].
			made ifFalse: [(Delay forMilliseconds: 1) wait]].
		(r <- count) value + x].
	a := [:x | later := r <- callBack: b. 7].
	first := self valueOf: (r <- callBack: a).
	self assert: made description: 'the order did not come about: the second call never stood aside with the first returning'.
	self check: first is: 7.
	self check: (self valueOf: later) is: 1
]

{ #category : #'tests - the line' }
RemoteLineTest >> testACallAnswersWithAPromiseWhileTheOtherConnectionIsHeld [
	"It leaves the line before it is over; a call of the other connection stands at the object too."
	| p second third line mine |
	p := r <- answerLater: RemoteProbe new.
	self waitFor: probe entered.
	line := there lineOf: probe.
	mine := line active.
	second := (self api2: probe) <- hold: #second.
	self await: [(there2 table at: 4) = 1].
	third := self whileTheOtherIsHeld: [
		probe gate signal.
		self until: [line active ~~ mine] orSay: 'the call keeps the line'].
	(probe gateOf: #second) signal.
	self check: {self valueOf: p. self valueOf: second. self valueOf: third} is: #(entered second 3)
]

{ #category : #'tests - the line' }
RemoteLineTest >> testACallBeginsToWaitWhileTheOtherConnectionIsHeld [
	"It steps aside for the block that it has asked."
	| p third line mine back |
	back := Semaphore new.
	p := r <- callBackLater: [:x | back wait. x].
	self waitFor: probe entered.
	line := there lineOf: probe.
	mine := line active.
	third := self whileTheOtherIsHeld: [
		probe gate signal.
		self until: [line active ~~ mine] orSay: 'the call keeps the line'].
	back signal.
	self check: {self valueOf: p. self valueOf: third} is: #(1 3)
]

{ #category : #'tests - the line' }
RemoteLineTest >> testACallEndsWhileTheOtherConnectionIsHeld [
	"A call of the other connection stands at the object too. That the first call is answered shows nothing by itself: its answer leaves before it leaves the line, in one step."
	| p second third |
	p := r <- hold: #first.
	self waitFor: probe entered.
	second := (self api2: probe) <- hold: #second.
	self await: [(there2 table at: 4) = 1].
	third := self whileTheOtherIsHeld: [
		self assert: p isSettled not.
		(probe gateOf: #first) signal.
		self until: [p isSettled] orSay: 'the first call has no answer'].
	(probe gateOf: #second) signal.
	self check: {self valueOf: p. self valueOf: second. self valueOf: third} is: #(first second 3)
]

{ #category : #'tests - the line' }
RemoteLineTest >> testACallGoesOnWhileTheOtherConnectionIsHeld [
	"The block that it asked has answered, and it takes its place back."
	| p third line mine back |
	back := Semaphore new.
	p := r <- callBack: [:x | back wait. x].
	self await: [(line := there lineOf: probe) notNil and: [line aside notEmpty]].
	mine := line aside last.
	third := self whileTheOtherIsHeld: [
		back signal.
		self until: [line active == mine or: [p isSettled]] orSay: 'the call has not its place back'].
	self check: {self valueOf: p. self valueOf: third} is: #(1 3)
]

{ #category : #'tests - the line' }
RemoteLineTest >> testACancelInTheLineWhileTheOtherConnectionIsHeld [
	"The cancel is taken before the call to the other object, which was sent after it. The last call stands behind the cancelled one, so that one would have run before it."
	| p waits third last |
	p := r <- hold: #first.
	self waitFor: probe entered.
	waits := r <- add: 1.
	self await: [(there lineOf: probe) waiting size = 1].
	third := self whileTheOtherIsHeld: [self aside: [waits cancel] orSay: 'the cancel cannot be sent'].
	last := r <- echo: 4.
	(probe gateOf: #first) signal.
	self check: {self valueOf: p. self valueOf: third. self valueOf: last. probe log isEmpty} is: #(first 3 4 true)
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
	"It ends with a call at the object and one behind that. The other connection's call was sent after both. While each connection has a line of its own that call is answered without the end, so this says something only when an object has one line."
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
	"A hundred have arrived before the answer is known there, and go to the object when it is, by the task that made the answer. That is held twice, both times inside the connection's lock: as it makes the answer, while 50 more are sent, and as the first of the hundred goes in, while 50 more are sent. The last hundred are sent when the answer is known here. All those go in by who reads the messages. The first pause gives the reader time to come to the lock, so that one of its calls is next when the lock is given back before the hundred are in. Whether it has come is left to chance: where it has not, that fault can pass, and nothing that is right can fail. The second only makes the failure's words clear: a hundred that go in with no lock are red without it, but by a limit and not by the order."
	| child p all guard byTask making first go |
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
	making := RemoteLineProbe holdHashOf: child.
	[RemoteLineProbe watch: [:s | s == #add: ifTrue: [ | n |
		n := guard critical: [byTask addLast: GroupTask active notNil. byTask size].
		n = 1 ifTrue: [first signal. go wait]]].
	[(probe gateOf: #first) signal.
	self waitFor: (making at: 1).
	self assertThat: making holdsTheLockOf: there.
	all := all , ((101 to: 150) collect: [:i | p <- add: i]).
	self pause] ensure: [(making at: 2) signal].
	[self waitFor: first.
	all := all , ((151 to: 200) collect: [:i | p <- add: i]).
	self pause] ensure: [go signal].
	p value.
	all := all , ((201 to: 300) collect: [:i | p <- add: i]).
	self check: (self valueOf: all last) is: 300.
	all do: [:each | each value]] ensure: [
		RemoteLineProbe watch: nil.
		go signal].
	self check: ((1 to: 300) collect: [:i | self nextOf: child log]) asArray = (1 to: 300) asArray is: true.
	self check: {(byTask select: [:each | each]) size. (byTask reject: [:each | each]) size} is: #(100 200)
]

{ #category : #'tests - the line' }
RemoteLineTest >> testEachConnectionKeepsItsOrder [
	"Two clients of one object, a connection each, and a Process each. Neither sends its second half before the first half of both is answered, so the log changes sides twice at the least. A client that fails lets the other go on, and its error is the test's. Each client waits for every one of its calls, so that one which fails in the middle is the test's error at once and not a log that stays one short until the ceiling."
	| q halves group ends all changes |
	q := self api2: probe.
	halves := {Semaphore new. Semaphore new}.
	group := TaskGroup independent.
	[ends := #(1 -1) collect: [:sign |
		group spawn: [ | client mine other second |
			client := sign = 1 ifTrue: [r] ifFalse: [q].
			mine := halves at: (sign = 1 ifTrue: [1] ifFalse: [2]).
			other := halves at: (sign = 1 ifTrue: [2] ifFalse: [1]).
			[((1 to: 150) collect: [:i | client <- add: i * sign]) do: [:p | p value]] ensure: [mine signal].
			self waitFor: other.
			second := (151 to: 300) collect: [:i | client <- add: i * sign].
			second do: [:p | p value].
			self valueOf: second last]].
	self check: (ends collect: [:p | p value]) asArray is: #(300 -300)] ensure: [group cancel].
	all := (1 to: 600) collect: [:i | self nextOf: probe log].
	self check: (all select: [:x | x > 0]) asArray = (1 to: 300) asArray is: true.
	self check: (all select: [:x | x < 0]) asArray = ((1 to: 300) collect: [:i | i negated]) asArray is: true.
	changes := (2 to: 600) inject: 0 into: [:n :i | ((all at: i) > 0) = ((all at: i - 1) > 0) ifTrue: [n] ifFalse: [n + 1]].
	Transcript showLine: testSelector , ': the log changes sides ' , changes printString , ' times'.
	self assert: changes >= 2
]

{ #category : #'tests - the line' }
RemoteLineTest >> testTwoClientsOfTwoObjects [
	"Each goes to the one object and through its answer to the other, the two in opposite order, many times: whoever takes two locks in two orders stands, when the two meet. That is left to chance, and with one worker they do not. Each client asks for every one of its calls in their order, so that one which fails is the test's error and not the last one's wait."
	| b q rb qb group ends |
	b := RemoteLineProbe new.
	probe child: b.
	b child: probe.
	q := self api2: probe.
	rb := self api: b.
	qb := self api2: b.
	group := TaskGroup independent.
	[ends := {{r. rb}. {qb. q}} collect: [:each |
		group spawn: [ | calls entered sum |
			entered := OrderedCollection new.
			calls := (1 to: 300) collect: [:i |
				entered addLast: (each at: 2) <- enter.
				((each at: 1) <- child) <- echo: i].
			sum := calls inject: 0 into: [:n :p | n + p value].
			entered do: [:p | p value].
			self valueOf: calls last.
			sum]].
	self check: (ends collect: [:p | p value]) is: #(45150 45150)] ensure: [group cancel]
]
