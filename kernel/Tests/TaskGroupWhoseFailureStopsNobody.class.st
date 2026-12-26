"A broken variant for TaskGroupTest: the first error of a run: is recorded and the other tasks are not asked to stop."
Class {
	#name : #TaskGroupWhoseFailureStopsNobody,
	#superclass : #TaskGroup
}

{ #category : #errors }
TaskGroupWhoseFailureStopsNobody >> record: anError [
	(independent or: [closed]) ifTrue: [^ false].
	first := anError.
	closed := true.
	^ true
]
