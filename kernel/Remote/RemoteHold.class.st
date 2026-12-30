"What one Remote holds of the other side's exports: the number, and how many times it came. It is the value of the Remote's Ephemeron, so it names the Remote weakly. Read and written inside the connection's lock."
Class {
	#name : #RemoteHold,
	#superclass : #Object,
	#instVars : [
		'number',
		'count',
		'released',
		'remote',
		'seen'
	]
}

{ #category : #accessing }
RemoteHold >> count [
	^ count
]

{ #category : #accessing }
RemoteHold >> count: anInteger [
	count := anInteger
]

{ #category : #accessing }
RemoteHold >> number [
	^ number
]

{ #category : #accessing }
RemoteHold >> remote [
	"nil once the Remote was collected."
	^ remote at: 1
]

{ #category : #accessing }
RemoteHold >> seen [
	"The count when the Ephemeron was made: a higher one at its end says that the Remote came again meanwhile."
	^ seen
]

{ #category : #accessing }
RemoteHold >> seen: anInteger [
	seen := anInteger
]

{ #category : #accessing }
RemoteHold >> setNumber: anInteger [
	number := anInteger.
	count := 0.
	released := false.
	remote := WeakArray new: 1
]

{ #category : #accessing }
RemoteHold >> setRemote: aRemote [
	remote at: 1 put: aRemote
]

{ #category : #releasing }
RemoteHold >> isReleased [
	^ released
]

{ #category : #releasing }
RemoteHold >> release [
	released := true
]
