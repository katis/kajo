"What a promise becomes in RemoteTest: it takes an eventual send itself, sends it on to its target, waits until that has begun, and cancels the task it runs in."
Class {
	#name : #RemoteRelay,
	#superclass : #Object,
	#instVars : [
		'target'
	]
}

{ #category : #accessing }
RemoteRelay >> to: aRemoteProbe [
	target := aRemoteProbe
]

{ #category : #eventual }
RemoteRelay >> eventualSend: aSymbol withArguments: anArray [
	| p |
	p := target eventualSend: aSymbol withArguments: anArray.
	target entered wait.
	GroupTask active promise cancel.
	^ p
]
