"The connection has ended: what each promise of it that had no answer is broken with, and every later send over it."
Class {
	#name : #Disconnected,
	#superclass : #Error
}

{ #category : #accessing }
Disconnected >> messageText ^<String> [
	^ messageText ifNil: ['the connection has ended']
]
