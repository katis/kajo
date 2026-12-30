"Programs with an arrow, each run on an EventualRecorder by EventualSendTest, which holds what each must send: compiled by the bootstrap when the image is built, and again from the same source by the kernel's compiler."
Class {
	#name : #EventualSendSample,
	#superclass : #Object
}

{ #category : #programs }
EventualSendSample >> binary: x [
	^ x <- + 1
]

{ #category : #programs }
EventualSendSample >> blocks: x [
	x <- ifTrue: [x mark: 1] ifFalse: [x mark: 2].
	x <- and: [x mark: 3].
	x <- ifNil: [x mark: 4].
	x <- ifNotNil: [:e | x mark: 5].
	x <- timesRepeat: [x mark: 6].
	^ x <- to: 3 do: [:i | x mark: i]
]

{ #category : #programs }
EventualSendSample >> captured: x [
	| t |
	t := 1.
	x <- or: [t := t + 1].
	x arguments last first value.
	^ x mark: t
]

{ #category : #programs }
EventualSendSample >> cascade: x [
	^ x <- foo; <- at: 1 put: 2; mark: 3; <- + 4; yourself
]

{ #category : #programs }
EventualSendSample >> chain: x [
	^ x <- profile <- name
]

{ #category : #programs }
EventualSendSample >> inALoop: x [
	1 to: 3 do: [:i | x <- foo: i].
	^ x
]

{ #category : #programs }
EventualSendSample >> inAnArgument: x [
	^ x with: x <- foo
]

{ #category : #programs }
EventualSendSample >> keyword: x [
	^ x <- at: 1 put: #a
]

{ #category : #programs }
EventualSendSample >> keywordAfterABinary: x [
	^ x , x <- at: 1
]

{ #category : #programs }
EventualSendSample >> minus: x [
	x <-1.
	^ x <- - 1
]

{ #category : #programs }
EventualSendSample >> operand: x [
	^ x , x <- size
]

{ #category : #programs }
EventualSendSample >> order: x [
	^ (x mark: 1) <- foo: (x mark: 2) bar: (x mark: 3)
]

{ #category : #programs }
EventualSendSample >> special: x [
	x <- size.
	x <- at: 1.
	x <- value.
	x <- == nil.
	x <- isNil.
	^ x <- class
]

{ #category : #programs }
EventualSendSample >> unary: x [
	^ x <- foo
]
