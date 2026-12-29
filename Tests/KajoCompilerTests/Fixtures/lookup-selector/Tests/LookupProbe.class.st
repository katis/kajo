"What LookupSelectorTests asks (docs/modules/lookup-step.md): Behavior>>lookupSelector: against the scan written in Smalltalk that it was, over the whole image and over a class that changes between two asks."
Class {
	#name : #LookupProbe,
	#superclass : #Object,
	#classInstVars : [
		'asked',
		'differed',
		'sampleA',
		'sampleB',
		'replaced'
	]
}

{ #category : #comparing }
LookupProbe class >> asked [
	^ asked
]

{ #category : #comparing }
LookupProbe class >> askTimes: n [
	"Only asks: a method in the receiver's class, one of Object, none."
	1 to: n do: [:i |
		LookupProbe class lookupSelector: #asked.
		LookupProbe class lookupSelector: #yourself.
		LookupProbe class lookupSelector: #nobodyUnderstandsThis].
	^ n
]

{ #category : #comparing }
LookupProbe class >> compareEvery: stride [
	"Every behavior of the image asked for every selector that any behavior has, and for some that none has. What must come back is a table of the class's chain, the nearest class's method kept; every stride-th pair is asked of the scan too. Answers how many differ."
	| all selectors k table m |
	all := Smalltalk allBehaviors.
	selectors := IdentitySet new.
	all do: [:b | selectors addAll: b selectors].
	#(#nobodyUnderstandsThis #nobodyUnderstands:this: #<=><= #Object #x) do: [:s | selectors add: s].
	selectors := selectors asArray.
	asked := 0.
	differed := 0.
	k := 0.
	all do: [:b |
		table := self tableOf: b.
		selectors do: [:s |
			m := b lookupSelector: s.
			asked := asked + 1.
			m == (table at: s ifAbsent: [nil]) ifFalse: [differed := differed + 1].
			k := k + 1.
			k = stride ifTrue: [
				k := 0.
				m == (self scan: b for: s) ifFalse: [differed := differed + 1]]]].
	^ differed
]

{ #category : #comparing }
LookupProbe class >> scan: aBehavior for: aSymbol [
	"Behavior>>lookupSelector: as it was, and as its fallback is."
	| c |
	c := aBehavior.
	[c == nil] whileFalse: [
		(c compiledMethodAt: aSymbol ifAbsent: [nil]) ifNotNil: [:m | ^ m].
		c := c superclass].
	^ nil
]

{ #category : #comparing }
LookupProbe class >> tableOf: aBehavior [
	| table c d |
	table := IdentityDictionary new.
	c := aBehavior.
	[c == nil] whileFalse: [
		d := c methodDictionary.
		d == nil ifFalse: [
			1 to: d basicSize by: 2 do: [:i | | s |
				s := d slotAt: i.
				(s == nil or: [table includesKey: s]) ifFalse: [table at: s put: (d slotAt: i + 1)]]].
		c := c superclass].
	^ table
]

{ #category : #changing }
LookupProbe class >> changes [
	"A class changed and methods installed between two asks: 0, or the number of the first ask that answered another method than the class has. No temp holds a method: a class is not reshaped while a stack names one of its methods."
	self defineSample.
	(self sampleAnswers: nil) ifFalse: [^ 1].
	sampleA compile: 'lookupSample ^ 1'.
	(self sampleAnswers: sampleA >> #lookupSample) ifFalse: [^ 2].
	sampleB compile: 'lookupSample ^ 2'.
	(self sampleAnswers: sampleB >> #lookupSample) ifFalse: [^ 3].
	sampleB new lookupSample = 2 ifFalse: [^ 4].
	replaced := {sampleB >> #lookupSample}.
	sampleB compile: 'lookupSample ^ 3'.
	(replaced at: 1) == (sampleB >> #lookupSample) ifTrue: [^ 5].
	(self sampleAnswers: sampleB >> #lookupSample) ifFalse: [^ 6].
	replaced := nil.
	sampleB addInstVarName: 'more'.
	(self sampleAnswers: sampleB >> #lookupSample) ifFalse: [^ 7].
	sampleB removeSelector: #lookupSample.
	(self sampleAnswers: sampleA >> #lookupSample) ifFalse: [^ 8].
	sampleA addInstVarName: 'one'.
	(self sampleAnswers: sampleA >> #lookupSample) ifFalse: [^ 9].
	sampleB new lookupSample = 1 ifFalse: [^ 10].
	sampleA removeSelector: #lookupSample.
	(self sampleAnswers: nil) ifFalse: [^ 11].
	sampleB compile: 'lookupSample ^ 5'.
	Smalltalk removeClass: sampleB.
	(sampleB lookupSelector: #lookupSample) == (self scan: sampleB for: #lookupSample) ifFalse: [^ 12].
	(sampleB lookupSelector: #yourself) == (self scan: sampleB for: #yourself) ifFalse: [^ 13].
	^ 0
]

{ #category : #changing }
LookupProbe class >> defineSample [
	sampleA := Object subclass: #LookupSampleA instanceVariableNames: '' classVariableNames: '' package: 'Kernel' tag: 'Tests-Live'.
	sampleB := sampleA subclass: #LookupSampleB instanceVariableNames: '' classVariableNames: '' package: 'Kernel' tag: 'Tests-Live'.
	^ 0
]

{ #category : #sending }
LookupProbe class >> addShape [
	"The class asked is reshaped (every method made again) and given an instance variable its method answers."
	sampleB addInstVarName: 'more'.
	sampleB compile: 'lookupSample more := 3. ^ more'.
	^ 0
]

{ #category : #sending }
LookupProbe class >> freeSample [
	"The class asked removed and its index freed; answers the index."
	| index |
	index := sampleB classIndex.
	Smalltalk removeClass: sampleB.
	sampleB := nil.
	Smalltalk garbageCollect.
	^ index
]

{ #category : #sending }
LookupProbe class >> dropSample [
	sampleB removeSelector: #lookupSample.
	^ 0
]

{ #category : #sending }
LookupProbe class >> reuseSample [
	"A class of another superclass with a method of the same selector, asked from now on; answers its index."
	sampleB := Object subclass: #LookupSampleNew instanceVariableNames: '' classVariableNames: '' package: 'Kernel' tag: 'Tests-Live'.
	sampleB compile: 'lookupSample ^ 7'.
	^ sampleB classIndex
]

{ #category : #sending }
LookupProbe class >> sendSample [
	"One send of the changed selector: what the lookup cache of the worker it runs on finds."
	^ sampleB basicNew lookupSample
]

{ #category : #changing }
LookupProbe class >> installIn: which [
	"1 the superclass, 2 the class asked."
	(which = 1 ifTrue: [sampleA] ifFalse: [sampleB]) compile: 'lookupSample ^ ' , which printString.
	^ which
]

{ #category : #changing }
LookupProbe class >> sampleAnswers: aMethodOrNil [
	^ (sampleB lookupSelector: #lookupSample) == aMethodOrNil and: [(self scan: sampleB for: #lookupSample) == aMethodOrNil]
]

{ #category : #changing }
LookupProbe class >> whoseSample [
	"Whose method lookupSelector: answers: 0 none, 1 the superclass's, 2 the class's own."
	| m |
	m := sampleB lookupSelector: #lookupSample.
	m isNil ifTrue: [^ 0].
	^ m methodClass == sampleA ifTrue: [1] ifFalse: [2]
]
