"A send. isEventual: it was written with the arrow, receiver <- message (docs/modules/eventual-send.md), and compiles as the ordinary send eventualSend:withArguments:, never inlined."
Class {
	#name : #MessageNode,
	#superclass : #ParseNode,
	#instVars : [
		'receiver',
		'selector',
		'arguments',
		'inlined',
		'hidden',
		'eventual'
	]
}

{ #category : #accessing }
MessageNode >> arguments [
	^ arguments
]

{ #category : #accessing }
MessageNode >> beInlined [
	inlined := true
]

{ #category : #accessing }
MessageNode >> hidden [
	^ hidden
]

{ #category : #accessing }
MessageNode >> isEventual [
	^ eventual
]

{ #category : #accessing }
MessageNode >> isInlined [
	^ inlined
]

{ #category : #accessing }
MessageNode >> isSuper [
	^ receiver class == VariableNode and: [receiver name = 'super']
]

{ #category : #accessing }
MessageNode >> receiver [
	^ receiver
]

{ #category : #accessing }
MessageNode >> selector [
	^ selector
]

{ #category : #accessing }
MessageNode >> setReceiver: r selector: s arguments: a eventual: aBoolean [
	receiver := r.
	selector := s.
	arguments := a.
	inlined := false.
	eventual := aBoolean.
	hidden := OrderedCollection new
]

{ #category : #accessing }
MessageNode class >> receiver: r selector: s arguments: a line: n [
	^ self receiver: r selector: s arguments: a line: n eventual: false
]

{ #category : #accessing }
MessageNode class >> receiver: r selector: s arguments: a line: n eventual: aBoolean [
	^ self new setReceiver: r selector: s arguments: a eventual: aBoolean; line: n; yourself
]
