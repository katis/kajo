"Calling C, part 4c (docs/modules/ffi-views-errno.md): bindings of the process's own C library for ForeignTest's errno tests, one marked <errno> and one not."
Class {
	#name : #ErrnoProbe,
	#superclass : #Object
}

{ #category : #calls }
ErrnoProbe class >> close: fd <Int32> ^<Int32> [
	<cfunction: 'close'>
	<errno>
]

{ #category : #calls }
ErrnoProbe class >> closePlain: fd <Int32> ^<Int32> [
	<cfunction: 'close'>
]

{ #category : #lib }
ErrnoProbe class >> library [
	<library: ''>
]
