"The tests of experiments/module-try. They need the module's class files as text: start the test with the sources directory set to experiments/module-try/modules (DESIGN.md says how), or the first assertion of each test says so."
Class {
	#name : #ModuleTryTest,
	#superclass : #TestCase,
	#instVars : [
		'made'
	]
}

{ #category : #running }
ModuleTryTest >> setUp [
	made := OrderedCollection new
]

{ #category : #running }
ModuleTryTest >> tearDown [
	made do: [:each | each unload]
]

{ #category : #private }
ModuleTryTest >> fakeNotes: aDictionary [
	^ TryFakeDirectory files: aDictionary
]

{ #category : #private }
ModuleTryTest >> handedWith: aDirectory [
	^ Dictionary new
		at: 'Notes' put: aDirectory;
		at: 'OrderedCollection' put: OrderedCollection;
		at: 'WriteStream' put: WriteStream;
		at: 'String' put: String;
		at: 'Error' put: Error;
		yourself
]

{ #category : #private }
ModuleTryTest >> make: aSource notes: aDirectory [
	^ made add: (TryModuleLoader make: aSource with: (self handedWith: aDirectory))
]

{ #category : #private }
ModuleTryTest >> notesAgent [
	^ self notesAgentWith: #()
]

{ #category : #private }
ModuleTryTest >> notesAgentWith: moreTexts [
	| texts |
	texts := #('NotesAgent/Note.class.st' 'NotesAgent/Summarizer.class.st') collect: [:path |
		(Smalltalk primReadFile: path)
			ifNil: [self fail: 'cannot read ' , path , ': start the test with the sources directory experiments/module-try/modules']].
	^ TryModuleSource
		named: 'NotesAgent'
		imports: #('Notes' 'OrderedCollection' 'WriteStream' 'String' 'Error')
		classTexts: texts , moreTexts
]

{ #category : #private }
ModuleTryTest >> refusalOf: aBlock is: aString [
	"aBlock signals an Error with this text: a refusal for another reason is not the one the test is about."
	| text |
	text := [aBlock value. 'nothing was refused'] on: Error do: [:e | e return: e messageText].
	self assert: text equals: aString
]

{ #category : #tests }
ModuleTryTest >> testAModuleSummarizesWhatItWasHanded [
	| module files expected |
	files := Dictionary new.
	files at: 'a.txt' put: 'first of a' , (String with: (Character value: 10)) , 'second of a'; at: 'b.txt' put: 'only of b'.
	module := self make: self notesAgent notes: (self fakeNotes: files).
	expected := WriteStream on: String new.
	expected nextPutAll: 'a.txt: first of a'; cr; nextPutAll: 'b.txt: only of b'; cr.
	self assert: (module at: 'Summarizer') new summary equals: expected contents
]

{ #category : #tests }
ModuleTryTest >> testAnImportThatWasNotHandedIsRefused [
	| handed |
	handed := Dictionary new.
	handed at: 'Notes' put: (self fakeNotes: Dictionary new).
	self refusalOf: [TryModuleLoader make: self notesAgent with: handed] is: 'NotesAgent imports OrderedCollection and was not handed it'
]

{ #category : #tests }
ModuleTryTest >> testANameTheModuleWasNotHandedIsRefused [
	"A class of the module that names Transcript, which is no import: the loader reads the method's literals and refuses the class it finds there. In the design the make primitive refuses it."
	| stray files |
	stray := 'Class {
	#name : #Stray,
	#superclass : #Object
}

{ #category : #x }
Stray >> tell [
	Transcript show: 1 printString
]
'.
	files := Dictionary new.
	self refusalOf: [self make: (self notesAgentWith: (Array with: stray)) notes: (self fakeNotes: files)] is: 'NotesAgent1Stray>>tell names Transcript, which the module was not handed'.
	self deny: (Smalltalk includesKey: #NotesAgent1Base)
]

{ #category : #tests }
ModuleTryTest >> testTheStandInDirectoryNarrows [
	| root notes |
	root := TryDirectory root: 'NotesAgent' index: Dictionary new.
	notes := root / 'sub'.
	self deny: notes isWritable.
	self should: [notes write: 'x.txt' contents: 'x'] raise: Error.
	self should: [notes writableAt: 'deeper'] raise: Error.
	self should: [notes read: '../Note.class.st'] raise: Error.
	self should: [root / '..'] raise: Error.
	self assert: (root writableAt: 'sub') isWritable
]

{ #category : #tests }
ModuleTryTest >> testTwoMakingsShareNothing [
	| one two a b |
	a := Dictionary new.
	a at: 'a.txt' put: 'from one'.
	b := Dictionary new.
	b at: 'a.txt' put: 'from two'.
	one := self make: self notesAgent notes: (self fakeNotes: a).
	two := self make: self notesAgent notes: (self fakeNotes: b).
	self deny: (one at: 'Summarizer') == (two at: 'Summarizer').
	self deny: (one at: 'Note') == (two at: 'Note').
	self assert: ((one at: 'Summarizer') new summary includesSubstring: 'from one').
	self assert: ((two at: 'Summarizer') new summary includesSubstring: 'from two').
	self assert: ((one at: 'Summarizer') new summary includesSubstring: 'from one')
]
