"What EventualSendTest sends to (docs/modules/eventual-send.md): it takes an eventual send as whatever takes one later will, by eventualSend:withArguments:, and writes down who was sent what. It answers another recorder with the same log, named after the send. The ordinary messages of the programs are written down too, and mark:, which shows the order of evaluation."
Class {
	#name : #EventualRecorder,
	#superclass : #Object,
	#instVars : [
		'name',
		'log',
		'arguments'
	]
}

{ #category : #accessing }
EventualRecorder >> arguments [
	"Each eventual send's Array, in order."
	^ arguments
]

{ #category : #accessing }
EventualRecorder >> log [
	^ log
]

{ #category : #accessing }
EventualRecorder >> mark: anInteger [
	log add: 'mark ' , anInteger printString
]

{ #category : #accessing }
EventualRecorder >> name [
	^ name
]

{ #category : #accessing }
EventualRecorder >> note: aSelector with: anArray [
	| s |
	s := WriteStream on: String new.
	s nextPutAll: name; nextPutAll: ' '; nextPutAll: aSelector.
	anArray do: [:x |
		s nextPutAll: ' '.
		s nextPutAll: ((x isKindOf: EventualRecorder) ifTrue: [x name] ifFalse: [x isBlock ifTrue: ['[]'] ifFalse: [x printString]])].
	log add: s contents
]

{ #category : #accessing }
EventualRecorder >> setName: aString log: aCollection arguments: anotherCollection [
	name := aString.
	log := aCollection.
	arguments := anotherCollection
]

{ #category : #eventual }
EventualRecorder >> eventualSend: aSelector withArguments: anArray [
	arguments add: anArray.
	self note: aSelector with: anArray.
	^ EventualRecorder new setName: '(' , log last , ')' log: log arguments: arguments
]

{ #category : #ordinary }
EventualRecorder >> , anObject [
	self note: #, with: {anObject}
]

{ #category : #ordinary }
EventualRecorder >> < anObject [
	self note: #< with: {anObject}
]

{ #category : #ordinary }
EventualRecorder >> with: anObject [
	self note: #with: with: {anObject}
]

{ #category : #'instance creation' }
EventualRecorder class >> named: aString [
	^ self new setName: aString log: OrderedCollection new arguments: OrderedCollection new
]
