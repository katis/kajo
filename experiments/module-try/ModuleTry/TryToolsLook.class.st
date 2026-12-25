"A throwaway of experiments/module-try. What the browser shows of a made module, read from its model with no window: a BrowserModel whose client is a FakeDevClient that answers each request with a DevSession of this image, the object that answers a target's requests."
Class {
	#name : #TryToolsLook,
	#superclass : #Object
}

{ #category : #private }
TryToolsLook class >> answer: aKind with: args from: aSession [
	aKind = 'package.list' ifTrue: [^ aSession packageList].
	aKind = 'class.hierarchy' ifTrue: [^ aSession classHierarchy].
	aKind = 'class.definition' ifTrue: [^ aSession classDefinition: (args at: 'className')].
	aKind = 'class.selectors' ifTrue: [^ aSession classSelectors: (args at: 'className') side: (args at: 'side')].
	aKind = 'method.source' ifTrue: [^ aSession methodSource: (args at: 'className') selector: (args at: 'selector') side: (args at: 'side')].
	aKind = 'method.implementors' ifTrue: [^ aSession methodImplementors: (args at: 'selector')].
	aKind = 'method.compile' ifTrue: [
		^ aSession methodCompile: (args at: 'className') source: (args at: 'source') category: (args at: 'category') side: (args at: 'side')].
	^ self error: 'unknown request ' , aKind , ': the look does not answer it'
]

{ #category : #private }
TryToolsLook class >> show: aTitle text: aString [
	Transcript show: '--- ' , aTitle; cr; show: aString; cr
]

{ #category : #looking }
TryToolsLook class >> report: n [
	"What the browser shows after n makings of NotesAgent."
	| test source made session client browser |
	test := ModuleTryTest new.
	source := test notesAgent.
	made := (1 to: n) collect: [:i | TryModuleLoader make: source with: (test handedWith: (test fakeNotes: Dictionary new))].
	session := DevSession conn: 1 client: 'developer' package: 'ModuleTry'.
	client := FakeDevClient on: [:kind :args | self answer: kind with: args from: session].
	browser := BrowserModel new client: client; yourself.
	browser refresh.
	browser selectPackage: 'ModuleTry'.
	self show: 'the class tree of the package ModuleTry ({id. parent. title})' text: browser classTree printString.
	browser selectClass: 'NotesAgent1Note'.
	self show: 'NotesAgent1Note, its definition' text: browser source.
	self show: 'NotesAgent1Note, instance side selectors' text: browser selectors printString.
	browser selectClass: 'NotesAgent1Base'.
	self show: 'NotesAgent1Base, its definition' text: browser source.
	browser selectClass: 'NotesAgent1Summarizer'.
	browser selectSelector: 'noteNamed:'.
	self show: 'the status line and the source of noteNamed:' text: browser status , ' | ' , browser source.
	self show: 'implementors of summary' text: ((session methodImplementors: 'summary') collect: [:e | Json write: e]) asArray printString.
	self show: 'the file the class would be written to' text: ((session classTonel: 'NotesAgent1Note') at: 'path') printString.
	browser accept: 'noteNamed: aName
	^ Transcript'.
	self show: 'accepting a noteNamed: that names Transcript, which the module was not handed' text: browser status.
	^ made size
]
