"What Promise and TaskGroup give to who carries a promise and does not want its value, a connection above all (docs/modules/remote-calls-kernel.md): hearOfEnd:, whileWaiting:, resolveApart:, breakApartWith:, beAsked and TaskGroup outermost. Every order is made; every wait is for progress."
Class {
	#name : #PromiseCarrierTest,
	#superclass : #TestCase
}

{ #category : #private }
PromiseCarrierTest >> awaitEnd: aPromise [
	"Wait for a Process of forked: to end, with a ceiling that is no part of what a test shows; past it this signals TimedOut. The wait sleeps. One that looked at the Process and yielded, again and again, kept the young collection of a Process that allocates from ending when the VM had two workers, and two tests here stood still (decision 168; the fault is the scheduler's, and older)."
	aPromise valueWithin: 300 seconds
]

{ #category : #private }
PromiseCarrierTest >> check: actual is: expected [
	"Compare, and print what was compared on every run."
	Transcript showLine: testSelector , ': ' , actual printString.
	self assert: actual equals: expected
]

{ #category : #private }
PromiseCarrierTest >> errorOf: aBlock [
	^ aBlock on: Error do: [:e | e]
]

{ #category : #private }
PromiseCarrierTest >> forked: aBlock [
	"Fork aBlock. Answers a promise that is resolved when its Process has ended, however it ended."
	| done |
	done := Promise new.
	[aBlock ensure: [done resolve: true]] fork.
	^ done
]

{ #category : #tests }
PromiseCarrierTest >> testACancelOfManyPromisesTellsEachCarrier [
	"One cancel ends more promises than a stack is deep in frames, as that of a group with many calls does."
	| group heard n teller |
	n := 60000.
	heard := 0.
	group := TaskGroup independent.
	1 to: n do: [:i | group promise hearOfEnd: [:p | heard := heard + 1]].
	teller := self forked: [group cancel].
	self awaitEnd: teller.
	self check: heard is: n
]

{ #category : #tests }
PromiseCarrierTest >> testACarrierTakenAwayAsTheEndIsTold [
	"A block that has not been taken back when the promise ends has its turn. One cancel ends both promises, and whichever carrier is told first takes the other's back."
	| group heard one two p q |
	heard := OrderedCollection new.
	group := TaskGroup independent.
	p := group promise.
	q := group promise.
	one := [:x | heard add: #one. q hearNoMore: two].
	two := [:x | heard add: #two. p hearNoMore: one].
	p hearOfEnd: one.
	q hearOfEnd: two.
	group cancel.
	self check: heard size is: 2
]

{ #category : #tests }
PromiseCarrierTest >> testACarrierTakenAwayHearsNothing [
	| p heard one two |
	heard := OrderedCollection new.
	one := [:x | heard add: #one].
	two := [:x | heard add: #two].
	p := Promise new.
	self check: p hasCarrier is: false.
	p hearOfEnd: one; hearOfEnd: two; hearNoMore: one; hearNoMore: one.
	self check: p hasCarrier is: true.
	p resolve: 1.
	self check: heard asArray is: #(#two).
	p hearNoMore: two.
	p := Promise new hearOfEnd: one; hearNoMore: one; yourself.
	self check: p hasCarrier is: false.
	p resolve: 1.
	self check: heard size is: 1
]

{ #category : #tests }
PromiseCarrierTest >> testAGroupInsideNoOther [
	"Made in a task of a group, and still inside none: a task of it may wait for the group of its maker. The task that may not handles its own error: one that nobody handles stops the task for a debugger in a target that serves, and the test stood still there (decision 168)."
	| inner outer |
	outer := TaskGroup independent.
	inner := (outer spawn: [{TaskGroup outermost. TaskGroup independent}]) value.
	self check: (inner collect: [:g | g outer == outer]) asArray is: #(false true).
	self check: inner first outer is: nil.
	self check: (inner first spawn: [outer wait. #waited]) value is: #waited.
	self check: (inner last spawn: [self errorOf: [outer wait. #waited]]) value class is: Error
]

{ #category : #tests }
PromiseCarrierTest >> testAWaitGoesThroughWhileWaiting [
	"Every wait for the value, around the wait and before the answer; a block given waits for nothing."
	| p log |
	log := OrderedCollection new.
	p := PromiseCarrierProbe new log: log; yourself.
	p whenResolved: [:v | nil].
	self check: log asArray is: #().
	p resolve: 5.
	self check: p value is: 5.
	self check: (p valueWithin: 60000) is: 5.
	self check: log asArray is: #(#begin #end #begin #end).
	p := PromiseCarrierProbe new log: log; yourself.
	self check: (self errorOf: [p valueWithin: 1]) class is: TimedOut.
	self check: (self errorOf: [p value]) class is: TaskCancelled.
	self check: log size is: 8
]

{ #category : #tests }
PromiseCarrierTest >> testBeAskedCountsAsAsking [
	"Whoever carries the error on says so, before the break or after it: then it is not the group's too."
	self check: (TaskGroup run: [:group |
		group promise beAsked; breakWith: Error new.
		group promise breakWith: Error new; beAsked.
		#answered]) is: #answered.
	self check: (self errorOf: [TaskGroup run: [:group | group promise breakWith: Error new. #answered]]) class is: Error
]

{ #category : #tests }
PromiseCarrierTest >> testCarriersTakenAwayBesideTheEnd [
	"In 2000 rounds one Process settles the promise as another takes 40 of its 80 blocks back. The other 40 hear once each. Whether the two meet is the scheduler's. The two sleep until their start: two that looked at a flag and yielded held both of two workers while this Process waited for its young collection (awaitEnd:)."
	| missed twice errors |
	missed := 0.
	twice := 0.
	errors := 0.
	2000 timesRepeat: [ | p counts drop start a b |
		p := Promise new.
		counts := Array new: 40.
		1 to: 40 do: [:i |
			counts at: i put: 0.
			p hearOfEnd: [:x | counts at: i put: (counts at: i) + 1]].
		drop := (1 to: 40) collect: [:i | [:x | i]].
		drop do: [:each | p hearOfEnd: each].
		start := Semaphore new.
		a := self forked: [start wait. p resolve: 1].
		b := self forked: [
			start wait.
			[drop do: [:each | p hearNoMore: each]] on: Error do: [:e | errors := errors + 1]].
		start signal; signal.
		self awaitEnd: a.
		self awaitEnd: b.
		counts do: [:n |
			n = 0 ifTrue: [missed := missed + 1].
			n > 1 ifTrue: [twice := twice + 1]]].
	self check: {missed. twice. errors} is: #(0 0 0)
]

{ #category : #tests }
PromiseCarrierTest >> testHearingOfTheEndIsNotAsking [
	"A broken promise that only its carrier heard of is the error of its group (D8)."
	| heard e p |
	heard := SharedQueue new.
	e := self errorOf: [TaskGroup run: [:group |
		p := group promise.
		p hearOfEnd: [:x | heard nextPut: x].
		p breakWith: (Error new messageText: 'unasked'; yourself).
		#answered]].
	self check: e messageText is: 'unasked'.
	self check: p isAsked is: false.
	self check: heard size is: 1.
	self assert: heard next == p.
	self check: heard isEmpty is: true
]

{ #category : #tests }
PromiseCarrierTest >> testHearingOfTheEndOnTheEventLoop [
	"A carrier's block is not the screen's: it runs also after a cancel of the group, where the promise ended. Shown where a shell runs the loop."
	| group p heard given started |
	UIEventLoop isRunning ifFalse: [started := UIEventLoop start].
	UIEventLoop isRunning ifFalse: [^ Transcript showLine: testSelector , ': no event loop in this host'].
	[group := TaskGroup independent.
	p := group promise.
	heard := SharedQueue new.
	given := Semaphore new.
	UIEventLoop soon: [p hearOfEnd: [:x | heard nextPut: ProcessorScheduler activeProcess]. given signal].
	given wait.
	group cancel.
	self check: heard next == ProcessorScheduler activeProcess is: true]
		ensure: [started == true ifTrue: [UIEventLoop stop]]
]

{ #category : #tests }
PromiseCarrierTest >> testHearsOnceHoweverItEnds [
	| heard group promises late |
	heard := OrderedCollection new.
	group := TaskGroup independent.
	promises := (1 to: 5) collect: [:i | group promise hearOfEnd: [:p | heard add: i]; yourself].
	promises first resolve: 1; resolve: 2.
	(promises at: 2) breakWith: Error new.
	(promises at: 3) cancel; cancel.
	(promises at: 4) whenOver: [:p | heard add: #whenOver].
	(promises at: 4) resolve: 3.
	self check: heard asArray is: #(1 2 3 4 #whenOver).
	(promises at: 2) beAsked.
	group cancel.
	self check: heard asArray is: #(1 2 3 4 #whenOver 5).
	late := Promise new resolve: 1; yourself.
	late hearOfEnd: [:p | heard add: #late].
	self check: heard last is: #late.
	late := Promise new hearOfEnd: [:p | heard add: #one]; hearOfEnd: [:p | heard add: #two]; hearOfEnd: [:p | heard add: #three]; yourself.
	late resolve: 1.
	self check: (heard includes: #one) & (heard includes: #two) & (heard includes: #three) is: true.
	self check: heard size is: 10
]

{ #category : #tests }
PromiseCarrierTest >> testManyCarriersAllHear [
	"More than a stack is deep in frames. One of them fails and one ends the Process that tells them: the others hear all the same."
	| p heard n teller |
	n := 60000.
	heard := 0.
	p := Promise new.
	1 to: n do: [:i | p hearOfEnd: [:x |
		heard := heard + 1.
		i = 1000 ifTrue: [Error new signal: 'one of them'].
		i = 2000 ifTrue: [ProcessorScheduler activeProcess terminate]]].
	teller := self forked: [[p resolve: 1] on: Error do: [:e | nil]].
	self awaitEnd: teller.
	self check: heard is: n
]

{ #category : #tests }
PromiseCarrierTest >> testSettledApartRunsNoBlockInTheSender [
	"A block that somebody gave runs in a Process of its own; with none the promise is settled when this answers."
	| ran p me |
	me := ProcessorScheduler activeProcess.
	p := Promise new.
	p resolveApart: 1.
	self check: {p isResolved. p value} is: #(true 1).
	p := Promise new.
	p breakApartWith: Error new.
	self check: p isBroken is: true.
	ran := SharedQueue new.
	p := Promise new.
	p whenResolved: [:v | ran nextPut: {v. ProcessorScheduler activeProcess == me}].
	p resolveApart: 2.
	self check: ran next is: #(2 false).
	self check: p value is: 2.
	p := Promise new.
	p whenBroken: [:e | ran nextPut: {e messageText. ProcessorScheduler activeProcess == me}].
	p breakApartWith: (Error new messageText: 'b'; yourself).
	self check: ran next is: #('b' false).
	p := Promise new.
	p whenOver: [:x | ran nextPut: {x value. ProcessorScheduler activeProcess == me}].
	p resolveApart: 3.
	self check: ran next is: #(3 false).
	p resolveApart: 4.
	self check: p value is: 3
]
