Extension {
	#name : #UndefinedObject
}

{ #category : #'module try' }
UndefinedObject >> run: worker of: workers [
	"What kajo run starts in the measuring image. The file 'measure.txt' of the sources directory names the row: a selector of TryNameCost and its rounds, or making, count or look and how many makings."
	| words n |
	words := (Smalltalk primReadFile: 'measure.txt') substrings.
	n := (words at: 2) asInteger.
	words first = 'making' ifTrue: [^ TryMakingCost report: n].
	words first = 'count' ifTrue: [^ TryMakingCost count: n].
	words first = 'look' ifTrue: [^ TryToolsLook report: n].
	Transcript show: (TryNameCost perform: (words first , ':') asSymbol with: n); cr.
	^ n
]
