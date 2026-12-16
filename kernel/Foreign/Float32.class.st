"A C type: a 32-bit float. Takes a Float (rounded to 32 bits) or an Integer that converts exactly, and answers a Float."
Class {
	#name : #Float32,
	#superclass : #Object
}

{ #category : #types }
Float32 class >> foreignGives [
	"What a C function declared to answer this type answers in Kajo (the type checker reads it): the names of its types, empty for none."
	^ #(Float)
]

{ #category : #types }
Float32 class >> foreignTakes [
	"What a binding takes for an argument of this type (the type checker reads it): the names of its types, empty for none."
	^ #(Number)
]
