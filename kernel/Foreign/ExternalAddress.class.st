"An address in C memory, as a number with the stamp of the launch that made it (ADR 0017, 5). The VM refuses an address whose stamp is not this launch's, so an image saved with one loads and runs and its use is a ForeignError. nil stands for NULL: a C function that answers NULL answers nil. Calling C, part 2, part 6: an address knows its memory, the ExternalBytes it was made from (nil for one C gave); + keeps it and refuses to leave it, the VM refuses an address whose memory was freed or that lies outside it, a declared length is checked against the bytes left in it, and the address keeps its ExternalBytes alive, so the finalizer never runs under it."
Class {
	#name : #ExternalAddress,
	#superclass : #Object,
	#instVars : [
		'address',
		'stamp',
		'memory'
	]
}

{ #category : #accessing }
ExternalAddress >> address ^<Integer> [
	^ address
]

{ #category : #accessing }
ExternalAddress >> memory [
	"The ExternalBytes this address was made from, or nil."
	^ memory
]

{ #category : #accessing }
ExternalAddress >> stamp [
	^ stamp
]

{ #category : #arithmetic }
ExternalAddress >> + anInteger <Integer> ^<ExternalAddress> [
	"The address anInteger bytes further, of the same launch and the same memory. An address made from an ExternalBytes may not leave it: from its first byte to just past its last."
	| offset |
	anInteger isInteger ifFalse: [^ ForeignError new function: '+'; signal: 'an address moves by an Integer'].
	memory isNil ifFalse: [
		offset := address + anInteger - memory address.
		(offset >= 0 and: [offset <= memory size])
			ifFalse: [^ ForeignError new function: '+'; signal: 'an address outside its ExternalBytes (' , offset printString , ' of ' , memory size printString , ' bytes)']].
	^ ExternalAddress basicNew setAddress: address + anInteger stamp: stamp memory: memory
]

{ #category : #comparing }
ExternalAddress >> = other [
	^ (other isKindOf: ExternalAddress) and: [address = other address and: [stamp = other stamp]]
]

{ #category : #comparing }
ExternalAddress >> hash [
	^ address hash
]

{ #category : #converting }
ExternalAddress >> asExternalAddress ^<ExternalAddress> [
	^ ExternalAddress basicNew setAddress: address stamp: stamp memory: memory
]

{ #category : #initialization }
ExternalAddress >> setAddress: anInteger stamp: aStamp [
	address := anInteger.
	stamp := aStamp
]

{ #category : #initialization }
ExternalAddress >> setAddress: anInteger stamp: aStamp memory: anExternalBytes [
	address := anInteger.
	stamp := aStamp.
	memory := anExternalBytes
]

{ #category : #printing }
ExternalAddress >> printOn: aStream [
	aStream nextPutAll: self class name; nextPutAll: ' 0x'; nextPutAll: (address printString: 16)
]

{ #category : #types }
ExternalAddress class >> foreignGives [
	"Calling C: a C function declared to answer an address answers one, or nil for NULL (the type checker reads it)."
	^ #(ExternalAddress Nil)
]

{ #category : #types }
ExternalAddress class >> foreignTakes [
	"Calling C: an ExternalAddress of this launch, or nil for NULL, or a ByteSpan of an ExternalBytes (the type checker reads it)."
	^ #(ExternalAddress ByteSpan Nil)
]
