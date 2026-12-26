"An Error for TaskGroupTest: it notes in a queue that its copies share that it was reported, instead of writing on the Transcript."
Class {
	#name : #TaskGroupProbeError,
	#superclass : #Error,
	#instVars : [
		'reports'
	]
}

{ #category : #accessing }
TaskGroupProbeError >> reportUnhandled [
	reports nextPut: messageText
]

{ #category : #accessing }
TaskGroupProbeError >> reports: aSharedQueue [
	reports := aSharedQueue
]
