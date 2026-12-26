"Calling C, structures (docs/modules/ffi-structures.md): the layouts the image build and a live definition make, a new structure's fields, and two calls of the C library. Every value, refusal and race is the Swift tests' (ForeignStructureTests and beside it)."
Class {
	#name : #StructureTest,
	#superclass : #TestCase
}

{ #category : #running }
StructureTest >> define: aName fields: aString [
	^ Smalltalk readTonel: 'Class { #name : #' , aName , ', #superclass : #CStruct, #instVars : [ ' , aString , ' ] }'
]

{ #category : #running }
StructureTest >> tearDown [
	Smalltalk isReleaseImage ifTrue: [^ self].
	#(#StructureTestOuter #StructureTestInner) do: [:n | (Smalltalk classNamed: n) ifNotNil: [:c | Smalltalk removeClass: c]]
]

{ #category : #tests }
StructureTest >> testADefinitionMakesTheLayout [
	"Defined live: the outer one first, which is no structure until the class of its field is there; a retyped field and a class removed are seen by both."
	| outer inner |
	Smalltalk isReleaseImage ifTrue: [^ self].
	outer := self define: 'StructureTestOuter' fields: '''tag <Int8>'', ''in <StructureTestInner>'''.
	self assert: outer layout equals: 'StructureTestOuter is no C structure: the variable in has the type StructureTestInner, which is no field''s'.
	inner := self define: 'StructureTestInner' fields: '''x <Double>'', ''on <CBool>'''.
	self assert: inner layout equals: {#[12 10 15 13]}.
	self assert: outer layout equals: {#[12 1 12 10 15 13 13]. inner}.
	self define: 'StructureTestInner' fields: '''x <Float32>'', ''on <CBool>'''.
	self assert: outer layout equals: {#[12 1 12 9 15 13 13]. inner}.
	self define: 'StructureTestInner' fields: '''x <Float32>'', ''on'''.
	self assert: inner layout equals: 'StructureTestInner is no C structure: the variable on has no type'.
	self assert: outer layout isString.
	Smalltalk removeClass: inner.
	self assert: (outer layout includesSubstring: 'which is no field''s')
]

{ #category : #tests }
StructureTest >> testANewStructureIsZero [
	| tv |
	tv := TimeVal new.
	self assert: tv seconds equals: 0.
	self assert: tv microseconds equals: 0.
	self assert: TimeVal basicNew seconds isNil
]

{ #category : #tests }
StructureTest >> testTheBuildMakesTheLayouts [
	"In a release image too."
	self assert: TimeVal layout equals: {#[12 7 5 13]}.
	self assert: DivResult layout equals: {#[12 5 5 13]}.
	self assert: CStruct layout isNil
]

{ #category : #tests }
StructureTest >> testTheCLibrary [
	"gettimeofday by pointer and div's result by value, each on its first call and its second."
	| tv r |
	Foreign isAvailable ifFalse: [^ self].
	1 to: 2 do: [:i |
		tv := TimeVal new.
		self assert: (StructProbe now: tv zone: nil) equals: 0.
		self assert: tv seconds > 1700000000.
		self assert: (tv microseconds between: 0 and: 999999).
		r := StructProbe divide: -17 by: 5.
		self assert: r class equals: DivResult.
		self assert: r quotient equals: -3.
		self assert: r remainder equals: -2]
]
