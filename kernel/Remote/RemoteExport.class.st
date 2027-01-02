"An object this side gave out: its number, how many times it was given, its kind (RemoteConnection class>>kindOf:), and its line. active is the call that runs. aside are calls that wait for an answer and let others in meanwhile, the innermost last; returning are those of them whose answer has come and that want their place back. loose counts the calls that stand in no line. Everything here is inside the connection's lock."
Class {
	#name : #RemoteExport,
	#superclass : #Object,
	#instVars : [
		'object',
		'number',
		'count',
		'kind',
		'loose',
		'active',
		'aside',
		'returning',
		'waiting'
	]
}

{ #category : #accessing }
RemoteExport >> active [
	^ active
]

{ #category : #accessing }
RemoteExport >> aside [
	^ aside
]

{ #category : #accessing }
RemoteExport >> count [
	^ count
]

{ #category : #accessing }
RemoteExport >> count: anInteger [
	count := anInteger
]

{ #category : #accessing }
RemoteExport >> kind [
	^ kind
]

{ #category : #accessing }
RemoteExport >> number [
	^ number
]

{ #category : #accessing }
RemoteExport >> object [
	^ object
]

{ #category : #accessing }
RemoteExport >> setObject: anObject number: anInteger kind: aSymbol [
	object := anObject.
	number := anInteger.
	kind := aSymbol.
	count := 0.
	loose := 0.
	aside := OrderedCollection new.
	returning := OrderedCollection new.
	waiting := OrderedCollection new
]

{ #category : #accessing }
RemoteExport >> waiting [
	^ waiting
]

{ #category : #line }
RemoteExport >> admit: aCall [
	"Whether aCall starts now. One that does not waits in the line. Calls that want their place back do not keep it out: when nobody is active the innermost of aside is not among them (it would have its place), and what the innermost waits for is let in whoever returns behind it."
	(self isLoose: aCall) ifTrue: [loose := loose + 1. ^ true].
	(active isNil and: [(waiting isEmpty or: [aside notEmpty]) and: [self lets: aCall]]) ifTrue: [active := aCall. ^ true].
	waiting addLast: aCall.
	^ false
]

{ #category : #line }
RemoteExport >> isIdle [
	^ active isNil and: [loose = 0 and: [aside isEmpty and: [waiting isEmpty]]]
]

{ #category : #line }
RemoteExport >> isLoose: aCall [
	^ kind == #noLine or: [aCall needsNoLine]
]

{ #category : #line }
RemoteExport >> leave: aCall [
	"The call is over, or has answered with a promise. Answers the call to start now, or nil."
	(self isLoose: aCall) ifTrue: [loose := loose - 1. ^ nil].
	active == aCall ifTrue: [active := nil] ifFalse: [
		aside remove: aCall ifAbsent: [nil].
		returning remove: aCall ifAbsent: [nil].
		waiting remove: aCall ifAbsent: [nil]].
	^ self takeNext
]

{ #category : #line }
RemoteExport >> lets: aCall [
	"Whether aCall may run beside the calls that stand aside: when the innermost waits for an answer that aCall is part of making."
	^ aside isEmpty or: [aside last waitsForItselfThrough: aCall]
]

{ #category : #line }
RemoteExport >> stepAside: aCall [
	"aCall begins to wait. Answers the call to start now, or nil."
	active == aCall ifFalse: [^ nil].
	active := nil.
	aside addLast: aCall.
	^ self takeNext
]

{ #category : #line }
RemoteExport >> stepBack: aCall [
	"aCall has its answer. Whether it must wait for its place."
	(aside includes: aCall) ifFalse: [^ false].
	(active isNil and: [aside last == aCall]) ifTrue: [aside removeLast. active := aCall. ^ false].
	returning addLast: aCall.
	aCall turn.
	^ true
]

{ #category : #line }
RemoteExport >> takeNext [
	"Whoever wants its place back comes before who has not begun."
	| next |
	(active notNil or: [waiting isEmpty and: [aside isEmpty]]) ifTrue: [^ nil].
	(aside notEmpty and: [returning includes: aside last]) ifTrue: [
		active := aside removeLast.
		returning remove: active.
		active turn signal.
		^ nil].
	next := waiting detect: [:c | self lets: c] ifNone: [^ nil].
	waiting remove: next.
	active := next.
	^ next
]
