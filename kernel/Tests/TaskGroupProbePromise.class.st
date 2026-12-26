"A subclass of Promise for TaskGroupTest: it hears of its own end with whenOver:."
Class {
	#name : #TaskGroupProbePromise,
	#superclass : #Promise,
	#instVars : [
		'heard'
	]
}

{ #category : #accessing }
TaskGroupProbePromise >> tell: aSharedQueue [
	heard := aSharedQueue.
	self whenOver: [:p | heard nextPut: p]
]
