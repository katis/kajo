"Calling C, part 4c (docs/modules/ffi-views-errno.md): a part of a byte object for a call, the object, a start from 1 and a size. A binding takes a ByteSpan where it takes the object: over a ByteArray, a String or a Symbol where it declares ByteArray, over a ByteArray where it declares InOutBytes (C writes only the part, and only the part goes back), over an ExternalBytes where it declares ExternalAddress (the address of the part, a declared length checked against the size). C gets the address of the part's first byte. The VM reads the three slots once before a call and checks them itself; the checks here are a convenience, and the object is held by the VM for the call, so a store into a span during a call changes nothing of it. A span is of exactly this class."
Class {
	#name : #ByteSpan,
	#superclass : #Object,
	#instVars : [
		'bytes',
		'start',
		'size'
	]
}

{ #category : #accessing }
ByteSpan >> at: i <Integer> ^<Integer> [
	(i isInteger and: [i >= 1 and: [i <= size]]) ifFalse: [^ self error: 'index ' , i printString , ' outside a span of ' , size printString].
	^ (bytes isKindOf: String) ifTrue: [bytes byteAt: start + i - 1] ifFalse: [bytes at: start + i - 1]
]

{ #category : #accessing }
ByteSpan >> bytes [
	"The object the span is a part of."
	^ bytes
]

{ #category : #accessing }
ByteSpan >> size ^<Integer> [
	^ size
]

{ #category : #accessing }
ByteSpan >> start ^<Integer> [
	"The index of the part's first byte in its object, from 1."
	^ start
]

{ #category : #accessing }
ByteSpan >> stop ^<Integer> [
	"The index of the part's last byte (start - 1 when it is empty)."
	^ start + size - 1
]

{ #category : #converting }
ByteSpan >> asByteArray ^<ByteArray> [
	"A ByteArray of the part's bytes, copied."
	| out |
	out := ByteArray new: size.
	1 to: size do: [:i | out at: i put: (self at: i)].
	^ out
]

{ #category : #initialization }
ByteSpan >> setBytes: anObject start: anInteger size: aSize [
	bytes := anObject.
	start := anInteger.
	size := aSize
]

{ #category : #printing }
ByteSpan >> printOn: aStream [
	aStream nextPutAll: 'a ByteSpan ('; print: start; nextPutAll: ' to: '; print: self stop; nextPutAll: ' of a '; nextPutAll: bytes class name; nextPutAll: ')'
]

{ #category : #'instance creation' }
ByteSpan class >> on: anObject from: start <Integer> size: size <Integer> ^<ByteSpan> [
	"The part of anObject (a ByteArray, a String, a Symbol or an ExternalBytes) of size bytes from start (from 1)."
	| n |
	((anObject isKindOf: ByteArray) or: [(anObject isKindOf: String) or: [anObject isKindOf: ExternalBytes]])
		ifFalse: [^ self error: 'a ByteSpan is a part of a ByteArray, a String or an ExternalBytes'].
	(start isInteger and: [size isInteger]) ifFalse: [^ self error: 'a ByteSpan''s start and size are Integers'].
	n := (anObject isKindOf: String) ifTrue: [anObject byteSize] ifFalse: [anObject size].
	(start >= 1 and: [size >= 0 and: [start - 1 + size <= n]])
		ifFalse: [^ self error: 'a ByteSpan from ' , start printString , ' of ' , size printString , ' bytes is outside ' , n printString , ' bytes'].
	^ self basicNew setBytes: anObject start: start size: size
]

{ #category : #'instance creation' }
ByteSpan class >> on: anObject from: start <Integer> to: stop <Integer> ^<ByteSpan> [
	^ self on: anObject from: start size: stop - start + 1
]

{ #category : #types }
ByteSpan class >> foreignGives [
	"Calling C: not a result (the type checker reads it)."
	^ #()
]

{ #category : #types }
ByteSpan class >> foreignTakes [
	"Calling C: not a C type of its own; ByteArray, InOutBytes and ExternalAddress take a span (the type checker reads it)."
	^ #()
]
