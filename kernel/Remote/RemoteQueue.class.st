"The messages of one direction, in order. Any number of Processes put them; one Process at a time takes them, and there is one only while there are messages. So a connection where nothing is under way has no Process, and keeps no run from ending."
Class {
	#name : #RemoteQueue,
	#superclass : #Object,
	#instVars : [
		'lock',
		'items',
		'reading',
		'taker'
	]
}

{ #category : #accessing }
RemoteQueue >> nextPut: aMessage [
	"Inside an exit block of the sender: a message that is in has a reader."
	lock critical: [
		items addLast: aMessage.
		reading ifFalse: [
			reading := true.
			[self read] forkAt: ProcessorScheduler userSchedulingPriority]]
]

{ #category : #accessing }
RemoteQueue >> setTaker: aConnection [
	taker := aConnection.
	lock := Mutex new.
	items := OrderedCollection new.
	reading := false
]

{ #category : #private }
RemoteQueue >> read [
	"All there is at once, until there is none. That there is none is read inside the lock and kept: the empty collection stays where the next message is put."
	| all |
	[lock critical: [
		items isEmpty
			ifTrue: [all := nil. reading := false]
			ifFalse: [all := items. items := OrderedCollection new]].
	all isNil] whileFalse: [all do: [:m | taker take: m]]
]

{ #category : #'instance creation' }
RemoteQueue class >> for: aConnection [
	^ self basicNew setTaker: aConnection; yourself
]
