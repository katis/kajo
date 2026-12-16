"A C type: an unsigned 16-bit integer. Takes an Integer in its range and answers an Integer."
Class {
	#name : #UInt16,
	#superclass : #Object
}

{ #category : #types }
UInt16 class >> foreignGives [
	"What a C function declared to answer this type answers in Kajo (the type checker reads it): the names of its types, empty for none."
	^ #(Integer)
]

{ #category : #types }
UInt16 class >> foreignTakes [
	"What a binding takes for an argument of this type (the type checker reads it): the names of its types, empty for none."
	^ #(Integer)
]
