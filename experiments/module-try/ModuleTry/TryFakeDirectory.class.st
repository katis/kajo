"NEVER COMPILED OR RUN. A throwaway of experiments/module-try. A directory that is a Dictionary, with the protocol of TryDirectory that a module uses: the fake platform a test hands a module in place of the real one."
Class {
	#name : #TryFakeDirectory,
	#superclass : #Object,
	#instVars : [
		'files',
		'writable'
	]
}

{ #category : #'instance creation' }
TryFakeDirectory class >> files: aDictionary [
	"A directory for reading only, holding aDictionary's texts under its keys."
	^ self new setFiles: aDictionary writable: false
]

{ #category : #reading }
TryFakeDirectory >> entries [
	^ files keysSortedSafely
]

{ #category : #testing }
TryFakeDirectory >> isWritable [
	^ writable
]

{ #category : #reading }
TryFakeDirectory >> read: aName [
	^ files at: aName ifAbsent: [self error: 'cannot read ' , aName]
]

{ #category : #initialization }
TryFakeDirectory >> setFiles: aDictionary writable: aBoolean [
	files := aDictionary.
	writable := aBoolean
]

{ #category : #writing }
TryFakeDirectory >> write: aName contents: aString [
	writable ifFalse: [^ self error: 'this handle only reads'].
	files at: aName put: aString
]
