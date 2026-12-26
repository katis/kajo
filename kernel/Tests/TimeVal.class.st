"The tests' structure for gettimeofday (docs/modules/ffi-structures.md): struct timeval as Apple's systems declare it. Linux's second field is 8 bytes; the size is the same and the value small, so its low half is read here."
Class {
	#name : #TimeVal,
	#superclass : #CStruct,
	#instVars : [
		'seconds <Int64>',
		'microseconds <Int32>'
	]
}

{ #category : #accessing }
TimeVal >> microseconds ^<Integer> [
	^ microseconds
]

{ #category : #accessing }
TimeVal >> seconds ^<Integer> [
	^ seconds
]
