"The object that the programs of RemoteProgramsTest send to."
Class {
	#name : #RemoteShop,
	#superclass : #RemoteObject,
	#instVars : [
		'items',
		'gate',
		'entered',
		'kept',
		'log'
	]
}

{ #category : #accessing }
RemoteShop >> entered [
	^ entered
]

{ #category : #accessing }
RemoteShop >> gate [
	^ gate
]

{ #category : #accessing }
RemoteShop >> log [
	^ log
]

{ #category : #accessing }
RemoteShop >> setUp [
	items := OrderedCollection new add: 1; add: 2; yourself.
	gate := Semaphore new.
	entered := Semaphore new.
	log := SharedQueue new
]

{ #category : #remote }
RemoteShop >> answerWith: other [
	<remote>
	^ (other <- count) value
]

{ #category : #remote }
RemoteShop >> ask: other [
	"Another object calls this one back."
	<remote>
	^ (other <- answerWith: self) value
]

{ #category : #remote }
RemoteShop >> count [
	<remote>
	^ items size
]

{ #category : #remote }
RemoteShop >> each: aBlock [
	<remote>
	^ items collect: [:x | (aBlock <- value: x) value]
]

{ #category : #remote }
RemoteShop >> keep: x [
	<remote>
	^ kept := x
]

{ #category : #remote }
RemoteShop >> kept [
	<remote>
	^ kept
]

{ #category : #remote }
RemoteShop >> meet: other [
	<remote>
	entered signal.
	gate wait.
	^ (other <- count) value
]

{ #category : #remote }
RemoteShop >> next [
	"Waits until there is one, as a long poll does, so it stands in no line."
	<remote: #noLine>
	gate wait.
	^ items removeFirst
]

{ #category : #remote }
RemoteShop >> nextInLine [
	"The same with the mark forgotten."
	<remote>
	gate wait.
	^ items removeFirst
]

{ #category : #remote }
RemoteShop >> put: x [
	<remote>
	items addLast: x.
	gate signal.
	^ x
]

{ #category : #remote }
RemoteShop >> save [
	<remote>
	entered signal.
	gate wait.
	log nextPut: #saved
]

{ #category : #remote }
RemoteShop >> warn [
	<remote>
	Warning signal: 'old'.
	^ #warned
]

{ #category : #'instance creation' }
RemoteShop class >> new [
	^ self basicNew setUp; yourself
]
