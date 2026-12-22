"Calling C, part 4d (docs/modules/ffi-main-thread.md): a binding of the process's own C library marked <mainThread>, for ForeignTest: called only on the main worker."
Class {
	#name : #MainThreadProbe,
	#superclass : #Object
}

{ #category : #calls }
MainThreadProbe class >> pid ^<Int32> [
	<cfunction: 'getpid'>
	<mainThread>
]

{ #category : #lib }
MainThreadProbe class >> library [
	<library: ''>
]
