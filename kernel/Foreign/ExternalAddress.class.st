"An address in C memory, as a number with the stamp of the launch that made it (ADR 0017, 5). The VM refuses an address whose stamp is not this launch's, so an image saved with one loads and runs and its use is a ForeignError. nil stands for NULL: a C function that answers NULL answers nil."
Class {
	#name : #ExternalAddress,
	#superclass : #Object,
	#instVars : [
		'address',
		'stamp'
	]
}

{ #category : #accessing }
ExternalAddress >> address ^<Integer> [
	^ address
]

{ #category : #accessing }
ExternalAddress >> stamp [
	^ stamp
]

{ #category : #arithmetic }
ExternalAddress >> + anInteger <Integer> ^<ExternalAddress> [
	"The address anInteger bytes further, of the same launch."
	^ ExternalAddress basicNew setAddress: address + anInteger stamp: stamp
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
	^ ExternalAddress basicNew setAddress: address stamp: stamp
]

{ #category : #initialization }
ExternalAddress >> setAddress: anInteger stamp: aStamp [
	address := anInteger.
	stamp := aStamp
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
	"Calling C: an ExternalAddress of this launch, or nil for NULL (the type checker reads it)."
	^ #(ExternalAddress Nil)
]
