"What a promise becomes in RemoteTest: it takes an eventual send itself, sends it on to its target, waits until that has begun, and does what the test gave it, still inside the send."
Class {
	#name : #RemoteRelay,
	#superclass : #Object,
	#instVars : [
		'target',
		'then'
	]
}

{ #category : #accessing }
RemoteRelay >> to: aRemoteProbe then: aBlock [
	target := aRemoteProbe.
	then := aBlock
]

{ #category : #eventual }
RemoteRelay >> eventualSend: aSymbol withArguments: anArray [
	| p |
	p := target eventualSend: aSymbol withArguments: anArray.
	target entered wait.
	then cull: p.
	^ p
]
