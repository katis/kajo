"A broken variant for TaskGroupTest: the exit of run: asks one task and waits for it, then the next."
Class {
	#name : #TaskGroupThatWaitsBeforeItAsks,
	#superclass : #TaskGroup
}

{ #category : #'running a block' }
TaskGroupThatWaitsBeforeItAsks >> close [
	| all |
	all := OrderedCollection new.
	signal critical: [
		closed := true.
		self tasksDo: [:t | all addFirst: t]].
	all do: [:t |
		signal critical: [t ask].
		self waitUntil: [t hasEnded]].
	super close
]
