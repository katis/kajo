"A call of a C function that was not made: no such library or function, a value that does not fit its declared type, an address of another launch, a VM that calls no C. Nothing was called."
Class {
	#name : #ForeignError,
	#superclass : #Error,
	#instVars : [
		'function'
	]
}

{ #category : #accessing }
ForeignError >> function [
	^ function
]

{ #category : #accessing }
ForeignError >> function: aString [
	function := aString
]
