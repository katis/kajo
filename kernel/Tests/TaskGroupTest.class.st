"TaskGroup, Promise and the path of a task's error (docs/modules/task-groups-kernel.md, part 3; the model, docs/models/task-group.md). Every order asserted is made with Semaphores, and every wait is for progress. What was compared is printed on each run. With the workers the run has: the forced orders hold with any number, and what depends on the scheduler (a task with no turn yet, the runners terminated anywhere) prints how often it was met."
Class {
	#name : #TaskGroupTest,
	#superclass : #TestCase,
	#instVars : [
		'startedLoop',
		'developer',
		'letGo'
	]
}

{ #category : #private }
TaskGroupTest >> await: aBlock [
	"Progress, never a clock: a test that hangs here is ended by its gate."
	[aBlock value] whileFalse: [ProcessorScheduler yield]
]

{ #category : #private }
TaskGroupTest >> check: actual is: expected [
	"Compare, and print what was compared on every run."
	Transcript showLine: testSelector , ': ' , actual printString.
	self assert: actual equals: expected
]

{ #category : #private }
TaskGroupTest >> error: aString in: aCollection [
	^ TaskGroupProbeError new reports: aCollection; messageText: aString; yourself
]

{ #category : #private }
TaskGroupTest >> errorOf: aBlock [
	"The error aBlock signals, or its value."
	^ aBlock on: Error do: [:e | e]
]

{ #category : #private }
TaskGroupTest >> hasNothingLeft: aTaskGroup [
	"The group's tasks, the clock of a limit among them (its second variable)."
	^ (aTaskGroup instVarAt: 2) isNil
]

{ #category : #private }
TaskGroupTest >> heldAfter: aBlock [
	"A weak hold of what aBlock's promise came to, in frames of its own, so that nothing here names it. Its Process has ended."
	| w p |
	w := WeakArray new: 1.
	p := aBlock value: w.
	p task ifNotNil: [:t | self await: [t process isNil or: [t process isTerminated]]].
	^ w
]

{ #category : #private }
TaskGroupTest >> isOfThisTest: aDebugStop [
	"A stop is listed a moment before it has noted its frames: then not yet."
	| frames |
	frames := aDebugStop notedSummary at: 'frames' ifAbsent: [#()].
	^ frames anySatisfy: [:f | (f at: 'method') beginsWith: 'TaskGroupTest>>']
]

{ #category : #private }
TaskGroupTest >> letTasksGo [
	((Debugger stops reject: [:s | letGo includes: s]) select: [:s | self isOfThisTest: s]) do: [:s |
		letGo add: s.
		s command: #terminateReplyTo:session: arguments: #() replyTo: {OrderedCollection new. nil}]
]

{ #category : #private }
TaskGroupTest >> sorted: aSharedQueue [
	| out |
	out := OrderedCollection new.
	[aSharedQueue isEmpty] whileFalse: [out add: aSharedQueue next].
	^ out asArray sort: [:a :b | a <= b]
]

{ #category : #private }
TaskGroupTest >> spawnWaiting: aGroup log: aCollection as: aSymbol [
	"A task that only an ask ends, in its wait when this answers."
	| in p |
	in := Semaphore new.
	p := aGroup spawn: [[in signal. Semaphore new wait] ensure: [aCollection nextPut: aSymbol]].
	in wait.
	^ p
]

{ #category : #private }
TaskGroupTest >> stop: aProcess [
	"Ask it to end, as terminate does, and wait for its end without terminate's bound: a clock."
	self await: [aProcess isTerminated or: [aProcess primInterrupt: 1]].
	self await: [aProcess isTerminated]
]

{ #category : #private }
TaskGroupTest >> stopDeveloper [
	developer ifNotNil: [:d | self stop: d].
	developer := nil
]

{ #category : #running }
TaskGroupTest >> setUp [
	"In a target that serves, an error that nobody handles stops its task for a debugger, and run: waits until the developer lets the task go. A Process stands in for the developer here, for the stops of these tests only."
	letGo := OrderedCollection new.
	Debugger stopsErrors ifTrue: [developer := [[true] whileTrue: [self letTasksGo. (Delay forMilliseconds: 1) wait]] fork]
]

{ #category : #running }
TaskGroupTest >> tearDown [
	self stopDeveloper.
	startedLoop == true ifTrue: [UIEventLoop stop]
]

{ #category : #scenarios }
TaskGroupTest >> isTheOtherAskedWhenATaskHasFailed: aTaskGroupClass [
	"The failed task has ended: was the other one asked? The release lets the broken variant end."
	| failing other release ready done asked |
	release := Semaphore new.
	ready := Semaphore new.
	done := Semaphore new.
	[[aTaskGroupClass run: [:group |
		other := group spawn: [release wait].
		failing := group spawn: [self error: 'the first'].
		ready signal]] on: Error do: [:e | nil].
	done signal] fork.
	ready wait.
	self await: [failing task process isTerminated].
	asked := other task isAsked.
	release signal.
	done wait.
	^ asked
]

{ #category : #scenarios }
TaskGroupTest >> isTheSecondAskedWhenTheFirstUnwinds: aTaskGroupClass [
	"The exit block of the first task looks whether the second was asked. Its own cancel of the second lets the broken variant end."
	| first second in asked |
	in := Semaphore new.
	[aTaskGroupClass run: [:group |
		first := group spawn: [[in signal. Semaphore new wait] ensure: [asked := second task isAsked. second cancel]].
		second := group spawn: [in signal. Semaphore new wait].
		in wait.
		in wait.
		self error: 'leave the block']] on: Error do: [:e | nil].
	^ asked
]

{ #category : #scenarios }
TaskGroupTest >> leaveARunByReturn: aSharedQueue into: aCollection [
	TaskGroup run: [:group |
		aCollection add: (self spawnWaiting: group log: aSharedQueue as: #task).
		^ #returned].
	^ #notReturned
]

{ #category : #scenarios }
TaskGroupTest >> onTheEventLoop: aBlock [
	"aBlock's value, evaluated as an event of the UI's loop, which is started for the test where a shell can run one; nil in a host with no shell (kajo test), which is printed."
	| done answer |
	UIEventLoop isRunning ifFalse: [startedLoop := UIEventLoop start].
	UIEventLoop isRunning ifFalse: [Transcript showLine: testSelector , ': no event loop in this host'. ^ nil].
	done := Semaphore new.
	UIEventLoop soon: [[answer := aBlock value] ensure: [done signal]].
	done wait.
	^ answer
]

{ #category : #tests }
TaskGroupTest >> testABrokenPromiseNobodyAskedInAnIndependentGroup [
	"When the group ends, so not before its cancel; to the group's block, or a report. Once."
	| reports group heard |
	reports := SharedQueue new.
	heard := SharedQueue new.
	group := TaskGroup independent.
	group promise breakWith: (self error: 'one' in: reports).
	self check: reports size is: 0.
	group cancel.
	group cancel.
	self check: (self sorted: reports) is: #('one').
	group := TaskGroup independent.
	group onError: Error do: [:e | heard nextPut: e messageText].
	group promise breakWith: (self error: 'two' in: reports).
	group cancel.
	self check: (self sorted: heard) is: #('two').
	self check: reports size is: 0
]

{ #category : #tests }
TaskGroupTest >> testABrokenPromiseNobodyAskedIsTheErrorOfRun [
	| reports e |
	reports := SharedQueue new.
	e := self errorOf: [TaskGroup run: [:group |
		group promise breakWith: (self error: 'unasked' in: reports).
		#notAnswered]].
	self check: e messageText is: 'unasked'.
	self check: reports size is: 0
]

{ #category : #tests }
TaskGroupTest >> testABrokenPromiseNobodyAskedWhenRunIsLeftIsReported [
	| reports e |
	reports := SharedQueue new.
	e := self errorOf: [TaskGroup run: [:group |
		group promise breakWith: (self error: 'unasked' in: reports).
		self error: 'the block']].
	self check: e messageText is: 'the block'.
	self check: (self sorted: reports) is: #('unasked')
]

{ #category : #tests }
TaskGroupTest >> testABrokenPromiseSomebodyAskedIsNotTheErrorOfRun [
	"By value, by whenBroken: and by whenResolved:, each."
	| reports heard |
	reports := SharedQueue new.
	heard := SharedQueue new.
	self check: (TaskGroup run: [:group | | p |
		p := group promise.
		p breakWith: (self error: 'a' in: reports).
		heard nextPut: (self errorOf: [p value]) messageText.
		p := group promise.
		p whenBroken: [:x | heard nextPut: x messageText].
		p breakWith: (self error: 'b' in: reports).
		p := group promise.
		p whenResolved: [:v | heard nextPut: #wrong].
		p breakWith: (self error: 'c' in: reports).
		#answered]) is: #answered.
	self check: (self sorted: heard) is: #('a' 'b').
	self check: reports size is: 0
]

{ #category : #tests }
TaskGroupTest >> testACancelRightAfterASpawnEndsATaskWithNoTurnYet [
	"The ask is refused by a Process that had no turn; the task reads its mark. Which of them had a turn is the scheduler's: how many is printed."
	| group ran promises |
	ran := SharedQueue new.
	100 timesRepeat: [
		group := TaskGroup independent.
		promises := (1 to: 4) collect: [:i | group spawn: [ran nextPut: i. Semaphore new wait]].
		group cancel.
		group wait.
		self assert: (promises allSatisfy: [:p | p task process isTerminated]).
		promises do: [:p | p isCancelled ifFalse: [self fail: 'cancelled, and taken for a failure: ' , p error printString]]].
	Transcript showLine: 'of 400 tasks cancelled at once ' , ran size printString , ' had begun their block'
]

{ #category : #tests }
TaskGroupTest >> testACancelledGroupDoesNotWaitForItsPromises [
	| group p woke |
	woke := Semaphore new.
	group := TaskGroup independent.
	p := group promise.
	[self errorOf: [p value]. woke signal] fork.
	group cancel.
	group wait.
	woke wait.
	self assert: p isCancelled.
	self deny: (p resolve: 1).
	self assert: group promise isCancelled
]

{ #category : #tests }
TaskGroupTest >> testADeathSomebodyAskedForIsNotReported [
	"The error is made by who finds the task, so what is read is the Transcript: that of a group whose task nobody asked has a line for it."
	| log told |
	log := SharedQueue new.
	told := #(true false) collect: [:asks | | group p in |
		in := Semaphore new.
		group := TaskGroupThatKeepsItsReports basicNew setIndependent: true; yourself.
		p := group spawn: [in signal. Semaphore new wait].
		in wait.
		asks ifTrue: [p whenBroken: [:e | log nextPut: #told]].
		p task process primTerminate.
		group cancel.
		group wait.
		group reports size].
	self check: told asArray is: #(0 1).
	self check: (self sorted: log) is: #(#told)
]

{ #category : #tests }
TaskGroupTest >> testADeathWhoseSignalAWaiterTookWithItIsFound [
	"The one that waits has taken the death's signal and is asked before it can look (this Process has the lock). The next to wait finds the death all the same."
	| group signal forever dead first second e |
	group := TaskGroup independent.
	signal := group instVarAt: 1.
	forever := group spawn: [Semaphore new wait].
	dead := group spawn: [Semaphore new wait].
	first := [forever value] fork.
	self await: [first state == #waiting and: [dead task process state == #waiting]].
	signal critical: [
		dead task process primTerminate.
		self await: [signal semaphore excessSignals = 0 and: [(signal semaphore slotAt: 2) isNil and: [first state == #waiting]]].
		self assert: (first primInterrupt: 1)].
	self await: [first isTerminated].
	self check: dead isSettled is: false.
	second := [e := self errorOf: [forever value]] fork.
	self await: [dead isBroken].
	forever cancel.
	self await: [second isTerminated].
	self check: e class is: TaskCancelled.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testAFailureAfterACancelOfARunIsReported [
	| reports in go p runner |
	reports := SharedQueue new.
	in := Semaphore new.
	go := Semaphore new.
	runner := [TaskGroup run: [:group |
		p := group spawn: [[1] ensure: [in signal. go wait. (self error: 'late' in: reports) signal]].
		Semaphore new wait]] fork.
	in wait.
	runner primInterrupt: 1.
	self await: [p notNil and: [p task isAsked]].
	go signal.
	self await: [runner isTerminated].
	self assert: p task process isTerminated.
	self check: (self sorted: reports) is: #('late')
]

{ #category : #tests }
TaskGroupTest >> testAFailureAfterACancelReachesTheGroup [
	"The cancel finds the task in its exit block, which then fails."
	| log group in go p |
	log := SharedQueue new.
	in := Semaphore new.
	go := Semaphore new.
	group := TaskGroup independent.
	group onError: Error do: [:e | log nextPut: e messageText].
	p := group spawn: [[1] ensure: [in signal. go wait. self error: 'late']].
	in wait.
	group cancel.
	go signal.
	group wait.
	self check: (self sorted: log) is: #('late').
	self assert: p isBroken
]

{ #category : #tests }
TaskGroupTest >> testAFailureAsksTheOthersBeforeItsTaskEnds [
	self check: (self isTheOtherAskedWhenATaskHasFailed: TaskGroup) is: true
]

{ #category : #tests }
TaskGroupTest >> testAFailureAsksTheOthersFailsWithoutTheRule [
	self check: (self isTheOtherAskedWhenATaskHasFailed: TaskGroupWhoseFailureStopsNobody) is: false
]

{ #category : #tests }
TaskGroupTest >> testAFailureBeforeACancelIsHandledOnce [
	"The group's block has begun when the cancel comes, and runs to its end."
	| log group in go p |
	log := SharedQueue new.
	in := Semaphore new.
	go := Semaphore new.
	group := TaskGroup independent.
	group onError: Error do: [:e | log nextPut: #begun. in signal. go wait. log nextPut: #ended].
	p := group spawn: [self error: 'failed'].
	in wait.
	group cancel.
	go signal.
	group wait.
	self check: (self sorted: log) is: #(#begun #ended).
	self assert: p isBroken
]

{ #category : #tests }
TaskGroupTest >> testAForkInTheBlockOfRunGoesToNoGroup [
	"Known, and said in the class comment: the form is group spawn:."
	| gate p |
	gate := Semaphore new.
	TaskGroup run: [:group | p := [gate wait] fork].
	self deny: p isTerminated.
	gate signal
]

{ #category : #tests }
TaskGroupTest >> testAGroupHoldsNothingOfATaskThatHasEnded [
	"What it answered, what it failed with, what the block of a cancelled one named, and the value of a promise with no task: each is collected while its group lives, and nothing else happens in the group. One that a task still names is not."
	| groups weak gate alive |
	groups := (1 to: 5) collect: [:i | TaskGroup independent onError: Error do: [:e | nil]; yourself].
	gate := Semaphore new.
	alive := WeakArray new: 1.
	(Object new) in: [:x | alive at: 1 put: x. (groups at: 5) spawn: [gate wait. x hash]].
	weak := {
		self heldAfter: [:w | (groups at: 1) spawn: [w at: 1 put: Object new]].
		self heldAfter: [:w | (groups at: 2) spawn: [w at: 1 put: (Error new messageText: 'x'; yourself). (w at: 1) signal]].
		self heldAfter: [:w | | x | x := Object new. w at: 1 put: x. ((groups at: 3) spawn: [Semaphore new wait. x hash]) cancel; yourself].
		self heldAfter: [:w | (groups at: 4) promise in: [:p | p resolve: (w at: 1 put: Object new). p]]}.
	(1 to: 40) do: [:i | (weak allSatisfy: [:w | (w at: 1) isNil]) ifFalse: [
		Smalltalk garbageCollect.
		(Delay forMilliseconds: 1) wait]].
	self check: (weak collect: [:w | (w at: 1) isNil]) is: #(true true true true).
	self check: (alive at: 1) isNil is: false.
	gate signal.
	groups do: [:g |
		g wait.
		self assert: (self hasNothingLeft: g).
		g cancel]
]

{ #category : #tests }
TaskGroupTest >> testAGroupOwnsAPromiseOfASubclass [
	"run: waits for it, a cancel cancels it, and its error is the group's, as for one of promise. In a group that has stopped it is cancelled already."
	| p in answer done group reports e |
	in := Semaphore new.
	done := Semaphore new.
	[answer := TaskGroup run: [:g | p := g promiseOf: TaskGroupProbePromise. in signal. #block]. done signal] fork.
	in wait.
	self check: p class is: TaskGroupProbePromise.
	20 timesRepeat: [ProcessorScheduler yield].
	self assert: answer isNil.
	p resolve: 1.
	done wait.
	self check: answer is: #block.
	group := TaskGroup independent.
	p := group promiseOf: TaskGroupProbePromise.
	group cancel.
	group wait.
	self check: p isCancelled is: true.
	p := group promiseOf: TaskGroupProbePromise.
	self check: {p class. p isCancelled} is: {TaskGroupProbePromise. true}.
	reports := SharedQueue new.
	e := self errorOf: [TaskGroup run: [:g | (g promiseOf: TaskGroupProbePromise) breakWith: (self error: 'unasked' in: reports)]].
	self check: e messageText is: 'unasked'.
	self check: reports size is: 0
]

{ #category : #tests }
TaskGroupTest >> testAHandlerThatCancelsItsGroupRunsToItsEnd [
	"Two failures whose block cancels the group: neither block cuts the other."
	| log group in go |
	log := SharedQueue new.
	in := Semaphore new.
	go := Semaphore new.
	group := TaskGroup independent.
	group onError: Error do: [:e | log nextPut: #begun. in signal. go wait. group cancel. log nextPut: #ended].
	2 timesRepeat: [group spawn: [self error: 'x']].
	in wait.
	in wait.
	go signal.
	go signal.
	group wait.
	self check: (self sorted: log) is: #(#begun #begun #ended #ended)
]

{ #category : #tests }
TaskGroupTest >> testALimitOnOneWaiterLeavesTheOthersWaiting [
	| p gate others done early |
	p := Promise new.
	done := SharedQueue new.
	gate := TaskGroup independent.
	others := (1 to: 4) collect: [:i | [done nextPut: p value] fork].
	self await: [others allSatisfy: [:o | o state == #waiting]].
	early := gate spawn: [Semaphore new wait].
	self check: (self errorOf: [early valueWithin: 5]) class is: TimedOut.
	self assert: (others allSatisfy: [:o | o isTerminated not]).
	p resolve: 3.
	self check: {done next. done next. done next. done next} is: #(3 3 3 3).
	gate cancel.
	gate wait
]

{ #category : #tests }
TaskGroupTest >> testANestedRunIsCancelledFromOutside [
	| log group in inner outer |
	log := SharedQueue new.
	in := Semaphore new.
	group := TaskGroup independent.
	outer := group spawn: [TaskGroup run: [:g |
		inner := self spawnWaiting: g log: log as: #inner.
		in signal.
		inner value]].
	in wait.
	group cancel.
	group wait.
	self assert: outer isCancelled.
	self assert: inner task process isTerminated.
	self check: (self sorted: log) is: #(#inner)
]

{ #category : #tests }
TaskGroupTest >> testAProcessTerminatedInItsWaitStopsWaiting [
	"Nobody cancelled the group. The others that wait are not left asleep, whichever of them led."
	| group gate waiters done p |
	group := TaskGroup independent.
	gate := Semaphore new.
	done := Semaphore new.
	p := group spawn: [gate wait].
	waiters := (1 to: 6) collect: [:i | [group wait. done signal] fork].
	self await: [waiters allSatisfy: [:w | w state == #waiting]].
	#(1 3 5) do: [:i | self stop: (waiters at: i)].
	self deny: p task process isTerminated.
	gate signal.
	3 timesRepeat: [done wait].
	self await: [waiters allSatisfy: [:w | w isTerminated]].
	group cancel
]

{ #category : #tests }
TaskGroupTest >> testAPromiseWithNoTaskBehindIt [
	"D4: step R1 resolves this class from a message's answer."
	| p log done |
	log := SharedQueue new.
	done := Semaphore new.
	p := Promise new.
	p whenResolved: [:v | log nextPut: v]; whenBroken: [:e | log nextPut: #broken].
	3 timesRepeat: [[log nextPut: p value. done signal] fork].
	self deny: p isResolved.
	self assert: (p resolve: 7).
	3 timesRepeat: [done wait].
	self deny: (p resolve: 8).
	p whenResolved: [:v | log nextPut: v + 1].
	self check: (self sorted: log) is: #(7 7 7 7 8).
	p := Promise new.
	p whenResolved: [:v | log nextPut: #resolved]; whenBroken: [:e | log nextPut: e class name asString].
	self assert: (p breakWith: ZeroDivide new).
	self check: (self errorOf: [p value]) class is: ZeroDivide.
	self check: (self sorted: log) is: {'ZeroDivide'}.
	p := Promise new.
	p whenResolved: [:v | log nextPut: v]; whenBroken: [:e | log nextPut: e].
	p cancel.
	self check: (self errorOf: [p value]) class is: TaskCancelled.
	self assert: log isEmpty
]

{ #category : #tests }
TaskGroupTest >> testAPromisesCancelEndsItsTaskAlone [
	| log group a b |
	log := SharedQueue new.
	group := TaskGroup independent.
	a := self spawnWaiting: group log: log as: #a.
	b := self spawnWaiting: group log: log as: #b.
	a cancel.
	self check: (self errorOf: [a value]) class is: TaskCancelled.
	self check: (self sorted: log) is: #(#a).
	self deny: b isSettled.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testAQueuedTaskIsCancelledWithoutABeginning [
	"By its promise, by its group, and by the failure of another; who waits for it wakes."
	| group first second woke e waiter |
	woke := Semaphore new.
	group := TaskGroup independent.
	group atMost: 1.
	first := group spawn: [Semaphore new wait].
	second := group spawn: [self error: 'must not run'].
	waiter := [e := self errorOf: [second value]. woke signal] fork.
	self await: [waiter state == #waiting].
	second cancel.
	woke wait.
	self check: e class is: TaskCancelled.
	self assert: second task process isNil.
	second := group spawn: [self error: 'must not run'].
	group cancel.
	group wait.
	self assert: (first isCancelled and: [second isCancelled and: [second task process isNil]]).
	e := self errorOf: [TaskGroup run: [:g |
		g atMost: 1.
		g spawn: [1 / 0].
		second := g spawn: [Semaphore new wait]]].
	self check: e class is: ZeroDivide.
	self assert: second isCancelled
]

{ #category : #tests }
TaskGroupTest >> testASpawnAfterACancelStartsNothing [
	| group p ran |
	ran := false.
	group := TaskGroup independent.
	group cancel.
	p := group spawn: [ran := true].
	group wait.
	self assert: p isCancelled.
	self assert: p task process isNil.
	self deny: ran.
	self check: (self errorOf: [p value]) class is: TaskCancelled
]

{ #category : #tests }
TaskGroupTest >> testASpawnBeforeACancelIsCancelled [
	| group p |
	group := TaskGroup independent.
	p := group spawn: [Semaphore new wait].
	group cancel.
	group wait.
	self assert: p isCancelled.
	self assert: p task process isTerminated
]

{ #category : #tests }
TaskGroupTest >> testASpawnFromOutsideAfterRunHasAnsweredStartsNothing [
	| group p |
	TaskGroup run: [:g | group := g].
	p := group spawn: [1].
	self assert: p isCancelled
]

{ #category : #tests }
TaskGroupTest >> testASubclassHearsOfItsCancel [
	"By whenOver:, sent to itself: by its own cancel, a time limit and the group's cancel."
	| group heard |
	heard := SharedQueue new.
	group := TaskGroup independent.
	{[:p | p cancel]. [:p | self errorOf: [p valueWithin: 1]]. [:p | group cancel]} do: [:end | | p |
		p := (group promiseOf: TaskGroupProbePromise) tell: heard; yourself.
		end value: p.
		self assert: heard next == p.
		self check: heard size is: 0]
]

{ #category : #tests }
TaskGroupTest >> testATaskInACCallEndsWhenTheCallReturns [
	"The group waits for it. Tried until the task was seen in C both before and after the cancel: only then was the cancel asked while C held the call, and it is taken at the first poll after the return, before the task reads stop. A cancel asked of a task that runs is taken at its next budget check, and a task that read stop first has ended with its value."
	| source target cell tries met values |
	Foreign isAvailable ifFalse: [^ self].
	source := ByteArray new: 4000000.
	1 to: source size by: 7 do: [:i | source at: i put: i \\ 251].
	target := ByteArray new: (LibZ compressBound: source size).
	tries := 0.
	values := 0.
	met := false.
	[met or: [tries = 50]] whileFalse: [ | group p log stop |
		tries := tries + 1.
		stop := false.
		log := SharedQueue new.
		cell := ByteArray new: 8.
		group := TaskGroup independent.
		p := group spawn: [[[stop] whileFalse: [
			1 to: 8 do: [:i | cell at: i put: ((target size bitShift: (i - 1) * -8) bitAnd: 255)].
			LibZ compress: target length: cell from: source size: source size]] ensure: [log nextPut: #ensure]].
		self await: [(Foreign primCallOf: p task process) notNil].
		group cancel.
		met := (Foreign primCallOf: p task process) notNil.
		stop := true.
		group wait.
		self assert: p task process isTerminated.
		met ifTrue: [self assert: p isCancelled] ifFalse: [
			p isResolved ifTrue: [values := values + 1].
			self assert: (p isCancelled or: [p isResolved])].
		self check: (self sorted: log) is: #(#ensure)].
	Transcript showLine: 'in C when it was cancelled: ' , met printString , ' at try ' , tries printString , ', ended with its value before: ' , values printString.
	self assert: met
]

{ #category : #tests }
TaskGroupTest >> testATaskInARunCancelsItsOwnGroup [
	| log group p |
	log := SharedQueue new.
	group := TaskGroup independent.
	p := group spawn: [TaskGroup run: [:inner |
		self spawnWaiting: inner log: log as: #inner.
		group cancel.
		log nextPut: #after]].
	group wait.
	self assert: p isCancelled.
	self check: (self sorted: log) is: #(#inner)
]

{ #category : #tests }
TaskGroupTest >> testATaskOfAnIndependentGroupFailsAlone [
	"Nobody asks before it has failed, so it is reported; who asks later gets a copy."
	| reports group a b gate |
	reports := SharedQueue new.
	gate := Semaphore new.
	group := TaskGroup independent.
	a := group spawn: [gate wait. 5].
	b := group spawn: [(self error: 'alone' in: reports) signal].
	self await: [b task process isTerminated].
	self check: (self sorted: reports) is: #('alone').
	self check: (self errorOf: [b value]) messageText is: 'alone'.
	self check: reports size is: 0.
	self deny: a task isAsked.
	gate signal.
	self check: a value is: 5.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testATaskThatCancelsItsOwnGroupEndsInItsCancel [
	| log group other |
	log := SharedQueue new.
	group := TaskGroup independent.
	other := self spawnWaiting: group log: log as: #other.
	group spawn: [[group cancel. log nextPut: #after] ensure: [log nextPut: #ensure]].
	group wait.
	self check: (self sorted: log) is: #(#ensure #other).
	self assert: other isCancelled
]

{ #category : #tests }
TaskGroupTest >> testATaskThatCancelsItsOwnGroupInAnExitBlockFinishesTheBlock [
	"As an ask would have it. The Process's own terminate would cut the block."
	| log group p |
	log := SharedQueue new.
	group := TaskGroup independent.
	p := group spawn: [[1] ensure: [group cancel. log nextPut: #restOfTheBlock]. log nextPut: #after].
	group wait.
	self check: (self sorted: log) is: #(#restOfTheBlock).
	self assert: p isCancelled
]

{ #category : #tests }
TaskGroupTest >> testATaskThatDiedGivesItsPlaceBack [
	| group first second |
	group := TaskGroup independent.
	group atMost: 1.
	first := group spawn: [Semaphore new wait].
	second := group spawn: [7].
	self await: [first task process state == #waiting].
	first task process primTerminate.
	self check: second value is: 7.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testATaskThatWasEndedWhereItStoodStopsTheOthers [
	"The one before it only an ask ends, so a wait for the tasks in order would never see it."
	| e first |
	e := self errorOf: [TaskGroup run: [:group | | dead in |
		first := group spawn: [Semaphore new wait].
		in := Semaphore new.
		dead := group spawn: [in signal. Semaphore new wait].
		in wait.
		dead task process primTerminate]].
	self assert: (e messageText beginsWith: 'a task ended without unwinding').
	self assert: first isCancelled
]

{ #category : #tests }
TaskGroupTest >> testATaskWhoseFirstTurnFindsItsMarkRunsNoBlock [
	"The same order made by hand, with any number of workers: marked before it is started."
	| group task ended ran |
	ran := false.
	ended := Semaphore new.
	group := TaskGroup independent.
	task := GroupTask basicNew setGroup: group block: [ran := true] signal: SharedSignal new; yourself.
	task instVarAt: 5 put: true.
	self assert: task isAsked.
	task start: ended.
	ended wait.
	self deny: ran.
	self assert: task promise isCancelled
]

{ #category : #tests }
TaskGroupTest >> testATasksLastActIsThereBeforeItsFirstSend [
	"An ask can land at the first send of a Process: were the exit block entered a send later, a task cancelled there would end as one that died. So the first frame is the exit's own. (testACancelRightAfterASpawn... met the other order in 46 of 60 runs of a release build.)"
	| group frames |
	group := TaskGroup independent.
	frames := (group spawn: [thisContext stack collect: [:c | c method printString]]) value.
	self check: frames last is: 'BlockClosure>>ensure:'.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testATasksOwnValueIsAnError [
	| group e |
	group := TaskGroup independent.
	e := Promise new.
	group spawn: [e resolve: (self errorOf: [GroupTask active promise value])].
	self check: e value messageText is: 'a task cannot wait for its own value'.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testAnAskDoesNotCutTheOverBlocks [
	"Who resolves, and who cancels, is asked in the first of two blocks: both run to their end, and then it ends."
	{[:p | p resolve: 1]. [:p | p cancel]} do: [:end | | p log in go ender |
		log := SharedQueue new.
		in := Semaphore new.
		go := Semaphore new.
		p := Promise new.
		p whenOver: [:x | in signal. go wait. log nextPut: #first]; whenOver: [:x | log nextPut: #second].
		ender := [end value: p. log nextPut: #wentOn] fork.
		in wait.
		"In its wait: an ask of a Process that runs lands some sends later."
		self await: [ender state == #waiting].
		self assert: (ender primInterrupt: 1).
		go signal.
		self await: [ender isTerminated].
		self check: {log next. log next. log size} is: #(#first #second 0)]
]

{ #category : #tests }
TaskGroupTest >> testAnErrorCountsWhenTheDeveloperLetsTheTaskGo [
	"The path of a development image, whose host this one need not be: the task stops, the other runs on, and the terminate of the stop tells the group."
	| reports e other failing done gate |
	Smalltalk isReleaseImage ifTrue: [^ self].
	self stopDeveloper.
	reports := SharedQueue new.
	gate := Semaphore new.
	done := Semaphore new.
	[e := self errorOf: [TaskGroup run: [:group |
		other := group spawn: [gate wait. #ranOn].
		failing := group spawn: [[(self error: 'stopped' in: reports) signal] on: Error do: [:x | Debugger stop: x]]]].
	done signal] fork.
	self await: [failing notNil and: [failing task process notNil and: [(Debugger stopOf: failing task process) notNil]]].
	self await: [failing task process state == #waiting].
	self deny: other task isAsked.
	gate signal.
	self await: [other task process isTerminated].
	self assert: other isResolved.
	self deny: failing isSettled.
	self assert: (Debugger stopOf: failing task process) terminate notNil.
	done wait.
	self check: e messageText is: 'stopped'.
	self check: reports size is: 0
]

{ #category : #tests }
TaskGroupTest >> testAnErrorOfAHandlerIsReported [
	| reports group p |
	reports := SharedQueue new.
	group := TaskGroup independent.
	group onError: Error do: [:e | (self error: 'the handler' in: reports) signal].
	p := group spawn: [(self error: 'the task' in: reports) signal].
	self check: (self errorOf: [p value]) messageText is: 'the task'.
	"In a target that serves the developer saw it instead."
	self check: (self sorted: reports) is: (Debugger stopsErrors ifTrue: [#()] ifFalse: [#('the handler')]).
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testAnErrorOfAnOverBlockLeavesTheOthersTheirTurn [
	"Two promises that one cancel ends, each with two blocks, all of which fail; and the group is stopped all the same."
	| group log reports task canceller |
	Debugger stopsErrors ifTrue: [^ self].
	log := SharedQueue new.
	reports := SharedQueue new.
	group := TaskGroup independent.
	task := self spawnWaiting: group log: SharedQueue new as: #task.
	2 timesRepeat: [group promise in: [:p | 2 timesRepeat: [
		p whenOver: [:x | log nextPut: #told. (self error: 'a block' in: reports) signal]]]].
	canceller := [group cancel] fork.
	self await: [canceller isTerminated].
	group wait.
	self check: log size is: 4.
	self assert: reports size > 0.
	self assert: task isCancelled
]

{ #category : #tests }
TaskGroupTest >> testAnErrorSomebodyAskedForIsNotReported [
	"In an independent group, by each way to ask, before the task fails. A block of the group for the error runs all the same."
	| reports log group gate |
	reports := SharedQueue new.
	log := SharedQueue new.
	gate := Semaphore new.
	group := TaskGroup independent.
	{[:p | self check: (self errorOf: [p value]) messageText is: 'asked'].
	[:p | p whenBroken: [:e | log nextPut: e messageText]].
	[:p | p whenResolved: [:v | log nextPut: 'wrong']].
	[:p | p whenOver: [:q | log nextPut: q error messageText , ', over']]} do: [:ask | | p asker |
		p := group spawn: [gate wait. (self error: 'asked' in: reports) signal].
		asker := [ask value: p] fork.
		self await: [p isAsked].
		gate signal.
		self await: [asker isTerminated and: [p task process isTerminated]]].
	self check: (self sorted: log) is: #('asked' 'asked, over').
	self check: reports size is: 0.
	group onError: Error do: [:e | log nextPut: 'the group''s'].
	(group spawn: [gate wait. (self error: 'asked' in: reports) signal]) in: [:p |
		p whenBroken: [:e | log nextPut: e messageText].
		gate signal].
	group wait.
	self check: (self sorted: log) is: #('asked' 'the group''s').
	self check: reports size is: 0.
	group cancel
]

{ #category : #tests }
TaskGroupTest >> testAnErrorThatATerminatedRunRecordedIsReported [
	| reports p in runner |
	reports := SharedQueue new.
	in := Semaphore new.
	runner := [TaskGroup run: [:group |
		p := group spawn: [(self error: 'the task' in: reports) signal].
		self await: [p task process isTerminated].
		in signal.
		Semaphore new wait]] fork.
	in wait.
	self stop: runner.
	self check: (self sorted: reports) is: #('the task')
]

{ #category : #tests }
TaskGroupTest >> testAnErrorThatRunDoesNotSignalIsReported [
	"The block fails on its own after a task's error was recorded: both reach somebody."
	| reports e p |
	reports := SharedQueue new.
	e := self errorOf: [TaskGroup run: [:group |
		p := group spawn: [(self error: 'the task' in: reports) signal].
		self await: [p task process isTerminated].
		self error: 'the block']].
	self check: e messageText is: 'the block'.
	self check: (self sorted: reports) is: #('the task')
]

{ #category : #tests }
TaskGroupTest >> testAnInnerTaskCancelsTheOuterGroup [
	| log group p |
	log := SharedQueue new.
	group := TaskGroup independent.
	p := group spawn: [[TaskGroup run: [:inner | inner spawn: [group cancel]. Semaphore new wait]] ensure: [log nextPut: #outer]].
	group wait.
	self assert: p isCancelled.
	self check: (self sorted: log) is: #(#outer)
]

{ #category : #tests }
TaskGroupTest >> testAtMostRaisedStartsThoseThatWait [
	| group first second |
	group := TaskGroup independent.
	group atMost: 1.
	first := group spawn: [Semaphore new wait].
	second := group spawn: [8].
	self assert: second task process isNil.
	group atMost: 2.
	self check: second value is: 8.
	self should: [group atMost: 0] raise: Error.
	group cancel.
	group wait.
	self assert: first isCancelled
]

{ #category : #tests }
TaskGroupTest >> testAtMostRunsNoMoreAtOnce [
	"Three have begun before one may go on; the most that ran together is counted by the tasks."
	| in gate lock now most answers |
	in := Semaphore new.
	gate := Semaphore new.
	lock := Mutex new.
	now := 0.
	most := 0.
	answers := TaskGroup run: [:group | | promises |
		group atMost: 3.
		promises := (1 to: 12) collect: [:i | group spawn: [
			lock critical: [now := now + 1. most := most max: now].
			in signal.
			gate wait.
			lock critical: [now := now - 1].
			i]].
		3 timesRepeat: [in wait].
		12 timesRepeat: [gate signal].
		(promises collect: [:p | p value]) asArray].
	self check: answers is: (1 to: 12) asArray.
	self check: most is: 3
]

{ #category : #tests }
TaskGroupTest >> testCancelWaitsForNothing [
	"The task's exit block waits for this Process, so a cancel that waited would never answer."
	| gate group p in |
	gate := Semaphore new.
	in := Semaphore new.
	group := TaskGroup independent.
	p := group spawn: [[in signal. Semaphore new wait] ensure: [gate wait]].
	in wait.
	group cancel.
	self deny: p task process isTerminated.
	gate signal.
	group wait.
	self assert: p task process isTerminated.
	self assert: p isCancelled
]

{ #category : #tests }
TaskGroupTest >> testCancellingIsNotAnError [
	| log group in |
	log := SharedQueue new.
	in := Semaphore new.
	group := TaskGroup independent.
	group onError: Error do: [:e | log nextPut: #handler].
	group spawn: [
		[[in signal. Semaphore new wait] on: Error do: [:e | log nextPut: #onDo]] ensure: [log nextPut: #ensure]].
	in wait.
	group cancel.
	group wait.
	self check: (self sorted: log) is: #(#ensure)
]

{ #category : #tests }
TaskGroupTest >> testEveryTaskIsAskedBeforeAnyIsWaitedFor [
	self check: (self isTheSecondAskedWhenTheFirstUnwinds: TaskGroup) is: true
]

{ #category : #tests }
TaskGroupTest >> testEveryTaskIsAskedBeforeAnyIsWaitedForFailsWithoutTheRule [
	self check: (self isTheSecondAskedWhenTheFirstUnwinds: TaskGroupThatWaitsBeforeItAsks) is: false
]

{ #category : #tests }
TaskGroupTest >> testManyGroupsWithFailuresAndTerminatesLeaveNothingAlive [
	"Forty runners, each with six tasks and a nested run:; a third of the runners fail, a third are terminated by another Process, which may find them anywhere. When a runner has ended, every task it registered has."
	| runners all lock alive kills |
	lock := Mutex new.
	all := (1 to: 40) collect: [:k | OrderedCollection new].
	runners := (1 to: 40) collect: [:k | [
		[TaskGroup run: [:group |
			1 to: 5 do: [:i | | p |
				p := group spawn: [i even ifTrue: [Semaphore new wait] ifFalse: [i]].
				lock critical: [(all at: k) add: p]].
			group spawn: [TaskGroup run: [:inner | | p |
				p := inner spawn: [Semaphore new wait].
				lock critical: [(all at: k) add: p].
				p value]].
			k \\ 3 = 0 ifTrue: [group spawn: [(self error: 'one' in: SharedQueue new) signal]].
			k \\ 3 = 1 ifTrue: [self error: 'the block'].
			Semaphore new wait]] on: Error do: [:e | nil]] fork].
	kills := 0.
	runners doWithIndex: [:r :k | k \\ 3 = 2 ifTrue: [kills := kills + 1. self stop: r]].
	runners doWithIndex: [:r :k | k \\ 3 = 0 ifTrue: [self stop: r]].
	self await: [runners allSatisfy: [:r | r isTerminated]].
	alive := 0.
	all do: [:each | each do: [:p | (p task process isNil or: [p task process isTerminated]) ifFalse: [alive := alive + 1]]].
	Transcript showLine: 'terminated ' , kills printString , ' runners, tasks registered ' , (all inject: 0 into: [:n :each | n + each size]) printString.
	self check: alive is: 0
]

{ #category : #tests }
TaskGroupTest >> testNoLateAnswerComesToTheEventLoopAfterACancel [
	"The answer is an event that waits behind the one that cancels the group."
	| group gate p log |
	log := SharedQueue new.
	gate := Semaphore new.
	group := TaskGroup independent.
	p := group spawn: [gate wait. 5].
	(self onTheEventLoop: [
		p whenResolved: [:v | log nextPut: #late].
		gate signal.
		self await: [p task process isTerminated].
		group cancel.
		#cancelled]) isNil ifTrue: [gate signal].
	self onTheEventLoop: [#behindIt].
	group wait.
	self assert: p isResolved.
	self check: log size is: 0
]

{ #category : #tests }
TaskGroupTest >> testNoWaitLooksAtEveryTask [
	"Fifty tasks live through two hundred spawns and their values, and none of the waits looks at them. A death makes one look, whoever waits."
	| group gate others dead waiter seen |
	group := TaskGroupThatKeepsItsReports basicNew setIndependent: true; yourself.
	gate := Semaphore new.
	others := (1 to: 50) collect: [:i | group spawn: [gate wait. i]].
	1 to: 200 do: [:i | self assert: (group spawn: [i]) value = i].
	group promise in: [:p | [p resolve: 7] fork. self check: p value is: 7].
	self check: group looks is: 0.
	dead := group spawn: [Semaphore new wait].
	self await: [dead task process state == #waiting].
	waiter := [seen := others last value] fork.
	self await: [waiter state == #waiting].
	dead task process primTerminate.
	self await: [dead isBroken].
	self check: group looks is: 1.
	50 timesRepeat: [gate signal].
	self await: [waiter isTerminated].
	self check: seen is: 50.
	group wait.
	self check: group looks is: 1.
	group cancel
]

{ #category : #tests }
TaskGroupTest >> testOnErrorDoIsRefusedInRun [
	self should: [TaskGroup run: [:group | group onError: Error do: [:e | nil]]] raise: Error
]

{ #category : #tests }
TaskGroupTest >> testOnErrorDoRunsInTheTaskThatFailed [
	| group got p other |
	group := TaskGroup independent.
	group onError: ZeroDivide do: [:e | got := {e class. GroupTask active}].
	group onError: Error do: [:e | other := e class].
	p := group spawn: [1 / 0].
	group wait.
	self check: got first is: ZeroDivide.
	self assert: got last == p task.
	p := group spawn: [3 foo].
	group wait.
	self check: other is: MessageNotUnderstood.
	group cancel
]

{ #category : #tests }
TaskGroupTest >> testRunAnswersItsBlocksValueOnceEveryTaskHasEnded [
	| gate promises answer |
	gate := Semaphore new.
	answer := TaskGroup run: [:group |
		promises := (1 to: 5) collect: [:i | group spawn: [gate wait. i * i]].
		5 timesRepeat: [gate signal].
		#block].
	self check: answer is: #block.
	self assert: (promises allSatisfy: [:p | p task process isTerminated]).
	self check: (promises collect: [:p | p value]) asArray is: #(1 4 9 16 25)
]

{ #category : #tests }
TaskGroupTest >> testRunLeftByAReturnLeavesNothingBehind [
	| log all |
	log := SharedQueue new.
	all := OrderedCollection new.
	self check: (self leaveARunByReturn: log into: all) is: #returned.
	self assert: all first task process isTerminated.
	self check: (self sorted: log) is: #(#task)
]

{ #category : #tests }
TaskGroupTest >> testRunLeftByAnErrorOfItsBlockLeavesNothingBehind [
	| log e p |
	log := SharedQueue new.
	e := self errorOf: [TaskGroup run: [:group |
		p := self spawnWaiting: group log: log as: #task.
		self error: 'the block']].
	self check: e messageText is: 'the block'.
	self assert: p task process isTerminated.
	self check: (self sorted: log) is: #(#task)
]

{ #category : #tests }
TaskGroupTest >> testRunOnTheEventLoopIsAnError [
	"Neither block is evaluated, and no clock is started."
	| ran got |
	ran := OrderedCollection new.
	got := self onTheEventLoop: [{
		UIEventLoop isActive.
		self errorOf: [TaskGroup run: [:group | ran add: #run. 1]].
		self errorOf: [TaskGroup run: [:group | ran add: #within. 2] within: 600 seconds]}].
	got isNil ifTrue: [^ self].
	self check: got first is: true.
	Smalltalk isReleaseImage ifTrue: [^ self check: (got copyFrom: 2 to: 3) is: #(1 2)].
	self check: ran asArray is: #().
	self check: (got at: 2) messageText is: 'run: would stop the UI''s event loop: send it in another Process'.
	self check: (got at: 3) messageText is: 'run: would stop the UI''s event loop: send it in another Process'
]

{ #category : #tests }
TaskGroupTest >> testRunWaitsForAPromiseOfItsGroup [
	| p in answer done |
	in := Semaphore new.
	done := Semaphore new.
	[answer := TaskGroup run: [:group | p := group promise. in signal. #block]. done signal] fork.
	in wait.
	20 timesRepeat: [ProcessorScheduler yield].
	self assert: answer isNil.
	p resolve: 1.
	done wait.
	self check: answer is: #block
]

{ #category : #tests }
TaskGroupTest >> testRunWhoseProcessIsTerminatedLeavesNothingBehind [
	| log in p runner |
	log := SharedQueue new.
	in := Semaphore new.
	runner := [TaskGroup run: [:group |
		p := self spawnWaiting: group log: log as: #task.
		in signal.
		Semaphore new wait]] fork.
	in wait.
	self stop: runner.
	self assert: p task process isTerminated.
	self check: (self sorted: log) is: #(#task)
]

{ #category : #tests }
TaskGroupTest >> testRunWithinAnswersWhatCameInTime [
	"The clock does not hold the group, and has ended with it."
	| group e |
	self check: (TaskGroup run: [:g | group := g. (g spawn: [5]) value] within: 600 seconds) is: 5.
	self assert: (self hasNothingLeft: group).
	e := self errorOf: [TaskGroup run: [:g | group := g. g spawn: [1 / 0]] within: 600 seconds].
	self check: e class is: ZeroDivide.
	self assert: (self hasNothingLeft: group)
]

{ #category : #tests }
TaskGroupTest >> testRunWithinStopsTheTasksAndSignalsTimedOut [
	| log e p group |
	log := SharedQueue new.
	e := self errorOf: [TaskGroup run: [:g |
		group := g.
		p := self spawnWaiting: g log: log as: #task.
		#notAnswered] within: 20].
	self check: e class is: TimedOut.
	self check: e milliseconds is: 20.
	self assert: p task process isTerminated.
	self check: (self sorted: log) is: #(#task).
	self assert: (self hasNothingLeft: group)
]

{ #category : #tests }
TaskGroupTest >> testTheErrorKeepsTheFramesOfTheTaskThatFailed [
	| frames |
	frames := [TaskGroup run: [:group | group spawn: [3 foo]]] on: Error do: [:e | e frames].
	self check: frames first is: 'Object>>doesNotUnderstand:'.
	self check: (frames at: 2) is: 'TaskGroupTest>>[]'.
	self assert: (frames includes: 'GroupTask>>runTask').
	self assert: (frames indexOf: 'TaskGroup class>>run:') > (frames indexOf: 'GroupTask>>runTask')
]

{ #category : #tests }
TaskGroupTest >> testTheFirstErrorStopsTheOthersAndIsSignalledWhereRunWasSent [
	| log e other |
	log := SharedQueue new.
	e := self errorOf: [TaskGroup run: [:group |
		other := self spawnWaiting: group log: log as: #other.
		group spawn: [3 foo].
		#notAnswered]].
	self check: e class is: MessageNotUnderstood.
	self check: e message selector is: #foo.
	self check: (self sorted: log) is: #(#other).
	self assert: other task process isTerminated.
	self assert: other isCancelled
]

{ #category : #tests }
TaskGroupTest >> testTheSecondErrorIsReportedAndNotSignalled [
	"In one order: the second is in its exit block when the first stops the group, and then fails."
	| reports e in go second |
	reports := SharedQueue new.
	in := Semaphore new.
	go := Semaphore new.
	e := self errorOf: [TaskGroup run: [:group |
		second := group spawn: [[1] ensure: [in signal. go wait. (self error: 'second' in: reports) signal]].
		in wait.
		group spawn: [(self error: 'first' in: reports) signal].
		self await: [second task isAsked].
		go signal]].
	self check: e messageText is: 'first'.
	self check: (self sorted: reports) is: #('second')
]

{ #category : #tests }
TaskGroupTest >> testTwoFailuresTellSomebodyOnceEach [
	"Both tasks are about to fail, in an exit block so that the first failure's ask ends neither before it has: run: signals one and the other is reported, whichever was first."
	| reports e in go |
	10 timesRepeat: [
		reports := SharedQueue new.
		in := Semaphore new.
		go := Semaphore new.
		e := self errorOf: [TaskGroup run: [:group |
			#('a' 'b') do: [:name | group spawn: [[1] ensure: [in signal. go wait. (self error: name in: reports) signal]]].
			in wait.
			in wait.
			go signal.
			go signal]].
		self check: ({e messageText. reports next} sort: [:x :y | x <= y]) is: #('a' 'b').
		self assert: reports isEmpty]
]

{ #category : #tests }
TaskGroupTest >> testTwoHandlersThatCancelEachOthersGroup [
	| log a b in go |
	log := SharedQueue new.
	in := Semaphore new.
	go := Semaphore new.
	a := TaskGroup independent.
	b := TaskGroup independent.
	a onError: Error do: [:e | in signal. go wait. b cancel. log nextPut: #a].
	b onError: Error do: [:e | in signal. go wait. a cancel. log nextPut: #b].
	a spawn: [self error: 'x'].
	b spawn: [self error: 'y'].
	in wait.
	in wait.
	go signal.
	go signal.
	a wait.
	b wait.
	self check: (self sorted: log) is: #(#a #b)
]

{ #category : #tests }
TaskGroupTest >> testTwoWaitersOfABrokenPromiseEachGetACopy [
	"Both are in their handler at once: one exception for both would fail in the first one's return."
	| group p in out got go |
	group := TaskGroup independent.
	in := Semaphore new.
	go := Semaphore new.
	out := Semaphore new.
	got := SharedQueue new.
	group onError: Error do: [:e | nil].
	p := group spawn: [1 / 0].
	2 timesRepeat: [[got nextPut: ([p value] on: ZeroDivide do: [:e | in signal. go wait. e return: e]). out signal] fork].
	in wait.
	in wait.
	go signal.
	go signal.
	out wait.
	out wait.
	self deny: got next == got next.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testValueInTheBlockOfARunWhoseLimitPassed [
	| e |
	e := self errorOf: [TaskGroup run: [:g | (g spawn: [Semaphore new wait]) value] within: 20].
	self check: e class is: TimedOut
]

{ #category : #tests }
TaskGroupTest >> testValueInTheBlockOfAStoppedRunSignalsTheFirstError [
	"The block waits for one task while another fails; the error counts once."
	| reports e |
	reports := SharedQueue new.
	e := self errorOf: [TaskGroup run: [:group | | waiting |
		waiting := group spawn: [Semaphore new wait].
		group spawn: [(self error: 'the other' in: reports) signal].
		waiting value.
		#notReached]].
	self check: e messageText is: 'the other'.
	self check: reports size is: 0
]

{ #category : #tests }
TaskGroupTest >> testValueOfATaskThatWasEndedWhereItStood [
	| group p e |
	group := TaskGroup independent.
	p := group spawn: [Semaphore new wait].
	self await: [p task process state == #waiting].
	p task process primTerminate.
	e := self errorOf: [p value].
	self assert: (e messageText beginsWith: 'a task ended without unwinding').
	self assert: p isBroken.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testValueOnTheEventLoopIsAnError [
	| p got |
	self deny: UIEventLoop isActive.
	p := Promise new.
	p resolve: 1.
	got := self onTheEventLoop: [{UIEventLoop isActive. (self errorOf: [p value]). (self errorOf: [p valueWithin: 1])}].
	got isNil ifTrue: [^ self].
	self check: got first is: true.
	Smalltalk isReleaseImage ifTrue: [^ self check: (got copyFrom: 2 to: 3) is: #(1 1)].
	self check: (got at: 2) messageText is: 'value would stop the UI''s event loop: use whenResolved:'.
	self check: (got at: 3) messageText is: 'value would stop the UI''s event loop: use whenResolved:'
]

{ #category : #tests }
TaskGroupTest >> testValueWithinAnswersWhatCameInTime [
	"The value, the error, and of a promise with no task; the limit is far off."
	| group gate p |
	group := TaskGroup independent.
	group onError: Error do: [:e | nil].
	gate := Semaphore new.
	p := group spawn: [gate wait. 5].
	gate signal.
	self check: (p valueWithin: 600 seconds) is: 5.
	self check: (self errorOf: [(group spawn: [1 / 0]) valueWithin: 600 seconds]) class is: ZeroDivide.
	p := Promise new.
	[p resolve: 6] fork.
	self check: (p valueWithin: 600 seconds) is: 6.
	p := Promise new.
	self check: (self errorOf: [p valueWithin: 1]) class is: TimedOut.
	self assert: p isCancelled.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testValueWithinGivesUpAndCancels [
	"The task never answers, so the limit is what ends the wait. Another that asks gets TaskCancelled."
	| group p e other done |
	done := Semaphore new.
	group := TaskGroup independent.
	p := group spawn: [Semaphore new wait].
	[other := self errorOf: [p value]. done signal] fork.
	e := self errorOf: [p valueWithin: 20].
	self check: e class is: TimedOut.
	self check: e messageText is: 'not done after 20 ms'.
	done wait.
	self check: other class is: TaskCancelled.
	group wait.
	self assert: p isCancelled.
	group cancel
]

{ #category : #tests }
TaskGroupTest >> testWaitIsNotRefusedForAGroupMadeInside [
	| p |
	TaskGroup run: [:group |
		p := group spawn: [ | own |
			own := TaskGroup independent.
			own spawn: [1].
			own wait.
			#waited].
		self check: p value is: #waited]
]

{ #category : #tests }
TaskGroupTest >> testWaitIsRefusedInsideTheGroup [
	"By a task of it, in the block of its run:, by a task further in, and by a task of a run: sent in its block by a Process that is no task."
	| refused |
	refused := OrderedCollection new.
	TaskGroup run: [:group |
		(group spawn: [refused add: (self errorOf: [group wait]) messageText]) value.
		refused add: (self errorOf: [group wait]) messageText.
		(group spawn: [TaskGroup run: [:inner | (inner spawn: [refused add: (self errorOf: [group wait]) messageText]) value]]) value.
		(group spawn: [TaskGroup run: [:middle | (middle spawn: [
			TaskGroup run: [:inner | (inner spawn: [refused add: (self errorOf: [group wait]) messageText]) value]]) value]]) value.
		TaskGroup run: [:inner | (inner spawn: [refused add: (self errorOf: [group wait]) messageText]) value]].
	self check: refused size is: 5.
	self assert: (refused allSatisfy: [:text | text beginsWith: 'wait: the sender runs inside'])
]

{ #category : #tests }
TaskGroupTest >> testWaitOnTheEventLoopIsAnError [
	"Of a group with nothing in it, so that it answers where it is not refused."
	| group got |
	group := TaskGroup independent.
	group wait.
	got := self onTheEventLoop: [{UIEventLoop isActive. (self errorOf: [group wait])}].
	got isNil ifTrue: [^ self].
	self check: got first is: true.
	Smalltalk isReleaseImage ifTrue: [^ self assert: got last == group].
	self assert: got last ~~ group.
	self check: got last messageText is: 'wait would stop the UI''s event loop: send it in another Process'
]

{ #category : #tests }
TaskGroupTest >> testWhenOverCountsAsAsking [
	"A broken promise that somebody hears of is not the error of its group (D8)."
	| reports log |
	reports := SharedQueue new.
	log := SharedQueue new.
	self check: (TaskGroup run: [:group | | p |
		p := group promise.
		p whenOver: [:x | log nextPut: x error messageText].
		p breakWith: (self error: 'a' in: reports).
		p := group promise.
		p breakWith: (self error: 'b' in: reports).
		p whenOver: [:x | log nextPut: x error messageText].
		#answered]) is: #answered.
	self check: (self sorted: log) is: #('a' 'b').
	self check: reports size is: 0
]

{ #category : #tests }
TaskGroupTest >> testWhenOverOfATaskCancelledBeforeItsFirstTurn [
	"The order made by hand: marked before it is started. And one that never had a Process, cancelled as it waits for its place, by its promise and by its group."
	| group task ended log p q |
	log := SharedQueue new.
	ended := Semaphore new.
	group := TaskGroup independent.
	task := GroupTask basicNew setGroup: group block: [log nextPut: #ran] signal: (group instVarAt: 1); yourself.
	task promise whenOver: [:x | log nextPut: x isCancelled].
	task instVarAt: 5 put: true.
	self assert: task isAsked.
	task start: ended.
	ended wait.
	self check: (self sorted: log) is: #(true).
	group := TaskGroup independent.
	group atMost: 1.
	group spawn: [Semaphore new wait].
	p := group spawn: [log nextPut: #ran].
	q := group spawn: [log nextPut: #ran].
	{p. q} do: [:each | each whenOver: [:x | log nextPut: x isCancelled]].
	p cancel.
	self check: log size is: 1.
	group cancel.
	self check: {log next. log next. log size} is: #(true true 0).
	self assert: (p task process isNil and: [q task process isNil]).
	group wait
]

{ #category : #tests }
TaskGroupTest >> testWhenOverOfATaskThatDied [
	"Whoever finds it runs the block."
	| group p in log |
	log := SharedQueue new.
	in := Semaphore new.
	group := TaskGroup independent.
	p := group spawn: [in signal. Semaphore new wait].
	p whenOver: [:x | log nextPut: {x isBroken. ProcessorScheduler activeProcess}].
	in wait.
	p task process primTerminate.
	self check: log size is: 0.
	self errorOf: [p value].
	self assert: log next last == ProcessorScheduler activeProcess.
	self check: log size is: 0.
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testWhenOverOfManyTasksCancelledAtOnce [
	"Which of them had a turn is the scheduler's: how many is printed. Each block runs, once."
	| ran told |
	ran := SharedQueue new.
	told := SharedQueue new.
	100 timesRepeat: [ | group |
		group := TaskGroup independent.
		4 timesRepeat: [(group spawn: [ran nextPut: 1. Semaphore new wait]) whenOver: [:p | told nextPut: p isCancelled]].
		group cancel.
		group wait].
	Transcript showLine: 'of 400 tasks cancelled at once ' , ran size printString , ' had begun their block'.
	self check: told size is: 400.
	self check: ((1 to: 400) allSatisfy: [:i | told next]) is: true
]

{ #category : #tests }
TaskGroupTest >> testWhenOverRunsHoweverAPromiseEnds [
	"Of a promise with no task and of a task's, given before the end and after it; the block gets the promise, and runs once."
	| log group ends |
	log := SharedQueue new.
	group := TaskGroup independent.
	ends := {
		{#free. [:p | p resolve: 5]}.
		{#free. [:p | p breakWith: ZeroDivide new]}.
		{#free. [:p | p cancel]}.
		{[5]. [:gate | gate signal]}.
		{[1 / 0]. [:gate | gate signal]}.
		{[Semaphore new wait]. [:gate | gate signal]}}.
	ends do: [:each | | p gate |
		gate := Semaphore new.
		p := each first == #free ifTrue: [group promise] ifFalse: [group spawn: [gate wait. each first value]].
		p whenOver: [:q | log nextPut: {#before. q}].
		self check: log size is: 0.
		each last value: (each first == #free ifTrue: [p] ifFalse: [gate]).
		each == ends last ifTrue: [p cancel].
		self await: [p isSettled].
		p whenOver: [:q | log nextPut: {#after. q}].
		self await: [log size = 2].
		p task ifNotNil: [:t | self await: [t process isTerminated]].
		2 timesRepeat: [self assert: log next last == p].
		self check: {p isResolved. p isBroken. p isCancelled. log size} is:
			(#(#(true false false 0) #(false true false 0) #(false false true 0) #(true false false 0) #(false true false 0) #(false false true 0)) at: (ends indexOf: each))].
	group cancel.
	group wait
]

{ #category : #tests }
TaskGroupTest >> testWhenOverSentOnTheEventLoop [
	"It runs there, as an event, for a value and for a cancel of the promise; after a cancel of the group it does not."
	| group gate p q r log done |
	log := SharedQueue new.
	done := Semaphore new.
	gate := Semaphore new.
	group := TaskGroup independent.
	p := group spawn: [gate wait. 5].
	q := group promise.
	r := group promise.
	(self onTheEventLoop: [
		{p. q. r} do: [:each | each whenOver: [:x | log nextPut: {UIEventLoop isActive. x isCancelled}. done signal]].
		#given]) isNil ifTrue: [gate signal. group cancel. group wait. ^ self].
	gate signal.
	done wait.
	self check: log next is: #(true false).
	q cancel.
	done wait.
	self check: log next is: #(true true).
	group cancel.
	group wait.
	self assert: r isCancelled.
	self onTheEventLoop: [#behindIt].
	self check: log size is: 0
]

{ #category : #tests }
TaskGroupTest >> testWhenResolvedAndWhenBrokenOfATask [
	| group log gate a b |
	group := TaskGroup independent.
	group onError: Error do: [:e | nil].
	log := SharedQueue new.
	gate := Semaphore new.
	a := group spawn: [gate wait. 5].
	b := group spawn: [gate wait. 1 / 0].
	a whenResolved: [:v | log nextPut: v printString]; whenBroken: [:e | log nextPut: #wrong].
	b whenResolved: [:v | log nextPut: #wrong]; whenBroken: [:e | log nextPut: e class name asString].
	gate signal.
	gate signal.
	group wait.
	self check: (self sorted: log) is: #('5' 'ZeroDivide')
]

{ #category : #tests }
TaskGroupTest >> testWhenResolvedSentOnTheEventLoopRunsThere [
	"The promise is settled by a task, once the block was given and once before."
	| group gate p log done |
	log := SharedQueue new.
	done := Semaphore new.
	gate := Semaphore new.
	group := TaskGroup independent.
	p := group spawn: [gate wait. 5].
	(self onTheEventLoop: [
		p whenResolved: [:v | log nextPut: {v. UIEventLoop isActive}. done signal].
		#given]) isNil ifTrue: [gate signal. group wait. ^ self].
	gate signal.
	done wait.
	self check: log next is: {5. true}.
	self onTheEventLoop: [
		p whenResolved: [:v | log nextPut: #later. done signal].
		log nextPut: #first].
	done wait.
	self check: {log next. log next} is: #(#first #later).
	group cancel.
	group wait
]
