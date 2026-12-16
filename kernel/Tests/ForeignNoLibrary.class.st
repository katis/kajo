"A binding of a library that does not exist (ForeignTest)."
Class {
	#name : #ForeignNoLibrary,
	#superclass : #Object
}

{ #category : #accessing }
ForeignNoLibrary class >> library [
	<library: 'kajo-no-such-library'>
]

{ #category : #calls }
ForeignNoLibrary class >> f ^<Void> [
	<cfunction: 'f'>
]
