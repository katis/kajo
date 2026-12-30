"Says that it is what passes by copy, for RemoteTest."
Class {
	#name : #RemoteFake,
	#superclass : #Object
}

{ #category : #testing }
RemoteFake >> isCharacter [
	^ true
]

{ #category : #testing }
RemoteFake >> isFloat [
	^ true
]

{ #category : #testing }
RemoteFake >> isFraction [
	^ true
]

{ #category : #testing }
RemoteFake >> isInteger [
	^ true
]

{ #category : #testing }
RemoteFake >> isNumber [
	^ true
]

{ #category : #testing }
RemoteFake >> isSymbol [
	^ true
]
