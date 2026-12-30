"Fails when it is asked what it is, for RemoteTest: a connection reads its class."
Class {
	#name : #RemoteTouchy,
	#superclass : #RemoteObject
}

{ #category : #remote }
RemoteTouchy >> enter [
	<remote>
	^ #entered
]

{ #category : #remote }
RemoteTouchy >> me [
	<remote>
	^ self
]

{ #category : #testing }
RemoteTouchy >> isBlock [
	^ self error: 'asked'
]

{ #category : #testing }
RemoteTouchy >> isCharacter [
	^ self error: 'asked'
]

{ #category : #testing }
RemoteTouchy >> isFloat [
	^ self error: 'asked'
]

{ #category : #testing }
RemoteTouchy >> isFraction [
	^ self error: 'asked'
]

{ #category : #testing }
RemoteTouchy >> isInteger [
	^ self error: 'asked'
]

{ #category : #testing }
RemoteTouchy >> isKindOf: aClass [
	^ self error: 'asked'
]

{ #category : #testing }
RemoteTouchy >> isSymbol [
	^ self error: 'asked'
]
