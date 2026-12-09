"The native tier's core, part 3: a ring of six methods that call each other (r0: calls r1: and r2:, r1: calls r2: and r3:, ...), which the program recompiles from their sources while other Processes run them; each answers fib n."
Class {
	#name : #ReplaceRing,
	#superclass : #Object,
	#category : #Bench
}

{ #category : #bench }
ReplaceRing >> r0: n [
	n < 2 ifTrue: [^ n].
	^ (self r1: n - 1) + (self r2: n - 2)
]

{ #category : #bench }
ReplaceRing >> r1: n [
	n < 2 ifTrue: [^ n].
	^ (self r2: n - 1) + (self r3: n - 2)
]

{ #category : #bench }
ReplaceRing >> r2: n [
	n < 2 ifTrue: [^ n].
	^ (self r3: n - 1) + (self r4: n - 2)
]

{ #category : #bench }
ReplaceRing >> r3: n [
	n < 2 ifTrue: [^ n].
	^ (self r4: n - 1) + (self r5: n - 2)
]

{ #category : #bench }
ReplaceRing >> r4: n [
	n < 2 ifTrue: [^ n].
	^ (self r5: n - 1) + (self r0: n - 2)
]

{ #category : #bench }
ReplaceRing >> r5: n [
	n < 2 ifTrue: [^ n].
	^ (self r0: n - 1) + (self r1: n - 2)
]
