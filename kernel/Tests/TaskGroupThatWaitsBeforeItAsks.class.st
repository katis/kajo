"A broken variant for TaskGroupTest: the exit of run: asks one task and waits for it, then the next."
Class {
	#name : #TaskGroupThatWaitsBeforeItAsks,
	#superclass : #TaskGroup
}

{ #category : #'running a block' }
TaskGroupThatWaitsBeforeItAsks >> close [
	signal critical: [closed := true].
	tasks copy do: [:t |
		signal critical: [t ask].
		self waitUntil: [t hasEnded]].
	super close
]
