"A remote reference: it stands for an object on the other side of a connection. It takes eventual sends, remote <- message, each of which answers a promise at once, and a few plain messages of its own. A plain send of anything else is an error that says so, value, size, at:, at:put: and copy among them, which every other object answers: a call must be seen where it is written. Two references of one connection to one object are the same Remote.

release gives the object back. A Remote that the program forgot is released after a full collection has found it, which may be late: what it names there is held until then."
Class {
	#name : #Remote,
	#superclass : #Object,
	#instVars : [
		'connection',
		'hold'
	]
}

{ #category : #accessing }
Remote >> connection ^<RemoteConnection> [
	^ connection
]

{ #category : #accessing }
Remote >> hold [
	^ hold
]

{ #category : #accessing }
Remote >> number ^<Integer> [
	^ hold number
]

{ #category : #accessing }
Remote >> setConnection: aConnection hold: aHold [
	connection := aConnection.
	hold := aHold
]

{ #category : #eventual }
Remote >> eventualSend: aSymbol withArguments: anArray ^<Promise> [
	"What the arrow sends. Signals RemoteRefused, and sends nothing, when an argument does not pass."
	^ connection send: aSymbol arguments: anArray to: self
]

{ #category : #'not here' }
Remote >> at: index [
	^ self notHere: #at:
]

{ #category : #'not here' }
Remote >> at: index put: anObject [
	^ self notHere: #at:put:
]

{ #category : #'not here' }
Remote >> copy [
	^ self notHere: #copy
]

{ #category : #'not here' }
Remote >> doesNotUnderstand: aMessage [
	^ self notHere: aMessage selector
]

{ #category : #'not here' }
Remote >> notHere: aSymbol [
	^ self error: 'a Remote does not understand #' , aSymbol , ', since its object is on the other side: send it with the arrow, remote <- message'
]

{ #category : #'not here' }
Remote >> shallowCopy [
	"Two Remotes with one hold would be released with the first that is forgotten."
	^ self notHere: #shallowCopy
]

{ #category : #'not here' }
Remote >> size [
	^ self notHere: #size
]

{ #category : #'not here' }
Remote >> value [
	^ self notHere: #value
]

{ #category : #printing }
Remote >> printOn: aStream [
	aStream nextPutAll: 'a Remote('; print: self number; nextPut: $)
]

{ #category : #releasing }
Remote >> isBroken ^<Boolean> [
	"Released, or its connection has ended."
	^ hold isReleased or: [connection isClosed]
]

{ #category : #releasing }
Remote >> release ^<Self> [
	"Nobody here wants the object any more. A call that has left still has it. A later send to me is refused."
	connection release: hold
]

{ #category : #releasing }
Remote >> whenBroken: aBlock <[Exception, ^Dynamic]> ^<Self> [
	"Run aBlock with Disconnected when the connection ends, in a Process of its own; at once here when it has ended."
	connection whenBroken: aBlock
]

{ #category : #'instance creation' }
Remote class >> on: aConnection hold: aHold [
	^ self basicNew setConnection: aConnection hold: aHold; yourself
]
