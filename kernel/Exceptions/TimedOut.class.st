"Signalled to who gave a time limit when the time has passed: Promise>>valueWithin:, TaskGroup class>>run:within:."
Class {
	#name : #TimedOut,
	#superclass : #Error,
	#instVars : [
		'milliseconds'
	]
}

{ #category : #accessing }
TimedOut >> after: anInteger [
	milliseconds := anInteger
]

{ #category : #accessing }
TimedOut >> messageText ^<String> [
	^ messageText ifNil: ['not done after ' , milliseconds printString , ' ms']
]

{ #category : #accessing }
TimedOut >> milliseconds ^<Integer | Nil> [
	"The limit that passed."
	^ milliseconds
]
