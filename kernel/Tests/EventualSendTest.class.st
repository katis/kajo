"The arrow (docs/modules/eventual-send.md): receiver <- message is one ordinary send, eventualSend:withArguments:, of the selector and a new Array of the arguments, whoever compiled it. EventualSendTests.swift holds the forms and the refusals of both compilers, and runs failuresOf:times: with every program compiled to native code."
Class {
	#name : #EventualSendTest,
	#superclass : #TestCase
}

{ #category : #tests }
EventualSendTest >> testAnObjectThatTakesNoEventualSend [
	"Until something takes one, an eventual send ends in doesNotUnderstand: of the one selector, and a block receiver is not run as a loop."
	| caught ran |
	caught := [3 <- foo: 4] on: MessageNotUnderstood do: [:e | e message].
	self assert: caught selector equals: #eventualSend:withArguments:.
	self assert: caught arguments first == #foo:.
	self assert: (caught arguments at: 2) equals: #(4).
	ran := false.
	caught := [[ran := true. false] <- whileTrue] on: MessageNotUnderstood do: [:e | e message].
	self assert: caught selector equals: #eventualSend:withArguments:.
	self assert: caught arguments first == #whileTrue.
	self deny: ran
]

{ #category : #tests }
EventualSendTest >> testEachSendHasAnArrayOfItsOwn [
	| x sent |
	x := EventualRecorder named: 'x'.
	sent := (1 to: 2) collect: [:i | EventualSendSample new unary: x; keyword: x. x arguments last].
	self assert: (x arguments allSatisfy: [:a | a class == Array]).
	self assert: x arguments first equals: #().
	self deny: (sent at: 1) == (sent at: 2)
]

{ #category : #tests }
EventualSendTest >> testTheKernelsCompilerMakesTheSamePrograms [
	"Each program's source compiled again here: the installed method's code, and the same sends when it runs."
	EventualSendTest programs do: [:p | | installed code x answer |
		installed := EventualSendSample compiledMethodAt: p first.
		code := Compiler compile: installed sourceCode in: EventualSendSample.
		self assert: (code matches: installed) isNil description: p first.
		x := EventualRecorder named: 'x'.
		answer := (code makeMethodIn: EventualSendSample) valueWithReceiver: EventualSendSample new arguments: {x}.
		self assert: x log asArray equals: (p at: 2).
		self assert: answer name equals: (p at: 3)]
]

{ #category : #tests }
EventualSendTest >> testThePrograms [
	self assert: (EventualSendSample selectors asArray collect: [:s | s asString]) sort equals: (EventualSendTest programs collect: [:p | p first asString]) sort.
	self assert: (EventualSendTest failuresOf: EventualSendSample times: 1) equals: ''
]

{ #category : #tests }
EventualSendTest >> testTheSelectorIsALiteralAndTheRangeIsTheWhole [
	"A search for senders looks for the selector among a method's literals; the debugger marks the send's range."
	| m src range |
	m := EventualSendSample compiledMethodAt: #keyword:.
	src := m sourceCode.
	self assert: (m literals includes: #at:put:).
	range := m sourceRangeAt: m sourceMapEntries last first.
	self assert: (src copyFrom: range first to: range last) equals: 'x <- at: 1 put: #a'
]

{ #category : #programs }
EventualSendTest class >> failuresOf: aClass times: anInteger [
	"Run every program of aClass (EventualSendSample, or a class with the same methods) anInteger times: '' when each sent and answered what programs says every time, else the first difference."
	anInteger timesRepeat: [
		self programs do: [:p | | x answer |
			x := EventualRecorder named: 'x'.
			answer := aClass new perform: p first with: x.
			(x log asArray = (p at: 2) and: [answer name = (p at: 3)]) ifFalse: [
				^ p first , ' sent ' , x log asArray printString , ' and answered ' , answer name]]].
	^ ''
]

{ #category : #programs }
EventualSendTest class >> programs [
	"{selector. what it sends, in order. the name of what it answers} of each program of EventualSendSample."
	^ {
		{#binary:. #('x + 1'). '(x + 1)'}.
		{#blocks:. #('x ifTrue:ifFalse: [] []' 'x and: []' 'x ifNil: []' 'x ifNotNil: []' 'x timesRepeat: []' 'x to:do: 3 []'). '(x to:do: 3 [])'}.
		{#captured:. #('x or: []' 'mark 2'). 'x'}.
		{#cascade:. #('x foo' 'x at:put: 1 2' 'mark 3' 'x + 4'). 'x'}.
		{#chain:. #('x profile' '(x profile) name'). '((x profile) name)'}.
		{#inAnArgument:. #('x foo' 'x with: (x foo)'). 'x'}.
		{#inALoop:. #('x foo: 1' 'x foo: 2' 'x foo: 3'). 'x'}.
		{#keyword:. #('x at:put: 1 #a'). '(x at:put: 1 #a)'}.
		{#keywordAfterABinary:. #('x , x' 'x at: 1'). '(x at: 1)'}.
		{#minus:. #('x < -1' 'x - 1'). '(x - 1)'}.
		{#operand:. #('x size' 'x , (x size)'). 'x'}.
		{#order:. #('mark 1' 'mark 2' 'mark 3' 'x foo:bar: x x'). '(x foo:bar: x x)'}.
		{#special:. #('x size' 'x at: 1' 'x value' 'x == nil' 'x isNil' 'x class'). '(x class)'}.
		{#unary:. #('x foo'). '(x foo)'}}
]
