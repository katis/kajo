"A class of the module NotesAgent (experiments/module-try). It is data for the try's loader, not a class of any package: the loader reads this text and defines the class under a name of its own. One note: a file's name and its first line."
Class {
	#name : #Note,
	#superclass : #Object,
	#instVars : [
		'name',
		'firstLine'
	]
}

{ #category : #'instance creation', #visibility : #public }
Note class >> name: aString firstLine: aLine [
	"The #visibility key is the design's guess at how a method says it is public. The kernel's Tonel reader reads it and ignores it, as every key it does not know. The try does not act on it."
	^ self new setName: aString firstLine: aLine
]

{ #category : #accessing, #visibility : #public }
Note >> firstLine [
	^ firstLine
]

{ #category : #accessing, #visibility : #public }
Note >> name [
	^ name
]

{ #category : #initialization }
Note >> setName: aString firstLine: aLine [
	name := aString.
	firstLine := aLine
]
