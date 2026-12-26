"The tests' structure for div: div_t, answered by value."
Class {
	#name : #DivResult,
	#superclass : #CStruct,
	#instVars : [
		'quotient <Int32>',
		'remainder <Int32>'
	]
}

{ #category : #accessing }
DivResult >> quotient ^<Integer> [
	^ quotient
]

{ #category : #accessing }
DivResult >> remainder ^<Integer> [
	^ remainder
]
