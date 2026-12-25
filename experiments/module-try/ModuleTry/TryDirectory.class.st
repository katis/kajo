"NEVER COMPILED OR RUN. A throwaway of experiments/module-try. A stand-in for the handle the design calls Directory, over today's file primitives, which reach only the sources directory the host opened the VM with (HOST-9). The primitives cannot list a directory, so the root is made with an index: for each path under the root, the names of its files. In the design the host hands the app its root; here a test makes it. The short form narrows the most: / answers a handle that only reads, and a handle that writes is asked for by name (the proposal's D11)."
Class {
	#name : #TryDirectory,
	#superclass : #Object,
	#instVars : [
		'path',
		'index',
		'writable'
	]
}

{ #category : #'instance creation' }
TryDirectory class >> root: aPath index: aDictionary [
	"The whole of aPath under the sources directory, for reading and writing. Only a test and the harness's own start should send this: in the design no code makes a root."
	^ self new setPath: aPath index: aDictionary writable: true
]

{ #category : #narrowing }
TryDirectory >> / aName [
	"The directory aName under this one, for reading only."
	^ TryDirectory new setPath: path , '/' , (self checked: aName) index: index writable: false
]

{ #category : #private }
TryDirectory >> checked: aName [
	"aName, if it names something directly under this directory: no path, no way up."
	(aName isString and: [aName isEmpty not]) ifFalse: [^ self error: 'a name is a String that is not empty'].
	((aName includesSubstring: '/') or: [(aName includesSubstring: '..') or: [aName includesSubstring: '\']])
		ifTrue: [^ self error: 'a name does not leave its directory: ' , aName].
	^ aName
]

{ #category : #reading }
TryDirectory >> entries [
	"The names of the files here."
	^ (index at: path ifAbsent: [#()]) copy
]

{ #category : #testing }
TryDirectory >> isWritable [
	^ writable
]

{ #category : #reading }
TryDirectory >> read: aName [
	"The text of the file aName here."
	^ (Smalltalk primReadFile: path , '/' , (self checked: aName))
		ifNil: [self error: 'cannot read ' , aName]
]

{ #category : #initialization }
TryDirectory >> setPath: aPath index: aDictionary writable: aBoolean [
	path := aPath.
	index := aDictionary.
	writable := aBoolean
]

{ #category : #narrowing }
TryDirectory >> writableAt: aName [
	"The directory aName under this one, for reading and writing. Only a handle that writes can hand that on."
	writable ifFalse: [^ self error: 'a handle that only reads cannot hand on writing'].
	^ TryDirectory new setPath: path , '/' , (self checked: aName) index: index writable: true
]

{ #category : #writing }
TryDirectory >> write: aName contents: aString [
	writable ifFalse: [^ self error: 'this handle only reads'].
	(Smalltalk primWriteFile: path , '/' , (self checked: aName) contents: aString) == true
		ifFalse: [^ self error: 'cannot write ' , aName]
]
