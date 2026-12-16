"A C type: nothing. Only a result: a binding declared ^<Void> answers nil."
Class {
	#name : #Void,
	#superclass : #Object
}

{ #category : #types }
Void class >> foreignGives [
	"What a C function declared to answer this type answers in Kajo (the type checker reads it): the names of its types, empty for none."
	^ #(Nil)
]

{ #category : #types }
Void class >> foreignTakes [
	"What a binding takes for an argument of this type (the type checker reads it): the names of its types, empty for none."
	^ #()
]
