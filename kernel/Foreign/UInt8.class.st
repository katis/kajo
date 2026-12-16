"A C type: an unsigned 8-bit integer. Takes an Integer in its range and answers an Integer."
Class {
	#name : #UInt8,
	#superclass : #Object
}

{ #category : #types }
UInt8 class >> foreignGives [
	"What a C function declared to answer this type answers in Kajo (the type checker reads it): the names of its types, empty for none."
	^ #(Integer)
]

{ #category : #types }
UInt8 class >> foreignTakes [
	"What a binding takes for an argument of this type (the type checker reads it): the names of its types, empty for none."
	^ #(Integer)
]
