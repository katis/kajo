"NEVER COMPILED OR RUN. A class of the module NotesAgent (experiments/module-try): data for the try's loader. It reads every file of the directory it was handed as Notes and answers one line for each. Notes, OrderedCollection, WriteStream, String and Error are the module's imports; Note is the module's own class. It names nothing else."
Class {
	#name : #Summarizer,
	#superclass : #Object
}

{ #category : #summarizing }
Summarizer >> firstLineOf: aString [
	| lines |
	lines := aString lines.
	^ lines isEmpty ifTrue: [''] ifFalse: [lines first]
]

{ #category : #summarizing }
Summarizer >> noteNamed: aName [
	| text |
	text := [Notes read: aName]
		on: Error
		do: [:e | ^ Note name: aName firstLine: '(could not be read)'].
	^ Note name: aName firstLine: (self firstLineOf: text)
]

{ #category : #summarizing, #visibility : #public }
Summarizer >> summary [
	| found out |
	found := OrderedCollection new.
	Notes entries do: [:each | found add: (self noteNamed: each)].
	out := WriteStream on: String new.
	found do: [:note |
		out nextPutAll: note name; nextPutAll: ': '.
		out nextPutAll: note firstLine; cr].
	^ out contents
]
