"Eventual sends over a connection inside one image, and to promises and objects of this one (docs/modules/remote-calls-kernel.md): what passes, the two tables and their counts, the line of an object, cancels, limits, the end of a connection."
Class {
	#name : #RemoteTest,
	#superclass : #RemoteTestCase
}

{ #category : #private }
RemoteTest >> makeAndRelease: aBlock [
	"In frames of its own, so that nothing here names the object."
	| probe w |
	probe := RemoteProbe new.
	w := self weak: probe.
	aBlock value: (self api: probe).
	^ w
]

{ #category : #'tests - any receiver' }
RemoteTest >> testACancelGoesOnToWhatAPromiseBecame [
	"The call that waits there for the promise's object has sent the message on."
	| probe p |
	probe := RemoteProbe new.
	p := (Promise new resolve: probe; yourself) <- slowly.
	probe entered wait.
	p cancel.
	self check: probe log next is: #ended.
	self check: (probe <- enter) value is: #entered
]

{ #category : #'tests - any receiver' }
RemoteTest >> testAPromiseOfATaskTakesMessages [
	"To what it becomes, in the order sent, whether it is known yet or not (D4: one promise)."
	| probe go task early late |
	probe := RemoteProbe new.
	go := Semaphore new.
	task := TaskGroup independent spawn: [go wait. probe].
	early := (1 to: 20) collect: [:i | task <- add: i].
	self check: early first isSettled is: false.
	go signal.
	task value.
	late := (21 to: 40) collect: [:i | task <- add: i].
	late last value.
	self check: (early allSatisfy: [:p | p isResolved]) is: true.
	self check: ((1 to: 40) collect: [:i | probe log next]) asArray is: (1 to: 40) asArray.
	self check: ((task <- child: 1) in: [:p | (self errorOf: [p value]) remoteClassName]) is: 'RemoteRefused'
]

{ #category : #'tests - any receiver' }
RemoteTest >> testAPromiseOfATaskThatHasNoObject [
	| broken cancelled group |
	group := TaskGroup independent.
	broken := group spawn: [1 / 0].
	self check: (self errorOf: [(broken <- enter) value]) remoteClassName is: 'ZeroDivide'.
	cancelled := group promise cancel; yourself.
	self check: (self errorOf: [(cancelled <- enter) value]) remoteClassName is: 'TaskCancelled'.
	self check: (self errorOf: [((group spawn: ['text']) <- size) value]) remoteClassName is: 'RemoteRefused'.
	self check: (self errorOf: [((group spawn: [self api: RemoteProbe new]) <- zero) value]) remoteClassName is: 'ZeroDivide'
]

{ #category : #'tests - any receiver' }
RemoteTest >> testAQueueHasOneReaderAtATime [
	"The queue runs empty, and is put into, again and again: each message is taken once and in its place."
	| taker q n |
	taker := RemoteQueueProbe new.
	q := RemoteQueue for: taker.
	n := 20000.
	1 to: n do: [:i |
		q nextPut: i.
		i \\ 3 = 0 ifTrue: [ProcessorScheduler yield]].
	self await: [taker log size >= n].
	self check: {taker log size. taker log asArray = (1 to: n) asArray. taker overlaps} is: {n. true. 0}
]

{ #category : #'tests - any receiver' }
RemoteTest >> testAnObjectOfThisImage [
	"As to the peer: not at once, checked, and nothing is left of it."
	| probe p local |
	local := RemoteConnection local.
	probe := RemoteProbe new.
	p := probe <- poll.
	self check: p isSettled is: false.
	(probe <- letGo) value.
	self check: p value is: #polled.
	self check: (self errorOf: [((probe <- zero) <- child) value]) remoteClassName is: 'ZeroDivide'.
	self check: (self errorOf: [(probe <- hidden) value]) remoteClassName is: 'RemoteRefused'.
	probe child: probe.
	p := (probe <- child) <- size.
	self check: p value is: 42.
	self check: ([:x | x + 1] <- value: 2) value is: 3.
	((1 to: 200) collect: [:i | probe <- add: i]) last value.
	self check: ((1 to: 200) collect: [:i | probe log next]) asArray = (1 to: 200) asArray is: true.
	self check: (self collectUntil: [(local lineOf: probe) isNil]) is: true
]

{ #category : #'tests - any receiver' }
RemoteTest >> testAnObjectThatTakesNoMessage [
	"Every receiver answers a promise. One whose class does not pass by reference could be nobody's peer, so what it is sent breaks."
	{3. nil. 'text'. Object new. {1}. RemoteProbe} do: [:x | | p |
		p := x <- foo: 4.
		self check: (p isKindOf: Promise) is: true.
		self check: (self errorOf: [p value]) remoteClassName is: 'RemoteRefused'].
	self check: (self errorOf: [3 <- foo: Object new]) class is: RemoteRefused
]

{ #category : #'tests - any receiver' }
RemoteTest >> testNothingRunsWhenNothingIsUnderWay [
	"A connection where nothing is under way has no Process, so none keeps a run from ending: every Process that was not there before goes. A bound of a minute, for one that never does."
	| r before left turns |
	Ephemeron ensureFinalizationProcess.
	before := ProcessorScheduler primAllProcesses.
	(RemoteProbe new <- enter) value.
	r := self api: RemoteProbe new.
	(r <- enter) value.
	turns := 0.
	[left := ProcessorScheduler primAllProcesses reject: [:p | p isNil or: [p isTerminated or: [before anySatisfy: [:q | q == p]]]].
	left isEmpty or: [turns = 600]] whileFalse: [
		turns := turns + 1.
		(Delay forMilliseconds: 100) wait].
	Transcript showLine: testSelector , ': after ' , turns printString , ' looks ' , left size printString , ' Processes more than before'.
	self check: left size is: 0
]

{ #category : #'tests - any receiver' }
RemoteTest >> testOneLineForAnObjectHoweverItIsNamed [
	"As the receiver itself, and as the reference to it that another object was given."
	| probe other calls |
	probe := RemoteProbe new.
	other := RemoteProbe new.
	calls := OrderedCollection new add: (other <- overlap: probe times: 20); yourself.
	20 timesRepeat: [calls add: (probe <- overlap)].
	calls do: [:p | p value].
	self check: probe most is: 1
]

{ #category : #'tests - ends' }
RemoteTest >> testACallThatEndsItsOwnProcessHasNoAnswer [
	| r |
	r := self api: RemoteProbe new.
	self check: (self errorOf: [(r <- endHere) value]) remoteClassName is: 'TaskCancelled'.
	self check: (r <- enter) value is: #entered.
	self idle
]

{ #category : #'tests - ends' }
RemoteTest >> testACallWhoseProcessDiedGivesItsLineBack [
	"Nobody hears of such an end, so the limit is the order: the cancel that follows it sees to the dead, and the next call to the object runs."
	| r p |
	r := self api: RemoteProbe new.
	p := (r <- dieHere) within: 1.
	self check: (self errorOf: [p value]) class is: TimedOut.
	self check: (r <- enter) value is: #entered.
	self idle
]

{ #category : #'tests - ends' }
RemoteTest >> testACancelEndsTheCall [
	| probe r p |
	probe := RemoteProbe new.
	r := self api: probe.
	p := r <- slowly.
	probe entered wait.
	p cancel.
	self check: (self errorOf: [p value]) class is: TaskCancelled.
	self check: probe log next is: #ended.
	self check: (r <- enter) value is: #entered.
	self check: probe log isEmpty is: true
]

{ #category : #'tests - ends' }
RemoteTest >> testACancelOfACallInTheLine [
	| probe r held p after |
	probe := RemoteProbe new.
	r := self api: probe.
	held := r <- wait.
	probe entered wait.
	p := r <- add: 1.
	after := r <- add: 2.
	self await: [(there lineOf: probe) waiting size = 2].
	p cancel.
	self await: [(there lineOf: probe) waiting size = 1].
	probe gate signal.
	after value.
	held value.
	self check: probe log next is: 2.
	self idle
]

{ #category : #'tests - ends' }
RemoteTest >> testAClosedLocalConnectionIsMadeAgain [
	| first |
	first := RemoteConnection local.
	self assert: first == RemoteConnection local.
	first close.
	self check: (RemoteProbe new <- enter) value is: #entered.
	self check: first == RemoteConnection local is: false
]

{ #category : #'tests - ends' }
RemoteTest >> testAConnectionEndsWithALongLine [
	"No call of the line begins, and none is taken from it through the ends of those before."
	| probe r |
	probe := RemoteProbe new.
	r := self api: probe.
	r <- slowly.
	probe entered wait.
	20000 timesRepeat: [r <- add: 1].
	self await: [(there lineOf: probe) waiting size = 20000].
	here close.
	self check: probe log next is: #ended.
	there group wait.
	self check: probe log isEmpty is: true
]

{ #category : #'tests - ends' }
RemoteTest >> testAConnectionIsInsideNoGroup [
	"Whoever made it: a call that it serves may wait for the group its maker was in."
	| c |
	TaskGroup run: [:g | c := RemoteConnection loop].
	self check: c group outer is: nil.
	c close
]

{ #category : #'tests - ends' }
RemoteTest >> testAGroupCancelsItsCalls [
	"D5: a call belongs to the group it was sent in."
	| probe r group p |
	probe := RemoteProbe new.
	r := self api: probe.
	group := TaskGroup independent.
	p := (group spawn: [{r <- slowly}]) value first.
	probe entered wait.
	group cancel.
	group wait.
	self check: p isCancelled is: true.
	self check: probe log next is: #ended.
	self idle
]

{ #category : #'tests - ends' }
RemoteTest >> testAGroupWaitsForItsCalls [
	"run: answers when its call has, and a failure beside it cancels the call."
	| probe r p e |
	probe := RemoteProbe new.
	r := self api: probe.
	self check: (TaskGroup run: [:g | p := r <- echo: 1. #block]) is: #block.
	self check: p isResolved is: true.
	e := self errorOf: [TaskGroup run: [:g | p := r <- slowly. probe entered wait. g spawn: [self error: 'beside']. #block]].
	self check: e messageText is: 'beside'.
	self check: p isCancelled is: true.
	self check: probe log next is: #ended
]

{ #category : #'tests - ends' }
RemoteTest >> testAnErrorGoesDownALongChain [
	"3000 messages, each to the answer of the one before; the first fails when all have come."
	| probe r p |
	probe := RemoteProbe new.
	r := self api: probe.
	r <- wait.
	probe entered wait.
	p := r <- fail.
	3000 timesRepeat: [p := p <- child].
	probe gate signal.
	self check: (self errorOf: [p value]) messageText is: 'Error: no'.
	self idle
]

{ #category : #'tests - ends' }
RemoteTest >> testAnUnaskedErrorOfACallIsItsGroups [
	"D8: the connection hears of the call's end, and that does not count as asking. One that was sent on is told once, at its end."
	| r e |
	r := self api: RemoteProbe new.
	e := self errorOf: [TaskGroup run: [:g | r <- fail. #notAnswered]].
	self check: e class is: RemoteError.
	self check: (TaskGroup run: [:g | (r <- fail) whenBroken: [:x | nil]. #answered]) is: #answered.
	self check: (TaskGroup run: [:g | ((r <- fail) <- enter) whenBroken: [:x | nil]. #answered]) is: #answered
]

{ #category : #'tests - ends' }
RemoteTest >> testCancelsAnywhereLeaveNothing [
	| probe r met |
	probe := RemoteProbe new.
	probe child: RemoteProbe new.
	r := self api: probe.
	met := 0.
	1 to: 300 do: [:i | | p q |
		p := r <- overlap.
		q := (r <- child) <- echo: i.
		1 to: i \\ 7 do: [:k | ProcessorScheduler yield].
		p isSettled ifFalse: [met := met + 1].
		p cancel.
		i \\ 3 = 0 ifTrue: [q cancel] ifFalse: [q value]].
	(r <- enter) value.
	self idle.
	Transcript showLine: testSelector , ': met ' , met printString , ' of 300'.
	"The Remotes of the children were forgotten: the collector gives them back."
	self collectUntil: [there table = #(1 0 0 0 0)].
	self check: there table is: #(1 0 0 0 0).
	self check: (here table at: 2) is: 1
]

{ #category : #'tests - ends' }
RemoteTest >> testCloseReachesTheOtherSide [
	| probe r |
	probe := RemoteProbe new.
	r := self api: probe.
	r <- slowly.
	probe entered wait.
	here close.
	self check: probe log next is: #ended.
	self await: [there isClosed]
]

{ #category : #'tests - ends' }
RemoteTest >> testDisconnectedBreaksEverything [
	| probe r p heard other |
	probe := RemoteProbe new.
	r := self api: probe.
	heard := SharedQueue new.
	r whenBroken: [:e | heard nextPut: e class].
	p := r <- slowly.
	other := p <- enter.
	probe entered wait.
	here cut.
	there cut.
	self check: (self errorOf: [p value]) class is: Disconnected.
	self check: (self errorOf: [other value]) class is: Disconnected.
	self check: heard next is: Disconnected.
	self check: r isBroken is: true.
	p := r <- enter.
	self check: (self errorOf: [p value]) class is: Disconnected.
	self check: (self errorOf: [(p <- enter) value]) class is: Disconnected.
	self check: probe log next is: #ended.
	there group wait.
	self check: probe log isEmpty is: true
]

{ #category : #'tests - limits' }
RemoteTest >> testATimeLimitCancelsTheCall [
	"Nobody opens the gate."
	| probe r |
	probe := RemoteProbe new.
	r := self api: probe.
	self check: (self errorOf: [(r <- slowly) valueWithin: 1]) class is: TimedOut.
	self check: (r <- enter) value is: #entered.
	self idle
]

{ #category : #'tests - limits' }
RemoteTest >> testAnAnswerThatDoesNotComeIsTimedOut [
	"The limit is the order here: nobody opens the gate, so the answer cannot come before it. The call there is cancelled, and one with a longer limit of its own is not."
	| probe r p e |
	self connectWithLimit: 40.
	probe := RemoteProbe new.
	r := self api: probe.
	p := (r <- slowly) within: 600 seconds.
	probe entered wait.
	e := self errorOf: [(r <- enter) value].
	self check: e class is: TimedOut.
	self check: (e messageText beginsWith: 'no answer to call 2 #enter after 40 ms') is: true.
	self check: p isSettled is: false.
	probe gate signal.
	self check: p value is: #saved.
	p := r <- slowly.
	probe entered wait.
	self check: (self errorOf: [p value]) class is: TimedOut.
	self check: {probe log next. probe log next. probe log next} is: #(#ended #saved #ended).
	self idle
]

{ #category : #'tests - limits' }
RemoteTest >> testValueWithinIsNotCutShortByTheLimit [
	"Longer than the connection's limit: the clock has gone past that when the gate is opened."
	| probe r p done |
	self connectWithLimit: 40.
	probe := RemoteProbe new.
	r := self api: probe.
	p := r <- slowly.
	probe entered wait.
	done := SharedQueue new.
	[done nextPut: (self errorOf: [p valueWithin: 600 seconds])] fork.
	self await: [p isAsked].
	self check: (self errorOf: [(r <- enter) value]) class is: TimedOut.
	self check: (self errorOf: [(r <- enter) value]) class is: TimedOut.
	probe gate signal.
	self check: done next is: #saved
]

{ #category : #'tests - passing' }
RemoteTest >> testABlockTakesValueOnly [
	| block |
	block := self api: [:x | x + 1].
	self check: (block <- value: 4) value is: 5.
	self check: (self errorOf: [(block <- method) value]) remoteClassName is: 'RemoteRefused'.
	self check: (self errorOf: [(block <- value) value]) class is: RemoteError
]

{ #category : #'tests - passing' }
RemoteTest >> testAMarkIsReadAgainWhenTheMethodIsCompiledAgain [
	| r m |
	Smalltalk isReleaseImage ifTrue: [^ self].
	r := self api: RemoteProbe new.
	[#(true false true) do: [:marked |
		RemoteProbe compile: 'changing' , (marked ifTrue: ['
		<remote>'] ifFalse: ['']) , '
		^ #ran' classified: #all.
		m := self errorOf: [(r <- changing) value].
		self check: (marked ifTrue: [m] ifFalse: [m remoteClassName]) is: (marked ifTrue: [#ran] ifFalse: ['RemoteRefused'])]]
			ensure: [RemoteProbe removeSelector: #changing]
]

{ #category : #'tests - passing' }
RemoteTest >> testAPlainSendToARemoteSaysHowToSend [
	| r e |
	r := self api: RemoteProbe new.
	e := self errorOf: [r echo: 5].
	self check: e messageText is: 'a Remote does not understand #echo:, since its object is on the other side: send it with the arrow, remote <- message'.
	#(#size #value #copy #shallowCopy) do: [:s | self check: (self errorOf: [r perform: s]) class is: Error].
	self check: (self errorOf: [r at: 1]) class is: Error.
	self check: (self errorOf: [r at: 1 put: 2]) class is: Error.
	self check: (r isKindOf: Remote) is: true
]

{ #category : #'tests - passing' }
RemoteTest >> testAWrongNumberOfArgumentsIsRefused [
	| r |
	r := self api: RemoteProbe new.
	self check: (self errorOf: [(r eventualSend: #echo: withArguments: #()) value]) messageText is: 'RemoteRefused: wrong number of arguments for #echo:'.
	self check: (self errorOf: [(r eventualSend: #enter withArguments: #(1)) value]) remoteClassName is: 'RemoteRefused'.
	self check: (self errorOf: [((self api: [:x | x]) eventualSend: #value: withArguments: #()) value]) remoteClassName is: 'RemoteRefused'.
	self idle
]

{ #category : #'tests - passing' }
RemoteTest >> testAnAnswerThatDoesNotPass [
	"It breaks the promise, and the call is over like any other."
	| r |
	r := self api: ([:x | Object new]).
	self check: (self errorOf: [(r <- value: 1) value]) remoteClassName is: 'RemoteRefused'.
	self idle
]

{ #category : #'tests - passing' }
RemoteTest >> testCallAndValue [
	| r |
	r := self api: RemoteProbe new.
	self check: (r <- echo: 5) value is: 5.
	self check: (r <- size) value is: 42.
	self idle.
	self check: there table is: #(1 0 0 0 0)
]

{ #category : #'tests - passing' }
RemoteTest >> testOnlyMarkedMethodsAreCalled [
	| r |
	r := self api: RemoteProbe new.
	#(#hidden #class #yourself #nope) do: [:s |
		self check: (self errorOf: [(r eventualSend: s withArguments: #()) value]) messageText is: 'RemoteRefused: #' , s , ' of RemoteProbe is not marked <remote>'].
	self check: (self errorOf: [(r <- instVarAt: 1) value]) class is: RemoteError
]

{ #category : #'tests - passing' }
RemoteTest >> testWhatIsRefusedAtTheSender [
	| r a sent |
	r := self api: RemoteProbe new.
	sent := here sentCount.
	a := {1. nil}.
	a at: 2 put: a.
	{Object new. a. {Set new}. Object. RemoteProbe. RemoteTest new. 3 -> 4. Dictionary new at: r put: 1; yourself} do: [:x | | e |
		e := self errorOf: [r <- echo: x].
		self check: e class is: RemoteRefused.
		Transcript showLine: e messageText].
	self check: here sentCount is: sent.
	a := {1}.
	self check: (r <- echo: {a. a}) value is: {a. a}
]

{ #category : #'tests - passing' }
RemoteTest >> testWhatPassesByCopy [
	| r probe s a back all |
	probe := RemoteProbe new.
	r := self api: probe.
	all := {nil. true. false. 1. -5. 1 bitShift: 100. 1.5. 1/3. $a. 'text'. 'päivää'. ''. #sym. #[1 2 3]. #(). #(1 #(2 'x')). #(#array #(1)). OrderedCollection new add: 1; add: 'y'; yourself}.
	all do: [:x | | v |
		v := (r <- echo: x) value.
		self check: v is: x.
		self assert: v class == x class].
	s := #[1 2 3] copy.
	(r <- add: s) value.
	back := probe log next.
	self check: back is: s.
	self assert: back ~~ s.
	back at: 1 put: 9.
	self check: {back. s} is: {#[9 2 3]. #[1 2 3]}.
	a := {1. 'in'. {2}}.
	(r <- add: a) value.
	back := probe log next.
	self assert: (back ~~ a and: [back last ~~ a last]).
	a := Dictionary new at: #k put: {'v'}; yourself.
	back := (r <- echo: a) value.
	self check: (back at: #k) is: #('v').
	self assert: back ~~ a
]

{ #category : #'tests - promises' }
RemoteTest >> testABlockThatWaitsForTheSameConnection [
	"A block of whenResolved: is nobody's to wait for but its own Process's: the messages that it waits for are read meanwhile."
	| probe r heard |
	probe := RemoteProbe new.
	r := self api: probe.
	heard := SharedQueue new.
	(r <- wait) whenResolved: [:x | heard nextPut: (r <- echo: 2) value].
	(r <- zero) whenBroken: [:e | heard nextPut: (r <- echo: 3) value].
	probe entered wait.
	probe gate signal.
	self check: heard next + heard next is: 5
]

{ #category : #'tests - promises' }
RemoteTest >> testAPromiseAsAnArgument [
	| r p q |
	r := self api: RemoteProbe new.
	self check: (r <- echo: (r <- size)) value is: 42.
	self check: (r <- echo: {1. (r <- size)}) value is: #(1 42).
	p := Promise new.
	q := r <- echo: {2. {p}}.
	self check: q isSettled is: false.
	p resolve: 'late'.
	self check: q value is: #(2 #('late')).
	p := Promise new.
	q := r <- echo: p.
	p cancel.
	self check: (self errorOf: [q value]) remoteClassName is: 'TaskCancelled'.
	self check: (self errorOf: [(r <- echo: (Promise new resolve: Object new; yourself)) value]) remoteClassName is: 'RemoteRefused'.
	self idle
]

{ #category : #'tests - promises' }
RemoteTest >> testAPromiseInsideWhatAPromiseBecame [
	"The promise that is waited for becomes one that holds another."
	| r p inner |
	r := self api: RemoteProbe new.
	inner := Promise new.
	p := Promise new.
	p resolve: {inner}.
	inner resolve: 6.
	self check: (r <- echo: p) value first value is: 6
]

{ #category : #'tests - promises' }
RemoteTest >> testAPromiseOfAnObjectOfThisSideKeepsItsOrder [
	| r mine p early |
	mine := RemoteProbe new.
	r := self api: RemoteProbe new.
	p := r <- echo: mine.
	early := (1 to: 10) collect: [:i | p <- add: i].
	p value.
	(11 to: 20) do: [:i | p <- add: i].
	(p <- enter) value.
	early do: [:e | e value].
	self check: ((1 to: 20) collect: [:i | mine log next]) asArray is: (1 to: 20) asArray
]

{ #category : #'tests - promises' }
RemoteTest >> testASendToAnAnswerThatIsACopy [
	| r p early |
	r := self api: RemoteProbe new.
	p := r <- echo: 'x'.
	early := p <- size.
	self check: (self errorOf: [early value]) remoteClassName is: 'RemoteRefused'.
	p value.
	self check: (self errorOf: [(p <- size) value]) remoteClassName is: 'RemoteRefused'
]

{ #category : #'tests - promises' }
RemoteTest >> testAnAnswerThatIsAPromiseFreesTheLine [
	| probe mine r p |
	probe := RemoteProbe new.
	mine := RemoteProbe new.
	r := self api: probe.
	p := r <- callAfterReturn: mine.
	mine entered wait.
	self check: (r <- enter) value is: #entered.
	mine gate signal.
	self check: p value is: #waited
]

{ #category : #'tests - promises' }
RemoteTest >> testAnExceptionBreaksThePromise [
	| r p e |
	r := self api: RemoteProbe new.
	e := self errorOf: [(r <- zero) value].
	self check: e class is: RemoteError.
	self check: e remoteClassName is: 'ZeroDivide'.
	p := (r <- fail) <- echo: 1.
	e := self errorOf: [((p <- child) <- child) value].
	self check: e messageText is: 'Error: no'.
	e := self errorOf: [(r <- echo: (r <- zero)) value].
	self check: e remoteClassName is: 'ZeroDivide'
]

{ #category : #'tests - promises' }
RemoteTest >> testPipelining [
	"All three have left before the first is answered: it is held at its gate."
	| a b c r p1 p2 p3 before |
	a := RemoteProbe new.
	b := RemoteProbe new.
	c := RemoteProbe new.
	a child: b.
	b child: c.
	r := self api: a.
	r <- wait.
	a entered wait.
	before := here sentCount.
	p1 := r <- child.
	p2 := p1 <- child.
	p3 := p2 <- echo: 7.
	self check: here sentCount - before is: 3.
	self check: {p1 isSettled. p2 isSettled. p3 isSettled} is: #(false false false).
	a gate signal.
	self check: p3 value is: 7
]

{ #category : #'tests - references' }
RemoteTest >> testAForgottenRemoteIsReleased [
	| w |
	w := self makeAndRelease: [:r | (r <- enter) value].
	self check: (self collectUntil: [(here table at: 2) = 0]) is: true.
	self check: (self collectUntil: [(w at: 1) isNil]) is: true.
	self idle.
	self check: there table is: #(0 0 0 0 0)
]

{ #category : #'tests - references' }
RemoteTest >> testAReferenceThatGoesHomeIsTheObject [
	| probe mine r |
	probe := RemoteProbe new.
	mine := RemoteProbe new.
	r := self api: probe.
	self assert: (r <- echo: mine) value == mine.
	(r <- add: mine) value.
	self check: probe log next class is: Remote.
	(r <- add: r) value.
	self assert: probe log next == probe
]

{ #category : #'tests - references' }
RemoteTest >> testAReleaseBehindACallInFlight [
	"The call waits in the line when the release arrives: it has its object, and the argument too."
	| probe arg r a held p other |
	probe := RemoteProbe new.
	arg := RemoteProbe new.
	r := self api: probe.
	a := self api: arg.
	held := r <- wait.
	probe entered wait.
	p := r <- echo: a.
	other := r <- enter.
	a release.
	r release.
	self await: [(there lineOf: probe) count = 0].
	self check: (there lineOf: arg) isNil is: true.
	probe gate signal.
	self check: held value is: #waited.
	self check: other value is: #entered.
	self check: (p value <- enter) value is: #entered.
	self await: [(there lineOf: probe) isNil].
	self check: (there lineOf: arg) count is: 1
]

{ #category : #'tests - references' }
RemoteTest >> testAReleasedObjectIsCollected [
	| w |
	w := self makeAndRelease: [:r | (r <- enter) value. r release].
	self check: (self collectUntil: [(w at: 1) isNil]) is: true
]

{ #category : #'tests - references' }
RemoteTest >> testARemoteSomebodyHasIsNotReleased [
	| probe r |
	probe := RemoteProbe new.
	r := self api: probe.
	5 timesRepeat: [Smalltalk garbageCollect. Ephemeron mournAll].
	self check: (r <- enter) value is: #entered.
	self check: (there lineOf: probe) count is: 1
]

{ #category : #'tests - references' }
RemoteTest >> testARemoteThatComesAgainWhileItIsMournedStays [
	"The finalizer is run by hand after the Remote came a second time, as a collection between the two would order it."
	| probe r |
	probe := RemoteProbe new.
	probe child: probe.
	r := self api: probe.
	(r <- child) value.
	here mourn: r hold.
	self check: r isBroken is: false.
	self check: (r <- enter) value is: #entered.
	here mourn: r hold.
	self check: r isBroken is: true
]

{ #category : #'tests - references' }
RemoteTest >> testAnAnswerAfterItsCancelLeavesNothing [
	"The answer holds a reference that nobody will take."
	| probe r p |
	probe := RemoteProbe new.
	probe child: {1. RemoteProbe new}.
	r := self api: probe.
	1 to: 50 do: [:i |
		p := r <- child.
		1 to: i \\ 9 do: [:k | ProcessorScheduler yield].
		p cancel].
	p := nil.
	self idle.
	self check: (self collectUntil: [there table first = 1]) is: true.
	self check: (here table at: 2) is: 1
]

{ #category : #'tests - references' }
RemoteTest >> testAnAnswerThatNamesWhatIsGone [
	"The other side released the reference as the answer left: the message is made by hand. The promise breaks, and the connection goes on."
	| probe r p |
	probe := RemoteProbe new.
	r := self api: probe.
	p := r <- wait.
	probe entered wait.
	here take: {#resolve. p id. {#yours. 999. nil}}.
	self check: (self errorOf: [p value]) messageText is: 'RemoteRefused: an object of the message was released'.
	probe gate signal.
	self check: (r <- enter) value is: #entered.
	self check: (self errorOf: [r eventualSend: 'enter' withArguments: #()]) class is: Error.
	self idle
]

{ #category : #'tests - references' }
RemoteTest >> testThreeSides [
	"A Remote of one connection given to another: the middle passes the calls on, and a cancel."
	| probe middle second r p |
	probe := RemoteProbe new.
	middle := RemoteProbe new.
	second := RemoteConnection pair.
	middle child: (second first theRoot: (second last root: probe)).
	r := self api: middle.
	self check: ((r <- child) <- echo: 3) value is: 3.
	self check: ((r <- child) value <- size) value is: 42.
	p := (r <- child) <- slowly.
	probe entered wait.
	p cancel.
	self check: probe log next is: #ended.
	second first close
]

{ #category : #'tests - references' }
RemoteTest >> testTwoExportsAreOneRemote [
	| probe r1 r2 r3 |
	probe := RemoteProbe new.
	probe child: probe.
	r1 := self api: probe.
	r2 := (r1 <- child) value.
	r3 := (r1 <- child) value.
	self assert: (r1 == r2 and: [r2 == r3]).
	self check: (there lineOf: probe) count is: 3.
	self check: r1 hold count is: 3.
	r1 release.
	self await: [(there lineOf: probe) isNil].
	self assert: r2 isBroken.
	self check: (self errorOf: [r2 <- enter]) class is: RemoteRefused.
	self check: (self errorOf: [(self api: probe) <- echo: r2]) class is: RemoteRefused
]

{ #category : #'tests - the line' }
RemoteTest >> testACallThatIsNotWaitedForStaysInTheLine [
	"The holder of the line waits for a block that waits for go. The call of another object has been answered, so the one sent before it has arrived."
	| probe r in go p q |
	probe := RemoteProbe new.
	r := self api: probe.
	in := Semaphore new.
	go := Semaphore new.
	p := r <- askAndLook: [:x | in signal. go wait. x].
	in wait.
	q := r <- enter.
	((self api: RemoteProbe new) <- enter) value.
	self check: (there lineOf: probe) waiting size is: 1.
	go signal.
	self check: {p value. q value} is: #(0 #entered)
]

{ #category : #'tests - the line' }
RemoteTest >> testACallThatWaitsBesideTheOthers [
	"The mark on the method: poll waits, and letGo comes in, whatever else holds the line."
	| probe r p |
	probe := RemoteProbe new.
	r := self api: probe.
	p := r <- poll.
	self check: (r <- letGo) value is: #letGo.
	self check: p value is: #polled.
	self await: [(there lineOf: probe) isIdle]
]

{ #category : #'tests - the line' }
RemoteTest >> testACancelWhileOthersAreLetIn [
	| probe r in p |
	probe := RemoteProbe new.
	r := self api: probe.
	in := Semaphore new.
	p := r <- askAndLook: [:x | (r <- size) value. in signal. Semaphore new wait].
	in wait.
	p cancel.
	self check: (r <- size) value is: 42.
	here close.
	self await: [there isClosed]
]

{ #category : #'tests - the line' }
RemoteTest >> testAChainThroughManyAnswersIsLookedAtOnce [
	"Each answer is made from the one before, twice: as the receiver and as the argument. Whether the last waits for a call is read by looking at each once, and not at 2 to the 60th."
	| probe r first p |
	probe := RemoteProbe new.
	probe child: probe.
	r := self api: probe.
	r <- wait.
	probe entered wait.
	first := r <- child.
	p := first.
	60 timesRepeat: [p := p <- childWith: p].
	self check: (p needsAnyOf: {first id}) is: true.
	self check: (p needsAnyOf: #(-7)) is: false.
	probe gate signal.
	self assert: p value == r
]

{ #category : #'tests - the line' }
RemoteTest >> testAnObjectThatNeedsNoLine [
	| probe r p q |
	probe := RemoteProbe new lineRule: #noLine; yourself.
	r := self api: probe.
	p := r <- wait.
	q := r <- wait.
	probe entered wait.
	probe entered wait.
	probe gate signal; signal.
	self check: {p value. q value} is: #(#waited #waited)
]

{ #category : #'tests - the line' }
RemoteTest >> testAnotherConnectionsNumbersAreNoChain [
	"A call is served here and sends over another connection. The numbers of the calls it came from mean other calls there, so they do not go along."
	| seen r other |
	other := RemoteConnection pair.
	seen := SharedQueue new.
	r := self api: [:x | seen nextPut: RemoteCall active chain. ((other first theRoot: (other last root: [:y | seen nextPut: RemoteCall active chain. y])) <- value: x) value].
	self check: (r <- value: 3) value is: 3.
	self check: {seen next. seen next} is: #(#() #()).
	r := self api: [:f | seen nextPut: RemoteCall active chain. (f <- value: 1) value].
	self check: (r <- value: [:x | seen nextPut: RemoteCall active chain. x]) value is: 1.
	self check: seen next is: #().
	self check: seen next size is: 1.
	other first close
]

{ #category : #'tests - the line' }
RemoteTest >> testCallsRunInTheOrderSent [
	| probe r |
	probe := RemoteProbe new.
	r := self api: probe.
	((1 to: 200) collect: [:i | r <- add: i]) last value.
	self check: ((1 to: 200) collect: [:i | probe log next]) asArray = (1 to: 200) asArray is: true
]

{ #category : #'tests - the line' }
RemoteTest >> testCallsToOneObjectDoNotOverlap [
	| probe r |
	probe := RemoteProbe new.
	r := self api: probe.
	((1 to: 60) collect: [:i | r <- overlap]) do: [:p | p value].
	self check: probe most is: 1
]

{ #category : #'tests - the line' }
RemoteTest >> testCallsToTwoObjectsOverlap [
	"Each is inside until the other was seen inside."
	| a b p q |
	a := RemoteProbe new.
	b := RemoteProbe new.
	p := (self api: a) <- wait.
	q := (self api: b) <- wait.
	a entered wait.
	b entered wait.
	a gate signal.
	b gate signal.
	self check: {p value. q value} is: #(#waited #waited)
]

{ #category : #'tests - the line' }
RemoteTest >> testReentryIsForTheChainThatIsWaitedFor [
	"The block's call comes in while its caller waits for the block. The caller goes on only when that call is over, though the block did not wait for it."
	| probe r |
	probe := RemoteProbe new.
	r := self api: probe.
	self check: (r <- each: #(1 2) do: [:x | (r <- size) value + x]) value is: #(43 44).
	1 to: 20 do: [:i | self assert: (r <- askAndLook: [:x | r <- overlap. x]) value equals: 0].
	self assert: (r <- askNotAndLook: [:x | (r <- overlap) value]) value <= 1.
	(r <- overlap) value.
	self check: probe most is: 1.
	((1 to: 40) collect: [:i | r <- overlap]) do: [:p | p value].
	self check: probe most is: 1.
	self check: (there lineOf: probe) isIdle is: true
]
