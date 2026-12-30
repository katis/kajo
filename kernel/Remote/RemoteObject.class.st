"A class whose instances pass by reference: given to the other side of a connection, one arrives there as a Remote. Only its methods marked <remote> can be called by an eventual send, from the other side or from this one.

Calls to one object that come over one connection do not overlap: the next starts when the one before has ended or has answered with a promise. While a call waits for the value of an answer over the same connection, a call that is part of making that answer comes in, as in a plain send that is called back. Two waits do not let it in, and only the limit ends them: one for an argument that is a promise (a <- echo: (b <- askBack: a) stands still; send (b <- askBack: a) value), and one through a task group (run:, or value in a task that the method spawned). A method that waits for what another call to the same object brings (a long poll) says <remote: #noLine> and runs beside the others; an object all of whose calls may overlap answers #noLine to lineRule.

A class with another superclass passes by reference when its class side answers true to passesByReference; its line has no rule but the mark, since lineRule is asked of a RemoteObject only. A marked method with a primitive cannot be called: write one that sends it."
Class {
	#name : #RemoteObject,
	#superclass : #Object
}

{ #category : #remote }
RemoteObject >> lineRule ^<Symbol | Nil> [
	"nil: calls to me do not overlap. #noLine: each runs beside the others."
	^ nil
]

{ #category : #pragmas }
RemoteObject class >> consumesPragmas [
	<consumesPragmas: #(#remote #remote:)>
	^ #(#remote #remote:)
]

{ #category : #testing }
RemoteObject class >> passesByReference ^<Boolean> [
	^ true
]
