"Signalled by Promise>>value when the promise was cancelled: there is no value, and nothing failed. The task that was cancelled sees no error."
Class {
	#name : #TaskCancelled,
	#superclass : #Error
}

{ #category : #accessing }
TaskCancelled >> messageText ^<String> [
	^ messageText ifNil: ['the promise was cancelled']
]
