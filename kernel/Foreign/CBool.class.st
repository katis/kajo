"A C type: a C bool. Takes true or false and answers true or false."
Class {
	#name : #CBool,
	#superclass : #Object
}

{ #category : #types }
CBool class >> foreignGives [
	"What a C function declared to answer this type answers in Kajo (the type checker reads it): the names of its types, empty for none."
	^ #(Boolean)
]

{ #category : #types }
CBool class >> foreignTakes [
	"What a binding takes for an argument of this type (the type checker reads it): the names of its types, empty for none."
	^ #(Boolean)
]
