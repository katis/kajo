"NEVER COMPILED OR RUN. A throwaway of experiments/module-try. The one measurement: a loop that names a class through a class variable (a Binding in the literals, read with value) against the same loop with the class in the literals. The rule it is read by is written in DESIGN.md before any run."
Class {
	#name : #TryNameCost,
	#superclass : #Object,
	#classVars : [
		'Held'
	]
}

{ #category : #measuring }
TryNameCost class >> hold: aClass [
	Held := aClass
]

{ #category : #measuring }
TryNameCost class >> report: n [
	"Five pairs of runs of n rounds, one after the other in turn: each line is the microseconds through the literal, then through the Binding."
	| out |
	self hold: OrderedCollection.
	out := WriteStream on: String new.
	5 timesRepeat: [ | a b t |
		t := Smalltalk microsecondClock.
		self throughLiteral: n.
		a := Smalltalk microsecondClock - t.
		t := Smalltalk microsecondClock.
		self throughBinding: n.
		b := Smalltalk microsecondClock - t.
		out nextPutAll: a printString; nextPutAll: ' '; nextPutAll: b printString; cr].
	^ out contents
]

{ #category : #measuring }
TryNameCost class >> throughBinding: n [
	| c |
	1 to: n do: [:i | c := Held].
	^ c
]

{ #category : #measuring }
TryNameCost class >> throughLiteral: n [
	| c |
	1 to: n do: [:i | c := OrderedCollection].
	^ c
]
