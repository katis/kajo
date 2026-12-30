"Takes the messages of a RemoteQueue for RemoteTest, and notes whether two Processes ever took at once."
Class {
	#name : #RemoteQueueProbe,
	#superclass : #Object,
	#instVars : [
		'log',
		'inside',
		'overlaps'
	]
}

{ #category : #accessing }
RemoteQueueProbe >> log [
	^ log
]

{ #category : #accessing }
RemoteQueueProbe >> overlaps [
	^ overlaps
]

{ #category : #accessing }
RemoteQueueProbe >> setUp [
	log := OrderedCollection new.
	inside := false.
	overlaps := 0
]

{ #category : #accessing }
RemoteQueueProbe >> take: anObject [
	inside ifTrue: [overlaps := overlaps + 1].
	inside := true.
	log addLast: anObject.
	inside := false
]

{ #category : #'instance creation' }
RemoteQueueProbe class >> new [
	^ self basicNew setUp; yourself
]
