"A C type: a pointer to bytes C may change. Takes a ByteArray that is not read-only, copied in before the call and back after it. Not a result."
Class {
	#name : #InOutBytes,
	#superclass : #Object
}

{ #category : #types }
InOutBytes class >> foreignGives [
	"What a C function declared to answer this type answers in Kajo (the type checker reads it): the names of its types, empty for none."
	^ #()
]

{ #category : #types }
InOutBytes class >> foreignTakes [
	"What a binding takes for an argument of this type (the type checker reads it): the names of its types, empty for none."
	^ #(ByteArray ByteSpan)
]
