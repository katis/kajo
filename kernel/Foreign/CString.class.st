"A C type: a NUL-terminated string. Takes a String with no NUL inside, or nil for NULL, copied in; answers a String copied out (bytes that are not UTF-8 repaired with U+FFFD), or nil for NULL."
Class {
	#name : #CString,
	#superclass : #Object
}

{ #category : #types }
CString class >> foreignGives [
	"What a C function declared to answer this type answers in Kajo (the type checker reads it): the names of its types, empty for none."
	^ #(String Nil)
]

{ #category : #types }
CString class >> foreignTakes [
	"What a binding takes for an argument of this type (the type checker reads it): the names of its types, empty for none."
	^ #(String Nil)
]
