"The scheduler's protocol, class side: the VM schedules (module 3) and there is no instance (Smalltalk-80's global Processor is ProcessorScheduler here)."
Class {
	#name : #ProcessorScheduler,
	#superclass : #Object
}

{ #category : #accessing }
ProcessorScheduler class >> activeProcess [
	<primitive: 33>
	^ nil
]

{ #category : #accessing }
ProcessorScheduler class >> detachFromMain [
	<primitive: 32>
	^ nil
]

{ #category : #accessing }
ProcessorScheduler class >> primAllProcesses [
	"Every live Process (module 9b, the protocol's process.list), in an Array padded with nil."
	<primitive: 162>
	^ #()
]

{ #category : #accessing }
ProcessorScheduler class >> terminateActive [
	self activeProcess terminate
]

{ #category : #accessing }
ProcessorScheduler class >> userBackgroundPriority [
	^ 0
]

{ #category : #accessing }
ProcessorScheduler class >> userInterruptPriority [
	^ 2
]

{ #category : #accessing }
ProcessorScheduler class >> userSchedulingPriority [
	^ 1
]

{ #category : #accessing }
ProcessorScheduler class >> workerId [
	<primitive: 34>
	^ 0
]

{ #category : #accessing }
ProcessorScheduler class >> yield [
	<primitive: 21>
	^ nil
]

{ #category : #'main worker' }
ProcessorScheduler class >> onMainDo: aBlock [
	"Calling C, part 4d (docs/modules/ffi-main-thread.md, revision 1): aBlock's value, evaluated on the main worker, on the thread the host turns it on (a binding marked <mainThread> is called only there). A Process that is main-affine already just evaluates it; any other moves to the main worker for it and is any again when the block is left, by every way out (its value, an error that unwinds through it, a return out of it, a termination), through the ensure: block; an Error signalled in the block reaches the sender's handlers with the Process any again (a handler runs before the unwinding); a resumable one that is resumed moves back to the main worker before the block goes on. It keeps its priority: a normal-priority Process waits for a turn with budget left. In a host that turns no main worker (kajo run, kajo test) an Error at once, before any move."
	self activeProcess isMainAffine ifTrue: [^ aBlock value].
	self primToMain ifNil: [^ self error: 'this host turns no main worker (kajo run, kajo test): onMainDo: cannot run its block there'].
	^ [aBlock on: Error do: [:e | | v |
		self detachFromMain.
		v := e outer.
		self primToMain.
		e resume: v]] ensure: [self detachFromMain]
]

{ #category : #'main worker' }
ProcessorScheduler class >> primToMain [
	"Calling C, part 4d: the move to the main worker (primitive 27): answers the receiver there; fails, answering nil, in a host that turns no main worker."
	<primitive: 27>
	^ nil
]
