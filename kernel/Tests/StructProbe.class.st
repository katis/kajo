"The tests' bindings with structures (docs/modules/ffi-structures.md), of the C library: one by pointer, one as the result."
Class {
	#name : #StructProbe,
	#superclass : #Object
}

{ #category : #accessing }
StructProbe class >> library [
	<library: ''>
]

{ #category : #calls }
StructProbe class >> divide: n <Int32> by: d <Int32> ^<DivResult> [
	<cfunction: 'div'>
]

{ #category : #calls }
StructProbe class >> now: tv <Pointer[TimeVal]> zone: z <ExternalAddress> ^<Int32> [
	<cfunction: 'gettimeofday'>
]
