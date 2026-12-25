"A throwaway of experiments/module-try. What a making costs: the time of make:with: for NotesAgent, one making after another, and an image saved before the first and after each (every one after a full collection), so that the files' sizes give what the heap grew by. The bytes of the objects themselves are counted in the image, class by class, before the first making and after each."
Class {
	#name : #TryMakingCost,
	#superclass : #Object
}

{ #category : #measuring }
TryMakingCost class >> objectBytes [
	"The bytes of every object in old space, a header word and its slots each, garbage collected first."
	| total |
	Smalltalk garbageCollect.
	total := 0.
	Smalltalk allBehaviors do: [:c | | kind |
		kind := ClassBuilder kindOf: c.
		(#(#fixed #ephemeron) includes: kind)
			ifTrue: [total := total + (c instanceCount * (c instSize + 1) * 8)]
			ifFalse: [
				c allInstances do: [:x | | slots |
					slots := kind == #bytes ifTrue: [x basicSize + 7 // 8] ifFalse: [x basicSize].
					total := total + ((slots + c instSize + 1) * 8)]]].
	^ total
]

{ #category : #measuring }
TryMakingCost class >> count: n [
	"n makings, all kept: a line for each with the bytes of objects it added; making 0 is the control, nothing made between two counts."
	| source handed made bytes now |
	source := ModuleTryTest new notesAgent.
	handed := self handed.
	made := OrderedCollection new.
	self objectBytes.
	bytes := self objectBytes.
	0 to: n do: [:i |
		i > 0 ifTrue: [made add: (TryModuleLoader make: source with: handed)].
		now := self objectBytes.
		Transcript show: 'making ' , i printString , ' objects ' , (now - bytes) printString; cr.
		bytes := now].
	^ made size
]

{ #category : #measuring }
TryMakingCost class >> report: n [
	"n makings, all kept: a line for each with its number and its microseconds. The images are making-before and making-0 (none made) to making-n in the host's save folder."
	| source handed made t us |
	source := ModuleTryTest new notesAgent.
	handed := self handed.
	made := OrderedCollection new.
	"Twice before the first making: what a save adds alone is the control."
	self save: 'before'.
	self save: 0.
	1 to: n do: [:i |
		t := Smalltalk microsecondClock.
		made add: (TryModuleLoader make: source with: handed).
		us := Smalltalk microsecondClock - t.
		self save: i.
		Transcript show: 'making ' , i printString , ' us ' , us printString; cr].
	^ made size
]

{ #category : #private }
TryMakingCost class >> handed [
	| test |
	test := ModuleTryTest new.
	^ test handedWith: (test fakeNotes: Dictionary new)
]

{ #category : #private }
TryMakingCost class >> save: aName [
	Smalltalk garbageCollect.
	Smalltalk snapshot: 'making-' , aName displayString
]
