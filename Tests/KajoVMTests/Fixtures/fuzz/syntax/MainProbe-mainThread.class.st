"Calling C, part 4d (docs/modules/ffi-main-thread.md): a binding marked <mainThread>, called only on the main worker, and one with <errno> beside it."
Class {
	#name : #MainProbe,
	#superclass : #Object
}

{ #category : #calls }
MainProbe class >> isMainThread ^<Int32> [
	<cfunction: 'pthread_main_np'>
	<mainThread>
]

{ #category : #calls }
MainProbe class >> close: fd <Int32> ^<Int32> [
	<mainThread>
	<cfunction: 'close'>
	<errno>
]

{ #category : #lib }
MainProbe class >> library [
	<library: ''>
]
