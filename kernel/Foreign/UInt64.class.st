"A C type: an unsigned 64-bit integer. Takes an Integer in its range and answers an Integer."
Class {
	#name : #UInt64,
	#superclass : #Object
}

{ #category : #types }
UInt64 class >> foreignGives [
	"What a C function declared to answer this type answers in Kajo (the type checker reads it): the names of its types, empty for none."
	^ #(Integer)
]

{ #category : #types }
UInt64 class >> foreignTakes [
	"What a binding takes for an argument of this type (the type checker reads it): the names of its types, empty for none."
	^ #(Integer)
]
